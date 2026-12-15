# Dependencias aprobadas

Lista de las dependencias de terceros que una persona revisó. El CI rechaza cualquier dependencia que no esté aquí ([`scripts/ci/dependencias-aprobadas.py`](../../scripts/ci/dependencias-aprobadas.py), job `Dependencias aprobadas`), según la capa 4 de [código generado por IA](codigo-generado-por-ia.md): un paquete inventado o con un nombre parecido al real no entra sin que alguien lo mire.

## Cómo se aprueba una dependencia nueva

1. El PR que la añade la declara con el enlace a su repositorio oficial (regla 10 de [CLAUDE.md](../../CLAUDE.md)) y dice por qué hace falta.
2. Quien revisa comprueba en crates.io que el nombre es el del proyecto que se quiere (no uno parecido), que el repositorio es el oficial, la licencia, el mantenimiento y si Ubuntu 26.04 la empaqueta (se prefieren paquetes de Ubuntu).
3. Se añade una fila aquí en el mismo PR. El autor del PR no se aprueba a sí mismo: la fila la confirma una persona mantenedora al revisar.

La aprobación es por nombre de crate. Subir de versión uno ya aprobado no necesita una fila nueva: lo cubren el `Cargo.lock` y `cargo audit`. Una dependencia que no venga de crates.io (git, otro registro) siempre falla.

Python y JavaScript no tienen todavía archivos de bloqueo en el repo; cuando aparezcan `uv.lock` o `package-lock.json`, el chequeo se extiende a ellos en esa misma tarea.

## Rust (`Cargo.lock`)

Revisión inicial: 2026-12-15, 48 crates de `Cargo.lock`. Para cada uno se consultó la API de crates.io (`/api/v1/crates/<nombre>` y `/api/v1/crates/<nombre>/<versión>`): el repositorio es el que declara el crate en crates.io, la suma SHA-256 de la versión coincide con la del `Cargo.lock`, ninguna versión está retirada (*yanked*) y todas las licencias son compatibles con GPL-3.0-only ([ADR 0008](../decisions/0008-licencia.md)). La columna de Ubuntu dice si `resolute` (main o universe) tiene el paquete `librust-<crate>-dev` y en qué versión; la del `Cargo.lock` puede ser otra.

