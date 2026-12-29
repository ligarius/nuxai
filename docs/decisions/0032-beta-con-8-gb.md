# ADR 0032: La beta pide 8 GB de RAM como mínimo; la edición lite de 4 GB va después

- Estado: aceptado (2026-12-16, Liga)
- Fecha: 2026-12-16
- Issue: #194
- Ajusta: [ADR 0018](0018-presupuestos-de-recursos-y-oom.md) (VM de referencia), [ADR 0019](0019-ciclo-de-vida-del-motor.md) (qué se cuenta como "un motor"), [ADR 0020](0020-recomendacion-por-medicion.md) (equipo de referencia de los niveles), [ADR 0024](0024-pipeline-de-voz.md) (alternancia)

## Contexto

El [ADR 0015](0015-caso-base-4-gb-sin-gpu.md) propuso bajar el caso base de la especificación (AI Basic "desde 8 GB") a 4 GB sin GPU. Nunca se aceptó, pero el estándar de [`CLAUDE.md`](../../CLAUDE.md), los presupuestos del [ADR 0018](0018-presupuestos-de-recursos-y-oom.md), la alternancia del [ADR 0024](0024-pipeline-de-voz.md) y el CI se escribieron con 4 GB como referencia.

Lo medido hasta hoy en la VM de 4 GB y en el CI:

- Escritorio en reposo: 495 MiB usados (mediana de 5 arranques, `tests/performance/presupuestos.env`).
- Motor con Qwen3.5 2B Q4_K_M: PSS 1396 MiB; con el motor cargado quedan 3222–3230 MiB disponibles; primer token en 2,5–2,8 s (PR #128, #133, #186).
- Qwen3.5 4B Q4_K_M (2614 MiB en disco): 7,4 tokens/s de generación con 2 CPU frente a 16,3 del 2B, y 450 MiB de memoria anónima con `--no-repack` (contenedor limitado, PR #116). No se ha medido dentro de Nuxai instalado.
- La comparación de OOM en 4 GB (PR #186): con el OOM del núcleo la VM se atasca más de 25 minutos; solo `systemd-oomd` la recupera.
- Gate de escritorio (PR #188, contenedor): Tauri pesa unos 160–200 MiB de PSS más que QML.

Con 4 GB, cada función nueva compite con el modelo por la misma memoria: la voz tiene que turnarse con el chat, el modelo útil más grande es el 2B y la interfaz se elige en parte por 200 MiB. Liga decidió el 2026-12-16 centrar la beta en 8 GB y dejar una edición lite para 4 GB más adelante, con la VM de 4 GB del CI como prueba informativa para ver qué se rompe sin frenar el avance.

## Decisión

1. **Mínimo de la beta:** x86-64 con 8 GB de RAM y sin GPU. Es el caso base de la beta, no un modo degradado. El perfil AI Basic de la especificación queda como estaba: "solo CPU, desde 8 GB".
2. **Edición lite de 4 GB después de la beta.** No se diseña ni se promete en M1–M4. Para que no se pierda de vista, el CI sigue instalando y conversando en una VM de 4 GB, sin bloquear: sus cifras se publican junto a las de 8 GB. Cuando la lite entre en el roadmap tendrá su propio ADR (modelo, escritorio y voz).
3. **[ADR 0018](0018-presupuestos-de-recursos-y-oom.md):** el método de medición no cambia; la VM de referencia pasa a ser la de 8 GB. Los presupuestos de `tests/performance/presupuestos.env` se miden y se hacen cumplir en 8 GB. Los límites del slice de IA (`MemoryHigh=`, `MemoryMax=`) y la protección de la sesión se fijan con las cifras de 8 GB.
4. **[ADR 0019](0019-ciclo-de-vida-del-motor.md):** se mantienen la carga bajo demanda, la descarga por inactividad y **un solo modelo de chat cargado**. "Un solo motor" se lee como un solo motor por capacidad: un modelo de STT puede convivir con el de chat si la suma medida cabe en el presupuesto de 8 GB.
5. **[ADR 0020](0020-recomendacion-por-medicion.md):** los umbrales de **fluido**, **usable** y **no recomendado** se fijan con la medición en el equipo de 8 GB sin GPU. En un equipo con menos de 8 GB el instalador avisa de que no es un equipo soportado por la beta y deja seguir; el bench sigue decidiendo qué modelo recomienda.
6. **[ADR 0024](0024-pipeline-de-voz.md):** en 8 GB, dictado y chat conviven si la suma medida de sus PSS cabe; la alternancia (descargar el LLM para dictar) queda solo para la lite o para cuando la medición diga que no caben. Los presupuestos y latencias de voz se miden en la VM de 8 GB.
7. **Modelo por defecto:** el candidato es Qwen3.5 4B Q4_K_M (`unsloth/Qwen3.5-4B-GGUF@e87f176479d0855a907a41277aca2f8ee7a09523`, sha256 `00fe7986ff5f6b463e62455821146049db6f9313603938a70800d1fb69ef11a4`, Apache 2.0). Sustituye al 2B solo si, en Nuxai instalado en la VM de 8 GB sin red, el escritorio sigue vivo y el primer token y los tokens/s medidos son aceptables para Liga. El 2B sigue disponible para equipos más lentos y para la lite. **Resultado (2026-12-16, Liga, con la medición de #196):** se mantiene Qwen3.5 2B. En la VM de 8 GB con 2 CPU, el 4B dio el primer token en 18,9 s frente a 3,2 s del 2B (PSS 1770 y 1396 MiB, escritorio vivo en los dos); el 4B queda como opción a instalar.
8. **Gate de escritorio (#138):** la diferencia de RAM entre Tauri y QML pesa menos en 8 GB; la elección se vuelve a evaluar con la VM de 8 GB como base, junto al tiempo hasta el primer render y lo que cada opción cuesta de mantener.
9. **Estándar de ingeniería:** "el equipo sin GPU es el caso base" se mantiene; "toda función nueva dice qué hace en 4 y 8 GB" pasa a "dice qué hace en 8 GB, y si se sabe, en 4 GB (lite)".
10. **[ADR 0015](0015-caso-base-4-gb-sin-gpu.md):** queda rechazado; su objetivo de servir hardware modesto pasa a la edición lite.

## Consecuencias

- Buenas: cabe un modelo de chat mejor junto al escritorio; voz y chat pueden convivir sin recargar el modelo; la elección de interfaz deja de depender de 200 MiB; el CI deja de fallar por un margen de 4 GB que la beta ya no promete.
- Malas: la beta deja fuera los equipos de 4 GB, que eran parte del público del proyecto; el riesgo es que la lite no llegue nunca porque todo se construya asumiendo 8 GB. Lo compensa la VM informativa de 4 GB del punto 2, cuyas cifras se publican.
- RAM: el presupuesto total sube de 4 a 8 GB; cada cifra sigue saliendo de una medición en la VM de referencia. Seguridad: sin cambios.

## Alternativas consideradas

- **Mantener 4 GB como caso base (ADR 0015):** sirve a más equipos, pero obliga a turnar voz y chat, limita el modelo al 2B y condiciona la interfaz.
- **8 GB sin VM de 4 GB en el CI:** más simple, pero nadie vería qué se rompe en 4 GB hasta que la lite empiece.
- **Dos ediciones desde la beta:** duplica pruebas y decisiones antes de tener la primera demo, contra el [ADR 0029](0029-ruta-demo-y-alcance.md).
