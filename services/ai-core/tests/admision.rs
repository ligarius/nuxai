//! Admisión de punta a punta sobre un socket Unix (ADR 0025, #180):
//! una sola generación activa, `429` con `Retry-After` para lo que no cabe,
//! salida de la cola al desconectarse, corte de la generación al
//! desconectarse durante el streaming y presupuesto por petición.

use std::path::PathBuf;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use nuxai_ai_core::admission::{Budget, Limits};
use nuxai_ai_core::engine::{Engine, EngineEvent, EngineRequest, ModelInfo};
use nuxai_ai_core::server::{AppState, router};
use serde_json::{Value, json};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::{UnixListener, UnixStream};
use tokio::sync::mpsc;

const TOKEN: &str = "token-de-prueba";
const MODEL: &str = "lento";

type TestResult = Result<(), Box<dyn std::error::Error>>;

/// Motor de prueba lento: cuenta generaciones activas, guarda el máximo y
/// los `max_tokens` recibidos, y deja de generar si el cliente se va.
#[derive(Default)]
struct Slow {
    active: AtomicUsize,
    max_active: AtomicUsize,
    calls: AtomicUsize,
    finished: AtomicUsize,
    max_tokens: Mutex<Vec<Option<u32>>>,
    tokens: usize,
}

struct SlowEngine(Arc<Slow>);

impl Engine for SlowEngine {
    fn id(&self) -> &str {
        "lento"
    }
    fn models(&self) -> Vec<ModelInfo> {
        vec![ModelInfo { id: MODEL.into() }]
    }
    fn chat(&self, request: EngineRequest) -> mpsc::Receiver<EngineEvent> {
        let (tx, rx) = mpsc::channel(1);
        let s = self.0.clone();
        s.calls.fetch_add(1, Ordering::SeqCst);
        if let Ok(mut v) = s.max_tokens.lock() {
            v.push(request.max_tokens);
        }
        let now = s.active.fetch_add(1, Ordering::SeqCst) + 1;
        s.max_active.fetch_max(now, Ordering::SeqCst);
        tokio::spawn(async move {
            for i in 0..s.tokens {
                tokio::time::sleep(Duration::from_millis(40)).await;
                if tx.send(EngineEvent::Text(format!("t{i} "))).await.is_err() {
                    break;
                }
            }
            s.active.fetch_sub(1, Ordering::SeqCst);
            s.finished.fetch_add(1, Ordering::SeqCst);
        });
        rx
    }
}

struct Gateway {
    socket: PathBuf,
    state: Arc<AppState>,
}

fn unique_dir() -> PathBuf {
    static NEXT: AtomicUsize = AtomicUsize::new(0);
    let n = NEXT.fetch_add(1, Ordering::SeqCst);
    std::env::temp_dir().join(format!("nuxai-adm-{}-{n}", std::process::id()))
}

async fn start(
    slow: &Arc<Slow>,
    limits: Limits,
    budget: Budget,
) -> Result<Gateway, Box<dyn std::error::Error>> {
    let dir = unique_dir();
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir)?;
    let socket = dir.join("gateway.sock");
    let listener = UnixListener::bind(&socket)?;
    let state = AppState::with_admission(
        Arc::new(SlowEngine(slow.clone())),
        TOKEN.into(),
        limits,
        budget,
    );
    let app = router(state.clone());
    tokio::spawn(async move {
        let _ = axum::serve(listener, app).await;
    });
    Ok(Gateway { socket, state })
}

fn slow(tokens: usize) -> Arc<Slow> {
    Arc::new(Slow {
        tokens,
        ..Slow::default()
    })
}

fn limits(chat_queue: usize) -> Limits {
    Limits {
        generations: 1,
        queue: [0, chat_queue, 0],
        retry_per_request: Duration::from_secs(7),
    }
}

fn chat(stream: bool, extra: Value) -> Value {
    let mut body = json!({
        "model": MODEL,
        "stream": stream,
        "messages": [{"role": "user", "content": "hola"}]
    });
    if let (Some(b), Some(e)) = (body.as_object_mut(), extra.as_object()) {
        for (k, v) in e {
            b.insert(k.clone(), v.clone());
        }
    }
    body
}

async fn send(gw: &Gateway, body: &Value) -> Result<UnixStream, Box<dyn std::error::Error>> {
    let mut stream = UnixStream::connect(&gw.socket).await?;
    let body = body.to_string();
    let req = format!(
        "POST /v1/chat/completions HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\
         Authorization: Bearer {TOKEN}\r\nContent-Type: application/json\r\n\
         Content-Length: {}\r\n\r\n{body}",
        body.len()
    );
    stream.write_all(req.as_bytes()).await?;
    Ok(stream)
}

/// Estado HTTP, encabezados y cuerpo crudo.
async fn finish(
    mut stream: UnixStream,
) -> Result<(u16, String, String), Box<dyn std::error::Error>> {
    let mut raw = Vec::new();
    stream.read_to_end(&mut raw).await?;
    let text = String::from_utf8(raw)?;
    let (head, rest) = text.split_once("\r\n\r\n").ok_or("respuesta sin cuerpo")?;
    let status: u16 = head.split(' ').nth(1).ok_or("sin estado")?.parse()?;
    Ok((status, head.to_ascii_lowercase(), rest.to_string()))
}