| Crate | Versión revisada | Licencia | Repositorio oficial (según crates.io) | Paquete en Ubuntu 26.04 | Por qué está |
|---|---|---|---|---|---|
| `atomic-waker` | 1.1.2 | Apache-2.0 OR MIT | <https://github.com/smol-rs/atomic-waker> | `1.1.2-1` | Vía `hyper` |
| `axum` | 0.8.9 | MIT | <https://github.com/tokio-rs/axum> | `0.8.8-8` | Directa de `nuxai-ai-core` |
| `axum-core` | 0.5.6 | MIT | <https://github.com/tokio-rs/axum> | `0.5.5+0.8.8-8` | Vía `axum` |
| `bytes` | 1.12.2 | MIT | <https://github.com/tokio-rs/bytes> | `1.11.1-1` | Vía `axum`, `axum-core`, `http`, `http-body` … |
| `errno` | 0.3.15 | MIT OR Apache-2.0 | <https://github.com/lambda-fairy/rust-errno> | `0.3.14-1` | Vía `signal-hook-registry` |
| `futures-core` | 0.3.34 | MIT OR Apache-2.0 | <https://github.com/rust-lang/futures-rs> | `0.3.31-1` | Vía `axum-core`, `futures-util`, `http-body-util`, `hyper` … |
| `futures-task` | 0.3.34 | MIT OR Apache-2.0 | <https://github.com/rust-lang/futures-rs> | `0.3.31-3` | Vía `futures-util` |
| `futures-util` | 0.3.34 | MIT OR Apache-2.0 | <https://github.com/rust-lang/futures-rs> | `0.3.31-1` | Directa de `nuxai-ai-core` |
| `http` | 1.6.0 | MIT OR Apache-2.0 | <https://github.com/hyperium/http> | `1.3.1-1` | Vía `axum`, `axum-core`, `http-body`, `http-body-util` … |
| `http-body` | 1.1.0 | MIT | <https://github.com/hyperium/http-body> | `1.0.1-1` | Vía `axum`, `axum-core`, `http-body-util`, `hyper` … |
| `http-body-util` | 0.1.5 | MIT | <https://github.com/hyperium/http-body> | `0.1.3-1` | Directa de `nuxai-ai-core` |
| `httparse` | 1.10.1 | MIT OR Apache-2.0 | <https://github.com/seanmonstar/httparse> | `1.10.1-1` | Vía `hyper` |
| `httpdate` | 1.0.3 | MIT OR Apache-2.0 | <https://github.com/pyfisch/httpdate> | `1.0.3-1` | Vía `hyper` |
| `hyper` | 1.13.1 | MIT | <https://github.com/hyperium/hyper> | `1.8.1-1` | Directa de `nuxai-ai-core` |
| `hyper-util` | 0.1.22 | MIT | <https://github.com/hyperium/hyper-util> | `0.1.19-1` | Directa de `nuxai-ai-core` |
| `itoa` | 1.0.19 | MIT OR Apache-2.0 | <https://github.com/dtolnay/itoa> | `1.0.15-1` | Vía `axum`, `http`, `hyper`, `serde_json` … |
| `libc` | 0.2.191 | MIT OR Apache-2.0 | <https://github.com/rust-lang/libc> | `0.2.178-2` | Vía `errno`, `mio`, `signal-hook-registry`, `socket2` … |
| `matchit` | 0.8.4 | MIT AND BSD-3-Clause | <https://github.com/ibraheemdev/matchit> | `0.8.6-2` | Vía `axum` |
| `memchr` | 2.8.4 | Unlicense OR MIT | <https://github.com/BurntSushi/memchr> | `2.7.6-1` | Vía `axum`, `serde_json` |
| `mime` | 0.3.18 | MIT OR Apache-2.0 | <https://github.com/hyperium/mime> | `0.3.17-1` | Vía `axum`, `axum-core` |
| `mio` | 1.2.6 | MIT | <https://github.com/tokio-rs/mio> | `1.1.1-1` | Vía `tokio` |
| `percent-encoding` | 2.3.2 | MIT OR Apache-2.0 | <https://github.com/servo/rust-url> | `2.3.2-2` | Vía `axum` |
| `pin-project-lite` | 0.2.19 | Apache-2.0 OR MIT | <https://github.com/taiki-e/pin-project-lite> | `0.2.16-1` | Vía `axum`, `axum-core`, `futures-util`, `http-body-util` … |
| `proc-macro2` | 1.0.107 | MIT OR Apache-2.0 | <https://github.com/dtolnay/proc-macro2> | `1.0.101-1` | Vía `quote`, `serde_derive`, `syn`, `tokio-macros` |
| `quote` | 1.0.47 | MIT OR Apache-2.0 | <https://github.com/dtolnay/quote> | `1.0.40-1` | Vía `serde_derive`, `syn`, `tokio-macros` |
| `serde` | 1.0.230 | MIT OR Apache-2.0 | <https://github.com/serde-rs/serde> | `1.0.228-3` | Directa de `nuxai-ai-core` |
| `serde_core` | 1.0.230 | MIT OR Apache-2.0 | <https://github.com/serde-rs/serde> | `1.0.228-2` | Vía `axum`, `serde`, `serde_json`, `serde_path_to_error` |
| `serde_derive` | 1.0.230 | MIT OR Apache-2.0 | <https://github.com/serde-rs/serde> | `1.0.228-2` | Vía `serde`, `serde_core` |
| `serde_json` | 1.0.157 | MIT OR Apache-2.0 | <https://github.com/serde-rs/json> | `1.0.145-2` | Directa de `nuxai-ai-core` |
| `serde_path_to_error` | 0.1.20 | MIT OR Apache-2.0 | <https://github.com/dtolnay/path-to-error> | `0.1.20-1` | Vía `axum` |
| `signal-hook-registry` | 1.4.9 | MIT OR Apache-2.0 | <https://github.com/vorner/signal-hook> | `1.4.0-1build1` | Vía `tokio` |
| `slab` | 0.4.12 | MIT | <https://github.com/tokio-rs/slab> | `0.4.9-1` | Vía `futures-util` |
| `smallvec` | 1.16.6 | MIT OR Apache-2.0 | <https://github.com/smallvec/smallvec> | `1.15.1-1` | Vía `hyper` |
| `socket2` | 0.6.7 | MIT OR Apache-2.0 | <https://github.com/rust-lang/socket2> | `0.5.10-1` | Vía `tokio` |
| `syn` | 3.0.10 | MIT OR Apache-2.0 | <https://github.com/dtolnay/syn> | `2.0.105-1` | Vía `serde_derive`, `tokio-macros` |
| `sync_wrapper` | 1.0.3 | Apache-2.0 | <https://github.com/Actyx/sync_wrapper> | `1.0.2-1` | Vía `axum`, `axum-core`, `tower` |
| `tokio` | 1.54.2 | MIT | <https://github.com/tokio-rs/tokio> | `1.48.0-2` | Directa de `nuxai-ai-core` |
| `tokio-macros` | 2.7.2 | MIT | <https://github.com/tokio-rs/tokio> | `2.6.0-1` | Vía `tokio` |
| `tower` | 0.5.3 | MIT | <https://github.com/tower-rs/tower> | `0.5.2-2` | Vía `axum` |
| `tower-layer` | 0.3.3 | MIT | <https://github.com/tower-rs/tower> | `0.3.3-1` | Vía `axum`, `axum-core`, `tower` |
| `tower-service` | 0.3.3 | MIT | <https://github.com/tower-rs/tower> | `0.3.3-1` | Vía `axum`, `axum-core`, `hyper-util`, `tower` |
| `try-lock` | 0.2.5 | MIT | <https://github.com/seanmonstar/try-lock> | `0.2.5-1` | Vía `want` |
| `unicode-ident` | 1.0.27 | (MIT OR Apache-2.0) AND Unicode-3.0 | <https://github.com/dtolnay/unicode-ident> | `1.0.13-1` | Vía `proc-macro2`, `syn` |
| `want` | 0.3.2 | MIT | <https://github.com/seanmonstar/want> | `0.3.0-1build1` | Vía `hyper` |
| `wasi` | 0.11.1+wasi-snapshot-preview1 | Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT | <https://github.com/bytecodealliance/wasi-rs> | No | Vía `mio`; solo en Windows/WASI, no se compila en Linux |
| `windows-link` | 0.2.1 | MIT OR Apache-2.0 | <https://github.com/microsoft/windows-rs> | No | Vía `windows-sys`; solo en Windows/WASI, no se compila en Linux |
| `windows-sys` | 0.61.2 | MIT OR Apache-2.0 | <https://github.com/microsoft/windows-rs> | No | Vía `errno`, `mio`, `socket2`, `tokio`; solo en Windows/WASI, no se compila en Linux |
| `zmij` | 1.0.23 | MIT | <https://github.com/dtolnay/zmij> | No | Vía `serde_json` |

### Observaciones de la revisión

- Las 8 dependencias directas son las de `services/ai-core/Cargo.toml`; las otras 40 llegan a través de ellas.
- `wasi`, `windows-link` y `windows-sys` están en el `Cargo.lock` porque Cargo resuelve todas las plataformas, pero no se compilan en Linux.
- 44 de los 48 crates tienen paquete en Ubuntu 26.04, a veces en otra versión mayor (`syn` 3 en el `Cargo.lock` frente a 2.0 en Ubuntu; `socket2` 0.6 frente a 0.5). Importa el día que el gateway se empaquete con las bibliotecas de Ubuntu en vez de crates.io.
- No se pudo abrir cada repositorio de GitHub desde la sesión que hizo la revisión (el proxy de red lo bloquea); el enlace es el que publica crates.io. Comando para comprobarlo: `curl -sI <repositorio> | head -1` debe dar `HTTP/2 200`.
