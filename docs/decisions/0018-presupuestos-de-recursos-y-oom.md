# ADR 0018: Presupuestos de RAM, límites por unidad y escritorio protegido del OOM

- Estado: aceptado (2026-12-11, Liga)
- Fecha: 2026-12-10
- Issue: #64
- Ajustado por: [ADR 0032](0032-beta-con-8-gb.md) (propuesto): la VM de referencia de los presupuestos pasa a 8 GB; la de 4 GB queda como prueba informativa

## Contexto

En 4 GB (ADR 0015) un modelo cargado puede agotar la memoria. Sin límites, el núcleo puede matar el compositor o la sesión del usuario. El repo no tiene hoy cifras de RAM medidas ni límites por unidad.

Comprobado en `ubuntu:26.04`: systemd 259.9, `systemd-oomd` 259.9 (paquete aparte), `systemd-zram-generator` 1.2.1 y `smem` 1.5.

## Decisión

1. **Método de medición único:** PSS por proceso (`/proc/<pid>/smaps_rollup`) y `memory.current` por cgroup, tras un tiempo de reposo fijo, mediana de 5 corridas, en la VM de 4 GB y en el contenedor del CI. Se implementa en #61.
2. **Presupuestos versionados:** cada servicio y el shell tienen una cifra en `tests/performance/presupuestos.env`; el CI falla si se supera.
3. **Límites por unidad:** los servicios de IA van en un slice propio con `MemoryHigh=` y `MemoryMax=`; el motor tiene el mayor margen y es el primero en morir.
4. **El escritorio no es la víctima:** `ManagedOOMMemoryPressure=kill` en el slice de IA y protección de la sesión de usuario (`MemoryLow=` o equivalente). Las directivas exactas se comprueban en `systemd.resource-control(5)` y `oomd.conf(5)` de systemd 259 antes de implementarlas.
5. **zram:** se evalúa con medición en 4 GB; no se activa por defecto sin datos.

## Consecuencias

- Un servicio nuevo sin presupuesto ni límite no pasa el CI.
- El motor puede morir bajo presión; el gateway lo informa y vuelve a cargar a pedido (ADR 0019).

## Alternativas consideradas

- **Confiar en el OOM killer del núcleo:** elige por tamaño y puede matar el compositor.
- **earlyoom:** otro demonio; `systemd-oomd` ya está en el archivo y usa cgroups.
