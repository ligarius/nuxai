# Nuxai: especificación maestra del sistema operativo AI-Native

Fecha de la versión 1.0: 2026-12-10

**Versión:** 1.0 · **Estado:** diseño y definición técnica · **Base:** Ubuntu LTS + LXQt + labwc + Wayland · **IA:** híbrida, local-first y cloud · **Modelo comercial:** Community + Pro + Enterprise

Nuxai es una distribución Linux AI-Native, basada en Ubuntu, con un escritorio ligero LXQt sobre Wayland y labwc, una interfaz de escritorio propia y un ecosistema de IA híbrido que combina modelos locales, proveedores cloud y agentes que ejecutan tareas bajo permisos controlados. Este documento es la referencia del proyecto; los cambios se registran como ADR (registro de decisiones técnicas) en el repositorio.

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
| Distribución base | Ubuntu LTS (propuesta: 26.04) |
| Arquitectura inicial | x86-64 |
| Kernel e inicio | Kernel de Ubuntu, systemd |
| Paquetes | APT + repositorio propio firmado |
| Sesión gráfica | Wayland |
| Escritorio | LXQt (panel, archivos, configuración, notificaciones, sesión) |
| Compositor | labwc (ventanas, composición, espacios de trabajo, entrada) |
| Sistema de archivos | ext4 inicialmente (Btrfs en evaluación para snapshots) |
| Recuperación | Snapshots y rollback validado |

LXQt no es un compositor y labwc no reemplaza a LXQt: son complementarios, y su integración debe probarse en capturas y compartición de pantalla, portales de escritorio, atajos globales, bloqueo de sesión, monitores, escalado HiDPI, portapapeles y suspensión.

## 3. Arquitectura general

El sistema se divide en seis capas. El desarrollo propio se concentra en las capas 2 a 6; la capa 1 se integra desde Ubuntu.

*(El documento original incluye aquí el diagrama «arquitectura de Nuxai · 6 capas». El diagrama vigente está en [la arquitectura](../architecture/overview.md).)*

| Capa | Responsabilidad |
|---|---|
| 1. Sistema operativo | Ubuntu, kernel, systemd, drivers, APT, Wayland, LXQt, labwc |
| 2. AI Desktop Shell | Asistente, búsqueda, launcher, agentes, notificaciones, configuración de IA |
| 3. AI Core | Comunicación con modelos, proveedores, streaming, contexto, herramientas, enrutamiento, sesiones |
| 4. AI Runtime | llama.cpp (por defecto), Ollama, vLLM y LocalAI a elección, modelos locales, proveedores cloud, detección de hardware, recursos |
| 5. Agent Runtime | Agentes, herramientas, MCP, sandbox, permisos, auditoría, ejecución de tareas |
| 6. Datos y memoria | Historial, memoria del usuario, índice documental, embeddings, configuración, registro de actividades |

## 4. Arquitectura de inteligencia artificial

Todas las apps y agentes hablan con un **AI Gateway** propio, compatible con la API de OpenAI, para que cambiar de proveedor no obligue a modificar cada aplicación.

| Componente | Responsabilidad |
|---|---|
| AI Gateway | Recibir solicitudes, elegir proveedor y modelo, streaming, herramientas, errores, consumo y límites, respuestas unificadas |
| AI Router | Decidir dónde se procesa (local, cloud, modelo especializado) según privacidad, hardware, calidad, latencia, costo, disponibilidad y preferencias |
| Motores locales: los cuatro (llama.cpp por defecto; Ollama, vLLM y LocalAI opcionales) y todo actualizable (ADR 0009) | Descargar, instalar, eliminar y ejecutar modelos locales |
| Runtime alternativo: llama.cpp | Más control de la inferencia y del consumo de recursos (equipos sin GPU) |
| Proveedores cloud | OpenAI, Anthropic, Google Gemini y otros compatibles, con BYOK (el usuario pone sus propias claves) |
| AI Model Manager | Buscar, descargar, actualizar y eliminar modelos; ver tamaño, RAM, VRAM y compatibilidad; avisar si un modelo excede los recursos |

Regla principal del router: **ninguna solicitud con datos locales o privados se envía a la nube sin autorización.** El usuario elige el motor local: llama.cpp viene por defecto y Ollama, vLLM (recomendado con GPU potente) y LocalAI se instalan desde el Hub. Todo se actualiza con nuxai update, que verifica firmas y sumas y permite volver atrás (ADR 0009).

