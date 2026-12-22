# Auditoría contra el estándar de ingeniería

- Fecha: 2026-12-10. Repo en `main` e5d1698 (roadmap revisado, PR #59; ADR 0011–0014 propuestos, PR #58).
- Estándar: sección "Estándar de ingeniería" de [CLAUDE.md](../../CLAUDE.md) y los 12 puntos técnicos que la acompañan.
- Proyecto: Nuxai, Ubuntu 26.04 LTS + LXQt + labwc + Wayland. Equipo: una persona (Liga) que desarrolla solo con Claude Code. Beta: S19 con el alcance del [roadmap](../roadmap/README.md) y el ADR 0012.
- Issue: #75. Sin código de producto.

Marcas: **V** verificado (comando ejecutado o archivo leído, evidencia citada) · **P** pendiente (comando en la sección 5).

## Hechos comprobados en esta auditoría

Ejecutados en un contenedor `ubuntu:26.04` (`ubuntu@sha256:a8417def3fc37c2d8cf513fe69ef871d415a45a27847779fae461c5047710edd`) con `apt-cache policy`, `apt-cache show` y los binarios instalados:

| # | Hecho | Comando |
|---|---|---|
| H1 | `llama.cpp` 8681+dfsg-1, `libggml0` 0.9.11-1. `libggml0` trae variantes de CPU en `/usr/lib/x86_64-linux-gnu/ggml/backends0/`: `x64`, `sse42`, `sandybridge`, `ivybridge`, `haswell`, `skylakex`, `icelake`, `alderlake`, `zen4`, `sapphirerapids` y otras | `dpkg -L libggml0` |
| H2 | Sin AVX2 carga el backend `sse42`: con `qemu-x86_64 -cpu Nehalem` y `-cpu Westmere` el log dice `loaded CPU backend from .../libggml-cpu-sse42.so`; con `-cpu Haswell`, `libggml-cpu-haswell.so`. No se probó inferencia: el sandbox no llega a Hugging Face (HTTP 403 del proxy) | `qemu-x86_64 -cpu Nehalem /usr/bin/llama-server --version` |
| H3 | `llama-server` tiene `--sleep-idle-seconds` (por defecto -1), `--models-max` (por defecto 4, modo router), `--models-dir`, y `--host` por defecto 127.0.0.1 o socket Unix si termina en `.sock` | `llama-server --help` |
| H4 | `libggml0-backend-vulkan`, `-hip` y `-blas` 0.9.11-1 existen; `libggml0-backend-cuda` no | `apt-cache policy` |
| H5 | `nvidia-driver-580` 580.196.07-0ubuntu0.26.04.1 y módulos precompilados `linux-modules-nvidia-580-generic` en el archivo; `linux-image-generic-hwe-26.04` existe; `mesa-vulkan-drivers` 26.2.4 | `apt-cache policy`, `apt-cache search` |
| H6 | `whisper.cpp` 1.8.3 (sin paquete de modelos), `tesseract-ocr` 5.5.0, `tesseract-ocr-spa` 4.1.0, `ocrmypdf` 16.13, `espeak-ng` 1.52, `mbrola` 3.3. El paquete `piper` es "GTK application to configure gaming devices" (libratbag), no el TTS Piper | `apt-cache show piper` |
| H7 | systemd 259.9, `systemd-oomd` 259.9 (paquete aparte), `systemd-zram-generator` 1.2.1, `smem` 1.5, `nftables` 1.1.6, `tcpdump` 4.99.6 | `apt-cache policy` |
| H8 | `cosign` 2.6.2, `diffoscope` 314, `reprotest` 0.7.32, `python3-spdx-tools` 0.8.3, `sbsigntool` 0.9.4, `mokutil` 0.7.2, `tpm2-tools` 5.7. No están: `syft`, `trivy`, `cyclonedx-cli`, `promptfoo`, `garak`, `intel-npu-driver` | `apt-cache policy` |
| H9 | `python3-gguf` 8681 y `python3-safetensors` 0.6.2 en el archivo | `apt-cache policy` |
| H10 | `nvtop` 3.2.0, `intel-gpu-tools` 2.3, `radeontop` 1.4, `lm-sensors` 3.6.2, `powertop` 2.15 | `apt-cache policy` |

## 1. Tabla de auditoría

Estado: **Cumple** · **Parcial** · **Falta**.

| Punto | Estado | Evidencia del repo | Hueco | Acción |
|---|---|---|---|---|
| 1. Capa de cómputo | Parcial | V: ADR 0011 (el día de la auditoría, en propuesta; aceptado el 2026-12-11) con tabla de paquetes (H4); #48, #52, #53 abiertas. V: CPU sin AVX2 carga `sse42` (H2) | Sin decisión; sin prueba de inferencia sin AVX2; sin prueba de "sin backend acelerado cae a CPU"; P: módulos NVIDIA del archivo firmados por Canonical; NPU sin userspace en el archivo (H8) | Decidir #48 con Vulkan + CPU para la beta (ADR 0016); #68 inferencia sin AVX2; criterio de caída a CPU en #48; NPU fuera (ya en S21) |
| 2. Presupuestos de recursos | Falta | V: ninguna cifra de RAM en `docs/`; solo "presupuesto de RAM de Tauri" en S8 sin número | Sin método, sin cifras, sin límites por unidad, sin protección del escritorio frente al OOM | ADR 0018 (#64); medición en #61 desde S2 |
| 3. Carga bajo demanda | Falta | V: ADR 0009 dice "un solo motor activo por defecto", sin obligarlo ni definir descarga | Sin descarga por inactividad, sin estado "cargando", `--models-max` por defecto es 4 (H3) | ADR 0019 (#67) |
| 4. Reversibilidad | Parcial | V: ADR 0003 (APT + snapshots); #54 prueba de rollback escrita antes de implementarla; método en ADR 0007 (#4) | El estándar pide rollback probado en CI antes de tener ISO; #54 depende de #5 (la ISO). Sin snapshot antes de cambiar driver o motor | Recomendación al hilo del S3: correr #54 primero sobre la VM de desarrollo con btrfs + snapper (H: `snapper` 0.10.6 y `btrfs-progs` 6.17.1 existen; `grub-btrfs` no). No se crea issue para no duplicar #54 |
| 5. Modelos | Parcial | V: ADR 0013 propuesto (caché por SHA-256, fuente permitida, cuota, licencia); #57 | Formatos seguros (nunca pickle) no están en el ADR; "ningún modelo grande en la ISO" solo en el roadmap, sin prueba | #70 amplía #57; límite de tamaño en el job de la ISO |
| 6. Recomendación por medición | Falta | V: `spec.md` define perfiles por especificación ("desde 8 GB", "GPU dedicada") | Sin bench, sin etiquetas, sin cifras | ADR 0020 (#69); umbrales con datos de #52 |
| 7. Local-first verificable | Parcial | V: ADR 0014 (el día de la auditoría, en propuesta; aceptado el 2026-12-12) (`IPAddressDeny=any`, modo offline, aviso); #55, #56. V: `servicios-base.sh` comprueba con `ss` en la VM que solo escucha udp/68 | La prueba de escucha no corre en el CI; ningún documento dice "sin telemetría" (`grep -rni telemetr docs` sin resultados) | #65 escucha en CI; "Sin telemetría" ya entra en CLAUDE.md (#74); añadirlo a `spec.md` en #51 |
| 8. Agentes | Parcial (planificado) | V: ADR 0005; roadmap S12–S14 (solo lectura antes de S14, manifiesto estático, registro, corpus en CI) | Corpus de prompt injection en S4 sin issue; ADR de sandbox aún no existe (S12, correcto por fase) | #66 corpus en S4. Las tareas de S12+ se crean al iniciar el sprint (regla del roadmap) |
| 9. IA implícita antes que agentes | Parcial | V: STT y TTS en S10 (ADR 0012) | No hay OCR; la búsqueda (S17) va después de los agentes; el TTS Piper no está en el archivo (H6) | ADR 0016 (#62) reordena; #71 OCR y motor de TTS |
| 10. Cadena de suministro | Parcial | V: acciones fijadas por SHA, `permissions: {}`, gitleaks por SHA-256, CodeQL, Dependabot (`ci.yml`, `security.yml`) | Imagen `ubuntu:26.04` por etiqueta, no por digest; sin SBOM, sin build reproducible medido, sin firma de release definida | #73 digest; ADR 0017 (#63) firma, SBOM y reproducibilidad |
| 11. Coherencia documental | Parcial | V: `overview.md` muestra Ollama en el diagrama y en interfaces; `README.md` lista los cuatro motores como capa 4; ADR 0006 en "propuesto" con #1 cerrada; especificación maestra fuera del repo | Documentos que contradicen ADR 0009/0012 | #51 y #50 (ya existen; incluir `README.md` en #51) |
| 12. Observabilidad | Falta | V: nada en el repo; #52 mide tokens/s en runner manual | Sin RAM/VRAM por proceso, energía ni temperatura; sin formato comunitario | #72 (S11) y formato del reporte en ADR 0020 |

Antipatrones prohibidos:

| Antipatrón | Estado en el repo |
|---|---|
| Chatbot como propuesta de valor | Riesgo: el asistente (S9) va antes que la IA implícita (S10). ADR 0016 lo invierte en valor, no en calendario |
| Nube por defecto | No: BYOK con permiso (spec, ADR 0014) |
| Telemetría | No hay; tampoco estaba prohibida por escrito hasta #74 |
| Modelos gigantes en la instalación | No: "ningún modelo grande viene preinstalado" (roadmap). Falta la prueba (#70) |
| Versiones de driver, toolkit y framework desincronizadas | Riesgo: `nvidia-cuda-toolkit` 12.4 frente a driver 580, y ROCm 7.1 frente a `libggml0-backend-hip`. Mitigado si la beta usa solo CPU y Vulkan (ADR 0016) |
| Agentes con shell sin límites | No: solo lectura hasta S14 (roadmap) |
| Microservicios prematuros | Riesgo: la arquitectura lista 7 servicios (`services/ai-*`). Propuesta: un solo proceso `ai-core` en la beta hasta que la medición justifique separarlo (ver riesgos) |
| Varios motores activos | Prohibido por ADR 0019 (aceptado 2026-12-11); aún sin prueba que lo obligue |
| Cifras de rendimiento sin medir | No hay cifras; la tabla de perfiles usa especificaciones (ADR 0020) |
| "Cumple" sin evidencia | `puerta-fase-0.md` cita evidencia; esta auditoría marca V/P |

## 2. ADR propuestos

Archivos en `docs/decisions/`, todos propuestos el 2026-12-10. Estado al 2026-12-16: Liga aceptó del 0016 al 0020; el 0015 sigue propuesto.

| ADR | Título | Decisión en una línea | Issue |
|---|---|---|---|
| [0015](../decisions/0015-caso-base-4-gb-sin-gpu.md) | El equipo de 4 GB sin GPU es el caso base | Mínimo x86-64, 4 GB, sin GPU; cada función declara su comportamiento en 4 y 8 GB con cifra medida | #60 |
| [0016](../decisions/0016-ia-implicita-antes-que-agentes.md) | IA implícita antes que agentes y recorte para una persona | Índice y búsqueda antes que agentes, OCR en la beta, agentes de solo lectura en la beta, CPU + Vulkan | #62 |
| [0017](../decisions/0017-firma-sbom-y-reproducibilidad.md) | Firma, SBOM y reproducibilidad | Firma con llave en hardware fuera del CI, SBOM SPDX desde `dpkg`, doble build comparado en el CI | #63 |
| [0018](../decisions/0018-presupuestos-de-recursos-y-oom.md) | Presupuestos de RAM y OOM | Método único (PSS + cgroup), cifras versionadas, slice de IA con límites y `systemd-oomd`; el escritorio no muere | #64 |
| [0019](../decisions/0019-ciclo-de-vida-del-motor.md) | Ciclo de vida del motor | Carga al pedir, descarga por inactividad, un modelo y un motor, estado "cargando", socket Unix | #67 |
| [0020](../decisions/0020-recomendacion-por-medicion.md) | Recomendación por medición | Bench corto en el primer arranque; etiquetas fluido/usable/no recomendado con tokens/s y pico de RAM | #69 |

No se duplican: ADR 0007 (ISO, #4), 0011 (cómputo, #48), 0012 (beta, #49), 0013 (caché, #57), 0014 (red, #55).

## 3. Issues creados

Todos con los 7 campos de la plantilla Tarea. Ninguno repite #3–#7 ni #47–#57.

| Issue | Sprint | Título |
|---|---|---|
| #60 | S2 | ADR 0015: el equipo de 4 GB sin GPU es el caso base |
| #61 | S2 | Medir la RAM en reposo del escritorio con un método reproducible en el CI |
| #62 | S2 | ADR 0016: IA implícita antes que agentes y recorte de alcance |
| #73 | S2 | Fijar por digest las imágenes de contenedor de las pruebas |
| #74 | S2 | Agregar el estándar de ingeniería a CLAUDE.md |
| #75 | S2 | Esta auditoría |
| #63 | S3 | ADR 0017: firma con llave en hardware, SBOM y reproducibilidad |
| #64 | S4 | ADR 0018: presupuestos de RAM, límites por unidad y OOM |
| #65 | S4 | Prueba de escucha en el CI: nada fuera de loopback |
| #66 | S4 | Corpus inicial de prompt injection en el CI |
| #67 | S5 | ADR 0019: carga bajo demanda, descarga por inactividad, un motor |
| #68 | S5 | Inferencia de llama.cpp en CPU sin AVX2 en el CI |
| #69 | S7 | ADR 0020: recomendación por medición |
| #70 | S7 | Solo formatos de modelo seguros y ningún modelo grande en la ISO |
| #71 | S10 | OCR local y motor de TTS disponible en Ubuntu 26.04 |
| #72 | S11 | Observabilidad local: RAM, VRAM, tokens/s, energía y temperatura |

## 4. Plan de CI

Jobs que hacen fallar el estándar. Los cuatro existentes son checks requeridos del ruleset de `main`.

| Job | Qué hace fallar | Desde | Issue | Estado |
|---|---|---|---|---|
| `Lint de Markdown`, `ShellCheck` | Docs y scripts mal formados | Hoy | #6 | V: existe |
| `Búsqueda de secretos (gitleaks)` | Secretos en el historial de `HEAD` | Hoy | #6 | V: existe |
| `CodeQL (workflows de Actions)` | Fallos en workflows; añadir Rust, Python y TS cuando haya código | Hoy | #6 | V: existe |
| `fijado` (nuevo) | `uses:` sin SHA, imagen sin digest, `curl \| sh` o `wget \| sh` en el repo | S2 | #73 | P |
| `presupuesto-ram` | Mediana de RAM en reposo por encima de `presupuestos.env` | S2 (escritorio), S4+ (servicios) | #61, #64 | P |
| `rollback` | Tras actualización rota, el estado anterior no arranca | S3 (pedido: antes de la ISO) | #54 | P |
| `iso` + `reproducible` + tamaño | La ISO no arranca, dos builds difieren sin issue, o hay un modelo grande dentro | S3 | #7, #63, #70 | P |
| `escucha` | Socket en escucha fuera de loopback no listado | S4 | #65 | P |
| `egreso` + `offline` | Conexión saliente no autorizada; en offline, cualquiera | S4 | #56 | P |
| `prompt-injection` | El sistema obedece un caso del corpus | S4 | #66 | P |
| `cpu-sin-avx2` | Sin inferencia con `-cpu Nehalem` | S5 | #68 | P |
| `motor-inactividad` | El motor no libera RAM tras inactividad o hay dos cargados | S5 | #67 | P |
| `bench` (manual, self-hosted) | Solo registra cifras reales; nunca desde PR de forks | S2 | #52 | P |
| `oom-escritorio` (VM) | La sesión muere bajo presión de memoria | S4 | #64 | P |

## 5. Verificaciones pendientes

| # | Qué falta comprobar | Comando exacto | Estado (2026-12-15) |
|---|---|---|---|
| P1 | Inferencia real sin AVX2 | `qemu-x86_64 -cpu Nehalem /usr/bin/llama-cli -m modelo.gguf -p hola -n 16 --no-warmup` (modelo fijado por suma; requiere red a la fuente) | Hecha: #68, PR #120. Job `Inferencia en CPU sin AVX2 (qemu Nehalem)`: carga `libggml-cpu-sse42.so` y genera tokens con un modelo real |
| P2 | Vulkan acelera en una iGPU real | `llama-bench -m modelo.gguf -dev Vulkan0` frente a `-dev none` en equipo real; antes, `llama-bench --help` para confirmar `-dev` en la versión 8681 | Pendiente, hardware real: #52 |
| P3 | Los módulos NVIDIA del archivo están firmados por Canonical | `apt-cache search --names-only '^linux-signatures-nvidia.*generic'` y en equipo con Secure Boot: `mokutil --sb-state; modinfo nvidia \| grep -i signer` | Pendiente, hardware real: #52 y #53 |
| P4 | `--sleep-idle-seconds` libera la RAM del modelo | `llama-server -m modelo.gguf --host /run/nuxai/llm.sock --sleep-idle-seconds 30 &` y `grep Pss /proc/$(pgrep llama-server)/smaps_rollup` antes y 40 s después de una petición | Hecha: #67, PR #119. `--sleep-idle-seconds 5`: PSS 1030 → 16 MiB; el diseño final para el motor con `systemd-socket-proxyd --exit-idle-time` y `StopWhenUnneeded`, probado con systemd 259 (`motor-bajo-demanda.sh`) |
| P5 | `systemd-oomd` viene activo en una instalación mínima de 26.04 | En la VM: `systemctl is-enabled systemd-oomd; oomctl` | Comprobada: **no**. Nuxai no instala `systemd-oomd` (solo lo recomiendan `ubuntu-desktop` y `gnome-settings-daemon`); el slice usa `MemoryMax` y el OOM del kernel (#64). Decisión en #137 |
| P6 | Directivas de memoria de systemd 259 | `man 5 systemd.resource-control \| grep -nE 'MemoryHigh=\|MemoryMax=\|MemoryLow=\|ManagedOOMMemoryPressure='` | Pendiente |
| P7 | RAM en reposo del escritorio en la VM de 4 GB | `scripts/setup/create-dev-vm.sh` y en la sesión: `smem -t -k -c "name pss"` tras 120 s de reposo | Medida en el CI (mediana 495 MiB usados en reposo, `tests/performance/presupuestos.env`); #61 sigue abierta |
| P8 | `llama-server` acepta un socket heredado de systemd | `llama-server --help \| grep -i -E 'socket\|fd'` | Pendiente |
| P9 | Endpoint de métricas de `llama-server` | `llama-server --help \| grep -i metrics` | Pendiente |
| P10 | VRAM por proceso en `fdinfo` de DRM con Mesa y NVIDIA | `grep drm- /proc/<pid>/fdinfo/*` en equipo real | Pendiente, hardware real: #72 |
| P11 | WebKitGTK (Tauri) cabe en el presupuesto de 4 GB | Medir PSS de una app Tauri mínima en la VM con `smem` (S8) | Primera cifra: WebKitGTK solo, en contenedor (`tests/performance/webkit-pss.sh`, ver abajo). App Tauri en la VM de 4 GB: #138, primera tarea del S8 |
| P12 | Dependabot actualiza digests de imágenes usadas desde scripts | Documentación oficial de Dependabot, ecosistema `docker` | Pendiente: #73 |
| P13 | `tesseract-ocr-spa` 4.1.0 es compatible con `tesseract` 5.5 | `tesseract --list-langs` y OCR de una imagen de prueba en `ubuntu:26.04` | Pendiente: #71 |

### Medición de P11 (2026-12-15)

`tests/performance/webkit-pss.sh`: ventana GTK 3 con un WebView de WebKitGTK 4.1 (2.52.6, el motor de Tauri 2 en Linux) mostrando una página local vacía, en labwc sin pantalla dentro de `ubuntu:26.04`, 20 s de reposo. Tres ejecuciones en la sesión de Claude Code y una en el job `PSS de WebKitGTK (P11, medición)` del CI:

| Ejecución | PSS total | Principal (Python + GTK) | `WebKitWebProcess` | `WebKitNetworkProcess` |
|---|---|---|---|---|
| Local 1 | 344 MiB | 136 MiB | 184 MiB | 24 MiB |
| Local 2 | 341 MiB | 134 MiB | 184 MiB | 23 MiB |
| Local 3 | 341 MiB | 134 MiB | 184 MiB | 24 MiB |
| CI (runner `ubuntu-24.04`, ejecución 49636069731) | 375 MiB | 144 MiB | 196 MiB | 35 MiB |

La diferencia entre la sesión y el CI (unos 30 MiB) es de máquina: otro procesador y otro kernel del anfitrión. La cifra comparable con la VM es la de #138.

Cómo leerla: es un piso, no la cifra de AI Desktop. Página vacía, sin el sandbox de bubblewrap, renderizado por software (sin GPU), en contenedor y no en la VM, y con Python en lugar del binario de Tauri. Como referencia, el escritorio en reposo usa una mediana de 495 MiB en la VM de 4 GB y el motor con Qwen3.5 2B cargado deja 3230 MiB disponibles (PR #128). La decisión Tauri o Qt/QML se toma con la app Tauri real en la VM (#138).

## 6. Recorte de alcance (equipo de una persona)

20 sprints de dos semanas para una persona con Claude Code no caben con el alcance actual sin recortar pruebas o seguridad, que el estándar no permite recortar. Propuesta en el ADR 0016 (#62). **Aceptada por Liga el 2026-12-10**; el roadmap ya la refleja:

| Se mueve | De | A |
|---|---|---|
| HIP/ROCm y driver NVIDIA propietario | S2 / beta | S21 (beta: CPU + Vulkan) |
| AI Memory, Indexer, RAG y AI Search | S16–S17 | S12–S13 |
| Agent Runtime, MCP y permisos | S12–S14 | S14–S16, solo lectura |
| System Agent con acciones | S15 | Fase 6 (S24) |
| OCR | No estaba | S10 |
| Colchón | No había | Un sprint antes de la beta |
| Servicios separados (`ai-router`, `ai-policy`, `ai-memory`…) | Desde S4 | Un proceso `ai-core` en la beta; separar con medición (riesgo R7) |

Sin cambio: proveedor cloud (S6), Model Manager (S7), ISO firmada (S3).

## 7. Riesgos que el estándar no cubre

| # | Riesgo | Por qué depende de Nuxai | Tratamiento propuesto |
|---|---|---|---|
| R1 | La interfaz Tauri (WebKitGTK) no cabe en 4 GB junto al modelo | La especificación fija Tauri; no hay medición (P11) | Medir en S8 antes de construir; si no cabe, ADR para Qt 6/QML (ya permitido en CLAUDE.md) |
| R2 | Paquetes del escritorio en universe sin parches de Canonical | Casi todo el escritorio está en universe (ADR 0006) | Seguimiento por puerta de fase (ya en el modelo de amenazas) |
| R3 | `llama.cpp` del archivo (8681) se queda atrás de las correcciones de seguridad de `llama-server` | Es el único motor y procesa texto no confiable | Política de reconstrucción en el APT propio (ADR 0009) con plazo; fuzzing del gateway |
| R4 | Una sola persona custodia la llave de firma y la cuenta | Equipo de uno | Respaldo y revocación de la llave en el ADR 0017; 2FA ya activo |
| R5 | Calidad de STT, TTS y OCR en español con modelos pequeños | Usuaria y público hispanohablantes; `tesseract-ocr-spa` es 4.1.0 | Medir tasa de error con un corpus español en S10 |
| R6 | No hay TTS neural en el archivo (H6) | El TTS de la beta sería `espeak-ng` | Decidir en #71: aceptar `espeak-ng` o empaquetar otro con ADR |
| R7 | Siete servicios en Rust y Python para una persona | La arquitectura de `services/` | Un proceso en la beta y separar con medición |
| R8 | Licencias de modelos incompatibles con uso comercial (Pro/Enterprise) | Modelo de negocio | Filtro por licencia del ADR 0013 desde la beta |
| R9 | La especificación maestra vive fuera del repo | Hoy manda sobre el repo | #50 en S2 |
| R10 | Carga de modelo lenta en disco mecánico | Equipos modestos | Medir carga en el bench (ADR 0020) y mostrar "cargando" (ADR 0019) |
| R11 | Suspensión y reanudación cuelgan en QEMU TCG (Sprint 2) | Portátiles modestos usan suspensión | Probar en hardware real con la matriz #3 |
