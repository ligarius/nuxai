# ADR 0016: IA implícita antes que agentes y recorte para un equipo de una persona

- Estado: aceptado (2026-12-10, Liga)
- Fecha: 2026-12-10
- Issue: #62
- Ajusta: [ADR 0012](0012-alcance-de-la-beta.md), [ADR 0011](0011-capa-de-computo-y-drivers.md) y el [roadmap](../roadmap/README.md), que ya reflejan esta decisión

## Contexto

El estándar de ingeniería pone la IA implícita (dictado, lectura, OCR y búsqueda con modelos pequeños) por delante de los agentes, porque es lo que hace útil el sistema en hardware modesto. El roadmap revisado pone STT y TTS en S10, no tiene OCR y deja la búsqueda (AI Search, sobre el índice) en S17, después de los agentes (S12–S15). El equipo es una persona que desarrolla con Claude Code; el plan de 20 sprints no se diseñó para ese tamaño.

Comprobado en `ubuntu:26.04` el 2026-12-10: `whisper.cpp` 1.8.3, `tesseract-ocr` 5.5.0, `tesseract-ocr-spa` 4.1.0, `ocrmypdf` 16.13 y `espeak-ng` 1.52 están en el archivo. El paquete `piper` del archivo es la herramienta de ratones de libratbag, no el TTS Piper.

## Decisión

1. Orden de valor: IA implícita (dictado, lectura, OCR, búsqueda local) → asistente → agentes de solo lectura → agentes con escritura.
2. La fase 4 (memoria, índice, RAG y búsqueda) va antes que la fase 3 (agentes).
3. OCR local entra en la beta con la IA implícita (S10).
4. La beta lleva agentes de solo lectura con manifiesto estático y registro. Escritura, ejecución y System Agent con acciones pasan a la fase 6.
5. Calendario para una persona, con lo que se mueve:

| Bloque | Sprints hoy | Propuesta |
|---|---|---|
| Capa de cómputo en la beta | S2: CPU, Vulkan, HIP; CUDA fuera | CPU y Vulkan. HIP/ROCm y NVIDIA propietario pasan a S21 |
| Proveedor cloud y router | S6 | S6, sin cambio (es pequeño y da salida a equipos de 4 GB) |
| IA implícita | S10: STT y TTS | S10: STT, TTS y OCR |
| AI Memory, Indexer, RAG y AI Search | S16–S17 | S12–S13 |
| Agent Runtime, MCP, permisos | S12–S14 | S14–S16, solo lectura en la beta |
| System Agent con acciones | S15 | Fase 6 (S24) |
| Integración y beta | S18–S19 | S17–S19, con un sprint de colchón |

## Consecuencias

- Lo útil en 4 GB llega antes y prueba el gateway con cargas reales sin el riesgo de los agentes.
- La beta pierde acciones del System Agent; el criterio "agente con herramientas autorizadas, confirmación de operaciones sensibles y registro" de la especificación se cumple con herramientas de solo lectura más la confirmación diseñada, pero sin escritura.
- Hay un sprint de colchón; sin él el plan supone que nada se retrasa.
- AI Pro con AMD se apoya solo en Vulkan en la beta.

## Alternativas consideradas

- **Mantener el orden actual:** agentes antes que búsqueda, en contra del estándar.
- **Recortar la nube en vez de los agentes:** la nube con permiso explícito es la salida de los equipos de 4 GB para tareas grandes.