## 5. Hardware y compatibilidad

La primera versión apunta a x86-64. Un servicio de detección (`ai-hardware`) identifica CPU, núcleos, RAM, GPU, VRAM, NPU cuando sea detectable, drivers, espacio y capacidades de aceleración, y recomienda modelos. Los perfiles son recomendaciones dinámicas, no requisitos rígidos.

| Perfil | Equipo | Uso de IA |
|---|---|---|
| AI Basic | Solo CPU y RAM (desde 8 GB) | Modelos pequeños cuantizados con llama.cpp (por defecto) u Ollama; cloud cuando haga falta |
| AI Pro | GPU dedicada | Modelos locales de mayor capacidad |
| AI Workstation | GPU de alta capacidad o varias GPU | Modelos locales avanzados |

| Fabricante | Estrategia inicial |
|---|---|
| NVIDIA | Drivers compatibles y CUDA |
| AMD | Vulkan; ROCm cuando el hardware sea compatible |
| Intel | CPU, Vulkan y OpenVINO |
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

La interfaz propia es el principal diferenciador frente a una distro tradicional. Se construye con React + TypeScript sobre Tauri (Rust), y Qt 6/QML para piezas que necesiten integración de bajo nivel con Wayland o LXQt.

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
| Voz | Dictado, transcripción y respuestas por voz | P1 |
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

Lenguajes: Rust para servicios de sistema, Python para integración con el ecosistema de IA, TypeScript y React para la interfaz, Tauri para la app de escritorio, Qt 6/QML para componentes nativos. Comunicación: sockets Unix entre servicios, HTTP para interfaces internas, WebSocket para streaming y eventos, D-Bus para el escritorio y systemd para administrar servicios.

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
- SBOM (lista de componentes) publicada con cada versión y firmas de artefactos con Sigstore.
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

- **Construcción de la ISO:** proceso automatizado que instala Ubuntu base, LXQt y labwc, añade componentes propios, servicios y branding, genera la ISO y ejecuta pruebas. Herramienta por decidir: mkosi (reproducible, ya preparado para imágenes protegidas a futuro) o las herramientas de Ubuntu (livecd-rootfs) que usa Lubuntu.
- **Recuperación:** Btrfs con snapshots, otra herramienta de snapshots compatible, o un entorno de rescate. Se probará con actualizaciones fallidas y restauración del sistema.

## 13. Alcance del MVP

El MVP demuestra que la IA funciona como parte real del sistema operativo; no se construye todo el producto en el primer lanzamiento.

| Bloque P0 (obligatorio) | Incluye |
|---|---|
| A. Sistema operativo | ISO instalable, Ubuntu LTS, LXQt, labwc, Wayland, branding, configuración inicial, detección básica de hardware, actualizaciones, recuperación validada |
| B. Asistente | Chat con streaming, historial, modelo local, proveedor cloud, selector de proveedor y modelo, atajo de teclado |
| C. Model Manager | Elegir motor (llama.cpp por defecto; Ollama, vLLM o LocalAI desde el Hub), descargar, actualizar y eliminar modelos, detectar RAM y GPU, ver recursos, elegir modelo |
| D. Documentos | Elegir carpetas, indexar PDF y TXT, consultar, resumir, buscar, mostrar fuentes |
| E. System Agent | Consultar hardware y procesos, diagnóstico básico, comandos permitidos, autorización, registro |

**P1 (después del MVP):** voz (dictado, transcripción, respuestas), más formatos, más proveedores y herramientas MCP, automatizaciones, agentes especializados, integraciones con apps, CLIs de IA y Hub de herramientas.

**Fuera del MVP:** generación de imágenes y video, marketplace de agentes, sincronización multidispositivo, cuenta de usuario propia, administración empresarial avanzada, ARM64 y agentes autónomos de larga duración.

## 14. Estructura del repositorio

Propuesta inicial; no todos los módulos se desarrollan a la vez. Nombre provisional: `ai-native-os` (alternativa: `nuxai`).

## 15. Roadmap de desarrollo

