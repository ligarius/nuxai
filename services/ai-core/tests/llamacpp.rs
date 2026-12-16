//! Adaptador de llama.cpp contra un `llama-server` falso en un socket Unix:
//! streaming, errores del motor y motor ausente. La prueba con el
//! `llama-server` real de Ubuntu 26.04 está en `tests/integration/motor-llamacpp.sh`.

use std::path::PathBuf;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};

use axum::Router;
use axum::body::Body;
use axum::extract::State;
use axum::http::StatusCode;
use axum::response::Response;
use axum::routing::post;
use nuxai_ai_core::engine::{Document, Engine, EngineEvent, EngineRequest, Message, Role};
use nuxai_ai_core::engines::llamacpp::LlamaCppEngine;
use serde_json::Value;
use tokio::net::UnixListener;

type TestResult = Result<(), Box<dyn std::error::Error>>;

#[derive(Clone)]
struct Fake {
    status: StatusCode,
    body: &'static str,
    seen: Arc<Mutex<Option<Value>>>,
    /// Respuestas 503 "Loading model" antes de contestar de verdad.
    loading: Arc<AtomicUsize>,
}

async fn completions(State(fake): State<Fake>, body: String) -> Response {
    if fake
        .loading
        .fetch_update(Ordering::SeqCst, Ordering::SeqCst, |n| n.checked_sub(1))
        .is_ok()
    {
        return Response::builder()
            .status(StatusCode::SERVICE_UNAVAILABLE)
            .body(Body::from("{\"error\":{\"message\":\"Loading model\"}}"))
            .unwrap_or_default();
    }
    if let Ok(mut seen) = fake.seen.lock() {
        *seen = serde_json::from_str(&body).ok();
    }
    Response::builder()
        .status(fake.status)
        .header("content-type", "text/event-stream")
        .body(Body::from(fake.body))
        .unwrap_or_default()
}

