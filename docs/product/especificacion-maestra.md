# Nuxai: especificación maestra del sistema operativo AI-Native

Versión 1.0: 2026-12-10 · Versión 1.1: 2026-12-15

**Versión:** 1.1 · **Estado:** en desarrollo (pre-alfa) · **Base:** Ubuntu LTS + LXQt + labwc + Wayland · **IA:** híbrida, local-first y cloud · **Modelo comercial:** Community + Pro + Enterprise

Nuxai es una distribución Linux AI-Native, basada en Ubuntu, con un escritorio ligero LXQt sobre Wayland y labwc, una interfaz de escritorio propia y un ecosistema de IA híbrido que combina modelos locales, proveedores cloud y agentes que ejecutan tareas bajo permisos controlados. Este documento es la referencia del proyecto; los cambios se registran como ADR (registro de decisiones técnicas) en el repositorio.

> [!IMPORTANT]
> Este archivo es la especificación maestra de Nuxai. Vive en el repositorio y se cambia por PR; el documento de claude.ai del que salió la versión 1.0 queda como espejo y no manda. Las decisiones de arquitectura se toman con un ADR en [`docs/decisions/`](../decisions/): si un ADR aceptado y este archivo no coinciden, manda el ADR y se corrige este archivo. Lo que cambió desde la 1.0 está en la [última sección](#cambios-de-la-versión-11).

**Principio rector: la inteligencia artificial es una capacidad del sistema operativo, no una aplicación aislada.**

## 1. Visión del producto

El usuario interactúa con su computador en lenguaje natural, consulta información, trabaja con documentos, administra recursos y ejecuta tareas del sistema mediante asistentes y agentes de IA integrados en todo el escritorio.

Objetivos:

- Interactuar con el computador mediante lenguaje natural.
- Ejecutar tareas reales con agentes de IA.
- Consultar y procesar documentos locales.
- Usar modelos de IA sin conexión a Internet, y conectarse a proveedores cloud.
- Automatizar tareas del sistema y de aplicaciones.
- Mantener el control sobre datos, permisos y acciones ejecutadas.

Principios de diseño:

| Principio | Significado |
|---|---|
| AI-Native | La IA forma parte de la arquitectura del sistema |
| Local-first | Procesar localmente cuando sea viable |
| Cloud-ready | Usar modelos externos cuando el usuario lo autorice |
| Privacidad | Nunca enviar información local a servicios externos en silencio |
| Seguridad | Agentes bajo permisos controlados |
| Modularidad | Componentes reemplazables sin reconstruir el sistema |
| Universalidad | Usuarios domésticos, profesionales, desarrolladores y empresas |
| Eficiencia | Escritorio liviano para reservar recursos a las apps y los modelos |

## 2. Sistema operativo base

**Decisión: Ubuntu LTS con LXQt + labwc + Wayland.** No se desarrolla un escritorio desde cero. Recomiendo fijar **Ubuntu 26.04 LTS**: Lubuntu 26.04 ya trae LXQt con sesión Wayland sobre labwc, lo que reduce el riesgo de integración ([guía de LXQt](https://lxqt-project.org/blog/2026/05/01/how-to-enable-wayland-lubuntu-26-04/), [notas de Ubuntu 26.04](https://documentation.ubuntu.com/release-notes/26.04/summary-for-lts-users/)).

| Componente | Tecnología |
|---|---|
| Distribución base | Ubuntu 26.04 LTS ([ADR 0006](../decisions/0006-version-ubuntu.md), propuesto; la ISO ya se construye sobre 26.04) |
| Arquitectura inicial | x86-64 |
| Kernel e inicio | Kernel de Ubuntu, systemd |
| Paquetes | APT + repositorio propio firmado |
| Sesión gráfica | Wayland |
| Escritorio | LXQt (panel, archivos, configuración, notificaciones, sesión) |
| Compositor | labwc (ventanas, composición, espacios de trabajo, entrada) |
| Sistema de archivos | btrfs sobre LUKS2 con subvolúmenes `@`, `@home`, `@snapshots` y `@var_log` ([ADR 0007](../decisions/0007-construccion-iso.md)) |
| Recuperación | Snapshots con snapper antes y después de cada operación de APT y vuelta atrás probada ([ADR 0007](../decisions/0007-construccion-iso.md)) |

LXQt no es un compositor y labwc no reemplaza a LXQt: son complementarios, y su integración debe probarse en capturas y compartición de pantalla, portales de escritorio, atajos globales, bloqueo de sesión, monitores, escalado HiDPI, portapapeles y suspensión.

## 3. Arquitectura general

El sistema se divide en seis capas. El desarrollo propio se concentra en las capas 2 a 6; la capa 1 se integra desde Ubuntu.

*(El documento original incluye aquí el diagrama «arquitectura de Nuxai · 6 capas». El diagrama vigente está en [la arquitectura](../architecture/overview.md).)*

| Capa | Responsabilidad |
|---|---|
| 1. Sistema operativo | Ubuntu, kernel, systemd, drivers, APT, Wayland, LXQt, labwc |
| 2. AI Desktop Shell | Asistente, búsqueda, launcher, agentes, notificaciones, configuración de IA |
| 3. AI Core | Comunicación con modelos, proveedores, streaming, contexto, herramientas, enrutamiento, sesiones |
| 4. AI Runtime | llama.cpp, único motor local de la beta ([ADR 0012](../decisions/0012-alcance-de-la-beta.md)); Ollama, vLLM y LocalAI opcionales desde la fase 6 ([ADR 0009](../decisions/0009-motores-locales-y-actualizaciones.md)); modelos locales, proveedores cloud, detección de hardware, recursos |
| 5. Agent Runtime | Agentes, herramientas, MCP, sandbox, permisos, auditoría, ejecución de tareas |
| 6. Datos y memoria | Historial, memoria del usuario, índice documental, embeddings, configuración, registro de actividades |

## 4. Arquitectura de inteligencia artificial

Todas las apps y agentes hablan con un **AI Gateway** propio, compatible con la API de OpenAI, para que cambiar de proveedor no obligue a modificar cada aplicación. El gateway escucha solo en un socket Unix con token local y hace streaming con Server-Sent Events ([ADR 0021](../decisions/0021-arquitectura-del-ai-gateway.md)).

| Componente | Responsabilidad |
|---|---|
| AI Gateway | Recibir solicitudes, elegir proveedor y modelo, streaming, herramientas, errores, consumo y límites, respuestas unificadas |
| AI Router | Decidir dónde se procesa (local, cloud, modelo especializado) según privacidad, hardware, calidad, latencia, costo, disponibilidad y preferencias |
| Motores locales: llama.cpp en la beta ([ADR 0012](../decisions/0012-alcance-de-la-beta.md)); Ollama, vLLM y LocalAI opcionales desde la fase 6, y todo actualizable ([ADR 0009](../decisions/0009-motores-locales-y-actualizaciones.md)) | Descargar, instalar, eliminar y ejecutar modelos locales |
| Proveedores cloud | OpenAI, Anthropic, Google Gemini y otros compatibles, con BYOK (el usuario pone sus propias claves) |
| AI Model Manager | Buscar, descargar, actualizar y eliminar modelos; ver tamaño, RAM, VRAM y compatibilidad; avisar si un modelo excede los recursos |

Regla principal del router: **ninguna solicitud con datos locales o privados se envía a la nube sin autorización.** La beta lleva un solo motor local, llama.cpp ([ADR 0012](../decisions/0012-alcance-de-la-beta.md)). Desde la fase 6 el usuario elige: Ollama, vLLM (recomendado con GPU potente) y LocalAI se instalan desde el Hub. Todo se actualiza con `nuxai update`, que verifica firmas y sumas y permite volver atrás ([ADR 0009](../decisions/0009-motores-locales-y-actualizaciones.md)). El modelo inicial es Qwen3.5 2B Q4_K_M, instalado a pedido y verificado por SHA-256 ([ADR 0022](../decisions/0022-instalar-el-modelo-inicial.md)).

## 5. Hardware y compatibilidad

La primera versión apunta a x86-64. Un servicio de detección (`ai-hardware`) identifica CPU, núcleos, RAM, GPU, VRAM, NPU cuando sea detectable, drivers, espacio y capacidades de aceleración, y recomienda modelos. Los perfiles son recomendaciones dinámicas, no requisitos rígidos.

| Perfil | Equipo | Uso de IA |
|---|---|---|
| AI Basic | Solo CPU y RAM: desde 8 GB, el caso base de la beta ([ADR 0032](../decisions/0032-beta-con-8-gb.md), aceptado); una edición lite de 4 GB llega después de la beta | Modelos pequeños cuantizados con llama.cpp; cloud cuando haga falta |
| AI Pro | GPU dedicada | Modelos locales de mayor capacidad con llama.cpp y backend Vulkan ([ADR 0011](../decisions/0011-capa-de-computo-y-drivers.md)) |
| AI Workstation | GPU de alta capacidad o varias GPU | Modelos locales avanzados con llama.cpp y backend Vulkan; vLLM desde la fase 6 |

| Fabricante | Estrategia inicial |
|---|---|
| NVIDIA | Vulkan con NVK (Mesa) en la beta; driver propietario con módulos firmados por Canonical en el Sprint 21; CUDA sin paquete en Ubuntu ([ADR 0011](../decisions/0011-capa-de-computo-y-drivers.md), [ADR 0016](../decisions/0016-ia-implicita-antes-que-agentes.md)) |
| AMD | Vulkan (RADV) en la beta; HIP/ROCm en el Sprint 21 ([ADR 0011](../decisions/0011-capa-de-computo-y-drivers.md), [ADR 0016](../decisions/0016-ia-implicita-antes-que-agentes.md)) |
| Intel | CPU y Vulkan (ANV) en la beta; OpenVINO sin decidir ([ADR 0011](../decisions/0011-capa-de-computo-y-drivers.md)) |
| NPU | Detección y soporte progresivo; no se promete compatibilidad universal en la v1 |

## 6. AI Agent Runtime

Los agentes ejecutan tareas reales, no son solo un chat: consultar el sistema, buscar archivos, leer documentos autorizados, crear y organizar carpetas, ejecutar comandos permitidos, administrar procesos autorizados y automatizar.

Componentes: Agent Manager, Tool Registry, Permission Manager, Execution Engine, Sandbox, Audit Log y MCP Connector.

Reglas obligatorias:

1. Ningún agente tiene acceso root general.
2. Las operaciones sensibles piden autorización, y las críticas muestran el resultado antes de confirmar.
3. Acceso limitado a archivos y carpetas, con permisos separados de lectura, escritura y ejecución.
4. Toda acción queda registrada; el usuario puede ver qué hizo el agente y por qué.
5. Toda tarea se puede detener.
6. Herramientas y procesos corren en sandbox.
7. Documentos y páginas web son datos no confiables, nunca instrucciones.

## 7. Memoria e indexación documental

El sistema consulta documentos locales sin subirlos a Internet, con arquitectura RAG y referencias a las fuentes para verificar cada respuesta.

- **AI Memory:** historial, preferencias, contexto de sesión, memoria autorizada y referencias a documentos. Visible, editable y eliminable.
- **AI Indexer:** el usuario elige carpetas; formatos iniciales PDF, TXT y Markdown (DOCX sujeto a validación). Extrae, fragmenta, genera embeddings y ofrece búsqueda semántica y textual.
- **Tecnología:** SQLite, FTS5, embeddings locales e índice vectorial local. Sin base de datos distribuida en el MVP.

## 8. AI Desktop Shell

La interfaz propia es el principal diferenciador frente a una distro tradicional. Se construye con React + TypeScript sobre Tauri (Rust), y Qt 6/QML para piezas que necesiten integración de bajo nivel con Wayland o LXQt. El asistente (lanzador, panel y ventana) va en Qt 6/QML con un anfitrión C++ mínimo, por la medición del gate de escritorio ([ADR 0033](../decisions/0033-asistente-en-qml.md), aceptado).

| Componente | Función |
|---|---|
| AI Assistant | Chat con streaming, historial, selección de modelo y proveedor, local o cloud, adjuntar y consultar documentos, ver acciones de agentes |
| AI Launcher | Abrir apps y ejecutar instrucciones ("resume este archivo", "crea una carpeta") con un atajo global |
| AI Search | Búsqueda unificada sobre apps, archivos, documentos indexados, historial, configuración y herramientas |
| AI Agent Center | Ver agentes y tareas, autorizar, detener, revisar resultados, auditoría y permisos |
| AI System Monitor | CPU, RAM, GPU, VRAM, temperaturas, modelos activos y almacenamiento |
| AI Dock, Notifications, Settings | Acceso rápido, avisos y configuración de IA |

## 9. Ampliaciones posteriores al MVP

Ideas ya acordadas que no entran en el MVP pero guían el diseño:

| Ampliación | Descripción | Prioridad |
|---|---|---|
| CLIs de IA | Claude Code, Codex, Gemini CLI, Copilot CLI, OpenCode, Aider y Qwen Code listas para usar; las propietarias se instalan desde su fuente oficial | P1 |
| Agentes especializados | Developer, Security, Office, Research, Data, Automation y Personal, combinables en equipos | P1 |
| Voz avanzada | Dictado, lectura en voz alta y OCR mínimos y locales entran en la beta (Sprint 10, [ADR 0016](../decisions/0016-ia-implicita-antes-que-agentes.md)); voz avanzada (conversación, voces) después | P1 |
| Hub de herramientas | Las 100 herramientas de IA más populares de GitHub, instalables en sandbox con recetas revisadas por la comunidad | P1 |
| Más proveedores y herramientas MCP | Mistral, DeepSeek, OpenRouter y otros | P1 |
| Visión y generación de imágenes | Análisis de fotos y capturas; generación local en equipos con GPU | Fuera del MVP |

## 10. Servicios principales

La arquitectura es modular, pero el MVP arranca con **tres procesos** (`ai-core`, `ai-agentd` y `ai-indexer`) y solo separa los demás cuando haya una necesidad técnica demostrable.

| Servicio | Responsabilidad |
|---|---|
| ai-core | Gateway y administración de solicitudes (incluye router, hardware y políticas al inicio) |
| ai-router | Selección de modelos y proveedores |
| ai-agentd | Ejecución de agentes y herramientas |
| ai-memory | Historial y memoria |
| ai-indexer | Indexación y recuperación documental |
| ai-hardware | Detección de recursos |
| ai-policy | Políticas y permisos |

Lenguajes: Rust para servicios de sistema, Python para integración con el ecosistema de IA, TypeScript y React para la interfaz, Tauri para la app de escritorio, Qt 6/QML para componentes nativos. Comunicación: sockets Unix entre servicios, HTTP para interfaces internas, Server-Sent Events para el streaming ([ADR 0021](../decisions/0021-arquitectura-del-ai-gateway.md); los eventos del sistema se deciden con su propio ADR en el Sprint 11), D-Bus para el escritorio y systemd para administrar servicios.

## 11. Seguridad y privacidad

La seguridad es la prioridad número uno de Nuxai: un sistema operativo con agentes que actúan sobre el equipo es un blanco atractivo, y una sola vulnerabilidad grave puede destruir la confianza en el proyecto. Regla base: **la IA nunca tiene privilegios de administrador por defecto, y ningún componente propio corre como root si no es imprescindible.** Ninguna función se publica sin pasar las puertas de seguridad del roadmap.

### 11.1 Modelo de amenazas

| Qué se protege | Quién puede atacar | Por dónde |
|---|---|---|
| Archivos y datos personales del usuario | Malware y apps maliciosas | Apps instaladas, herramientas del Hub, paquetes de terceros |
| Claves de API y credenciales | Contenido malicioso (PDF, web, correo) que manipula a la IA | Prompt injection en documentos, webs y respuestas de herramientas |
| Integridad del sistema y del arranque | Atacante en la red | Servicios expuestos, Wi-Fi públicas, API local mal protegida |
| Privacidad de conversaciones y memoria | Atacante con acceso físico | Equipo robado, USB, arranque alternativo |
| Infraestructura del proyecto (repositorio, firmas, servidores) | Compromiso de la cadena de suministro | Dependencias, CI, cuentas de mantenedores, servidor de actualizaciones |
| Modelos de IA | Modelos o pesos manipulados | Descargas de modelos sin verificar, formatos que ejecutan código |

El modelo de amenazas completo vive en `docs/security/threat-model.md` y se revisa en cada fase.

### 11.2 Controles por área

| Área | Controles |
|---|---|
| Arranque y disco | Secure Boot con el shim y el kernel firmados de Ubuntu; cifrado de disco completo (LUKS2) activado por defecto en el instalador, con desbloqueo opcional por TPM2 + PIN |
| Sistema base | Perfil endurecido inspirado en CIS Benchmark para Ubuntu; AppArmor en modo enforce con un perfil propio por cada servicio Nuxai; sysctl endurecido; sin servicios innecesarios; sin acceso root por SSH; sesión Wayland (las apps no pueden espiar a otras) |
| Servicios propios | Cada servicio corre con su propio usuario sin privilegios y sandbox de systemd (`ProtectSystem=strict`, `NoNewPrivileges`, `PrivateTmp`, `CapabilityBoundingSet` vacío, filtros seccomp); sockets Unix con permisos restringidos en vez de puertos de red |
| Agentes de IA | Permisos por capacidades declaradas y aprobadas; sandbox por agente (bubblewrap + seccomp o contenedor sin root); acceso solo a carpetas concedidas; red bloqueada salvo dominios permitidos; separación de lectura, escritura y ejecución; confirmación humana para acciones sensibles; límites de tiempo, CPU y memoria; botón de detener y registro de cada acción |
| Prompt injection | Todo contenido externo (documentos, webs, correos, salidas de herramientas) se marca como dato no confiable; el agente no puede ampliar sus propios permisos; las acciones que salen de lo pedido por el usuario requieren confirmación; pruebas automáticas con casos de inyección en el CI |
| API local y gateway | Sin puertos abiertos a la red; autenticación por token local con permisos del usuario; límites de uso; validación estricta de entradas |
| Modelos | Solo formatos que no ejecutan código (GGUF, safetensors); descargas verificadas por hash y firma desde un catálogo curado; aviso claro para modelos no verificados |
| Red | Cortafuegos (ufw/nftables) que bloquea todo lo entrante por defecto; DNS cifrado opcional; indicador visible cuando una solicitud va a la nube |
| Datos y privacidad | Claves de API cifradas en el llavero del sistema; memoria e historial cifrados en reposo; nada se indexa sin permiso; borrado completo en un clic; sin telemetría por defecto |
| Apps y herramientas de terceros | Flatpak con permisos mínimos para apps de escritorio; contenedores sin root para herramientas de desarrollo y del Hub; nunca se instala código de terceros en el sistema base sin confirmación |
| Actualizaciones | Repositorio APT propio firmado con claves guardadas en hardware (HSM o llave de seguridad); actualizaciones de seguridad automáticas (unattended-upgrades) para Ubuntu y Nuxai; snapshot antes de cada actualización y vuelta atrás probada |

Como el MVP no es inmutable, se compensa con AppArmor estricto, snapshots antes de cada cambio y verificación de integridad de los paquetes propios. La actualización por imágenes firmadas (sistema de solo lectura) queda como objetivo de seguridad posterior al MVP.

### 11.3 Cadena de suministro

- Builds reproducibles de la ISO y de los paquetes, generados solo en el CI, nunca en equipos personales.
- SBOM (lista de componentes) publicada con cada versión y firma OpenPGP de las releases con llave en token de hardware (`SHA256SUMS.gpg`, [ADR 0017](../decisions/0017-firma-sbom-y-reproducibilidad.md)).
- Dependencias fijadas por versión y hash; escaneo automático de vulnerabilidades (Dependabot, `cargo audit`, `pip-audit`, `npm audit`).
- Acciones de GitHub fijadas por hash, permisos mínimos en los workflows, secretos de firma separados del CI de pruebas.
- Ramas protegidas, revisión obligatoria de al menos otra persona, commits firmados y autenticación de dos factores para todos los mantenedores.
- El código generado por Claude Code pasa por la misma revisión humana y las mismas pruebas que cualquier otro.

### 11.4 Desarrollo seguro y respuesta a vulnerabilidades

- **Lenguajes seguros:** Rust para todo componente que corre con permisos de sistema; `unsafe` solo con justificación revisada.
- **Análisis en el CI:** análisis estático (CodeQL, clippy, Semgrep), búsqueda de secretos, fuzzing de los parsers de documentos y de la API del gateway, y pruebas de seguridad de los agentes.
- **Revisión de seguridad** obligatoria en todo cambio que toque permisos, sandbox, gateway, actualizaciones o criptografía.
- **Política de divulgación:** reportes privados por GitHub Security Advisories, respuesta inicial en 72 horas, parches críticos en 7 días como objetivo, avisos públicos con CVE.
- **Auditorías externas:** una auditoría independiente antes de la beta pública y antes de la versión 1.0; programa de recompensas (bug bounty) cuando haya presupuesto.
- **Plan de respuesta a incidentes** documentado: cómo revocar claves de firma comprometidas, retirar una actualización y avisar a los usuarios.

## 12. Actualizaciones, instalación y recuperación

El MVP usa una arquitectura tradicional y sencilla: **APT con un repositorio propio firmado** para los paquetes de la distro (AI Desktop, AI Core, Agent Runtime, integración, branding y configuración). Ubuntu con APT y snapshots no es un sistema inmutable; la actualización por imágenes se evaluará después.

- **Construcción de la ISO:** script propio con mmdebstrap, casper y xorriso en un contenedor `ubuntu:26.04`, desde una instantánea fija del archivo, con arranque BIOS y UEFI + Secure Boot; instalador Calamares con la configuración de Lubuntu como base ([ADR 0007](../decisions/0007-construccion-iso.md)).
- **Recuperación:** btrfs con snapper y `nuxai-rollback`, probado con una actualización rota en QEMU ([ADR 0007](../decisions/0007-construccion-iso.md)).

## 13. Alcance del MVP

El MVP demuestra que la IA funciona como parte real del sistema operativo; no se construye todo el producto en el primer lanzamiento.

| Bloque P0 (obligatorio) | Incluye |
|---|---|
| A. Sistema operativo | ISO instalable, Ubuntu LTS, LXQt, labwc, Wayland, branding, configuración inicial, detección básica de hardware y de GPU, actualizaciones de sistema, motor y modelos con `nuxai update`, recuperación validada (rollback probado antes de la ISO) |
| B. Asistente | Chat con streaming, historial, modelo local, proveedor cloud, selector de proveedor y modelo, atajo de teclado |
| C. Model Manager | Un motor local: llama.cpp con backend según hardware ([ADR 0012](../decisions/0012-alcance-de-la-beta.md)); descargar con suma verificada, actualizar y eliminar modelos en una caché única compartida entre apps, ver licencia y espacio de cada modelo ([ADR 0013](../decisions/0013-cache-unica-de-modelos.md)), detectar RAM y GPU, elegir modelo |
| D. Documentos | Elegir carpetas, indexar PDF y TXT, consultar, resumir, buscar archivos sobre el mismo índice (AI Search), mostrar fuentes |
| E. System Agent | Consultar hardware y procesos y diagnóstico básico, con herramientas de solo lectura, autorización y registro ([ADR 0016](../decisions/0016-ia-implicita-antes-que-agentes.md)); las acciones llegan en la fase 6 |
| F. IA implícita | Dictado (STT), lectura en voz alta (TTS) y OCR locales por el gateway, sin red, con permiso de micrófono y desactivables |
| G. Privacidad de red | Modo offline estricto y aviso de uso de la nube ([ADR 0014](../decisions/0014-politica-de-red-y-modo-offline.md)) |

**P1 (después del MVP, fase 6):** motores Ollama, vLLM y LocalAI; Hub de herramientas con catálogo firmado y CLIs de IA; canales `stable`/`testing` de `nuxai update`; voz avanzada; NPU, HIP/ROCm, driver NVIDIA propietario y más GPUs; System Agent con acciones y agentes con escritura y ejecución; más formatos y proveedores; automatizaciones y agentes especializados. Las herramientas MCP autorizadas de solo lectura entran en la beta (Sprint 15).

**Fuera del MVP:** generación de imágenes y video, marketplace de agentes, sincronización multidispositivo, cuenta de usuario propia, administración empresarial avanzada, ARM64 y agentes autónomos de larga duración.

**Ruta demo y declaraciones de alcance (2026-12-16, [ADR 0029](../decisions/0029-ruta-demo-y-alcance.md), aceptado).** El trabajo se ordena en hitos que una persona puede comprobar: M1 instalar y conversar sin red, M2 dictado y lectura, M3 documentos con referencias, M4 actualización, recuperación y nube opcional (detalle en el [roadmap](../roadmap/README.md)). Rigen estas declaraciones:

- **La beta es monousuario.** Una sola cuenta de persona por equipo; el aislamiento entre cuentas del [ADR 0023](../decisions/0023-multiusuario-local.md) llega después de la beta.
- **Sin cifrado propio de índice ni memoria.** Se protegen con LUKS2 y los permisos de la cuenta ([ADR 0026](../decisions/0026-cifrado-en-reposo.md)), y la interfaz lo avisa la primera vez que se indexa o se guarda algo.
- **El egreso por nombre se filtra en cada servicio.** El proxy único del [ADR 0027](../decisions/0027-egreso-supervisado.md) llega después de la beta; el límite está en el [modelo de amenazas](../security/threat-model.md).
- **Fuera de M1–M4:** agentes, MCP, servicio de memoria, Hub y motores distintos de llama.cpp.

## 14. Estructura del repositorio

El repositorio es [`nuxai`](https://github.com/ligarius/nuxai); su estructura de carpetas está descrita en el [README](../../README.md) y en la [arquitectura](../architecture/overview.md). No todos los módulos se desarrollan a la vez.

## 15. Roadmap de desarrollo

El desarrollo se organiza en **20 sprints de dos semanas (40 semanas, unos 10 meses) hasta una beta pública**, y luego 11 sprints de producto comercial. Es una estimación de planificación, no un compromiso de fecha: depende de la dedicación, la integración y las pruebas de hardware. El seguimiento vive en los [hitos de GitHub](https://github.com/ligarius/nuxai/milestones).

El plan de 20 sprints de la versión 1.0 se revisó el 2026-12-10 ([ADR 0012](../decisions/0012-alcance-de-la-beta.md), [ADR 0016](../decisions/0016-ia-implicita-antes-que-agentes.md)): un solo motor en la beta, capa de cómputo en la fase 0, IA implícita en el Sprint 10 y memoria e índice antes que los agentes. **El roadmap vigente, con sus criterios de aceptación, hitos de control y la tabla de lo que se movió, está en [`docs/roadmap/README.md`](../roadmap/README.md).** Esta especificación no repite la tabla para que no haya dos versiones.

Cada sprint tiene cinco elementos obligatorios: especificación, diseño técnico, implementación en tareas pequeñas con Claude Code, validación y cierre. Un sprint termina cuando se cumplen sus criterios de aceptación, no cuando Claude Code genera el código. Las tareas detalladas de cada sprint se crean en GitHub al empezarlo, no todas por adelantado.

Reglas de control: no avanzar con errores críticos pendientes; no añadir dependencias sin justificar; no duplicar funciones de Ubuntu o LXQt; no desarrollar módulos sin función definida; no incorporar servicios cloud sin política de privacidad; nunca permitir que agentes ejecuten comandos arbitrarios con privilegios elevados; pruebas automatizadas y documentación desde el inicio; versiones reproducibles; no confundir una demo con una versión de producción.

### Seguridad a lo largo del roadmap

La seguridad no espera al sprint de permisos y sandbox ([ADR 0005](../decisions/0005-seguridad-primero.md)). Cada fase cierra con su puerta de seguridad, listada en el [roadmap](../roadmap/README.md); los agentes no tienen herramientas de escritura ni de ejecución en la beta ([ADR 0016](../decisions/0016-ia-implicita-antes-que-agentes.md)).

## 16. Modelo comercial y comunidad

Estrategia freemium con un núcleo abierto para que la comunidad aporte.

| Plan | Incluye | Precio |
|---|---|---|
| Community | Sistema operativo, AI Desktop básico, modelos locales, asistente, gestión de modelos, indexación básica | Gratis y open source |
| Pro | Integraciones cloud avanzadas, más agentes, automatizaciones, memoria avanzada, sincronización opcional, servicios premium | Suscripción |
| Enterprise | Administración centralizada, políticas corporativas, auditoría, usuarios, configuración de proveedores, soporte, despliegue controlado | Licencia empresarial |

BYOK sigue funcionando en todos los planes: nadie está obligado a pagar una suscripción para usar su propia API. Precios, límites y costos se definen después de validar el producto. Comunidad: repositorio público en GitHub, guía de contribución, RFC/ADR para cambios grandes y documentación en español e inglés.

## 17. Estrategia de desarrollo y costos

Sin workstation ni GPU permanente en la primera etapa. Claude Code es la única herramienta de desarrollo asistido (decisión de diciembre de 2026: no se usa Codex); la arquitectura y las decisiones se documentan como ADR y se revisan antes de integrar cambios importantes.

| Área | Herramienta |
|---|---|
| Desarrollo asistido | Claude Code, con reglas en `CLAUDE.md` y skills en `.claude/skills/` |
| Versiones y CI/CD | GitHub y GitHub Actions |
| Virtualización | QEMU/KVM |
| Contenedores | Podman o Docker |
| Interfaz | React + TypeScript, Tauri, Figma, Playwright |
| Backend | Rust (sistema) y Python (IA) |
| Modelos | llama.cpp en la beta; Ollama, vLLM y LocalAI en la fase 6 |

Cada tarea para Claude Code es pequeña e incluye: objetivo, alcance, archivos afectados, requisitos técnicos, criterios de aceptación, pruebas y resultado esperado.

## 18. Riesgos técnicos

| Riesgo | Tratamiento |
|---|---|
| Integración LXQt/labwc | Prototipo y pruebas de compatibilidad en el Sprint 0 |
| Diferencias entre GPU | Matriz de hardware y detección |
| Consumo de RAM | Perfiles y selección de modelos; llama.cpp en equipos sin GPU |
| Actualizaciones fallidas | Snapshots y recuperación probada |
| Permisos de agentes | Sandbox y privilegios mínimos |
| Prompt injection | Separación entre instrucciones y datos |
| Dependencia de proveedores | AI Gateway y adaptadores |
| Costos cloud | BYOK y control de consumo |
| Complejidad del proyecto | MVP y desarrollo incremental |
| Compatibilidad de paquetes | Repositorio propio y CI |
| Licencias (núcleo abierto y planes pagos) | Definir qué es open source y qué no antes de aceptar contribuciones |

## 19. Competencia

La idea de un Linux preparado para agentes ya se explora: [Fedora Hummingbird](https://www.redhat.com/en/about/press-releases/fedora-hummingbird-linux-brings-agentic-linux-builders) (Red Hat, para quienes construyen agentes), la visión de [SUSE](https://www.suse.com/c/the-shift-to-an-agentic-os-suses-approach-to-linux-in-the-age-of-ai/) para empresas, y referencias de escritorio y rendimiento como [Pop!_OS](https://system76.com/pop/) y [CachyOS](https://cachyos.org/). Nuxai se diferencia por la experiencia de escritorio integrada, ligera, híbrida local/cloud, en español y pensada para todos los niveles de usuario.

## 20. Decisiones

Cada decisión se cierra con un ADR. Las filas que citan un ADR aceptado están cerradas; las marcadas "propuesto" o "ADR en el Sprint N" siguen pendientes.

| # | Decisión | Estado |
|---|---|---|
| 1 | Nombre comercial | Nuxai (confirmado por Liga el 2026-12-11) |
| 2 | Identidad visual y branding | Apariencia Noche (mockup A) y logo de onda de puntos, elegidos en el Sprint 2 |
| 3 | Versión exacta de Ubuntu LTS | 26.04 LTS ([ADR 0006](../decisions/0006-version-ubuntu.md), propuesto) |
| 4 | Sistema de archivos | btrfs sobre LUKS2 ([ADR 0007](../decisions/0007-construccion-iso.md)) |
| 5 | Método de construcción de la ISO | Script propio con mmdebstrap, casper y xorriso ([ADR 0007](../decisions/0007-construccion-iso.md)) |
| 6 | Instalador | Calamares con la configuración de Lubuntu como base ([ADR 0007](../decisions/0007-construccion-iso.md)) |
| 7 | Snapshots y recuperación | snapper y `nuxai-rollback` ([ADR 0007](../decisions/0007-construccion-iso.md)) |
| 8 | Sandbox para agentes | ADR en el Sprint 14 |
| 9 | Proveedor cloud inicial | ADR en el Sprint 6 |
| 10 | Modelo local predeterminado | Qwen3.5 2B Q4_K_M ([ADR 0022](../decisions/0022-instalar-el-modelo-inicial.md)); la recomendación por equipo se decide por medición ([ADR 0020](../decisions/0020-recomendacion-por-medicion.md)) |
| 11 | Arquitectura definitiva del AI Gateway | [ADR 0021](../decisions/0021-arquitectura-del-ai-gateway.md) |
| 12 | Actualización de componentes propios | APT firmado y `nuxai update` ([ADR 0009](../decisions/0009-motores-locales-y-actualizaciones.md)) |
| 13 | Requisitos mínimos de RAM y almacenamiento | 8 GB de RAM sin GPU como mínimo de la beta y caso base; edición lite de 4 GB después de la beta ([ADR 0032](../decisions/0032-beta-con-8-gb.md), aceptado; el [ADR 0015](../decisions/0015-caso-base-4-gb-sin-gpu.md) quedó rechazado) |
| 14 | Licencias y redistribución | Núcleo GPL-3.0-only ([ADR 0008](../decisions/0008-licencia.md)); qué partes son Pro o Enterprise se decide en la fase 6 |
| 15 | Telemetría y privacidad | Ninguna ([estándar de ingeniería](../../CLAUDE.md)); nube solo con permiso explícito y aviso ([ADR 0014](../decisions/0014-politica-de-red-y-modo-offline.md)) |
| 16 | Precios de los planes | Después de validar el producto |
| 17 | Decisiones de la revisión externa | Varias cuentas por equipo ([ADR 0023](../decisions/0023-multiusuario-local.md)), voz y OCR por el gateway ([ADR 0024](../decisions/0024-pipeline-de-voz.md)), admisión y prioridades ([ADR 0025](../decisions/0025-control-de-admision-y-qos.md)), cifrado en reposo ([ADR 0026](../decisions/0026-cifrado-en-reposo.md)), egreso supervisado ([ADR 0027](../decisions/0027-egreso-supervisado.md)), arranque medido con TPM ([ADR 0028](../decisions/0028-arranque-medido-y-sellado-tpm.md)); aceptadas el 2026-12-15 |
| 18 | Orden de trabajo y alcance de la demo | Ruta demo M1–M4 antes que más arquitectura; beta monousuario; proxy de egreso único después de la beta ([ADR 0029](../decisions/0029-ruta-demo-y-alcance.md), aceptado) |
| 19 | Qué es Nuxai | Plataforma primero: el AI Core es el producto central y la ISO de Nuxai su vehículo de referencia; paquete para Ubuntu 26.04 después de M1 ([ADR 0031](../decisions/0031-plataforma-primero.md), aceptado) |
| 20 | RAM de referencia de la beta | 8 GB sin GPU: presupuestos, niveles de recomendación y voz se miden en la VM de 8 GB; la VM de 4 GB del CI es informativa; el modelo por defecto sigue siendo Qwen3.5 2B tras medir el 4B (primer token 18,9 s frente a 3,2 s con 2 CPU) ([ADR 0032](../decisions/0032-beta-con-8-gb.md), aceptado) |
| 21 | Tecnología del asistente de escritorio | Qt 6/QML con anfitrión C++ mínimo; sin red desde QML y sin HTML del modelo; Tauri sigue disponible para otras interfaces ([ADR 0033](../decisions/0033-asistente-en-qml.md), aceptado) |

## 21. Criterios de la primera beta

La beta no está terminada solo porque el escritorio arranque. Debe cumplir:

1. ISO instalable que arranca en hardware x86-64 validado.
2. Sesión LXQt sobre Wayland y labwc, con Internet.
3. Asistente con inferencia local (llama.cpp, acelerada en GPU en el hardware validado) y un proveedor cloud; gestión básica de modelos con caché única.
4. Dictado, lectura en voz alta y OCR locales.
5. Modo offline estricto y prueba de egreso en verde.
6. Indexación de documentos y respuestas con referencias.
7. Agente con herramientas autorizadas de solo lectura, permisos por herramienta y registro.
8. Actualización de sistema, motor y modelos, y recuperación, probadas.
9. ISO reproducible y firmada con llave en hardware.
10. Secure Boot y cifrado de disco activados por defecto.
11. Todos los servicios Nuxai sin root, con perfil AppArmor y sandbox de systemd.
12. Pruebas de prompt injection y fuzzing pasando en el CI.
13. Auditoría de seguridad externa sin hallazgos críticos abiertos y política de divulgación publicada.
14. Documentación de instalación y pruebas básicas de seguridad.

## 22. Estado

El Sprint 0 (definición y preparación) se cerró el 2026-12-10. El avance de cada sprint está en los [hitos de GitHub](https://github.com/ligarius/nuxai/milestones) y el plan, en el [roadmap](../roadmap/README.md).

## Cambios respecto a la versión anterior de esta propuesta

| Tema | Antes | Ahora (especificación maestra) |
|---|---|---|
| Sistema protegido | Imagen inmutable desde el inicio | APT + snapshots en el MVP; imágenes se evalúan después |
| Construcción de la ISO | mkosi | Por decidir (mkosi o herramientas de Ubuntu) |
| Runtime local | llama.cpp primero | Los cuatro a elección: llama.cpp por defecto; Ollama, vLLM y LocalAI desde el Hub ([ADR 0009](../decisions/0009-motores-locales-y-actualizaciones.md)); la beta lleva solo llama.cpp ([ADR 0012](../decisions/0012-alcance-de-la-beta.md)) |
| Interfaz propia | Qt/QML o Tauri | React + TypeScript sobre Tauri, Qt 6/QML para piezas nativas; el asistente en Qt 6/QML ([ADR 0033](../decisions/0033-asistente-en-qml.md), aceptado) |
| Hardware | 5 niveles, CPU primero | 3 perfiles (Basic, Pro, Workstation); AI Basic cubre equipos sin GPU |
| Modelo comercial | Opcional | Community + Pro + Enterprise |
| CLIs, Hub y agentes especializados | En el plan principal | P1, después del MVP |

## Cambios de la versión 1.1

2026-12-15. Primera versión en el repositorio ([#50](https://github.com/ligarius/nuxai/issues/50)). No toma decisiones nuevas: alinea el texto de la 1.0 con los ADR ya aceptados.

| Sección | Cambio | Origen |
|---|---|---|
| Encabezado | El archivo del repo manda; el documento de claude.ai queda como espejo | #50, regla 1 de [CLAUDE.md](../../CLAUDE.md) |
| 2 | Ubuntu 26.04; btrfs sobre LUKS2 con snapper | [ADR 0006](../decisions/0006-version-ubuntu.md) (propuesto), [ADR 0007](../decisions/0007-construccion-iso.md) |
| 3, 4, 13, 17 | Un solo motor local en la beta (llama.cpp); los otros tres en la fase 6; modelo inicial | [ADR 0012](../decisions/0012-alcance-de-la-beta.md), [ADR 0009](../decisions/0009-motores-locales-y-actualizaciones.md), [ADR 0022](../decisions/0022-instalar-el-modelo-inicial.md) |
| 4, 10 | Streaming con Server-Sent Events sobre socket Unix, no WebSocket | [ADR 0021](../decisions/0021-arquitectura-del-ai-gateway.md) |
| 5 | AI Basic: se mantiene desde 8 GB, caso base de la beta; la edición lite de 4 GB va después; backends por fabricante | [ADR 0032](../decisions/0032-beta-con-8-gb.md), [ADR 0015](../decisions/0015-caso-base-4-gb-sin-gpu.md), [ADR 0011](../decisions/0011-capa-de-computo-y-drivers.md), [ADR 0016](../decisions/0016-ia-implicita-antes-que-agentes.md) |
| 9, 13 | Dictado, lectura y OCR mínimos entran en la beta; voz avanzada sigue en P1 | [ADR 0016](../decisions/0016-ia-implicita-antes-que-agentes.md) |
| 12 | Método de la ISO, instalador y recuperación decididos | [ADR 0007](../decisions/0007-construccion-iso.md) |
| 13 | Bloques P0 F (IA implícita) y G (privacidad de red); System Agent solo de consulta | [ADR 0016](../decisions/0016-ia-implicita-antes-que-agentes.md), [ADR 0014](../decisions/0014-politica-de-red-y-modo-offline.md) |
| 14 | Repositorio `nuxai` | Ya creado así |
| 15 | La tabla del roadmap se sustituye por el [roadmap revisado](../roadmap/README.md); se quita la tabla de choques, ya resuelta allí | [ADR 0012](../decisions/0012-alcance-de-la-beta.md), [ADR 0016](../decisions/0016-ia-implicita-antes-que-agentes.md) |
| 20 | Estado de cada decisión pendiente con su ADR | ADR 0006 a 0022 |
| 21 | Criterios de la beta alineados con la revisión del roadmap | [ADR 0012](../decisions/0012-alcance-de-la-beta.md), [ADR 0016](../decisions/0016-ia-implicita-antes-que-agentes.md), [ADR 0017](../decisions/0017-firma-sbom-y-reproducibilidad.md) |
| 22 | El "próximo paso" del Sprint 0 pasa a estado y enlaces | Sprint 0 cerrado |