async fn wait_until(what: impl Fn() -> bool) -> bool {
    for _ in 0..100 {
        if what() {
            return true;
        }
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    false
}

#[tokio::test]
async fn concurrent_clients_get_one_generation_and_the_rest_429() -> TestResult {
    let s = slow(5);
    let gw = start(&s, limits(1), Budget::default()).await?;
    let mut streams = Vec::new();
    for _ in 0..4 {
        streams.push(send(&gw, &chat(true, json!({}))).await?);
        tokio::time::sleep(Duration::from_millis(15)).await;
    }
    let mut ok = 0;
    let mut rejected = 0;
    for st in streams {
        let (status, head, body) = finish(st).await?;
        match status {
            200 => ok += 1,
            429 => {
                rejected += 1;
                assert!(head.contains("retry-after: "), "falta Retry-After: {head}");
                let v: Value = serde_json::from_str(&body)?;
                assert_eq!(v["error"]["code"], "queue_full");
            }
            other => return Err(format!("estado inesperado {other}: {body}").into()),
        }
    }
    assert_eq!((ok, rejected), (2, 2), "1 activa + 1 en cola, 2 rechazadas");
    assert_eq!(
        s.max_active.load(Ordering::SeqCst),
        1,
        "más de una generación a la vez"
    );
    Ok(())
}

#[tokio::test]
async fn retry_after_counts_who_is_ahead() -> TestResult {
    let s = slow(5);
    let gw = start(&s, limits(0), Budget::default()).await?;
    let first = send(&gw, &chat(true, json!({}))).await?;
    assert!(wait_until(|| s.active.load(Ordering::SeqCst) == 1).await);
    let (status, head, _) = finish(send(&gw, &chat(false, json!({}))).await?).await?;
    assert_eq!(status, 429);
    assert!(head.contains("retry-after: 7"), "{head}");
    drop(first);
    Ok(())
}

#[tokio::test]
async fn a_queued_client_that_leaves_does_not_hold_a_place() -> TestResult {
    let s = slow(6);
    let gw = start(&s, limits(1), Budget::default()).await?;
    let first = send(&gw, &chat(true, json!({}))).await?;
    assert!(wait_until(|| s.active.load(Ordering::SeqCst) == 1).await);

    let leaver = send(&gw, &chat(true, json!({}))).await?;
    assert!(wait_until(|| gw.state.admission().snapshot() == (1, 1)).await);
    drop(leaver);
    assert!(
        wait_until(|| gw.state.admission().snapshot() == (1, 0)).await,
        "quien se fue sigue en la cola"
    );

    let third = send(&gw, &chat(false, json!({}))).await?;
    let (status, _, body) = finish(third).await?;
    assert_eq!(status, 200, "{body}");
    assert_eq!(
        s.calls.load(Ordering::SeqCst),
        2,
        "quien se fue llegó al motor"
    );
    drop(first);
    Ok(())
}

#[tokio::test]
async fn disconnecting_mid_stream_stops_the_generation_and_frees_the_turn() -> TestResult {
    let s = slow(50);
    let gw = start(&s, limits(1), Budget::default()).await?;
    let mut first = send(&gw, &chat(true, json!({}))).await?;
    let mut buf = [0u8; 256];
    let n = first.read(&mut buf).await?;
    assert!(n > 0);
    assert!(wait_until(|| s.active.load(Ordering::SeqCst) == 1).await);
    drop(first);
    assert!(
        wait_until(|| s.finished.load(Ordering::SeqCst) == 1).await,
        "la generación siguió después de la desconexión"
    );
    assert_eq!(gw.state.admission().snapshot(), (0, 0));
    Ok(())
}

#[tokio::test]
async fn max_tokens_over_the_cap_is_rejected_before_the_engine() -> TestResult {
    let s = slow(1);
    let budget = Budget {
        max_tokens: 64,
        max_input_bytes: 1000,
    };
    let gw = start(&s, limits(1), budget).await?;
    let (status, _, body) =
        finish(send(&gw, &chat(false, json!({"max_tokens": 65}))).await?).await?;
    assert_eq!(status, 400);
    let v: Value = serde_json::from_str(&body)?;
    assert_eq!(v["error"]["code"], "context_length_exceeded");

    let big = "x".repeat(1001);
    let body = json!({"model": MODEL, "messages": [{"role": "user", "content": big}]});
    let (status, _, body) = finish(send(&gw, &body).await?).await?;
    assert_eq!(status, 400);
    let v: Value = serde_json::from_str(&body)?;
    assert_eq!(v["error"]["code"], "context_length_exceeded");

    let docs = json!({"nuxai_documents": [{"source": "a", "content": "y".repeat(996)}]});
    let (status, _, _) = finish(send(&gw, &chat(false, docs)).await?).await?;
    assert_eq!(status, 400, "los documentos cuentan para el presupuesto");
    assert_eq!(s.calls.load(Ordering::SeqCst), 0, "llegó al motor");
    Ok(())
}

#[tokio::test]
async fn max_tokens_is_passed_to_the_engine_with_the_cap_as_default() -> TestResult {
    let s = slow(1);
    let budget = Budget {
        max_tokens: 64,
        max_input_bytes: 1000,
    };
    let gw = start(&s, limits(1), budget).await?;
    let (status, _, _) = finish(send(&gw, &chat(false, json!({"max_tokens": 10}))).await?).await?;
    assert_eq!(status, 200);
    let (status, _, _) = finish(send(&gw, &chat(false, json!({}))).await?).await?;
    assert_eq!(status, 200);
    let (status, _, _) =
        finish(send(&gw, &chat(false, json!({"max_completion_tokens": 12}))).await?).await?;
    assert_eq!(status, 200);
    let seen = s.max_tokens.lock().map(|v| v.clone()).unwrap_or_default();
    assert_eq!(seen, vec![Some(10), Some(64), Some(12)]);
    Ok(())
}
