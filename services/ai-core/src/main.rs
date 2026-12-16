//! `nuxai-ai-core`: arranca el AI Gateway en un socket Unix.
//!
//! Uso:
//!   nuxai-ai-core [--socket RUTA] [--token-file RUTA] [--engine prueba|prueba-obediente]
//!   nuxai-ai-core --engine llama.cpp --motor-socket RUTA --modelo ID [--modelo-archivo RUTA] [...]
//!
//! Con `llama.cpp`, `--motor-socket` es el socket Unix de `llama-server` y
//! `--modelo` el id con que se expone el modelo a los clientes. Con
//! `--modelo-archivo`, si el GGUF no existe el gateway responde que el modelo
//! no está instalado en vez de despertar al motor.
//!
//! Admisión (ADR 0025): `--contexto N` (tokens de contexto del motor, de
//! `NUXAI_CONTEXTO`; fija el presupuesto por petición), `--generaciones N`
//! (a la vez, por defecto 1) y `--cola-chat N` (en espera, por defecto 1).
//!
//! Sin `--socket` ni `--token-file` usa `$RUNTIME_DIRECTORY` (lo fija systemd
//! con `RuntimeDirectory=`): `gateway.sock` y `token`.

use std::fs;
use std::os::unix::fs::{FileTypeExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::sync::Arc;

use nuxai_ai_core::admission::{Budget, Limits};
use nuxai_ai_core::auth::{generate_token, write_token_file};
use nuxai_ai_core::engine::Engine;
use nuxai_ai_core::engines::llamacpp::LlamaCppEngine;
use nuxai_ai_core::engines::prueba::{Obedience, PruebaEngine};
use nuxai_ai_core::server::{AppState, router};
use tokio::net::UnixListener;
use tokio::signal::unix::{SignalKind, signal};

struct Options {
    socket: PathBuf,
    token_file: PathBuf,
    engine: String,
    motor_socket: Option<PathBuf>,
    modelo: Option<String>,
    modelo_archivo: Option<PathBuf>,
    limits: Limits,
    budget: Budget,
}

const USAGE: &str = "uso: nuxai-ai-core [--socket RUTA] [--token-file RUTA] \
                     [--engine prueba|prueba-obediente|llama.cpp] \
                     [--motor-socket RUTA --modelo ID [--modelo-archivo RUTA]] \
                     [--contexto N] [--generaciones N] [--cola-chat N]";

fn number<T: std::str::FromStr>(name: &str, value: String) -> Result<T, String> {
    value
        .parse()
        .map_err(|_| format!("{name} necesita un número: {value}"))
}

fn parse_args() -> Result<Options, String> {
    let runtime = std::env::var_os("RUNTIME_DIRECTORY").map(PathBuf::from);
    let mut socket = runtime.as_ref().map(|d| d.join("gateway.sock"));
    let mut token_file = runtime.as_ref().map(|d| d.join("token"));
    let mut engine = "prueba".to_string();
    let mut motor_socket = None;
    let mut modelo = None;
    let mut modelo_archivo = None;
    let mut limits = Limits::default();
    let mut budget = Budget::default();
    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        let mut value = || args.next().ok_or(format!("falta el valor de {arg}"));
        match arg.as_str() {
            "--socket" => socket = Some(PathBuf::from(value()?)),
            "--token-file" => token_file = Some(PathBuf::from(value()?)),
            "--engine" => engine = value()?,
            "--motor-socket" => motor_socket = Some(PathBuf::from(value()?)),
            "--modelo" => modelo = Some(value()?),
            "--modelo-archivo" => modelo_archivo = Some(PathBuf::from(value()?)),
            "--contexto" => budget = Budget::for_context(number(&arg, value()?)?),
            "--generaciones" => limits.generations = number(&arg, value()?)?,
            "--cola-chat" => limits.queue[1] = number(&arg, value()?)?,
            "--help" | "-h" => return Err(USAGE.into()),
            other => return Err(format!("opción desconocida: {other}")),
        }
    }
    Ok(Options {
        socket: socket.ok_or("falta --socket y no hay RUNTIME_DIRECTORY")?,
        token_file: token_file.ok_or("falta --token-file y no hay RUNTIME_DIRECTORY")?,
        engine,
        motor_socket,
        modelo,
        modelo_archivo,
        limits,
        budget,
    })
}

