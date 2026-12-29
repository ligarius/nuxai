# Gate de escritorio: Tauri 2 frente a Qt 6/QML

Tarea [#138](https://github.com/ligarius/nuxai/issues/138), M1.4 de la ruta demo. Antes de escribir el asistente mínimo ([#182](https://github.com/ligarius/nuxai/issues/182)) se mide cuánto cuesta la misma interfaz de chat con las dos tecnologías que permite [CLAUDE.md](../../CLAUDE.md): Tauri 2 (WebKitGTK) y Qt 6/QML. La cifra de WebKitGTK sola con una página vacía (`tests/performance/webkit-pss.sh`, 341–375 MiB) es solo un piso.

## Qué se mide

Dos apps de prueba en [`tests/fixtures/gate-escritorio/`](../../tests/fixtures/gate-escritorio/), fuera de `applications/` y fuera de la ISO:

- `tauri/`: app Tauri 2.13.1 que muestra `ui/` (HTML, CSS y JavaScript sin dependencias, CSP estricta).
- `qml/main.qml`: la misma interfaz en QML, abierta con el visor `qml` del paquete `qml-qt6`.

Las dos muestran 20 mensajes y una respuesta de 300 fragmentos en streaming simulado (uno cada 10 ms). [`tests/performance/gate-escritorio.sh`](../../tests/performance/gate-escritorio.sh) las abre una detrás de otra en labwc sin pantalla dentro de un contenedor `ubuntu:26.04` y, por repetición, mide:

- **Primer render**: del lanzamiento a la línea `NUXAI-PRIMER-RENDER`, en el primer cuadro pintado. QML: primer `frameSwapped`. Tauri: la página cambia su título a `pintado` tras dos `requestAnimationFrame` y la app lo recibe con `on_document_title_changed`.
- **PSS**: suma de `/proc/<pid>/smaps_rollup` de los procesos de la app tras 15 s (el streaming ya terminó). Tauri: binario + `WebKitWebProcess` + `WebKitNetworkProcess`.
- **Pico de RSS**: suma de `VmHWM`. Es RSS, no PSS: cuenta entera cada biblioteca compartida.

## Resultado en contenedor (2026-12-16)

Comando: `NUXAI_MOTOR=docker NUXAI_REPETICIONES=2 NUXAI_CA_EXTRA=/root/.ccr/ca-bundle.crt tests/performance/gate-escritorio.sh` en el sandbox de desarrollo (sin GPU, render por software). WebKitGTK 2.52.6-0ubuntu0.26.04.2, Qt 6.10.2+dfsg-7, rustc 1.93.1 de Ubuntu.

| App | Repetición | Primer render (ms) | PSS (MiB) | Pico RSS (MiB) |
|---|---|---|---|---|
| Tauri | 1 | 1498 | 369 | 556 |
| Tauri | 2 | 859 | 361 | 540 |
| QML | 1 | 305 | 202 | 211 |
| QML | 2 | 194 | 196 | 205 |

El job `Gate de escritorio (Tauri frente a QML, medición)` del CI repite la medición con 3 repeticiones y deja la tabla en el resumen del job: esa es la cifra que cuenta.

Lectura: con esta interfaz, QML usa unos 160 MiB menos de PSS y dibuja su primer cuadro en menos de la mitad del tiempo. La primera repetición de cada app es más lenta (bibliotecas aún fuera de la caché). Liga eligió QML para el asistente el 2026-12-16; la decisión va como ADR propuesto en el PR [#199](https://github.com/ligarius/nuxai/pull/199). Esta página solo da la medición.

## Con 8 GB como base

La beta pide 8 GB ([ADR 0032](../decisions/0032-beta-con-8-gb.md), aceptado): la diferencia de PSS medida (unos 160–200 MiB) es alrededor del 2–2,5 % de la RAM del equipo base, frente al 4–5 % en 4 GB: deja de ser decisiva. Lo que sigue a favor de QML sin cambiar con la RAM es el primer render (menos de la mitad del tiempo en las dos mediciones) y que comparte Qt con LXQt. A favor de Tauri pesan el ecosistema web (React, componentes de chat y Markdown ya hechos) y que la interfaz es la misma que podría servir fuera de Nuxai (plataforma primero, decisión de Liga del 2026-12-16). Con esta lectura Liga eligió QML (ver arriba); la medición en la VM sigue pendiente.

## Límites

- Contenedor en el runner, no la VM de referencia: el PSS de un proceso no depende de la RAM total, pero lo que comparte con el resto del escritorio (Qt de LXQt, por ejemplo) cambia el reparto.
- Sin el sandbox de bubblewrap de WebKit, que no funciona en un contenedor sin privilegios: en el sistema real WebKit añade ese proceso.
- Interfaz de ejemplo: una interfaz React real suma su JavaScript; una QML real suma sus componentes.
- El primer render no incluye el arranque en frío del disco (páginas ya en caché tras compilar).

## Verificaciones pendientes

- Medir en la VM de 8 GB (referencia del ADR 0032) y en la de 4 GB, con Nuxai instalado, en reposo y con el motor cargado (criterio de aceptación de #138): instalar el binario Tauri y `qml-qt6` en la VM por un disco virtio, como hace `tests/performance/oom-comparar-vm.sh` con systemd-oomd, y ejecutar `smem -t -k -c "name pss"` con cada app abierta 120 s.
