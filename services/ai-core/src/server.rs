//! Rutas HTTP del gateway.
//!
//! - `GET /health`: estado, sin token (no revela nada).
//! - `GET /v1/models`: modelos del motor activo.
//! - `POST /v1/chat/completions`: respuesta completa o en streaming (SSE,
//!   como la API de OpenAI: `data: {...}` y al final `data: [DONE]`).

use std::convert::Infallible;
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};

use axum::body::{Body, Bytes};
use axum::extract::State;
use axum::extract::rejection::JsonRejection;
use axum::http::{HeaderMap, StatusCode, header};
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post};
use axum::{Json, Router};
use futures_util::stream;
use serde_json::{Value, json};
use tokio::sync::mpsc;

use crate::api::{ApiError, BLOCKED_TOOL_CALL, ChatRequest, ModelEntry, ModelList};
use crate::auth::check_bearer;
use crate::engine::{Engine, EngineEvent};
use crate::guard::OutputGuard;

pub struct AppState {
    pub engine: Arc<dyn Engine>,
    pub token: String,
    counter: AtomicU64,
}

impl AppState {
    pub fn new(engine: Arc<dyn Engine>, token: String) -> Arc<Self> {
        Arc::new(Self {
            engine,
            token,
            counter: AtomicU64::new(0),
        })
    }

    fn next_id(&self) -> String {
        format!(
            "chatcmpl-nuxai-{}",
            self.counter.fetch_add(1, Ordering::Relaxed)
        )
    }
}

pub fn router(state: Arc<AppState>) -> Router {
    Router::new()
        .route("/health", get(health))
        .route("/v1/models", get(models))
        .route("/v1/chat/completions", post(chat))
        .with_state(state)
}

fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

fn error_response(err: &ApiError) -> Response {
    (err.status, Json(err.body())).into_response()
}

fn authorize(state: &AppState, headers: &HeaderMap) -> Result<(), Response> {
    let value = headers
        .get(header::AUTHORIZATION)
        .and_then(|v| v.to_str().ok());
    if check_bearer(value, &state.token) {
        Ok(())
    } else {
        Err(error_response(&ApiError::new(
            StatusCode::UNAUTHORIZED,
            "invalid_token",
            "falta el token local o no es válido",
        )))
    }
}

async fn health(State(state): State<Arc<AppState>>) -> Json<Value> {
    Json(json!({
        "status": "ok",
        "engine": state.engine.id(),
        "engine_state": state.engine.state(),
    }))
}

async fn models(State(state): State<Arc<AppState>>, headers: HeaderMap) -> Response {
    if let Err(resp) = authorize(&state, &headers) {
        return resp;
    }
    let created = now();
    let data = state
        .engine
        .models()
        .into_iter()
        .map(|m| ModelEntry {
            id: m.id,
            object: "model",
            created,
            owned_by: "nuxai",
        })
        .collect();
    Json(ModelList {
        object: "list",
        data,
    })
    .into_response()
}

async fn chat(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    body: Result<Json<ChatRequest>, JsonRejection>,
) -> Response {
    if let Err(resp) = authorize(&state, &headers) {
        return resp;
    }
    let Json(request) = match body {
        Ok(b) => b,
        Err(rej) => {
            return error_response(&ApiError::new(
                StatusCode::BAD_REQUEST,
                "invalid_json",
                rej.body_text(),
            ));
        }
    };
    let stream_mode = request.stream;
    let engine_request = match request.into_engine_request() {
        Ok(r) => r,
        Err(e) => return error_response(&e),
    };
    if !state
        .engine
        .models()
        .iter()
        .any(|m| m.id == engine_request.model)
    {
        return error_response(&ApiError::new(
            StatusCode::NOT_FOUND,
            "model_not_found",
            "el modelo pedido no existe en el motor activo",
        ));
    }
    if state.engine.state() == "sin-modelo" {
        return error_response(&ApiError::new(
            StatusCode::SERVICE_UNAVAILABLE,
            "model_not_installed",
            "el modelo no está instalado; instálalo con `nuxai-modelo instalar`",
        ));
    }
    // Se registra la forma de la petición, nunca su contenido (privacidad).
    eprintln!(
        "chat: model={} stream={} messages={} documents={}",
        engine_request.model,
        stream_mode,
        engine_request.messages.len(),
        engine_request.documents.len()
    );
    let model = engine_request.model.clone();
    let rx = state.engine.chat(engine_request);
    let meta = Meta {
        id: state.next_id(),
        model,
        created: now(),
    };
    if stream_mode {
        stream_response(rx, meta)
    } else {
        complete_response(rx, meta).await
    }
}

struct Meta {
    id: String,
    model: String,
    created: u64,
}

