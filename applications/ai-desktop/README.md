# Asistente de escritorio

Asistente de Nuxai en Qt 6/QML con un anfitrión C++ mínimo ([ADR 0033](../../docs/decisions/0033-asistente-en-qml.md), tarea [#182](https://github.com/ligarius/nuxai/issues/182)).

Hoy contiene el núcleo, sin interfaz:

- `src/nucleo/cliente_gateway.*`: cliente del AI Gateway por su socket Unix (`/run/nuxai/ai-core/gateway.sock`), con el token de sesión y la respuesta en streaming (SSE). Una petición a la vez; errores con el código del gateway (`model_not_installed`, `engine_error`...) o uno propio (`connection_failed`, `connection_closed`, `invalid_response`).
- `src/nucleo/http.*` y `src/nucleo/sse.*`: parsers incrementales con límites (cabeceras 16 KiB, cuerpo 8 MiB, evento 256 KiB).
- `src/nucleo/red_cerrada.*`: el motor QML no puede abrir conexiones de red; imágenes remotas y `XMLHttpRequest` fallan sin salir del proceso (contrato de renderizado, #146).

Probar (contenedor `ubuntu:26.04`, con podman o docker):

```sh
tests/unit/asistente-nucleo.sh
```

Siguiente paso: el lanzador y la ventana en QML (diseño E de #182).
