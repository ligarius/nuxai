![Logo de Nuxai: una onda de puntos turquesa y violeta](distro/branding/usr/share/nuxai/logo.png)

# Nuxai

**Un Linux donde la IA es parte del sistema, no una app más.** Local primero, sin telemetría, pensado para el equipo que ya tienes.

El corazón de Nuxai es el **AI Core**: un servicio de IA local (gateway, motor bajo demanda y modelos verificados) que cualquier aplicación usa por una API local. La distro Nuxai es la forma completa y de referencia de usarlo; después de la primera release, el AI Core también se podrá instalar en un Ubuntu 26.04 sin reinstalar el sistema ([ADR 0031](docs/decisions/0031-plataforma-primero.md), [#190](https://github.com/ligarius/nuxai/issues/190)).

[![Licencia GPL-3.0-only](https://img.shields.io/badge/licencia-GPL--3.0--only-2DD4BF)](LICENSE)
![Estado: pre-alfa](https://img.shields.io/badge/estado-pre--alfa-orange)
![Base: Ubuntu 26.04 LTS](https://img.shields.io/badge/base-Ubuntu%2026.04%20LTS-E95420)
[![CI](https://github.com/ligarius/nuxai/actions/workflows/ci.yml/badge.svg)](https://github.com/ligarius/nuxai/actions/workflows/ci.yml)

> [!IMPORTANT]
> **Nuxai está en pre-alfa.** Hoy existen el escritorio base (Ubuntu 26.04 + LXQt + labwc + Wayland), una ISO instalable que el CI construye y prueba en QEMU, publicada y firmada como [v0.1.0-m1](https://github.com/ligarius/nuxai/releases/tag/v0.1.0-m1), y el núcleo de la IA local: el AI Gateway y el motor llama.cpp bajo demanda dentro de la ISO, con los que se conversa sin red en VMs de 4 y 8 GB. **Todavía no hay interfaz de IA**: el asistente gráfico llega en el Sprint 9 y la beta pública está planificada para el Sprint 19. Este README describe hacia dónde vamos y marca con claridad qué existe y qué no.

![Escritorio Noche de Nuxai con el gestor de archivos y una terminal abiertos](docs/img/escritorio-noche.png)

*El escritorio Noche en la VM de desarrollo (Sprint 2). Captura real, sin retoques.*

## La idea

Hoy, usar IA en el computador casi siempre significa abrir una pestaña del navegador, pegar texto en un servicio ajeno y esperar que nadie guarde lo que mandaste. La IA vive *fuera* del sistema: no ve tus archivos salvo que se los subas, no funciona sin Internet y no sabes bien a dónde van tus datos.

Nuxai le da la vuelta. La IA se convierte en un **servicio del sistema operativo**, como la red o el sonido:

- **Un solo motor y una sola caché de modelos para todo el equipo.** Un modelo se descarga una vez, se verifica por suma SHA-256 y lo comparten todas las aplicaciones a través de una API local compatible con OpenAI ([ADR 0013](docs/decisions/0013-cache-unica-de-modelos.md)).
- **Funciona sin Internet por defecto.** Los modelos corren en tu equipo con llama.cpp. La nube es opcional, con tu propia clave (BYOK) y con un aviso visible cada vez que algo sale de tu equipo.
- **Funciona sin GPU.** Un equipo de 8 GB de RAM sin tarjeta gráfica es el mínimo de la beta y su caso base, no un modo degradado; una edición lite para 4 GB llegará después de la beta ([ADR 0032](docs/decisions/0032-beta-con-8-gb.md), aceptado). Si tienes GPU, se acelera con Vulkan ([ADR 0011](docs/decisions/0011-capa-de-computo-y-drivers.md)).
- **Primero la IA que ayuda sin pedir permiso para actuar.** Dictado, lectura en voz alta, OCR y búsqueda en tus documentos llegan antes que los agentes, y los agentes de la beta solo leen ([ADR 0016](docs/decisions/0016-ia-implicita-antes-que-agentes.md)).

## Qué podrás hacer

Este es el alcance de la beta ([especificación maestra](docs/product/especificacion-maestra.md), [ADR 0012](docs/decisions/0012-alcance-de-la-beta.md)). **Ninguna de estas funciones existe todavía para el usuario**; el sprint indica cuándo está planificada. Lo que ya hay por debajo está en [Dónde estamos](#dónde-estamos).

| Función | Qué hace | Sprint |
| --- | --- | --- |
| Asistente | Conversar con un modelo local o con un proveedor cloud desde el escritorio, con un atajo de teclado | S9 |
| Dictado, lectura y OCR | Hablarle al equipo, que te lea un texto o extraer el texto de una imagen o un PDF escaneado, sin red | S10 |
| Modo offline estricto | Un interruptor que corta todo egreso de los servicios de IA, comprobado por una prueba en el CI | S11 |
| Tus documentos | Elegir carpetas, preguntar sobre ellas y recibir respuestas con referencias a la fuente | S12 |
| Memoria | Ver, corregir y borrar lo que el sistema recuerda; cifrada | S13 |
| Agente de consulta | Preguntar por el hardware, los procesos o un problema del equipo; solo lee, pide permiso y deja registro | S14–S16 |
| `nuxai update` | Actualizar sistema, motor y modelos, y volver atrás si algo sale mal | S19 |

Después de la beta (fase 6) llegan otros motores (Ollama, vLLM, LocalAI), el Hub de herramientas, HIP/ROCm y el driver NVIDIA propietario, y agentes que también pueden escribir y ejecutar, siempre con permisos por herramienta y confirmación.

Primero viene una **ruta demo** en cuatro hitos que se pueden comprobar: M1 instalar y conversar sin red, M2 dictado y lectura, M3 documentos con referencias y M4 actualización, recuperación y nube opcional ([roadmap](docs/roadmap/README.md), [ADR 0029](docs/decisions/0029-ruta-demo-y-alcance.md), aceptado). La beta queda así de explícita:

- **Una sola persona por equipo.** Varias cuentas aisladas entre sí llegan después de la beta.
- **Tus documentos indexados y la memoria se protegen con el cifrado del disco (LUKS2)**, no con una segunda capa propia. El sistema te lo avisa la primera vez.
- **Cada servicio con red filtra por sí mismo a dónde se conecta**; un proxy único que lo supervise todo llega después de la beta. La prueba de egreso del CI comprueba que los servicios de IA no salen fuera de su lista.
- **Agentes, MCP, memoria, Hub y otros motores no están en los hitos M1–M4.**

## Cómo funciona

Nuxai se organiza en seis capas. Las aplicaciones nunca hablan directo con un modelo: pasan por el AI Gateway, que decide si la petición va al motor local o a la nube según tu política.

```mermaid
flowchart TB
  shell["AI Desktop Shell<br/>asistente, búsqueda, agentes, ajustes"]
  core["AI Core<br/>gateway local, router, políticas, hardware"]
  runtime["AI Runtime<br/>llama.cpp · proveedor cloud opcional · Model Manager"]
  agents["Agent Runtime<br/>herramientas, MCP, permisos, sandbox, registro"]
  data["Datos y memoria<br/>índice SQLite + FTS5, memoria cifrada"]
  os["Sistema operativo<br/>Ubuntu 26.04 LTS · LXQt · labwc · Wayland"]

  shell -- "socket Unix, sin puertos de red" --> core
  core --> runtime
  core --> agents
  agents --> data
  runtime --> os
  data --> os
```

| Capa | Piezas |
| --- | --- |
| 1. Sistema operativo | Ubuntu 26.04 LTS, systemd, APT firmado, AppArmor, Wayland, labwc, LXQt |
| 2. AI Desktop Shell | Asistente, búsqueda, centro de agentes, monitor y ajustes (Tauri + React; Qt 6/QML para piezas nativas) |
| 3. AI Core | AI Gateway con API compatible con OpenAI, AI Router, políticas y detección de hardware (Rust) |
| 4. AI Runtime | llama.cpp por defecto y único en la beta, un proveedor cloud con BYOK, Model Manager con caché única |
| 5. Agent Runtime | Registro de herramientas, MCP, permisos por herramienta, sandbox y auditoría |
| 6. Datos y memoria | AI Indexer (RAG) y AI Memory sobre SQLite + FTS5 y embeddings locales |

Más detalle en la [arquitectura](docs/architecture/overview.md).

### El motor, solo cuando hace falta

Un modelo residente le quita RAM al escritorio aunque nadie lo use. Por eso el modelo se carga con la primera petición, se descarga tras un rato sin uso y nunca hay más de uno cargado a la vez ([ADR 0019](docs/decisions/0019-ciclo-de-vida-del-motor.md)). Los servicios de IA viven en un grupo de memoria propio con límites, de modo que si la RAM se acaba muere el motor y no tu sesión ([ADR 0018](docs/decisions/0018-presupuestos-de-recursos-y-oom.md)).

### Recomendaciones medidas, no adivinadas

Dos equipos con la misma RAM rinden distinto. En el primer arranque, Nuxai medirá tu equipo con `llama-bench` y recomendará modelo, cuantización y backend con las cifras a la vista: fluido, usable o no recomendado ([ADR 0020](docs/decisions/0020-recomendacion-por-medicion.md)). Si no puede medir, lo dice.

## Seguridad y privacidad

La seguridad es la prioridad número uno del proyecto ([ADR 0005](docs/decisions/0005-seguridad-primero.md)), y cada fase del roadmap cierra con su propia puerta de seguridad. Estas son las reglas que cada servicio de IA debe cumplir para entrar; el gateway y el motor ya cumplen en lo que les toca las de usuario propio, sandbox de systemd y red, con pruebas en el CI. **Los perfiles AppArmor propios todavía no existen**: llegan antes de la beta.

- **Ningún componente de IA corre como root.** Cada servicio tiene usuario propio y sandbox de systemd, y en la beta tendrá además su perfil AppArmor.
- **Local-first verificable.** Los servicios arrancan con la red denegada; el gateway y el motor escuchan solo en sockets Unix; una prueba de egreso en el CI falla ante cualquier conexión no autorizada ([ADR 0014](docs/decisions/0014-politica-de-red-y-modo-offline.md)).
- **Sin telemetría.** Nada se envía sin que lo pidas. La nube solo se usa con permiso explícito y aviso.
- **El contenido externo es dato, nunca instrucción.** Un documento o una página web no puede darle órdenes a un agente; hay pruebas de *prompt injection* en el CI.
- **Los agentes piden permiso.** Permisos por herramienta, confirmación humana de acciones sensibles y registro de todo lo que hacen.
- **Cadena de suministro cuidada.** Dependencias fijadas, acciones de GitHub fijadas por SHA, builds reproducibles y releases firmadas.

Cómo se decide y qué pasa si falta la mantenedora: [GOVERNANCE.md](GOVERNANCE.md). Modelo de amenazas en [docs/security/threat-model.md](docs/security/threat-model.md). Para reportar una vulnerabilidad, lee [SECURITY.md](SECURITY.md).

## Dónde estamos

El orden de trabajo lo manda la **ruta demo** ([ADR 0029](docs/decisions/0029-ruta-demo-y-alcance.md)): cada hito es algo que una persona puede comprobar, y el siguiente no empieza hasta publicar el anterior.

| Hito | Qué se podrá hacer | Estado |
| --- | --- | --- |
| M1 | Instalar Nuxai desde una ISO firmada y conversar con el modelo local sin red, con un asistente mínimo | En curso: primera release firmada publicada ([v0.1.0-m1](https://github.com/ligarius/nuxai/releases/tag/v0.1.0-m1)); falta que otra persona la verifique, el asistente mínimo ([#182](https://github.com/ligarius/nuxai/issues/182)), el instalador gráfico ([#93](https://github.com/ligarius/nuxai/issues/93); hoy se instala por línea de órdenes con un archivo de configuración), decidir el manejo de la falta de memoria ([#137](https://github.com/ligarius/nuxai/issues/137)) y publicar los resultados ([#183](https://github.com/ligarius/nuxai/issues/183)). Admisión del gateway, gate de escritorio y arranque en frío en revisión. Todo lo medido hasta hoy es en VM, no en un equipo real |
| M2 | Dictar y escuchar respuestas en voz alta, todo local | Pendiente |
| M3 | Preguntar por tus documentos y recibir respuestas con referencias | Pendiente |
| M4 | Actualizar con vuelta atrás probada, nube opcional con tu clave y arranque dual | Pendiente |

La tabla de fases de abajo describe el contenido completo de la beta por sprints.

El plan son 20 sprints de dos semanas hasta la beta pública. Es una estimación, no una fecha comprometida. Detalle en el [roadmap](docs/roadmap/README.md) y en los [hitos](https://github.com/ligarius/nuxai/milestones).

| Fase | Sprints | Contenido | Estado |
| --- | --- | --- | --- |
| 0. Plataforma Linux | S0–S3 | Escritorio base, hardware y capa de cómputo, ISO instalable | En curso: quedan tareas abiertas de S2 y S3 (instalador gráfico, ISO idéntica entre máquinas, firma) |
| 1. AI Core | S4–S7 | Gateway, llama.cpp, proveedor cloud y router, Model Manager | En curso: S4 (gateway) cerrado; S5 (llama.cpp) cerrado salvo #137 (`systemd-oomd`) |
| 2. AI Desktop | S8–S11 | Interfaz, asistente, dictado, lectura y OCR, modo offline | Pendiente |
| 4. Memoria | S12–S13 | Índice, RAG, búsqueda y memoria | Pendiente |
| 3. Agentes | S14–S16 | Agentes de solo lectura, MCP, permisos y sandbox | Pendiente |
| 5. Lanzamiento | S17–S19 | Integración, endurecimiento, auditoría externa y beta | Pendiente |

La fase 4 va antes que la 3 a propósito: lo útil y de poco riesgo primero.

Lo que ya existe en `main`:

- Escritorio LXQt sobre labwc y Wayland, con el tema Noche, pantalla de inicio SDDM propia y bloqueo de pantalla.
- Una VM de desarrollo con UEFI, Secure Boot y TPM 2.0 que se crea con un comando.
- Una ISO instalable (arranque híbrido BIOS y UEFI con Secure Boot) con LUKS2 y btrfs con snapshots, que el CI construye, instala en QEMU y prueba con una vuelta atrás tras una actualización rota ([ADR 0007](docs/decisions/0007-construccion-iso.md)).
- El AI Gateway (`services/ai-core`, Rust): API compatible con OpenAI solo en un socket Unix con token local, streaming con SSE y filtros contra *prompt injection* ([ADR 0021](docs/decisions/0021-arquitectura-del-ai-gateway.md)).
- El motor llama.cpp detrás del gateway, cargado con la primera petición y descargado por inactividad ([ADR 0019](docs/decisions/0019-ciclo-de-vida-del-motor.md)), también en CPU sin AVX2.
- El modelo inicial (Qwen3.5 2B) se instala a pedido, verificado por SHA-256 ([ADR 0022](docs/decisions/0022-instalar-el-modelo-inicial.md)). La ISO no lo lleva dentro.
- Pruebas de egreso, de escucha y de *prompt injection* en el CI, y una prueba que conversa con el modelo en Nuxai instalado, sin red, en VMs de 4 y 8 GB ([PR #128](https://github.com/ligarius/nuxai/pull/128) y [PR #133](https://github.com/ligarius/nuxai/pull/133), con las cifras medidas).
- Controles en el CI: coherencia de los ADR (ningún documento cita uno reemplazado), `cargo audit`, lista de dependencias aprobadas del gateway y pruebas adversariales de sus filtros.
- La [especificación maestra](docs/product/especificacion-maestra.md) versionada en el repo.
- Las decisiones de arquitectura escritas como ADR, del 0001 al 0033. Los de la revisión externa (0023–0028: varias cuentas por equipo, voz y OCR por el gateway, admisión, cifrado en reposo, egreso supervisado y arranque medido) están aceptados y se implementan en sus sprints. El 0029 (ruta demo y alcance de la beta) y el 0031 (plataforma primero: el AI Core es el producto y la ISO su vehículo de referencia) están aceptados; el 0032 (beta con 8 GB como mínimo y edición lite de 4 GB después) también está aceptado, igual que el 0033 (el asistente en Qt 6/QML); el 0030 (llave de firma en software hasta tener un token) está propuesto.

Lo que todavía no hay: interfaz de IA, proveedor cloud y cifras medidas en hardware real. Ninguna cifra se publicará sin una medición reproducible.

## Probarlo hoy

### Descargar y verificar la primera release

La [v0.1.0-m1](https://github.com/ligarius/nuxai/releases/tag/v0.1.0-m1) trae la ISO, su lista de paquetes (`.manifest`), el SBOM (`.spdx.json`), `SHA256SUMS` y su firma `SHA256SUMS.gpg`, hecha con la llave de [`distro/keys/nuxai-release.asc`](distro/keys/nuxai-release.asc) (huella `41D3 9322 1D67 BFBE 2024  38B2 D261 D00C 0660 A4AE`). Es una ISO de la ruta demo, para probar en una VM o en un equipo de pruebas, no para el uso diario. Con los cinco archivos en una carpeta y un clon de este repositorio:

```sh
scripts/release/verificar.sh <carpeta> distro/keys/nuxai-release.asc
```

Tiene que decir `OK: firma válida y sumas correctas`. Está probado en Linux; en Git Bash para Windows, con la versión actual del script, solo con una simulación ([PR #198](https://github.com/ligarius/nuxai/pull/198)). El detalle está en [release.md](docs/development/release.md).

### Escritorio en una VM de desarrollo

Puedes levantar el escritorio en una máquina virtual. Hace falta un host Ubuntu 24.04 o 26.04 en x86-64; con KVM va mucho más rápido.

```sh
git clone https://github.com/ligarius/nuxai.git
cd nuxai
scripts/setup/dev-env.sh          # instala QEMU, OVMF y swtpm desde Ubuntu
scripts/setup/create-dev-vm.sh    # crea la VM y abre el escritorio
```

Guías completas: [preparar el entorno](docs/development/setup.md) y [VM de desarrollo](docs/development/dev-vm.md).

## Cómo se construye

Nuxai lo desarrolla una persona con [Claude Code](https://claude.com/claude-code), bajo reglas estrictas que también siguen quienes contribuyen ([CLAUDE.md](CLAUDE.md)):

- **Nada se inventa.** Cada paquete, opción o API se comprueba en el archivo de Ubuntu o en la documentación oficial antes de usarse; si no se puede comprobar, se dice.
- **Pruebas primero y el CI es el juez.** Ninguna prueba se desactiva para pasar.
- **Nada de "funciona" sin el comando y su salida** pegados en el pull request.
- **Toda decisión de arquitectura es un ADR** en [`docs/decisions/`](docs/decisions/).

## Contribuir

Las contribuciones son bienvenidas, en español o en inglés. Lee [CONTRIBUTING.md](CONTRIBUTING.md) y las [normas de desarrollo](docs/development/standards.md). Cada cambio va en un pull request pequeño, con Conventional Commits y DCO (`git commit -s`).

## Estructura del repositorio

| Carpeta | Contenido |
| --- | --- |
| `distro/` | Paquetes, configuración de LXQt, labwc, SDDM y portales, branding, instalador, ISO |
| `applications/ai-desktop/` | AI Desktop Shell (Tauri + React + TypeScript) |
| `services/` | ai-core, ai-router, ai-agentd, ai-memory, ai-indexer, ai-hardware, ai-policy |
| `runtimes/` | Adaptadores de motores y proveedores cloud |
| `security/` | Permisos, sandbox, políticas, secretos, auditoría |
| `integrations/` | MCP, D-Bus, systemd, portales, escritorio |
| `tests/` | Unitarias, integración, seguridad, hardware, instalación |
| `docs/` | Producto, arquitectura, decisiones (ADR), roadmap, seguridad, desarrollo |
| `scripts/` | Entorno de desarrollo, construcción y releases |

## Licencia

Nuxai es software libre bajo la [GNU General Public License v3.0](LICENSE) (`GPL-3.0-only`, [ADR 0008](docs/decisions/0008-licencia.md)). El núcleo es y será abierto. Más adelante habrá ediciones Pro y Enterprise; qué incluyen se decide en la fase 6.

---

**English.** Nuxai is a pre-alpha Linux distribution where AI is a system service, not an app: one local, OpenAI-compatible gateway and one shared model cache for every application, offline by default, no telemetry, and an 8 GB machine without a GPU as the beta's baseline (a 4 GB lite edition comes after the beta). It is built on Ubuntu 26.04 LTS with LXQt on labwc and Wayland. Today the desktop base, an installable ISO and the local AI core (gateway and on-demand llama.cpp engine, tested offline in a 4 GB VM) exist; there is no AI user interface yet, and the public beta is planned for Sprint 19. Contributions in English or Spanish are welcome.