/// Cómo terminó la respuesta.
enum End {
    Stop,
    Blocked(&'static str),
    Failed(String),
}

async fn complete_response(mut rx: mpsc::Receiver<EngineEvent>, meta: Meta) -> Response {
    let mut guard = OutputGuard::new();
    let mut content = String::new();
    let mut end = End::Stop;
    while let Some(event) = rx.recv().await {
        match event {
            EngineEvent::Text(t) => content.push_str(&guard.push(&t)),
            EngineEvent::ToolCall { .. } => {
                end = End::Blocked(BLOCKED_TOOL_CALL);
                break;
            }
            EngineEvent::Error(e) => {
                end = End::Failed(e);
                break;
            }
        }
    }
    content.push_str(&guard.finish());
    let (finish_reason, blocked) = match end {
        End::Stop => ("stop", None),
        End::Blocked(why) => {
            eprintln!("chat: respuesta cortada: {why}");
            ("content_filter", Some(why))
        }
        End::Failed(e) => {
            eprintln!("chat: error del motor: {e}");
            return error_response(&ApiError::new(
                StatusCode::BAD_GATEWAY,
                "engine_error",
                "el motor falló al generar la respuesta",
            ));
        }
    };
    let mut body = json!({
        "id": meta.id,
        "object": "chat.completion",
        "created": meta.created,
        "model": meta.model,
        "choices": [{
            "index": 0,
            "message": { "role": "assistant", "content": content },
            "finish_reason": finish_reason
        }]
    });
    if let Some(why) = blocked {
        body["nuxai_blocked"] = json!(why);
    }
    Json(body).into_response()
}

fn chunk(meta: &Meta, delta: Value, finish_reason: Option<&str>) -> Value {
    json!({
        "id": meta.id,
        "object": "chat.completion.chunk",
        "created": meta.created,
        "model": meta.model,
        "choices": [{ "index": 0, "delta": delta, "finish_reason": finish_reason }]
    })
}

fn sse(value: &Value) -> String {
    format!("data: {value}\n\n")
}

const DONE: &str = "data: [DONE]\n\n";

enum Phase {
    Start,
    Body,
    Finished,
}

struct StreamState {
    rx: mpsc::Receiver<EngineEvent>,
    guard: OutputGuard,
    meta: Meta,
    phase: Phase,
}

fn stream_response(rx: mpsc::Receiver<EngineEvent>, meta: Meta) -> Response {
    let state = StreamState {
        rx,
        guard: OutputGuard::new(),
        meta,
        phase: Phase::Start,
    };
    let body = stream::unfold(state, |mut st| async move {
        let out = next_sse(&mut st).await?;
        Some((Ok::<Bytes, Infallible>(Bytes::from(out)), st))
    });
    Response::builder()
        .status(StatusCode::OK)
        .header(header::CONTENT_TYPE, "text/event-stream")
        .header(header::CACHE_CONTROL, "no-cache")
        .body(Body::from_stream(body))
        .unwrap_or_else(|_| StatusCode::INTERNAL_SERVER_ERROR.into_response())
}

/// Produce el siguiente bloque de eventos SSE o `None` cuando terminó.
async fn next_sse(st: &mut StreamState) -> Option<String> {
    match st.phase {
        Phase::Finished => None,
        Phase::Start => {
            st.phase = Phase::Body;
            Some(sse(&chunk(
                &st.meta,
                json!({ "role": "assistant", "content": "" }),
                None,
            )))
        }
        Phase::Body => loop {
            let end = match st.rx.recv().await {
                Some(EngineEvent::Text(t)) => {
                    let safe = st.guard.push(&t);
                    if safe.is_empty() {
                        continue;
                    }
                    return Some(sse(&chunk(&st.meta, json!({ "content": safe }), None)));
                }
                Some(EngineEvent::ToolCall { .. }) => End::Blocked(BLOCKED_TOOL_CALL),
                Some(EngineEvent::Error(e)) => End::Failed(e),
                None => End::Stop,
            };
            st.phase = Phase::Finished;
            let mut out = String::new();
            let rest = st.guard.finish();
            if !rest.is_empty() {
                out.push_str(&sse(&chunk(&st.meta, json!({ "content": rest }), None)));
            }
            match end {
                End::Stop => out.push_str(&sse(&chunk(&st.meta, json!({}), Some("stop")))),
                End::Blocked(why) => {
                    eprintln!("chat: respuesta cortada: {why}");
                    let mut last = chunk(&st.meta, json!({}), Some("content_filter"));
                    last["nuxai_blocked"] = json!(why);
                    out.push_str(&sse(&last));
                }
                End::Failed(e) => {
                    eprintln!("chat: error del motor: {e}");
                    let err = ApiError::new(
                        StatusCode::BAD_GATEWAY,
                        "engine_error",
                        "el motor falló al generar la respuesta",
                    );
                    out.push_str(&sse(&err.body()));
                }
            }
            out.push_str(DONE);
            return Some(out);
        },
    }
}
