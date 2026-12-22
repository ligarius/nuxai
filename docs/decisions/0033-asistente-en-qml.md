# ADR 0033: El asistente de escritorio se construye con Qt 6/QML

- Estado: aceptado (2026-12-22, Liga)
- Fecha: 2026-12-16
- Issue: #182 (asistente mínimo de M1), #138 (gate de escritorio)
- Ajusta: [especificación maestra](../product/especificacion-maestra.md) §interfaz y [`CLAUDE.md`](../../CLAUDE.md) regla 5 (React + Tauri como interfaz por defecto), solo para el asistente

## Contexto

La especificación y `CLAUDE.md` dicen "TypeScript/React + Tauri para la interfaz, Qt 6/QML para piezas nativas". El gate de escritorio (#138, PR #188) midió la misma interfaz de chat con las dos tecnologías, en contenedor `ubuntu:26.04` con labwc sin pantalla, render por software, WebKitGTK 2.52.6 y Qt 6.10.2:

| App | Primer render (ms) | PSS (MiB) |
|---|---|---|
| Tauri 2.13.1, 2 repeticiones | 1498 / 859 | 369 / 361 |
| QML (`qml-qt6`), 2 repeticiones | 305 / 194 | 202 / 196 |

Con 8 GB como mínimo de la beta ([ADR 0032](0032-beta-con-8-gb.md), aceptado) la diferencia de PSS pesa menos, pero sigue a favor de QML en la edición lite de 4 GB, y el primer render es menos de la mitad del tiempo. El diseño elegido para el asistente (E: lanzador, panel y ventana con historial en un solo asistente de tres tamaños, Súper+Espacio; comentario en #182) necesita abrirse rápido desde un atajo, que es donde más se nota el primer render.

Liga eligió QML (Qt 6) por tarjeta el 2026-12-16.

## Decisión

1. **El asistente de escritorio (#182) se escribe en QML con Qt 6** de los paquetes de Ubuntu 26.04 (Qt 6.10.2, componente universe, como labwc y llama.cpp; ver #155).
2. **El proceso anfitrión es un binario C++ mínimo con Qt** (`QGuiApplication` + `QQmlApplicationEngine`). Hace solo tres cosas: leer el token de `/run/nuxai/ai-core/token`, hablar con el gateway por socket Unix (`QLocalSocket`, HTTP/1.1 y SSE, [ADR 0021](0021-arquitectura-del-ai-gateway.md)) y exponer a QML un objeto con la conversación. Toda la lógica de modelos, admisión y red sigue en el gateway (Rust).
3. **Contrato de renderizado (#146) en QML:**
   - El texto del modelo se muestra con `Text.PlainText` o con Markdown convertido por el anfitrión a un subconjunto sin imágenes, sin enlaces activos y sin HTML crudo; nunca `Text.RichText` ni `Text.StyledText` con contenido del modelo.
   - El motor QML se crea con una `QQmlNetworkAccessManagerFactory` que rechaza toda petición: ni imágenes, ni fuentes, ni `XMLHttpRequest` a la red, ni siquiera por error.
   - El QML del asistente se carga solo desde recursos compilados en el binario (`qrc:`), nunca desde rutas escribibles por el usuario.
4. **Accesibilidad (#159):** se usa con teclado y expone nombres y roles con `Accessible.*` de Qt Quick; se prueba con el lector de pantalla del escritorio.
5. **Tauri y React no se quitan de la especificación:** siguen disponibles para interfaces futuras que lo justifiquen con su propia medición. Este ADR solo fija la tecnología del asistente.

## Consecuencias

- El asistente comparte Qt con LXQt: parte de sus bibliotecas ya están en memoria en el escritorio de Nuxai. Cuánto ahorra se mide en la VM, no se supone.
- Entra C++ como lenguaje del repositorio, acotado al anfitrión del asistente. Hace falta añadirlo a [`docs/development/standards.md`](../development/standards.md) (formato con `clang-format`, compilación con avisos como errores y prueba con `QTest`) en el PR que cree el binario, con sus dependencias declaradas (regla 10 de `CLAUDE.md`).
- El código que maneja datos externos en C++ (respuestas SSE del gateway) es pequeño y se prueba con el mismo corpus adversarial del gateway (#146) y con entradas truncadas o mal formadas.
- La interfaz no se reutiliza tal cual fuera de Nuxai en un navegador; el AI Core sigue siendo usable desde cualquier cliente compatible con OpenAI ([ADR 0031](0031-plataforma-primero.md), aceptado), que es lo que se empaqueta para Ubuntu (#190).
- Los paquetes Qt son de universe: quedan bajo la misma decisión pendiente de soporte de seguridad que el resto (#155).

## Alternativas consideradas

- **Tauri 2 + React:** ecosistema web y componentes de chat y Markdown hechos; en el gate usó unos 160 MiB más de PSS y tardó más del doble en el primer cuadro, y suma un proceso de WebKit con su propia superficie de red que hay que cerrar con CSP.
- **QML con anfitrión en Python (PySide6, `python3-pyside6.*` 6.10.2 en universe):** sin C++ nuevo, pero carga el intérprete de Python en un proceso que se abre con cada atajo; su PSS no se ha medido. Si C++ resulta un problema de mantenimiento, se mide y se propone en otro ADR.
- **QML con anfitrión en Rust (cxx-qt):** no está empaquetado en Ubuntu 26.04 (hay `librust-cxx-dev`, pero ningún paquete `librust-cxx-qt*` ni `librust-qmetaobject*`); traerlo de crates.io choca con la preferencia por paquetes de Ubuntu.

## Verificaciones pendientes

- PSS y primer render del asistente real en la VM de 8 GB (y en la de 4 GB, informativo), con el método de `tests/performance/gate-escritorio.sh`, en reposo y con el motor cargado.
- Prueba de que la fábrica de red de QML rechaza las peticiones: un mensaje con `![x](http://…)`, `<img src=…>` y CSS remoto no produce ninguna conexión (prueba de egreso de `tests/security/`).
