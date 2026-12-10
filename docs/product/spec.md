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
| AI Basic | Solo CPU, desde 8 GB de RAM | Modelos pequeños cuantizados con llama.cpp (por defecto) u Ollama; cloud cuando haga falta |
| AI Pro | GPU dedicada | Modelos locales de mayor capacidad; también Ollama o LocalAI |
| AI Workstation | GPU de alta capacidad o varias | Modelos locales avanzados; vLLM recomendado |

Nuxai debe funcionar sin GPU.

## Alcance del MVP (P0)

| Bloque | Incluye |
|---|---|
| A. Sistema operativo | ISO instalable, Ubuntu LTS, LXQt, labwc, Wayland, branding, configuración inicial, detección básica de hardware, actualizaciones de todo (sistema, motores, modelos y CLIs) con `nuxai update`, recuperación validada |
| B. Asistente | Chat con streaming, historial, modelo local, proveedor cloud, selector de proveedor y modelo, atajo de teclado |
| C. Model Manager | Elegir motor (llama.cpp por defecto; Ollama, vLLM o LocalAI desde el Hub), descargar, actualizar y eliminar modelos, detectar RAM y GPU, ver recursos, elegir modelo |
| D. Documentos | Elegir carpetas, indexar PDF y TXT, consultar, resumir, buscar, mostrar fuentes |
| E. System Agent | Consultar hardware y procesos, diagnóstico básico, comandos permitidos, autorización, registro |

**P1, después del MVP**: voz, más formatos y proveedores, herramientas MCP, automatizaciones, agentes especializados, CLIs de IA y Hub de herramientas.

**Fuera del MVP**: generación de imágenes y video, marketplace de agentes, sincronización multidispositivo, cuenta de usuario propia, administración empresarial avanzada, ARM64 y agentes autónomos de larga duración.

## Criterios de la primera beta

- ISO instalable que arranca en hardware x86-64 validado.
- Sesión LXQt sobre Wayland y labwc, con Internet.
- Asistente con inferencia local y un proveedor cloud; cambio y gestión básica de modelos.
- Indexación de documentos y respuestas con referencias.
- Agente con herramientas autorizadas, confirmación de operaciones sensibles y registro.
- Actualización del sistema y recuperación probadas.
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
