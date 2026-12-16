# ADR 0015: El equipo de 4 GB sin GPU es el caso base

- Estado: propuesto
- Fecha: 2026-12-10
- Issue: #60
- Ajustado por: [ADR 0032](0032-beta-con-8-gb.md) (propuesto): la beta pide 8 GB como mínimo; los 4 GB pasan a una edición lite posterior y, si se acepta, este ADR se marca rechazado

## Contexto

La especificación define AI Basic como "solo CPU, desde 8 GB de RAM" ([especificación maestra 1.0](../product/especificacion-maestra.md)). El estándar de ingeniería del proyecto ([CLAUDE.md](../../CLAUDE.md)) pide que el equipo sin GPU sea el caso base y que cada función diga qué hace en 4 y 8 GB. Hoy no hay ninguna cifra de RAM medida en el repo (auditoría, [auditoria-estandar.md](../development/auditoria-estandar.md)).

## Decisión

1. El hardware mínimo soportado es x86-64 con 4 GB de RAM y sin GPU. Es el caso base, no un modo degradado.
2. Toda tarea nueva que añada un servicio o una función de IA declara su comportamiento en 4 GB y en 8 GB (funciona, funciona con límites, o no se ofrece y por qué), con la cifra medida.
3. El perfil AI Basic pasa a "solo CPU, desde 4 GB de RAM". Qué modelos se recomiendan en cada equipo lo decide la medición del ADR 0020, no la cantidad de RAM.
4. La VM de desarrollo de 4 GB (`create-dev-vm.sh`) es el entorno de referencia para los presupuestos del ADR 0018.

## Consecuencias

- El escritorio, el gateway, el motor y la interfaz tienen que caber juntos en 4 GB: esto condiciona la elección de la interfaz (Tauri/WebKitGTK, S8) y el tamaño de los modelos por defecto.
- Algunas funciones (modelos de chat grandes, varios modelos a la vez) no se ofrecen en 4 GB; la interfaz lo dice en lugar de fallar.

## Alternativas consideradas

- **Mantener 8 GB como mínimo:** deja fuera el hardware modesto que el proyecto quiere servir.
- **2 GB:** no deja margen para un modelo útil junto al escritorio; sin evidencia de que sea viable.
