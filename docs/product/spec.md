# Especificación de producto (índice)

La especificación maestra de Nuxai vive en el repositorio: **[especificacion-maestra.md](especificacion-maestra.md)** (versión 1.1). Manda sobre cualquier copia fuera del repo; el documento de claude.ai del que salió la versión 1.0 es solo un espejo. Las decisiones de arquitectura se registran como ADR en [`docs/decisions/`](../decisions/), y si un ADR aceptado no coincide con la especificación, manda el ADR.

Este archivo es solo un índice para llegar rápido a cada parte.

| Para saber… | Ve a |
|---|---|
| Qué es Nuxai y sus principios | [1. Visión del producto](especificacion-maestra.md#1-visión-del-producto) |
| Base Ubuntu, escritorio, sistema de archivos | [2. Sistema operativo base](especificacion-maestra.md#2-sistema-operativo-base) |
| Las seis capas | [3. Arquitectura general](especificacion-maestra.md#3-arquitectura-general) y [arquitectura técnica](../architecture/overview.md) |
| Gateway, router y motores | [4. Arquitectura de IA](especificacion-maestra.md#4-arquitectura-de-inteligencia-artificial) |
| Perfiles de hardware y GPU | [5. Hardware y compatibilidad](especificacion-maestra.md#5-hardware-y-compatibilidad) |
| Agentes y sus reglas | [6. AI Agent Runtime](especificacion-maestra.md#6-ai-agent-runtime) |
| Memoria e índice de documentos | [7. Memoria e indexación](especificacion-maestra.md#7-memoria-e-indexación-documental) |
| Interfaz propia | [8. AI Desktop Shell](especificacion-maestra.md#8-ai-desktop-shell) |
| Seguridad y privacidad | [11. Seguridad y privacidad](especificacion-maestra.md#11-seguridad-y-privacidad) y [modelo de amenazas](../security/threat-model.md) |
| ISO, actualizaciones y recuperación | [12. Actualizaciones, instalación y recuperación](especificacion-maestra.md#12-actualizaciones-instalación-y-recuperación) |
| Qué entra en el MVP (P0) y qué después (P1) | [13. Alcance del MVP](especificacion-maestra.md#13-alcance-del-mvp) |
| Sprints, hitos y puertas de seguridad | [Roadmap](../roadmap/README.md) |
| Decisiones abiertas y cerradas | [20. Decisiones pendientes](especificacion-maestra.md#20-decisiones-pendientes) |
| Cuándo está lista la beta | [21. Criterios de la primera beta](especificacion-maestra.md#21-criterios-de-la-primera-beta) |
| Qué cambió entre versiones | [Cambios de la versión 1.1](especificacion-maestra.md#cambios-de-la-versión-11) |

## Cómo se cambia

1. Un cambio de redacción o de alcance que no decide arquitectura: PR que edita `especificacion-maestra.md`, sube la versión menor y añade una fila a su tabla de cambios.
2. Un cambio de arquitectura: primero un ADR propuesto; cuando Liga lo acepta, un PR ajusta la especificación y cita el ADR.
