# ADR 0019: Carga bajo demanda, descarga por inactividad y un solo motor activo

- Estado: aceptado (2026-12-11, Liga)
- Fecha: 2026-12-10
- Issue: #67
- Ajustado por: [ADR 0032](0032-beta-con-8-gb.md) (propuesto): un solo modelo de chat cargado; un modelo de STT puede convivir con él si la suma medida cabe en 8 GB

## Contexto

En 4 GB no se puede tener un modelo residente. El ADR 0009 habla de "un solo motor activo por defecto" pero no lo obliga, y no define cuándo se carga ni se descarga.

Comprobado con `llama-server --help` de `llama.cpp` 8681 en `ubuntu:26.04`:

- `--sleep-idle-seconds SECONDS`: el servidor duerme tras ese tiempo sin actividad (por defecto -1, desactivado).
- `--models-max N`: en modo router, máximo de modelos cargados a la vez (por defecto 4).
- `--host`: escucha en 127.0.0.1 por defecto, o en un socket Unix si la dirección termina en `.sock`.

## Decisión

1. El modelo se carga cuando llega la primera petición y el gateway expone el estado `cargando` a la interfaz.
2. Tras una inactividad configurable (valor por defecto a fijar con la medición de #67) se descarga. Mecanismo inicial: `--sleep-idle-seconds` si la medición confirma que libera la RAM del modelo; si no, el gateway detiene la unidad.
3. Un solo motor y un solo modelo cargados a la vez: `--models-max 1` si se usa el modo router; el gateway rechaza cargar un segundo.
4. El motor escucha solo en un socket Unix (ADR 0014).

## Consecuencias

- Primera respuesta más lenta tras inactividad; se muestra el estado `cargando` en lugar de bloquear.
- Si el núcleo mata el motor (ADR 0018), la siguiente petición lo vuelve a cargar.

## Alternativas consideradas

- **Modelo residente:** respuesta inmediata, pero ocupa RAM siempre; inviable en 4 GB.
- **Activación por socket de systemd:** posible, pero hay que verificar que `llama-server` acepta un socket heredado; queda como pendiente.
