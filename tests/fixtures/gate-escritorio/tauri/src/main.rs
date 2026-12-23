//! App Tauri 2 mínima del gate de escritorio (#138): muestra ../ui y escribe
//! `NUXAI-PRIMER-RENDER <ms desde la época>` cuando la página avisa de su
//! primer cuadro pintado (cambia el título a "pintado" tras dos
//! requestAnimationFrame), el punto equivalente al primer frameSwapped de QML.

use std::time::{SystemTime, UNIX_EPOCH};

use tauri::{WebviewUrl, WebviewWindowBuilder};

fn main() {
    let app = tauri::Builder::default()
        .setup(|app| {
            WebviewWindowBuilder::new(app, "main", WebviewUrl::default())
                .title("Nuxai · gate de escritorio")
                .inner_size(800.0, 600.0)
                .on_document_title_changed(|_ventana, titulo| {
                    if titulo == "pintado" {
                        let ms = SystemTime::now()
                            .duration_since(UNIX_EPOCH)
                            .map(|d| d.as_millis())
                            .unwrap_or(0);
                        println!("NUXAI-PRIMER-RENDER {ms}");
                    }
                })
                .build()?;
            Ok(())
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
