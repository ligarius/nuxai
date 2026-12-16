# ADR 0024: Dictado, lectura en voz alta y OCR por el gateway

- Estado: aceptado (2026-12-15, Liga)
- Fecha: 2026-12-15
- Issue: #149
- Ajustado por: [ADR 0032](0032-beta-con-8-gb.md) (propuesto): en 8 GB dictado y chat conviven si la suma medida cabe; la alternancia queda para la edición lite de 4 GB

## Contexto

Revisión externa, hallazgo 2.2. El Sprint 10 promete STT, TTS y OCR locales "por el gateway" ([roadmap](../roadmap/README.md), [ADR 0016](0016-ia-implicita-antes-que-agentes.md)), pero:

- El trait `Engine` (`services/ai-core/src/engine.rs`) solo sabe de chat.
- La API del [ADR 0021](0021-arquitectura-del-ai-gateway.md) no tiene `/v1/audio/*`.
- El [ADR 0019](0019-ciclo-de-vida-del-motor.md) permite un solo modelo cargado: dictar mientras el LLM está cargado obliga a decidir qué se descarga.
- En 4 GB, el motor con Qwen3.5 2B ya ocupa unos 1,4 GiB de PSS (PR #128).

Paquetes en Ubuntu 26.04 (índice de `resolute`, 2026-12-15): `whisper.cpp` y `libwhisper1` 1.8.3, `tesseract-ocr` 5.5.0, `espeak-ng` 1.52.0. El paquete `piper` es otra cosa (libratbag), no TTS ([auditoría](../development/auditoria-estandar.md)). La elección de TTS y OCR está en #71.

## Decisión

STT, TTS y OCR son **motores** del gateway, cada uno con su endpoint de la API de OpenAI, y comparten la regla de "un solo motor pesado cargado" con el LLM, con prioridad para el dictado.

1. **Qué es un motor:** un proceso local, sin red, detrás de un socket Unix, que el gateway arranca bajo demanda y para por inactividad, igual que `llama-server` ([ADR 0019](0019-ciclo-de-vida-del-motor.md)). El trait `Engine` se parte en capacidades (`chat`, `transcribe`, `speak`, `ocr`); cada adaptador implementa las suyas.
2. **Endpoints:** `POST /v1/audio/transcriptions` (STT) y `POST /v1/audio/speech` (TTS), con la forma de la API de OpenAI para que sirvan los clientes existentes. OCR no tiene equivalente en OpenAI: `POST /v1/nuxai/ocr` (extensión propia, como `nuxai_documents`).
3. **Presupuesto de RAM por etapa:** cada motor declara su PSS medido en la VM de 4 GB en `tests/performance/presupuestos.env` antes de entrar. Ningún motor entra sin cifra.
4. **Alternancia:** en 4 GB hay un solo motor pesado cargado a la vez. Si llega dictado y el LLM está cargado sin generar, se descarga el LLM. Si el LLM está generando, el dictado espera en la cola de admisión ([ADR 0025](0025-control-de-admision-y-qos.md)) con prioridad máxima. TTS con `espeak-ng` (si #71 lo elige) es ligero y no cuenta como motor pesado. En 8 GB, STT y LLM pueden convivir si la suma medida cabe en el presupuesto.
5. **Latencias medidas** en la VM de 4 GB antes de aceptar la implementación: primer texto del dictado tras soltar el botón, tiempo hasta el primer audio de TTS y página de OCR, en frío (motor descargado) y en caliente.

## Consecuencias

- Buenas: un solo camino para toda la IA local (permisos, registro, egreso y slice iguales); las apps usan clientes de OpenAI sin cambios.
- Malas: alternar LLM y STT en 4 GB cuesta recargar el modelo (segundos, a medir); el trait `Engine` cambia, lo que toca al adaptador de `llama.cpp` y al proveedor de prueba.
- Seguridad: el micrófono es dato sensible: permiso explícito por app, sin red, desactivable ([ADR 0016](0016-ia-implicita-antes-que-agentes.md)); el audio no se guarda salvo que la persona lo pida.

## Alternativas consideradas

- **STT y TTS fuera del gateway (cada app enlaza whisper.cpp):** más rápido de hacer, pero cada app carga su modelo, se pierde el control de RAM y de permisos, y contradice "por el gateway".
- **Mantener el LLM y el STT siempre cargados:** latencia mínima, no cabe en 4 GB.
- **Un solo servidor multimodal:** `llama-server` no transcribe audio en la versión 8681 de Ubuntu (a comprobar); depender de eso ataría la voz al motor de chat.

## Verificaciones pendientes

- Si el paquete `whisper.cpp` 1.8.3 trae un servidor (`whisper-server`) y si escucha en socket Unix: `dpkg -L whisper.cpp | grep bin/` y `whisper-server --help` en `ubuntu:26.04`.
- PSS de whisper.cpp con el modelo `base` y `small` en la VM de 4 GB.
