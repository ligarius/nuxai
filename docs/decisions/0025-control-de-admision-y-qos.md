# ADR 0025: Control de admisión y prioridades en el gateway

- Estado: aceptado (2026-12-15, Liga)
- Fecha: 2026-12-15
- Issue: #150

## Contexto

Revisión externa, hallazgo 2.3. `services/ai-core/src/server.rs` no tiene cola, ni límite de concurrencia, ni respuesta `429`: cada petición va directa al motor. Con un solo motor en CPU ([ADR 0019](0019-ciclo-de-vida-del-motor.md)) y varias apps (asistente en S9, dictado en S10, indexador en S12), sin admisión:

- Una app puede llenar el motor y dejar al dictado esperando sin límite.
- Peticiones con contextos largos piden más caché KV de la que cabe en 4 GB.
- El dictado, que es interactivo, compite en igualdad con el indexado, que puede esperar.

Lo que ya existe y no se puede romper: al desconectarse el cliente, `llamacpp.rs` cancela la generación en el motor.

## Decisión

El gateway admite peticiones con una cola acotada por prioridad, delante del motor, y rechaza con `429` y `Retry-After` lo que no cabe.

1. **Concurrencia:** por defecto, una generación a la vez por motor en CPU (configurable en `/etc/nuxai/`; con GPU se mide antes de subirla). Implementación con `tokio::sync::Semaphore` (tokio 1.54).
2. **Cola acotada por prioridad:** tres clases, en este orden: `dictado` (STT y TTS interactivos) > `chat` > `indexado` (trabajo de fondo). La clase la fija el gateway según el endpoint y la identidad del cliente ([ADR 0023](0023-multiusuario-local.md)), no la pide la app. Tamaño máximo de cola por clase (valor inicial a medir; propuesta: 4 de dictado, 8 de chat, 32 de indexado).
3. **Rechazo:** cola llena → `429 Too Many Requests` con `Retry-After` en segundos (estimado con los tokens/s medidos) y el error en formato OpenAI. Un cliente que espera en cola y se desconecta sale de la cola.
4. **Presupuesto por petición:** tope de tokens de contexto y de `max_tokens` por clase, calculado con el presupuesto de KV del motor; una petición que no cabe recibe `400` con el código `context_length_exceeded` antes de llegar al motor.
5. **Sin expropiación en la beta:** una generación de chat en curso no se corta por un dictado; el dictado va primero en la cola. Expropiar (cancelar el chat y reanudarlo) se decide con datos si la espera medida es mala.
6. **Cancelación:** la cancelación al desconectar se mantiene y tiene prueba en el CI que no puede romperse.

## Consecuencias

- Buenas: latencia predecible para el dictado; un cliente no tumba al resto; errores claros en lugar de esperas sin fin; menos riesgo de OOM por contextos enormes.
- Malas: las apps tienen que manejar `429`; la prioridad por endpoint es gruesa.
- RAM: la cola es memoria del gateway (peticiones en espera), acotada por el tamaño máximo; despreciable frente al motor.
- Seguridad: limita el abuso local (una app que inunda el gateway).

## Alternativas consideradas

- **Dejar la cola a `llama-server` (slots):** no conoce prioridades ni clientes, y no cubre STT ni TTS.
- **Sin límite, confiar en el OOM del slice:** el desenlace es matar el motor a mitad de una respuesta; peor experiencia y nada predecible.
- **Expropiar siempre a favor del dictado:** mejor latencia de voz, pero corta respuestas largas y complica el streaming; se deja para cuando haya mediciones.

## Verificaciones pendientes

- Tokens/s y espera media con 1, 2 y 4 clientes simultáneos en la VM de 4 GB, para fijar tamaños de cola y `Retry-After`.