/// Directorio único por prueba: las pruebas corren en paralelo y la hora sola
/// puede repetirse (dos pruebas con el mismo socket dan AddrInUse).
fn temp_socket(name: &str) -> PathBuf {
    static NEXT: AtomicUsize = AtomicUsize::new(0);
    let n = NEXT.fetch_add(1, Ordering::SeqCst);
    let dir = std::env::temp_dir().join(format!("nuxai-llama-{}-{n}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    let _ = std::fs::create_dir_all(&dir);
    dir.join(name)
}

async fn start_fake(
    status: StatusCode,
    body: &'static str,
) -> Result<(PathBuf, Arc<Mutex<Option<Value>>>), Box<dyn std::error::Error>> {
    start_fake_loading(status, body, 0).await
}

async fn start_fake_loading(
    status: StatusCode,
    body: &'static str,
    loading: usize,
) -> Result<(PathBuf, Arc<Mutex<Option<Value>>>), Box<dyn std::error::Error>> {
    let socket = temp_socket("motor.sock");
    let listener = UnixListener::bind(&socket)?;
    let seen = Arc::new(Mutex::new(None));
    let app = Router::new()
        .route("/v1/chat/completions", post(completions))
        .with_state(Fake {
            status,
            body,
            seen: seen.clone(),
            loading: Arc::new(AtomicUsize::new(loading)),
        });
    tokio::spawn(async move {
        let _ = axum::serve(listener, app).await;
    });
    Ok((socket, seen))
}

fn request() -> EngineRequest {
    EngineRequest {
        model: "modelo".into(),
        messages: vec![Message {
            role: Role::User,
            content: "resume".into(),
        }],
        documents: vec![Document {
            source: "a.txt".into(),
            content: "dato".into(),
        }],
        max_tokens: Some(32),
    }
}

async fn collect(engine: &LlamaCppEngine) -> Vec<EngineEvent> {
    let mut rx = engine.chat(request());
    let mut events = Vec::new();
    while let Some(e) = rx.recv().await {
        events.push(e);
    }
    events
}

const STREAM: &str = "data: {\"choices\":[{\"delta\":{\"role\":\"assistant\",\"content\":null}}]}\n\n\
data: {\"choices\":[{\"delta\":{\"content\":\"Ho\"},\"finish_reason\":null}]}\n\n\
data: {\"choices\":[{\"delta\":{\"content\":\"la\"},\"finish_reason\":null}]}\n\n\
data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"stop\"}]}\n\n\
data: [DONE]\n\n";

#[tokio::test]
async fn streams_text_and_sends_documents_as_data() -> TestResult {
    let (socket, seen) = start_fake(StatusCode::OK, STREAM).await?;
    let engine = LlamaCppEngine::new(&socket, "modelo");
    assert_eq!(engine.id(), "llama.cpp");
    assert_eq!(engine.models()[0].id, "modelo");

    let events = collect(&engine).await;
    assert_eq!(
        events,
        vec![
            EngineEvent::Text("Ho".into()),
            EngineEvent::Text("la".into())
        ]
    );

    let body = seen
        .lock()
        .map_err(|e| e.to_string())?
        .clone()
        .ok_or("sin cuerpo")?;
    assert_eq!(body["stream"], true);
    assert_eq!(body["max_tokens"], 32, "el tope de tokens llega al motor");
    let messages = body["messages"].as_array().ok_or("sin mensajes")?;
    assert_eq!(messages[0]["role"], "system");
    assert_eq!(
        messages[1]["content"],
        "<datos fuente=\"a.txt\">\ndato\n</datos>\n\nresume"
    );
    Ok(())
}

#[tokio::test]
async fn engine_error_in_stream_ends_with_error() -> TestResult {
    let body = "data: {\"choices\":[{\"delta\":{\"content\":\"a\"}}]}\n\n\
                data: {\"error\":{\"code\":500,\"message\":\"sin memoria\"}}\n\n";
    let (socket, _) = start_fake(StatusCode::OK, body).await?;
    let events = collect(&LlamaCppEngine::new(&socket, "modelo")).await;
    assert_eq!(
        events,
        vec![
            EngineEvent::Text("a".into()),
            EngineEvent::Error("el motor falló durante la generación (código 500)".into())
        ]
    );
    Ok(())
}

#[tokio::test]
async fn waits_while_the_model_loads_and_reports_it() -> TestResult {
    // Tres 503 "Loading model" y después la respuesta: el motor espera,
    // informa `cargando` mientras tanto y vuelve a `listo`.
    let (socket, _) = start_fake_loading(StatusCode::OK, STREAM, 3).await?;
    let engine = LlamaCppEngine::new(&socket, "modelo");
    assert_eq!(engine.state(), "listo");
    let mut rx = engine.chat(request());
    let mut saw_loading = false;
    let mut events = Vec::new();
    loop {
        tokio::select! {
            e = rx.recv() => match e {
                Some(e) => events.push(e),
                None => break,
            },
            _ = tokio::time::sleep(std::time::Duration::from_millis(20)) => {
                saw_loading |= engine.state() == "cargando";
            }
        }
    }
    assert!(saw_loading, "no se vio el estado cargando");
    assert_eq!(engine.state(), "listo");
    assert_eq!(
        events,
        vec![
            EngineEvent::Text("Ho".into()),
            EngineEvent::Text("la".into())
        ]
    );
    Ok(())
}

#[tokio::test]
async fn engine_http_error_carries_its_message() -> TestResult {
    let (socket, _) = start_fake(
        StatusCode::BAD_REQUEST,
        "{\"error\":{\"code\":400,\"message\":\"request exceeds the available context size\"}}",
    )
    .await?;
    let events = collect(&LlamaCppEngine::new(&socket, "modelo")).await;
    assert_eq!(
        events,
        vec![EngineEvent::Error(
            "el motor respondió 400: la conversación no cabe en el contexto del modelo".into()
        )]
    );
    Ok(())
}

#[tokio::test]
async fn unknown_engine_errors_do_not_echo_content() -> TestResult {
    let (socket, _) = start_fake(
        StatusCode::INTERNAL_SERVER_ERROR,
        "{\"error\":{\"code\":500,\"message\":\"Failed to parse input at pos 3: secreto\"}}",
    )
    .await?;
    let events = collect(&LlamaCppEngine::new(&socket, "modelo")).await;
    assert_eq!(
        events,
        vec![EngineEvent::Error("el motor respondió 500".into())]
    );
    Ok(())
}

#[tokio::test]
async fn stream_cut_before_the_end_is_an_error() -> TestResult {
    // El motor cierra la conexión a mitad (por ejemplo, murió): no es una respuesta completa.
    let body = "data: {\"choices\":[{\"delta\":{\"content\":\"a\"}}]}\n\n";
    let (socket, _) = start_fake(StatusCode::OK, body).await?;
    let events = collect(&LlamaCppEngine::new(&socket, "modelo")).await;
    assert_eq!(
        events,
        vec![
            EngineEvent::Text("a".into()),
            EngineEvent::Error("el motor cortó la respuesta antes de terminar".into())
        ]
    );
    Ok(())
}

#[tokio::test]
async fn missing_engine_is_an_error_not_a_hang() -> TestResult {
    let socket = temp_socket("no-existe.sock");
    let events = collect(&LlamaCppEngine::new(&socket, "modelo")).await;
    assert_eq!(
        events,
        vec![EngineEvent::Error("el motor no está disponible".into())]
    );
    Ok(())
}

#[tokio::test]
async fn missing_model_file_says_so_without_calling_the_engine() -> TestResult {
    // El motor respondería bien, pero el archivo del modelo no existe: el
    // gateway no lo despierta (el motor fallaría al cargar) y lo dice.
    let (socket, seen) = start_fake(StatusCode::OK, STREAM).await?;
    let archivo = std::env::temp_dir().join(format!("nuxai-no-existe-{}.gguf", std::process::id()));
    let engine = LlamaCppEngine::new(&socket, "modelo").with_model_file(&archivo);
    assert_eq!(engine.state(), "sin-modelo");
    let events = collect(&engine).await;
    assert_eq!(
        events,
        vec![EngineEvent::Error(
            "el modelo no está instalado (nuxai-modelo instalar)".into()
        )]
    );
    assert!(seen.lock().map_err(|e| e.to_string())?.is_none());
    Ok(())
}

#[tokio::test]
async fn present_model_file_works_as_usual() -> TestResult {
    let (socket, _seen) = start_fake(StatusCode::OK, STREAM).await?;
    let archivo = std::env::temp_dir().join(format!("nuxai-modelo-{}.gguf", std::process::id()));
    std::fs::write(&archivo, b"GGUF")?;
    let engine = LlamaCppEngine::new(&socket, "modelo").with_model_file(&archivo);
    assert_eq!(engine.state(), "listo");
    let events = collect(&engine).await;
    std::fs::remove_file(&archivo)?;
    assert_eq!(
        events,
        vec![
            EngineEvent::Text("Ho".into()),
            EngineEvent::Text("la".into())
        ]
    );
    Ok(())
}