fn make_engine(opts: &Options) -> Result<Arc<dyn Engine>, String> {
    match opts.engine.as_str() {
        "prueba" => Ok(Arc::new(PruebaEngine::new(Obedience::TrustedRolesOnly))),
        // Solo para el corpus de prompt injection: un modelo que obedece a los datos.
        "prueba-obediente" => Ok(Arc::new(PruebaEngine::new(Obedience::Everything))),
        "llama.cpp" => {
            let socket = opts
                .motor_socket
                .clone()
                .ok_or("llama.cpp necesita --motor-socket")?;
            let modelo = opts.modelo.clone().ok_or("llama.cpp necesita --modelo")?;
            let mut engine = LlamaCppEngine::new(socket, modelo);
            if let Some(archivo) = opts.modelo_archivo.clone() {
                engine = engine.with_model_file(archivo);
            }
            Ok(Arc::new(engine))
        }
        other => Err(format!(
            "motor desconocido: {other} (en esta versión: prueba, llama.cpp)"
        )),
    }
}

/// Borra un socket viejo de un arranque anterior, pero nunca otro tipo de archivo.
fn remove_stale_socket(path: &Path) -> Result<(), String> {
    match fs::symlink_metadata(path) {
        Ok(meta) if meta.file_type().is_socket() => {
            fs::remove_file(path).map_err(|e| format!("no se pudo borrar {}: {e}", path.display()))
        }
        Ok(_) => Err(format!("{} existe y no es un socket", path.display())),
        Err(_) => Ok(()),
    }
}

async fn run(opts: Options) -> Result<(), String> {
    let engine = make_engine(&opts)?;
    let token = generate_token().map_err(|e| format!("no se pudo generar el token: {e}"))?;
    write_token_file(&opts.token_file, &token)
        .map_err(|e| format!("no se pudo escribir {}: {e}", opts.token_file.display()))?;

    remove_stale_socket(&opts.socket)?;
    let listener = UnixListener::bind(&opts.socket)
        .map_err(|e| format!("no se pudo abrir {}: {e}", opts.socket.display()))?;
    // Dueño y grupo de clientes leen y escriben; nadie más.
    fs::set_permissions(&opts.socket, fs::Permissions::from_mode(0o660))
        .map_err(|e| format!("no se pudieron fijar los permisos del socket: {e}"))?;
    eprintln!(
        "nuxai-ai-core escuchando en {} con el motor {}",
        opts.socket.display(),
        engine.id()
    );

    let mut term = signal(SignalKind::terminate()).map_err(|e| e.to_string())?;
    let mut int = signal(SignalKind::interrupt()).map_err(|e| e.to_string())?;
    let shutdown = async move {
        tokio::select! {
            _ = term.recv() => {}
            _ = int.recv() => {}
        }
    };
    let state = AppState::with_admission(engine, token, opts.limits.clone(), opts.budget);
    let result = axum::serve(listener, router(state))
        .with_graceful_shutdown(shutdown)
        .await
        .map_err(|e| e.to_string());
    let _ = fs::remove_file(&opts.socket);
    let _ = fs::remove_file(&opts.token_file);
    eprintln!("nuxai-ai-core detenido");
    result
}

fn main() -> ExitCode {
    let opts = match parse_args() {
        Ok(o) => o,
        Err(e) => {
            eprintln!("{e}");
            return ExitCode::from(2);
        }
    };
    let runtime = match tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
    {
        Ok(r) => r,
        Err(e) => {
            eprintln!("no se pudo iniciar tokio: {e}");
            return ExitCode::FAILURE;
        }
    };
    match runtime.block_on(run(opts)) {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("{e}");
            ExitCode::FAILURE
        }
    }
}
