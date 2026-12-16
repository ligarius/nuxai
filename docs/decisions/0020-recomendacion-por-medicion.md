# ADR 0020: Recomendación por medición con bench de primer arranque

- Estado: aceptado (2026-12-11, Liga)
- Fecha: 2026-12-10
- Issue: #69
- Ajustado por: [ADR 0032](0032-beta-con-8-gb.md) (propuesto): los umbrales se fijan en el equipo de 8 GB sin GPU; con menos de 8 GB el instalador avisa de que no es un equipo soportado por la beta

## Contexto

`ai-hardware` debe recomendar modelo, cuantización, contexto y backend (spec, perfiles). Recomendar por especificaciones (RAM, nombre de GPU) da resultados falsos: dos equipos con la misma RAM rinden distinto. No hay cifras de rendimiento medidas en el repo.

## Decisión

1. En el primer arranque, y cuando cambie el hardware o el backend, un bench corto con `llama-bench` (de `llama.cpp-tools` 8681) y un modelo pequeño fijado por suma mide tokens/s de prompt y de generación y el pico de RAM (método del ADR 0018) en cada backend disponible.
2. Con esas cifras se elige modelo, cuantización, contexto y backend, y cada opción se etiqueta **fluido**, **usable** o **no recomendado**, mostrando los tokens/s y el pico de RAM medidos. Los umbrales se fijan con los datos de #52.
3. Prohibido recomendar sin medición. Si el bench no puede correr, se recomienda el modelo más pequeño y se dice que no hay medición.
4. Matriz de hardware comunitaria: el usuario puede exportar el resultado en un formato que solo contiene CPU, GPU, driver, backend, versiones, modelo y cifras. Sin números de serie, nombre de equipo, usuario ni IP. Nada se envía solo: el usuario decide si lo comparte.

## Consecuencias

- Recomendaciones honestas y comparables entre equipos.
- El primer arranque tarda más; el límite de tiempo del bench se fija midiendo en el equipo de 4 GB.

## Alternativas consideradas

- **Tabla por especificaciones:** prohibida por el estándar.
- **Bench largo:** más preciso, pero castiga el primer arranque en el equipo base.
