//! Rutas HTTP del gateway.
//!
//! - `GET /health`: estado, sin token (no revela nada).
//! - `GET /v1/models`: modelos del motor activo.
//! - `POST /v1/chat/completions`: respuesta completa o en streaming (SSE,
//!   como la API de OpenAI: `data: {...}` y al final `data: [DONE]`).
//!
//! Antes de llegar al motor, cada petición pasa el presupuesto y la admisión
//! (ADR 0025): una generación a la vez, cola acotada por prioridad y `429`
//! con `Retry-After` para lo que no cabe. El turno se suelta cuando termina
//! la respuesta o cuando el cliente se desconecta.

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

use crate::admission::{Admission, Budget, Class, Limits, Permit};
use crate::api::{ApiError, BLOCKED_TOOL_CALL, ChatRequest, ModelEntry, ModelList};
use crate::auth::check_bearer;
use crate::engine::{Engine, EngineEvent, EngineRequest};
use crate::guard::OutputGuard;

pub struct AppState {
    pub engine: Arc<dyn Engine>,
    pub token: String,
    counter: AtomicU64,
    admission: Admission,
    budget: Budget,
}

impl AppState {
    /// Gateway con la admisión y el presupuesto por defecto.
    pub fn new(engine: Arc<dyn Engine>, token: String) -> Arc<Self> {
        Self::with_admission(engine, token, Limits::default(), Budget::default())
    }

    pub fn with_admission(
        engine: Arc<dyn Engine>,
        token: String,
        limits: Limits,
        budget: Budget,
    ) -> Arc<Self> {
        Arc::new(Self {
            engine,
            token,
            counter: AtomicU64::new(0),
            admission: Admission::new(limits),
            budget,
        })
    }

    pub fn admission(&self) -> &Admission {
        &self.admission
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
    let mut engine_request = match request.into_engine_request() {
        Ok(r) => r,
        Err(e) => return error_response(&e),
    };
    if let Err(e) = apply_budget(&mut engine_request, state.budget) {
        return error_response(&e);
    }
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
    // Se pide turno al final, con la petición ya validada. Si el cliente se
    // desconecta mientras espera, hyper suelta este futuro y sale de la cola.
    let permit = match state.admission.acquire(Class::Chat).await {
        Ok(p) => p,
        Err(r) => return queue_full(r.retry_after_secs),
    };
    let model = engine_request.model.clone();
    let rx = state.engine.chat(engine_request);
    let meta = Meta {
        id: state.next_id(),
        model,
        created: now(),
    };
    if stream_mode {
        stream_response(rx, meta, permit)
    } else {
        let response = complete_response(rx, meta).await;
        drop(permit);
        response
    }
}

/// Presupuesto por petición (ADR 0025, punto 4): `400 context_length_exceeded`
/// antes de llegar al motor, y `max_tokens` siempre fijado.
fn apply_budget(request: &mut EngineRequest, budget: Budget) -> Result<(), ApiError> {
    let exceeded =
        |msg: &str| ApiError::new(StatusCode::BAD_REQUEST, "context_length_exceeded", msg);
    match request.max_tokens {
        Some(n) if n > budget.max_tokens => {
            return Err(exceeded(&format!(
                "max_tokens supera el máximo de este equipo ({})",
                budget.max_tokens
            )));
        }
        Some(_) => {}
        None => request.max_tokens = Some(budget.max_tokens),
    }
    let input: usize = request
        .messages
        .iter()
        .map(|m| m.content.len())
        .sum::<usize>()
        + request
            .documents
            .iter()
            .map(|d| d.source.len() + d.content.len())
            .sum::<usize>();
    if input > budget.max_input_bytes {
        return Err(exceeded(
            "la petición es demasiado larga para el contexto del modelo",
        ));
    }
    Ok(())
}

/// `429` con `Retry-After` y el error en formato OpenAI.
fn queue_full(retry_after_secs: u64) -> Response {
    let err = ApiError::new(
        StatusCode::TOO_MANY_REQUESTS,
        "queue_full",
        "el motor está ocupado; vuelve a intentarlo más tarde",
    );
    let mut response = error_response(&err);
    if let Ok(v) = header::HeaderValue::from_str(&retry_after_secs.to_string()) {
        response.headers_mut().insert(header::RETRY_AFTER, v);
    }
    response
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
    /// Turno de generación: se suelta al terminar o al soltarse el cuerpo
    /// (el cliente se desconectó).
    permit: Option<Permit>,
}

fn stream_response(rx: mpsc::Receiver<EngineEvent>, meta: Meta, permit: Permit) -> Response {
    let state = StreamState {
        rx,
        guard: OutputGuard::new(),
        meta,
        phase: Phase::Start,
        permit: Some(permit),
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
            st.permit = None;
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
