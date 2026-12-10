# ADR 0013: Caché única de modelos y licencia por modelo

- Estado: propuesto
- Fecha: 2026-12-10

## Contexto

Los modelos pesan gigabytes. Si cada aplicación o motor descarga los suyos, el disco se llena con copias del mismo archivo. Además, la licencia de cada modelo importa para los usuarios y para las ediciones Pro y Enterprise (ADR 0008 y modelo de proyecto). Se implementa en el Sprint 7 (H4) con el Model Manager.

## Decisión

1. **Una sola caché de modelos en el sistema**, administrada por el Model Manager (un servicio con usuario propio, sin root). Solo ese servicio escribe; el motor y las aplicaciones leen a través del gateway o con permiso de lectura.
2. **Direccionada por contenido:** cada archivo se guarda por su suma SHA-256. Dos apps que piden el mismo modelo usan el mismo archivo (deduplicación por hash). Un nombre amigable apunta al hash.
3. **Verificación antes de usar:** la suma se comprueba al terminar la descarga y la fuente debe estar en la lista permitida (ADR 0009). Un archivo que no coincide se descarta.
4. **Cuota de disco:** el usuario ve el espacio que ocupa cada modelo y el total, puede fijar un máximo y borrar. Antes de descargar se comprueba el espacio libre.
5. **Metadatos de licencia por modelo:** se guardan la licencia, su fuente y la URL. En GGUF se lee la clave `general.license` (expresión SPDX) si existe; si no, la tarjeta del modelo de la fuente. Un modelo sin licencia conocida se muestra como tal.
6. **Versiones:** la versión anterior se conserva hasta confirmar la nueva (ADR 0009).

Quedan por cerrar en #57: ruta exacta de la caché, grupo de lectura y formato del índice de metadatos.

## Consecuencias

- Un modelo se descarga una vez; ahorro de disco y de red.
- Un modelo manipulado en la caché afectaría a todas las apps: por eso solo escribe un servicio y se verifica la suma.
- La licencia visible permite filtrar modelos por uso comercial en Pro y Enterprise.
- Hace falta migrar a la caché los modelos que un motor de la fase 6 (por ejemplo Ollama, con su propio almacén) quiera usar, o enlazarlos.

## Alternativas consideradas

- **Caché por motor o por aplicación:** más simple al principio, pero duplica modelos y complica borrar y medir.
- **Usar el almacén de un motor concreto como caché del sistema:** ata Nuxai a ese motor, en contra del ADR 0009.

## Referencias

- Especificación GGUF, metadatos `general.license`: <https://github.com/ggml-org/ggml/blob/master/docs/gguf.md>
- ADR 0009 y ADR 0012.