El desarrollo se organiza en **20 sprints de dos semanas (40 semanas, unos 10 meses) hasta una beta pública**, y luego 11 sprints de producto comercial. Es una estimación de planificación, no un compromiso de fecha: depende de la dedicación, la integración y las pruebas de hardware. El seguimiento vive en los [hitos de GitHub](https://github.com/ligarius/nuxai/milestones).

| Sprint | Semanas | Fase | Objetivo | Criterio de aceptación |
|---|---|---|---|---|
| 0 | 1–2 | 0. Plataforma Linux | Definición y preparación: repositorio, ADR, estándares, CI, QEMU/KVM, versión de Ubuntu | Cualquier desarrollador clona el repositorio y reproduce el entorno siguiendo la documentación |
| 1 | 3–4 | 0. Plataforma Linux | Base Ubuntu: Ubuntu mínimo, APT, LXQt, labwc, Wayland, gestor de sesión | Iniciar sesión en un entorno Wayland estable en una VM |
| 2 | 5–6 | 0. Plataforma Linux | Escritorio y hardware: panel, archivos, atajos, bloqueo, capturas, portales, audio, monitores, suspensión | Usar el escritorio en una sesión prolongada sin fallas críticas |
| 3 | 7–8 | 0. Plataforma Linux | ISO e instalación: herramienta de imagen, ISO live, instalador, particionado, primer arranque | Instalar desde la ISO en una VM limpia sin intervención manual |
| 4 | 9–10 | 1. AI Core | AI Gateway: API local tipo OpenAI, streaming, sesiones, errores, autenticación local | Respuesta en streaming desde la API local con un proveedor de prueba |
| 5 | 11–12 | 1. AI Core | Motores locales (llama.cpp por defecto y Ollama): modelos, inferencia, cancelación, memoria | Conversar con un modelo local sin Internet |
| 6 | 13–14 | 1. AI Core | Proveedores cloud y AI Router: dos proveedores, BYOK, privacidad, consumo, fallback | Cambiar entre local y cloud sin modificar el cliente |
| 7 | 15–16 | 1. AI Core | Model Manager y `ai-hardware`: CPU, RAM, GPU, VRAM, NPU, recomendaciones | Mostrar qué modelos son compatibles con el hardware |
| 8 | 17–18 | 2. AI Desktop Shell | Arquitectura de AI Desktop: Tauri, React, TypeScript, comunicación con AI Core | Abrir AI Desktop desde LXQt y conectarse al AI Core |
| 9 | 19–20 | 2. AI Desktop Shell | AI Assistant: chat, streaming, historial, selectores, indicador local/cloud | Conversar con modelos locales y cloud desde la interfaz |
| 10 | 21–22 | 2. AI Desktop Shell | AI Launcher y AI Search con atajo global | Abrir apps y encontrar archivos desde una búsqueda unificada |
| 11 | 23–24 | 2. AI Desktop Shell | Integración del shell: configuración de IA, panel de estado, notificaciones | Acceder a las funciones de IA al iniciar el sistema |
| 12 | 25–26 | 3. Agentes | Agent Runtime: `ai-agentd`, Agent Manager, Tool Registry, estados, cancelación | Ejecutar una tarea con herramientas registradas y resultado verificable |
| 13 | 27–28 | 3. Agentes | MCP e integraciones: conector, descubrimiento, herramientas internas | Conectar un servidor MCP autorizado y usar una herramienta |
| 14 | 29–30 | 3. Agentes | Seguridad, permisos y sandbox: Permission Manager, Policy Engine, auditoría, prompt injection | El agente no puede salir de sus permisos y todo queda registrado |
| 15 | 31–32 | 3. Agentes | System Agent: diagnóstico, procesos, servicios, red, comandos permitidos | Consultar el equipo y ejecutar acciones permitidas en lenguaje natural |
| 16 | 33–34 | 4. Memoria | AI Memory: historial, contexto, preferencias, edición, retención | El usuario consulta, modifica y borra su memoria |
| 17 | 35–36 | 4. Memoria | AI Indexer y RAG: PDF, TXT, Markdown, FTS5, embeddings, referencias | Respuestas sobre documentos locales con referencias verificables |
| 18 | 37–38 | 5. Lanzamiento | Integración general y experiencia final | Todo lo P0 funciona junto en una instalación limpia |
| 19 | 39–40 | 5. Lanzamiento | ISO candidata, APT firmado, actualización, recuperación, pruebas de seguridad, beta | Un usuario externo instala, usa y actualiza siguiendo la documentación |

**Hitos de control:** H1 primera ISO instalable (S3) · H2 IA local (S5) · H3 IA local + cloud (S6) · H4 detección de hardware (S7) · H5 primer asistente gráfico (S9) · H6 escritorio AI integrado (S11) · H7 agentes con MCP (S13) · H8 seguridad y permisos (S14) · H9 System Agent (S15) · H10 RAG documental (S17) · H11 beta pública (S19).

**Fase 6, producto comercial (orientativa):** S20 estabilización · S21 hardware NVIDIA, AMD e Intel · S22 voz · S23 agentes avanzados · S24 integraciones · S25 canal estable y rollback · S26 UX, onboarding y accesibilidad · S27 Community · S28 Pro · S29 Enterprise · S30 lanzamiento comercial. No se adelantan funciones comerciales antes de resolver estabilidad, seguridad y mantenimiento.

Cada sprint tiene cinco elementos obligatorios: especificación, diseño técnico, implementación en tareas pequeñas con Claude Code, validación y cierre. Un sprint termina cuando se cumplen sus criterios de aceptación, no cuando Claude Code genera el código. Las tareas detalladas de cada sprint se crean en GitHub al empezarlo, no todas por adelantado.

Reglas de control: no avanzar con errores críticos pendientes; no añadir dependencias sin justificar; no duplicar funciones de Ubuntu o LXQt; no desarrollar módulos sin función definida; no incorporar servicios cloud sin política de privacidad; nunca permitir que agentes ejecuten comandos arbitrarios con privilegios elevados; pruebas automatizadas y documentación desde el inicio; versiones reproducibles; no confundir una demo con una versión de producción.

### Seguridad a lo largo del roadmap

El Sprint 14 concentra permisos y sandbox de agentes, pero la seguridad no espera hasta ahí (ADR 0005). Cada fase cierra con su puerta de seguridad:

| Fase (sprints) | Puerta de seguridad |
|---|---|
| 0. Plataforma (S0–S3) | Modelo de amenazas publicado; CI con análisis estático, dependencias y secretos; ramas protegidas y 2FA; Secure Boot y cifrado de disco en la ISO |
| 1. AI Core (S4–S7) | Gateway sin puertos de red, con autenticación local y fuzzing de su API; claves cifradas en el llavero; reglas de privacidad del router probadas |
| 2. AI Desktop (S8–S11) | App Tauri con política de contenido estricta y sin acceso directo al sistema; aviso visible de uso de la nube |
| 3. Agentes (S12–S15) | En S12 y S13 los agentes solo usan herramientas de lectura en entorno de prueba; escritura y ejecución se habilitan recién con el sandbox y los permisos de S14; pruebas de prompt injection en el CI |
| 4. Memoria (S16–S17) | Fuzzing de los parsers; memoria cifrada; nada se indexa sin permiso |
| 5. Lanzamiento (S18–S19) | Perfiles AppArmor de todos los servicios; APT firmado con llave en hardware; auditoría de seguridad externa |

### Puntos donde el roadmap choca con decisiones previas

| Tema | Roadmap de 20 sprints | Decisión previa | Propuesta |
|---|---|---|---|
| Plazo de la beta | 40 semanas | 16 semanas en la especificación | Se adopta 40 semanas; es más realista |
| Seguridad | Permisos y sandbox en S14 | Seguridad desde el inicio (ADR 0005) | Se mantiene S14 y se añaden puertas por fase; agentes sin escritura ni ejecución antes de S14 |
| Recuperación y snapshots | Se valida en S19 | Recuperación validada en el MVP | Decidir el sistema de archivos y los snapshots en S3, porque afectan el particionado de la ISO |
| Interfaz | Tauri + React | Escritorio liviano | Tauri usa el navegador del sistema y pesa mucho menos que Electron; se fija un presupuesto de RAM en S8 y Qt/QML como alternativa si no se cumple |
| Nombre del repositorio | `ai-native-os` | Ya creado como `nuxai` | Se mantiene `nuxai` |
| Funcionar sin GPU | Detección en S7 | Requisito de Liga | El criterio de S5 y S7 incluye un equipo sin GPU con 8 GB de RAM |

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
| Modelos | llama.cpp (por defecto), Ollama, vLLM y LocalAI |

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

## 20. Decisiones pendientes

No se consideran cerradas; cada una se resuelve con un ADR.

| # | Decisión | Propuesta actual |
|---|---|---|
| 1 | Nombre comercial | Nuxai (provisional) |
| 2 | Identidad visual y branding | Por definir |
| 3 | Versión exacta de Ubuntu LTS | 26.04 LTS |
| 4 | Sistema de archivos | ext4 o Btrfs (si se usan snapshots Btrfs) |
| 5 | Método de construcción de la ISO | mkosi o livecd-rootfs de Ubuntu |
| 6 | Instalador | Calamares (el que usa Lubuntu) u otro |
| 7 | Snapshots y recuperación | Por evaluar en el Sprint 0 |
| 8 | Sandbox para agentes | bubblewrap + seccomp o contenedores |
| 9 | Proveedor cloud inicial | Por definir |
| 10 | Modelo local predeterminado | Según perfil de hardware |
| 11 | Arquitectura definitiva del AI Gateway | Por definir |
| 12 | Actualización de componentes propios | APT firmado |
| 13 | Requisitos mínimos de RAM y almacenamiento | 8 GB de RAM (propuesta) |
| 14 | Licencias y redistribución | Núcleo open source; qué partes Pro/Enterprise son cerradas |
| 15 | Telemetría y privacidad | Ninguna por defecto (propuesta) |
| 16 | Precios de los planes | Después de validar el producto |

## 21. Criterios de la primera beta

La beta no está terminada solo porque el escritorio arranque. Debe cumplir:

1. ISO instalable que arranca en hardware x86-64 validado.
2. Sesión LXQt sobre Wayland y labwc, con Internet funcional.
3. Asistente operativo con inferencia local y un proveedor cloud.
4. Cambio entre modelos y gestión básica de modelos.
5. Indexación de documentos y respuestas con referencias.
6. Agente que ejecuta herramientas autorizadas, con confirmación de operaciones sensibles y registro de acciones.
7. Actualización del sistema y recuperación probadas.
8. Documentación de instalación y pruebas básicas de seguridad.
9. Secure Boot y cifrado de disco activados por defecto.
10. Todos los servicios Nuxai sin root, con perfil AppArmor y sandbox de systemd.
11. Pruebas de prompt injection y fuzzing pasando en el CI.
12. Auditoría de seguridad externa sin hallazgos críticos abiertos.
13. Política de divulgación de vulnerabilidades publicada.

## 22. Próximo paso: Sprint 0, definición y preparación

No se desarrollan varios sprints a la vez. El Sprint 0 deja listo todo lo necesario para que cualquier desarrollador, o Claude Code, trabaje de forma reproducible; las tareas están en el [hito Sprint 0](https://github.com/ligarius/nuxai/milestone/1).

1. Fijar la versión de Ubuntu LTS y la lista de paquetes de LXQt y labwc.
2. Estándares de código, reglas de ramas y configuración de Claude Code (`CLAUDE``.md`).
3. Documento de arquitectura y plan de pruebas.
4. Entorno QEMU/KVM reproducible.
5. CI con controles de seguridad y puerta de seguridad de la fase.
6. Decisión de licencia.

Resultado esperado: cualquier desarrollador clona el repositorio y reproduce el entorno siguiendo la documentación. Después vienen los Sprints 1 a 3: base Ubuntu, escritorio y primera ISO instalable (hito H1).

## Cambios respecto a la versión anterior de esta propuesta

| Tema | Antes | Ahora (especificación maestra) |
|---|---|---|
| Sistema protegido | Imagen inmutable desde el inicio | APT + snapshots en el MVP; imágenes se evalúan después |
| Construcción de la ISO | mkosi | Por decidir (mkosi o herramientas de Ubuntu) |
| Runtime local | llama.cpp primero | Los cuatro a elección: llama.cpp por defecto; Ollama, vLLM y LocalAI desde el Hub (ADR 0009) |
| Interfaz propia | Qt/QML o Tauri | React + TypeScript sobre Tauri, Qt 6/QML para piezas nativas |
| Hardware | 5 niveles, CPU primero | 3 perfiles (Basic, Pro, Workstation); AI Basic cubre equipos sin GPU |
| Modelo comercial | Opcional | Community + Pro + Enterprise |
| CLIs, Hub y agentes especializados | En el plan principal | P1, después del MVP |
