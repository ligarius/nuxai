# Plan de pruebas

Cómo se prueba Nuxai, quién es responsable de cada tipo de prueba y qué herramientas se usan. Las reglas generales están en [CLAUDE.md](../CLAUDE.md) (pruebas primero, no decir que algo funciona sin ejecutarlo) y en [docs/development/codigo-generado-por-ia.md](../docs/development/codigo-generado-por-ia.md).

## Principios

1. **Pruebas primero**: la prueba que falla se escribe antes del código que la hace pasar.
2. **Cada criterio de aceptación tiene al menos una prueba** automatizada, o una manual documentada si no se puede automatizar.
3. **El CI es el juez**: un PR no se fusiona con pruebas en rojo, y ninguna prueba se desactiva para que pase.
4. **Lo que no se probó se dice** en el PR.
5. **Un error que llega a `main` deja una prueba** que lo reproduce.

## Tipos de prueba

| Tipo | Carpeta | Qué cubre | Herramientas | Cuándo corre | Responsable |
|---|---|---|---|---|---|
| Unitarias | Junto al código (`#[cfg(test)]`) y [`unit/`](unit/) | Funciones y módulos aislados | `cargo test`, `pytest`; TypeScript se decide en el Sprint 8 | Cada PR | Autor del cambio |
| Integración | [`integration/`](integration/) | Servicios hablando entre sí por sus contratos (gateway, router, runtimes, agentd, indexer) | Servicios reales en contenedor o VM; proveedor cloud simulado | Cada PR que toque servicios | Autor del cambio; revisor confirma |
| Seguridad | [`security/`](security/) | Secretos, análisis estático, dependencias, prompt injection, permisos de agentes, fuzzing de parsers y de la API | gitleaks, CodeQL, shellcheck, `cargo audit`, `pip-audit`, `npm audit`, `cargo-fuzz`, casos de inyección propios | Cada PR y semanal | Mantenedor de seguridad (hoy Liga) |
| Instalación | [`installation/`](installation/) | Entorno de desarrollo, arranque de la ISO, instalación desatendida, actualización y rollback | QEMU/KVM, OVMF, swtpm, contenedores `ubuntu:24.04`/`26.04`, `scripts/build/test-iso-qemu.sh` | Cada PR que toque `scripts/` o `distro/`; nightly cuando exista la ISO | Autor del cambio |
| Hardware | [`hardware/`](hardware/) | Detección de CPU/GPU/RAM, perfiles AI Basic/Pro/Workstation, rendimiento de modelos, sesión prolongada | Equipos reales de la comunidad con un guion manual; matriz de hardware | Antes de cada hito y de la beta | Liga y comunidad |
| Interfaz | Junto a la app | Flujos de AI Desktop | Playwright (especificación, sección 17) | Cada PR de la interfaz, desde el Sprint 8 | Autor del cambio |

Quién revisa: el autor de un cambio no lo aprueba. Un cambio que toca seguridad se revisa además con la skill `revision-seguridad` desde una sesión distinta.

## Pruebas por fase

| Fase (sprints) | Qué se prueba antes de cerrarla | Tipo principal |
|---|---|---|
| 0. Plataforma Linux (S0–S3) | Entorno reproducible en host limpio; paquetes de Ubuntu 26.04 disponibles; sesión Wayland estable en VM; la ISO arranca e instala sin intervención en QEMU con BIOS y UEFI + Secure Boot + TPM; cifrado LUKS2; CI de seguridad activo | Instalación, seguridad |
| 1. AI Core (S4–S7) | Contrato de la API del gateway; streaming; conversación con modelo local sin Internet y sin GPU; cambio local/cloud sin tocar el cliente; el router no envía datos privados a la nube sin permiso; detección de hardware; fuzzing de la API | Unitarias, integración, seguridad |
| 2. AI Desktop (S8–S11) | Flujos de la interfaz; política de contenido estricta de Tauri; presupuesto de RAM; arranque del shell en LXQt | Interfaz, integración |
| 3. Agentes (S14–S16) | Solo herramientas de lectura en la beta (ADR 0016); el agente no sale de sus permisos; todo queda en el Audit Log; casos de prompt injection en el CI; sandbox | Seguridad, integración |
| 4. Memoria (S12–S13) | Consultar, modificar y borrar la memoria; respuestas con referencias verificables; fuzzing de parsers de documentos; nada se indexa sin permiso | Integración, seguridad |
| 5. Lanzamiento (S18–S19) | Todo P0 junto en instalación limpia; actualización y rollback; AppArmor en todos los servicios; pruebas en hardware real; auditoría externa | Instalación, hardware, seguridad |

## Pruebas disponibles hoy

| Prueba | Comando | Requisitos |
|---|---|---|
| Entorno de desarrollo en hosts limpios | `tests/installation/dev-env-contenedor.sh` | podman o docker |
| VM vacía con UEFI y TPM | `scripts/setup/vm-vacia.sh` | `scripts/setup/dev-env.sh` |
| Paquetes de Ubuntu 26.04 | `scripts/setup/verificar-paquetes-ubuntu.sh` | podman o docker |
| Arranque de la ISO (BIOS; UEFI con `NUXAI_UEFI=1`; Secure Boot con `NUXAI_SB=1`) | `scripts/build/test-iso-qemu.sh` | ISO de `scripts/build/build-iso.sh`, QEMU y OVMF |
| Instalación desatendida con LUKS2 y btrfs, y arranque del disco instalado | `tests/installation/instalar-iso-qemu.sh bios` y `... sb` (UEFI + Secure Boot + TPM) | ISO, QEMU, OVMF y swtpm |
| Lint, secretos y CodeQL | Automático en cada PR (`.github/workflows/`) | — |

Algunas de estas pruebas llegan en PR del Sprint 0 que aún no están fusionados.

## Cómo añadir pruebas

- Cada carpeta de `tests/` tendrá su propio README cuando tenga la primera prueba.
- Los scripts de prueba siguen [docs/development/standards.md](../docs/development/standards.md): `set -euo pipefail`, salida 0 si pasa y distinta de 0 si falla, y un mensaje claro de qué falló.
- Ninguna prueba usa secretos reales ni datos personales.
