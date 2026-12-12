# ADR 0021: Arquitectura del AI Gateway

- Estado: aceptado (2026-12-12, Liga)
- Fecha: 2026-12-12
- Issue: #107

## Contexto

El Sprint 4 tiene que entregar el AI Gateway con una interfaz común de motores y streaming desde la API local con un proveedor de prueba ([roadmap](../roadmap/README.md)). La [arquitectura](../architecture/overview.md) deja "Arquitectura definitiva del AI Gateway" para este sprint. Restricciones:

- Caso base de 4 GB sin GPU ([ADR 0015](0015-caso-base-4-gb-sin-gpu.md)): el gateway corre siempre y no puede gastar la RAM del motor.
- Ningún puerto de red y egreso denegado por defecto ([ADR 0005](0005-seguridad-primero.md), [ADR 0014](0014-politica-de-red-y-modo-offline.md)).
- Un motor en la beta, `llama.cpp`, y más motores en la fase 6 sin cambiar las aplicaciones ([ADR 0009](0009-motores-locales-y-actualizaciones.md), [ADR 0012](0012-alcance-de-la-beta.md)).
- El contenido externo es dato, nunca instrucción ([ADR 0005](0005-seguridad-primero.md)).
- Rust para servicios de sistema; las dependencias, mejor si están en Ubuntu.

## Decisión

El AI Gateway es el proceso `nuxai-ai-core`, en Rust, que sirve un subconjunto de la API de OpenAI por un socket Unix, con token local, y habla con los motores a través de un adaptador por motor.

1. **Pila:** `tokio` y `axum` 0.8. Ubuntu 26.04 los empaqueta (`librust-tokio-dev` 1.48.0, `librust-axum-dev` 0.8.8, `librust-hyper-dev` 1.8.1, `librust-serde-json-dev` 1.0.145; comprobado con `apt-cache policy` en `ubuntu:26.04` el 2026-12-12). El código compila con el `rustc` 1.93.1 de Ubuntu 26.04 (`rust-version = "1.93"` y `rust-toolchain.toml`) para poder empaquetarlo con la cadena de la distro. Mientras no haya APT propio, las versiones se fijan con `Cargo.lock`.
2. **Transporte:** solo socket Unix, en `/run/nuxai/ai-core/gateway.sock` (`RuntimeDirectory=` de systemd), con permisos `0660`: el usuario del servicio y el grupo `nuxai`, que reúne a las personas que pueden usar la IA. Nada escucha en TCP, ni siquiera en `127.0.0.1`: cualquier proceso de cualquier usuario puede conectarse a un puerto local y un navegador puede alcanzarlo con DNS rebinding.
3. **Autenticación:** al arrancar, el gateway genera un token de 256 bits con `/dev/urandom` y lo escribe en `/run/nuxai/ai-core/token` con permisos `0640`. Cada petición lo trae en `Authorization: Bearer`. El token se compara en tiempo constante y cambia en cada arranque. `GET /health` no pide token y solo dice si el servicio está vivo.
4. **API v1, compatible con OpenAI:**
   - `GET /v1/models` y `POST /v1/chat/completions`, con respuesta completa o en streaming.
   - El streaming usa Server-Sent Events como la API de OpenAI (`data: {...}` y `data: [DONE]`), no WebSocket: así los clientes y SDK existentes funcionan sin cambios. Si el shell necesita eventos del sistema (estado `cargando` del [ADR 0019](0019-ciclo-de-vida-del-motor.md), modo offline), se añaden en el Sprint 11 con su propio ADR.
   - Extensión `nuxai_documents: [{source, content}]`: el contenido externo viaja aparte de `messages` para que el gateway y el motor sepan que es dato.
   - `tools` y `functions` se rechazan con 400 hasta que existan herramientas con permisos (fase 3).
   - Un cambio incompatible sube la versión (`/v2`) y va en un ADR.
5. **Interfaz común de motores:** el trait `Engine` (`id`, `models`, `chat`) recibe las instrucciones (`messages`) y los datos (`documents`) por separado y devuelve eventos de texto, de llamada a herramienta o de error. Cada adaptador coloca los datos en su plantilla en turnos o bloques que el modelo no trate como instrucciones. El primer motor es un proveedor de prueba determinista (`prueba`); `llama.cpp` llega en el Sprint 5.
6. **Defensas en el gateway, que no dependen del modelo:**
   - Entrada: se quitan de todo el texto los tokens especiales de las plantillas de chat (`<|im_start|>`, `<|eot_id|>`, `[INST]`, `<start_of_turn>`...) y los caracteres de control e invisibles, para que un documento no pueda abrir un turno de `system` falso.
   - Salida: se sustituye toda imagen Markdown o HTML con URL remota por `[imagen externa bloqueada]`, también si llega partida en el streaming, para que una inyección no exfiltre datos por la descarga de la imagen.
   - Una llamada a herramienta del modelo corta la respuesta (`finish_reason: content_filter`, `nuxai_blocked: tool_call_not_allowed`).
   - El registro guarda la forma de cada petición (modelo, número de mensajes y documentos), nunca su contenido.
7. **Servicio:** unidad systemd con usuario propio sin root, en el slice de IA con `MemoryMax=` ([ADR 0018](0018-presupuestos-de-recursos-y-oom.md)), `IPAddressDeny=any` y `RestrictAddressFamilies=AF_UNIX` ([ADR 0014](0014-politica-de-red-y-modo-offline.md)).

## Consecuencias

- Las aplicaciones usan cualquier cliente de OpenAI apuntando al socket; cambiar de motor no las toca.
- RAM: el binario de prueba ocupa unos 4 MB de RSS en reposo y tras 200 peticiones en streaming (medición en el PR de implementación, con el comando). Cabe igual en 4 y 8 GB; el presupuesto va a `tests/performance/presupuestos.env` cuando el servicio entre en la ISO.
- Un cliente que solo hable TCP necesita un puente explícito; no se ofrece ninguno.
- Quitar tokens especiales borra también textos legítimos que los contengan (por ejemplo, un documento que explique plantillas de chat). Se acepta: es raro y la alternativa es un cambio de rol.
- El filtro de salida bloquea imágenes remotas legítimas en las respuestas. Se podrá permitir por dominio con un ADR cuando haya interfaz que lo muestre.
- El token en un archivo depende de los permisos del sistema de archivos; un proceso del grupo `nuxai` puede leerlo. El aislamiento por aplicación llega con los portales y permisos de la fase 3.

## Alternativas consideradas

- **Python con FastAPI:** más ecosistema de IA, pero un intérprete residente en 4 GB y menos garantías en un servicio que corre siempre. Python queda para integración (ADR 0005, `CLAUDE.md`).
- **`hyper` directamente, sin `axum`:** una dependencia menos, más código propio de enrutado y extracción de JSON; `axum` ya está en Ubuntu.
- **TCP en `127.0.0.1`:** compatible con todo, pero accesible por cualquier usuario local y por DNS rebinding desde el navegador.
- **WebSocket para el streaming:** lo citaba la arquitectura, pero ningún cliente de OpenAI lo usa para chat; SSE es lo que esperan.
- **D-Bus:** natural en el escritorio, pero no es compatible con la API de OpenAI y obliga a escribir un cliente propio en cada app.

## Referencias

- `axum::serve` acepta `tokio::net::UnixListener` desde axum 0.8 (compilado y probado en el PR de implementación).
- Server-Sent Events: [HTML Living Standard, sección 9.2](https://html.spec.whatwg.org/multipage/server-sent-events.html).
