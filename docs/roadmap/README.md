# Roadmap de desarrollo

20 sprints de dos semanas (40 semanas, ~10 meses) hasta una beta pública, y luego 11 sprints de producto comercial. Es una estimación de planificación, no un compromiso de fecha. Seguimiento en los [hitos de GitHub](https://github.com/ligarius/nuxai/milestones) y en las épicas (etiqueta `epic`).

| Sprint | Semanas | Fase | Objetivo | Criterio de aceptación |
| --- | --- | --- | --- | --- |
| 0 | 1–2 | 0. Plataforma Linux | Definición y preparación | Cualquiera clona el repo y reproduce el entorno con la documentación |
| 1 | 3–4 | 0. Plataforma Linux | Base Ubuntu + LXQt + labwc + Wayland | Sesión Wayland estable en una VM |
| 2 | 5–6 | 0. Plataforma Linux | Escritorio y hardware | Sesión prolongada sin fallas críticas |
| 3 | 7–8 | 0. Plataforma Linux | ISO e instalación (H1) | Instalar desde la ISO en una VM limpia sin intervención |
| 4 | 9–10 | 1. AI Core | AI Gateway con interfaz común de motores | Streaming desde la API local con proveedor de prueba |
| 5 | 11–12 | 1. AI Core | Motores locales: llama.cpp por defecto y Ollama (H2) | Conversar con un modelo local sin Internet, también sin GPU |
| 6 | 13–14 | 1. AI Core | Proveedores cloud y AI Router (H3) | Cambiar local/cloud sin modificar el cliente |
| 7 | 15–16 | 1. AI Core | Model Manager, `ai-hardware` y elección de motor (H4) | Mostrar modelos y motores compatibles con el hardware, y actualizarlos |
| 8 | 17–18 | 2. AI Desktop | Arquitectura de AI Desktop (Tauri + React) | Abrir AI Desktop desde LXQt y conectar al AI Core |
| 9 | 19–20 | 2. AI Desktop | AI Assistant (H5) | Conversar con modelos locales y cloud desde la interfaz |
| 10 | 21–22 | 2. AI Desktop | AI Launcher y AI Search | Abrir apps y encontrar archivos desde una búsqueda |
| 11 | 23–24 | 2. AI Desktop | Integración del shell (H6) | Funciones de IA accesibles al iniciar |
| 12 | 25–26 | 3. Agentes | Agent Runtime | Tarea con herramientas registradas (solo lectura) |
| 13 | 27–28 | 3. Agentes | MCP e integraciones (H7) | Usar una herramienta de un servidor MCP autorizado |
| 14 | 29–30 | 3. Agentes | Seguridad, permisos y sandbox (H8) | El agente no sale de sus permisos; todo queda registrado |
| 15 | 31–32 | 3. Agentes | System Agent (H9) | Consultar el equipo y ejecutar acciones permitidas |
| 16 | 33–34 | 4. Memoria | AI Memory | Consultar, modificar y borrar la memoria |
| 17 | 35–36 | 4. Memoria | AI Indexer y RAG (H10) | Respuestas con referencias verificables |
| 18 | 37–38 | 5. Lanzamiento | Integración general | Todo lo P0 funciona junto en instalación limpia |
| 19 | 39–40 | 5. Lanzamiento | Beta y `nuxai update` (H11) | Un usuario externo instala, usa y actualiza |

Fase 6 (orientativa): S20 estabilización · S21 hardware · S22 voz · S23 agentes avanzados · S24 integraciones · S25 canal estable y rollback · S26 UX · S27 Community · S28 Pro · S29 Enterprise · S30 lanzamiento comercial.

Motores locales: llama.cpp por defecto; Ollama, vLLM y LocalAI opcionales desde el Hub; todo actualizable con `nuxai update` ([ADR 0009](../decisions/0009-motores-locales-y-actualizaciones.md)). Los adaptadores de vLLM y LocalAI se suman entre los Sprints 7 y 11.

## Seguridad en cada fase

La seguridad no espera al Sprint 14 (ADR 0005). Cada fase cierra con su puerta:

| Fase | Puerta de seguridad |
| --- | --- |
| 0 (S0–S3) | Modelo de amenazas; CI con análisis estático, dependencias y secretos; ramas protegidas y 2FA; Secure Boot y cifrado de disco en la ISO |
| 1 (S4–S7) | Gateway sin puertos de red, con autenticación local y fuzzing; claves en el llavero; reglas de privacidad del router probadas |
| 2 (S8–S11) | App Tauri con política de contenido estricta, sin acceso directo al sistema; aviso de uso de la nube; presupuesto de RAM cumplido |
| 3 (S12–S15) | Antes de S14 los agentes solo usan herramientas de lectura; escritura y ejecución solo con sandbox y permisos; pruebas de prompt injection en CI |
| 4 (S16–S17) | Fuzzing de parsers; memoria cifrada; nada se indexa sin permiso |
| 5 (S18–S19) | AppArmor para todos los servicios; APT firmado con llave en hardware; auditoría externa |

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
