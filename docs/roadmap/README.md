# Roadmap de desarrollo

20 sprints de dos semanas (40 semanas, ~10 meses) hasta una beta pública, y luego 11 sprints de producto comercial. Es una estimación de planificación, no un compromiso de fecha. Seguimiento en los [hitos de GitHub](https://github.com/ligarius/nuxai/milestones) y en las épicas (etiqueta `epic`).

Esta revisión (2026-12-10, #47) mete la capa de cómputo en la fase 0, adelanta la decisión de sistema de archivos y rollback, reduce el MVP a un motor local y añade la IA implícita (dictado y lectura) antes que los agentes. El [ADR 0016](../decisions/0016-ia-implicita-antes-que-agentes.md) (aceptado el 2026-12-10) añade el OCR, pone el índice y la búsqueda antes que los agentes, deja los agentes de solo lectura en la beta, acota la aceleración a CPU + Vulkan y reserva un sprint de colchón.

## Cambios de esta revisión

| Cambio | Motivo | Decisión |
| --- | --- | --- |
| Capa de cómputo y drivers en S2 | El `llama.cpp` de Ubuntu 26.04 instala solo el backend CPU (`libggml0`); los backends Vulkan y HIP son paquetes aparte y el de CUDA no está en el archivo. Sin elegirlos, los perfiles AI Pro y Workstation no aceleran | ADR 0011 |
| ADR 0007 se decide en S1 y el rollback se prueba antes de la ISO | Con APT no inmutable (ADR 0003) la recuperación es la única red | ADR 0007 |
| MVP con un solo motor: llama.cpp | Cuatro adaptadores y cuatro fuentes de actualización no caben en la beta | ADR 0012, ajusta ADR 0009 |
| Hub de herramientas y CLIs fuera de la beta | El catálogo firmado y `nuxai update` de CLIs son un producto en sí mismos | ADR 0012 |
| IA implícita (STT y TTS locales) en S10 | Es el valor de menor riesgo y valida el gateway antes de los agentes | ADR 0012 |
| AI Search detrás del índice | En S10 no existía `ai-indexer` (S17); el orden era incoherente | Este roadmap |
| Caché única de modelos y licencia por modelo en S7 | Un modelo se descarga una vez y lo comparten las apps; la licencia importa para Pro y Enterprise | ADR 0013 |
| Modo offline estricto y prueba de egreso desde S4 | Local-first tiene que ser verificable, no una promesa | ADR 0014 |
| Firma de releases con llave en hardware en S3 | No se puede firmar la primera ISO con un proceso que se define en S18 | Puerta de fase 0 |
| Especificación maestra versionada en el repo en S1 | Hoy vive fuera del repositorio y manda sobre él | Tarea de documentación |

## Sprints ya cerrados al aplicar la revisión

Los Sprints 0 y 1 se cerraron antes de esta revisión. Lo que la revisión les asigna y quedó pendiente se absorbe así:

| Pendiente | Sprint original | Dónde queda |
| --- | --- | --- |
| ADR 0012, alcance de la beta | S0 | S2 (#49) |
| Coherencia de docs | S0 | S2 (#51) |
| Especificación maestra en `docs/product/` | S1 | S2 (#50) |
| ADR 0007 aceptado y prueba de rollback escrita antes de implementarla | S1 | Primera tarea del S3 (#4), antes de construir la ISO; prueba de rollback en #54 |

## Sprints

| Sprint | Semanas | Fase | Objetivo | Criterio de aceptación |
| --- | --- | --- | --- | --- |
| 0 | 1–2 | 0. Plataforma Linux | Definición y preparación | Cualquiera clona el repo y reproduce el entorno; especificación maestra en `docs/product/` y estados de ADR coherentes |
| 1 | 3–4 | 0. Plataforma Linux | Base Ubuntu + LXQt + labwc + Wayland; ADR 0007 | Sesión Wayland estable en una VM; ADR 0007 aceptado y prueba de rollback escrita antes de implementarla |
| 2 | 5–6 | 0. Plataforma Linux | Escritorio, hardware y capa de cómputo (ADR 0011) | Sesión prolongada sin fallas críticas; firmware, kernel y backend definidos; una prueba en equipo real muestra inferencia con Vulkan acelerada frente a CPU |
| 3 | 7–8 | 0. Plataforma Linux | ISO e instalación (H1) | Instalar sin intervención en VM limpia con BIOS y UEFI + Secure Boot + TPM y LUKS2; snapshot antes de actualizar y vuelta atrás probados; ISO reproducible en CI y firmada |
| 4 | 9–10 | 1. AI Core | AI Gateway con interfaz común de motores | Streaming desde la API local con proveedor de prueba; prueba de egreso en verde; corpus inicial de prompt injection en el CI |
| 5 | 11–12 | 1. AI Core | llama.cpp por defecto con backend según hardware (H2) | Conversar sin Internet y sin GPU, y con aceleración Vulkan cuando el equipo la tiene |
| 6 | 13–14 | 1. AI Core | Un proveedor cloud y AI Router (H3) | Cambiar local/cloud sin modificar el cliente; el router no envía datos privados sin permiso |
| 7 | 15–16 | 1. AI Core | Model Manager y `ai-hardware` (H4) | Modelos compatibles con el hardware, descarga con suma verificada, caché única compartida, licencia y espacio visibles, actualizar y borrar |
| 8 | 17–18 | 2. AI Desktop | Arquitectura de AI Desktop (Tauri + React) | Abrir AI Desktop desde LXQt y conectar al AI Core dentro del presupuesto de RAM |
| 9 | 19–20 | 2. AI Desktop | AI Assistant (H5) | Conversar con modelo local y cloud desde la interfaz |
| 10 | 21–22 | 2. AI Desktop | IA implícita: dictado, lectura y OCR locales | STT, TTS y OCR por el gateway, sin red, con permiso de micrófono y desactivables por el usuario |
| 11 | 23–24 | 2. AI Desktop | Integración del shell (H6) | Funciones de IA accesibles al iniciar; Agent Center, System Monitor, Settings, modo offline estricto y aviso de uso de la nube |
| 12 | 25–26 | 4. Memoria | AI Indexer, RAG y AI Search (H10) | Respuestas con referencias verificables; búsqueda de archivos sobre el mismo índice; nada se indexa sin permiso |
| 13 | 27–28 | 4. Memoria | AI Memory | Consultar, modificar y borrar la memoria; memoria cifrada |
| 14 | 29–30 | 3. Agentes | Agent Runtime y decisión de sandbox | Tarea con herramientas registradas de solo lectura; ADR de sandbox aceptado |
| 15 | 31–32 | 3. Agentes | MCP e integraciones de solo lectura (H7) | Usar una herramienta de lectura de un servidor MCP autorizado con manifiesto estático de herramientas y registro |
| 16 | 33–34 | 3. Agentes | Permisos, sandbox y System Agent de consulta (H8, H9) | El agente no sale de sus permisos; consulta el equipo sin modificarlo; todo queda registrado; pruebas de prompt injection en el CI |
| 17 | 35–36 | 5. Lanzamiento | Integración general | Todo lo P0 funciona junto en instalación limpia |
| 18 | 37–38 | 5. Lanzamiento | Colchón y endurecimiento | Errores críticos cerrados; matriz de hardware con GPU real ejecutada; auditoría externa sin hallazgos críticos abiertos |
| 19 | 39–40 | 5. Lanzamiento | Beta y `nuxai update` (H11) | Un usuario externo instala, usa, actualiza sistema, motor y modelos, y vuelve atrás |

Fase 6 (orientativa): S20 estabilización · S21 hardware ampliado (HIP/ROCm, driver NVIDIA propietario, más GPUs y NPU) · S22 adaptador de Ollama y voz avanzada · S23 vLLM y LocalAI, y Hub con catálogo firmado · S24 System Agent con acciones, agentes con escritura y ejecución, automatizaciones · S25 canales y rollback completo · S26 UX · S27 Community · S28 Pro · S29 Enterprise · S30 lanzamiento comercial.

## Qué se mueve y a dónde

| Antes | Ahora |
| --- | --- |
| Adaptador de Ollama (S5) | S22 |
| Adaptadores de vLLM y LocalAI (S7–S11) | S23 |
| Hub de herramientas y CLIs con catálogo firmado (S19) | S23 |
| AI Launcher y AI Search (S10) | Launcher de LXQt en la beta; AI Search en S12 |
| Memoria, índice, RAG y AI Search (S16–S17) | S12–S13, antes que los agentes (ADR 0016) |
| Agent Runtime, MCP y permisos (S12–S14) | S14–S16, solo lectura en la beta (ADR 0016) |
| System Agent con acciones (S15) | S24 (ADR 0016) |
| HIP/ROCm y driver NVIDIA propietario (S2) | S21; la beta acelera con CPU y Vulkan (ADR 0016) |
| OCR (no estaba) | S10 (ADR 0016) |
| Voz como P1 (S22) | STT y TTS mínimos en S10; voz avanzada en S22 |
| ADR 0007 de ISO, sistema de archivos y snapshots (S3) | S1 (en la práctica, primera tarea del S3: ver arriba) |
| APT y releases firmados con llave en hardware (fase 5) | S3 |
| `nuxai update` con canales (S19) | Beta: sistema, motor y modelos; canales en S25 |

Motores locales: llama.cpp por defecto y único de la beta; Ollama, vLLM y LocalAI llegan desde el Hub en la fase 6 ([ADR 0012](../decisions/0012-alcance-de-la-beta.md) sobre [ADR 0009](../decisions/0009-motores-locales-y-actualizaciones.md)). Ningún modelo grande viene preinstalado. La especificación de producto y el modelo de amenazas se actualizan en el mismo PR que este roadmap.

## Decisiones de la revisión externa (2026-12-15)

Aceptadas por Liga el 2026-12-15. Se implementan en el sprint de la función que afectan:

| ADR | Decisión | Sprint |
|---|---|---|
| [0023](../decisions/0023-multiusuario-local.md) | Otra cuenta local es adversaria: identidad por `SO_PEERCRED` en el gateway y datos de IA por cuenta | Antes del S12, el primer sprint que guarda datos de la persona |
| [0024](../decisions/0024-pipeline-de-voz.md) | Dictado, lectura en voz alta y OCR por el gateway | S10 |
| [0025](../decisions/0025-control-de-admision-y-qos.md) | Cola de admisión con prioridades y `429` en el gateway | S6 |
| [0026](../decisions/0026-cifrado-en-reposo.md) | Cifrado en reposo de índice, memoria, historial y swap | S12–S13 |
| [0027](../decisions/0027-egreso-supervisado.md) | Todo egreso pasa por un solo proxy supervisado | S6 |
| [0028](../decisions/0028-arranque-medido-y-sellado-tpm.md) | Arranque medido y desbloqueo con TPM + PIN | S18 |

## Seguridad en cada fase

La seguridad no espera a los agentes (ADR 0005). Cada fase cierra con su puerta. La fase 4 (memoria) se hace antes que la fase 3 (agentes) por el ADR 0016:

| Fase | Puerta de seguridad |
| --- | --- |
| 0 (S0–S3) | Modelo de amenazas; CI con análisis estático, dependencias y secretos; ramas protegidas y 2FA; Secure Boot y LUKS2 en la ISO; política de drivers y firma de módulos decidida; ISO reproducible y firmada con llave en hardware; rollback probado |
| 1 (S4–S7) | Gateway sin puertos de red, con autenticación local y fuzzing; claves en el llavero; reglas de privacidad del router probadas; prueba de egreso y modo offline; corpus de prompt injection; suma y fuente permitida de cada modelo |
| 2 (S8–S11) | App Tauri con política de contenido estricta; aviso de uso de la nube; presupuesto de RAM; STT y TTS locales sin red y con permiso explícito de micrófono |
| 4 (S12–S13) | Fuzzing de parsers; memoria cifrada; nada se indexa sin permiso |
| 3 (S14–S16) | En la beta los agentes solo leen; sandbox y permisos por herramienta; manifiesto estático de herramientas MCP; pruebas de prompt injection en el CI. Escritura y ejecución en la fase 6 |
| 5 (S17–S19) | AppArmor en todos los servicios; APT firmado con llave en hardware; matriz de hardware real; auditoría externa |

## Cómo se trabaja cada sprint

1. **Especificación:** qué se construye y qué queda fuera.
2. **Diseño técnico:** componentes, interfaces, dependencias y decisiones (ADR si corresponde).
3. **Implementación:** tareas pequeñas con Claude Code (reglas en `CLAUDE.md`).
4. **Validación:** pruebas automáticas y manuales.
5. **Cierre:** documentación, resultados, errores conocidos y aprobación.

Un sprint termina cuando se cumplen sus criterios de aceptación, no cuando se generó el código. Las tareas detalladas se crean al iniciar cada sprint.

## Reglas de control

- No avanzar con errores críticos pendientes.
- No introducir dependencias sin justificar.
- No duplicar funciones de Ubuntu o LXQt.
- No desarrollar módulos sin función definida.
- No incorporar servicios cloud sin política explícita de privacidad.
- No permitir que agentes ejecuten comandos arbitrarios con privilegios elevados.
- Pruebas automatizadas y documentación desde el comienzo.
- Versiones reproducibles.
- No confundir una demostración con una versión de producción.
