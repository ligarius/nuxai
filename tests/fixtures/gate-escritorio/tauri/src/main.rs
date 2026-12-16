//! App Tauri 2 mínima del gate de escritorio (#138): muestra ../ui y escribe
//! `NUXAI-PRIMER-RENDER <ms desde la época>` cuando la página termina de cargar.

use std::time::{SystemTime, UNIX_EPOCH};

use tauri::webview::PageLoadEvent;

fn main() {
    let app = tauri::Builder::default()
        .on_page_load(|_webview, payload| {
            if matches!(payload.event(), PageLoadEvent::Finished) {
                let ms = SystemTime::now()
                    .duration_since(UNIX_EPOCH)
                    .map(|d| d.as_millis())
                    .unwrap_or(0);
                println!("NUXAI-PRIMER-RENDER {ms}");
            }
        })
        .build(tauri::generate_context!());
    match app {
        Ok(app) => app.run(|_, _| {}),
        Err(e) => {
            eprintln!("no se pudo iniciar tauri: {e}");
            std::process::exit(1);
        }
    }
}
