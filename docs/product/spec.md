# Especificación de producto (resumen)

La especificación maestra completa (versión 1.0) es un documento vivo que mantiene Liga: <https://claude.ai/artifact/8rmAjRGSGxzAo4XB9qMeGL>. Este archivo es su resumen dentro del repositorio para que personas y Claude Code trabajen sin salir de él. Si hay diferencias, mandan la especificación maestra y los ADR; los cambios se registran como ADR.

## Qué es Nuxai

Una distribución Linux AI-Native basada en Ubuntu LTS, con escritorio ligero LXQt sobre Wayland y labwc, una interfaz de escritorio propia y un ecosistema de IA híbrido: modelos locales, proveedores cloud y agentes que ejecutan tareas bajo permisos controlados.

## Objetivos para el usuario

- Interactuar con el computador en lenguaje natural.
- Ejecutar tareas reales con agentes de IA.
- Consultar y procesar documentos locales.
- Usar modelos sin Internet y, cuando lo autorice, proveedores cloud.
- Automatizar tareas del sistema y de aplicaciones.
- Mantener el control sobre sus datos, permisos y acciones ejecutadas.

## Principios de diseño

| Principio | Significado |
|---|---|
| AI-Native | La IA forma parte de la arquitectura del sistema |
| Local-first | Procesar localmente cuando sea viable |
| Cloud-ready | Usar modelos externos cuando el usuario lo autorice |
| Privacidad | Nunca enviar información local a servicios externos en silencio |
| Seguridad | Agentes bajo permisos controlados; prioridad número uno ([ADR 0005](../decisions/0005-seguridad-primero.md)) |
| Modularidad | Componentes reemplazables sin reconstruir el sistema |
| Universalidad | Usuarios domésticos, profesionales, desarrolladores y empresas |
| Eficiencia | Escritorio liviano para reservar recursos a las apps y los modelos |

## Perfiles de hardware

Recomendaciones dinámicas que calcula `ai-hardware`, no requisitos rígidos. Arquitectura inicial: x86-64.

| Perfil | Equipo | Uso de IA |
|---|---|---|
| AI Basic | Solo CPU, desde 8 GB de RAM | Modelos pequeños cuantizados con llama.cpp (backend CPU); cloud cuando haga falta |
| AI Pro | GPU dedicada | Modelos locales de mayor capacidad con llama.cpp y backend de GPU ([ADR 0011](../decisions/0011-capa-de-computo-y-drivers.md)); Ollama o LocalAI desde la fase 6 |
| AI Workstation | GPU de alta capacidad o varias | Modelos locales avanzados con llama.cpp y backend de GPU; vLLM desde la fase 6 |

Nuxai debe funcionar sin GPU. Con GPU, debe acelerar: la capa de cómputo (kernel, firmware, drivers y backends) se decide en el Sprint 2 (ADR 0011).

## Alcance del MVP (P0)

| Bloque | Incluye |
|---|---|
| A. Sistema operativo | ISO instalable, Ubuntu LTS, LXQt, labwc, Wayland, branding, configuración inicial, detección básica de hardware y de GPU, actualizaciones de sistema, motor y modelos con `nuxai update`, recuperación validada (rollback probado antes de la ISO) |
| B. Asistente | Chat con streaming, historial, modelo local, proveedor cloud, selector de proveedor y modelo, atajo de teclado |
| C. Model Manager | Un motor local: llama.cpp con backend según hardware ([ADR 0012](../decisions/0012-alcance-de-la-beta.md)); descargar con suma verificada, actualizar y eliminar modelos en una caché única compartida entre apps, ver licencia y espacio de cada modelo ([ADR 0013](../decisions/0013-cache-unica-de-modelos.md)), detectar RAM y GPU, elegir modelo |
| D. Documentos | Elegir carpetas, indexar PDF y TXT, consultar, resumir, buscar archivos sobre el mismo índice (AI Search), mostrar fuentes |
| E. System Agent | Consultar hardware y procesos y diagnóstico básico, con herramientas de solo lectura, autorización y registro ([ADR 0016](../decisions/0016-ia-implicita-antes-que-agentes.md)); las acciones llegan en la fase 6 |
| F. IA implícita | Dictado (STT), lectura en voz alta (TTS) y OCR locales por el gateway, sin red, con permiso de micrófono y desactivables |
| G. Privacidad de red | Modo offline estricto y aviso de uso de la nube ([ADR 0014](../decisions/0014-politica-de-red-y-modo-offline.md)) |

**P1, después del MVP (fase 6)**: motores Ollama, vLLM y LocalAI; Hub de herramientas con catálogo firmado y CLIs de IA; canales `stable`/`testing` de `nuxai update`; voz avanzada; NPU, HIP/ROCm, driver NVIDIA propietario y más GPUs; System Agent con acciones y agentes con escritura y ejecución; más formatos y proveedores; automatizaciones y agentes especializados. Las herramientas MCP autorizadas de solo lectura entran en la beta (Sprint 15).

**Fuera del MVP**: generación de imágenes y video, marketplace de agentes, sincronización multidispositivo, cuenta de usuario propia, administración empresarial avanzada, ARM64 y agentes autónomos de larga duración.

## Criterios de la primera beta

- ISO instalable que arranca en hardware x86-64 validado.
- Sesión LXQt sobre Wayland y labwc, con Internet.
- Asistente con inferencia local (llama.cpp, acelerada en GPU en el hardware validado) y un proveedor cloud; gestión básica de modelos con caché única.
- Dictado, lectura en voz alta y OCR locales.
- Modo offline estricto y prueba de egreso en verde.
- Indexación de documentos y respuestas con referencias.
- Agente con herramientas autorizadas de solo lectura, permisos por herramienta y registro.
- Actualización de sistema, motor y modelos, y recuperación, probadas.
- ISO reproducible y firmada con llave en hardware.
- Secure Boot y cifrado de disco activados por defecto.
- Todos los servicios Nuxai sin root, con perfil AppArmor y sandbox de systemd.
- Pruebas de prompt injection y fuzzing pasando en el CI.
- Auditoría de seguridad externa sin hallazgos críticos abiertos y política de divulgación publicada.
- Documentación de instalación y pruebas básicas de seguridad.

## Modelo de proyecto

Community (núcleo abierto) + Pro + Enterprise. El núcleo es GPL-3.0 ([ADR 0008](../decisions/0008-licencia.md)); qué partes son Pro o Enterprise se decide en la Fase 6. El desarrollo asistido se hace solo con Claude Code ([CLAUDE.md](../../CLAUDE.md)).

## Dónde seguir

- Arquitectura: [docs/architecture/overview.md](../architecture/overview.md)
- Roadmap de 20 sprints: [docs/roadmap/README.md](../roadmap/README.md)
- Plan de pruebas: [tests/README.md](../../tests/README.md)
- Seguridad: [docs/security/threat-model.md](../security/threat-model.md)
