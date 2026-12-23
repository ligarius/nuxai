# Asistente de escritorio

Asistente de Nuxai en Qt 6/QML con un anfitrión C++ mínimo ([ADR 0033](../../docs/decisions/0033-asistente-en-qml.md), tarea [#182](https://github.com/ligarius/nuxai/issues/182)).

Contiene:

- `src/nucleo/cliente_gateway.*`: cliente del AI Gateway por su socket Unix (`/run/nuxai/ai-core/gateway.sock`), con el token de sesión y la respuesta en streaming (SSE). Una petición a la vez; errores con el código del gateway (`model_not_installed`, `engine_error`...) o uno propio (`connection_failed`, `connection_closed`, `invalid_response`).
- `src/nucleo/http.*` y `src/nucleo/sse.*`: parsers incrementales con límites (cabeceras 16 KiB, cuerpo 8 MiB, evento 256 KiB).
- `src/nucleo/red_cerrada.*`: el motor QML no puede abrir conexiones de red; imágenes remotas y `XMLHttpRequest` fallan sin salir del proceso (contrato de renderizado, #146).

Probar (formato, compilación y QTest en un contenedor `ubuntu:26.04`, con podman o docker):

```sh
tests/unit/asistente-nucleo.sh
```

- `src/conversacion.*`: la conversación para QML (mensajes, estado del motor según `GET /health`: `listo`, `cargando`, `respondiendo`, `sin-modelo`, `sin-servicio`, `sin-acceso`, `error`).
- `qml/Asistente.qml`: empieza como lanzador (una línea) y al enviar se abre como ventana con la conversación (diseño E de #182). Los mensajes se muestran siempre como texto plano. `Esc` cancela la respuesta o cierra.
- `src/main.cpp`: el programa `nuxai-asistente` (`--socket`, `--token-file`).

En la ISO: `distro/image-build/construir-iso.sh` lo compila (sin las pruebas, `-DNUXAI_PRUEBAS=OFF`) y lo instala en `/usr/bin/nuxai-asistente`, con su entrada en el menú (`nuxai-asistente.desktop`) y en el SBOM. labwc lo abre con **Súper+Espacio** (`distro/labwc/etc/skel/.config/labwc/rc.xml`).

Prueba en la VM: `tests/integration/conversar-vm.sh` lo abre con el atajo, pregunta, lee la respuesta por accesibilidad (como un lector de pantalla), mide el tiempo hasta la ventana y su PSS, y lo cierra con Esc (`tests/integration/asistente-vm-guion.py`).
