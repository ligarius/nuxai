# Estándares de código, ramas y revisión

Estas reglas valen igual para personas y para Claude Code. Las reglas específicas del agente están en [CLAUDE.md](../../CLAUDE.md) y las capas contra alucinaciones en [codigo-generado-por-ia.md](codigo-generado-por-ia.md).

## Reglas comunes

- Codificación UTF-8, fin de línea LF, salto de línea al final del archivo, sin espacios al final de línea. Lo fija [`.editorconfig`](../../.editorconfig).
- Código, identificadores y mensajes de registro en inglés; documentación, comentarios para personas y textos de la interfaz en español (se traducirán más adelante).
- Ningún secreto, clave ni dato personal en el repositorio, ni siquiera en pruebas. Usa valores claramente falsos.
- Toda herramienta de la tabla siguiente corre en el CI. Si el lenguaje aún no existe en el repo, su control se añade al CI en el mismo PR que trae el primer archivo de ese lenguaje.

## Convenciones por lenguaje

| Lenguaje | Uso en Nuxai | Formato | Lint y tipos | Pruebas | Bloqueo de versiones |
|---|---|---|---|---|---|
| Rust | Servicios de sistema | `cargo fmt --check` (rustfmt) | `cargo clippy --all-targets -- -D warnings` | `cargo test` | `Cargo.lock` en el repo |
| Python | Integración de IA | `ruff format --check` | `ruff check` y `mypy --strict` | `pytest` | Se decide con el primer código Python |
| TypeScript | Interfaz (React + Tauri) | `prettier --check` | `eslint` y `tsc --noEmit` | Se decide en el Sprint 8 | `package-lock.json` |
| C++ | Anfitrión del asistente (Qt 6/QML, [ADR 0033](../decisions/0033-asistente-en-qml.md)) | `clang-format --dry-run --Werror` ([config](../../applications/ai-desktop/.clang-format)) | `-Wall -Wextra -Wpedantic -Werror` (g++ de Ubuntu 26.04) | QTest con `ctest` (`tests/unit/asistente-nucleo.sh`) | Qt 6.10.2 de Ubuntu 26.04 |
| Shell | Scripts de build y setup | 2 espacios | `shellcheck --severity=style` | Script de prueba en `tests/` | — |
| Markdown | Documentación | — | `markdownlint-cli2` ([config](../../.markdownlint-cli2.jsonc)) | — | — |

Detalles:

- **Rust**: edición 2021 o posterior; cada bloque `unsafe` lleva un comentario `// SAFETY:` que explica por qué es correcto. Errores con `Result`, sin `unwrap()` fuera de pruebas.
- **Python**: la versión de Ubuntu 26.04, hoy 3.14 (paquete `python3` 3.14.3-0ubuntu2, ver [ADR 0006](../decisions/0006-version-ubuntu.md)); anotaciones de tipo en todo el código; prohibidos `eval`, `pickle` con datos externos y `subprocess(..., shell=True)`.
- **TypeScript**: `strict: true` en `tsconfig.json`; sin `any` salvo justificado en un comentario.
- **C++**: C++17 y solo Qt de Ubuntu, sin otras bibliotecas. Acotado al anfitrión del asistente: la lógica de modelos y red está en el gateway (Rust). Todo lo que llega del gateway tiene límite de tamaño y se prueba con respuestas cortadas y mal formadas; el texto del modelo nunca se muestra como HTML.
- **Shell**: `#!/usr/bin/env bash` y `set -euo pipefail`; variables entre comillas; nada de `curl | sh`; las descargas se verifican por suma o firma.

Las versiones exactas de cada herramienta se fijan cuando entra el primer código de ese lenguaje, en el mismo PR, y se declaran como dependencias.

## Ramas

- `main` está protegida: solo se cambia por pull request con el CI en verde y la aprobación de una persona mantenedora. Sin push directo ni force push (puerta de seguridad de la fase 0, issue #8).
- Ramas de trabajo, cortas y con un solo propósito:

| Prefijo | Para |
|---|---|
| `feat/` | Funcionalidad nueva |
| `fix/` | Corrección de un error |
| `docs/` | Solo documentación o ADR |
| `ci/` | Workflows, build y herramientas |
| `chore/` | Mantenimiento sin cambio de comportamiento |
| `claude/` | Ramas que crea una sesión de Claude Code; siguen las mismas reglas |

Ejemplo: `feat/s4-02-gateway-streaming`. Se borra la rama al fusionar.

## Commits

- Formato [Conventional Commits](https://www.conventionalcommits.org/es/v1.0.0/): `tipo(ámbito opcional): resumen en minúsculas`. Tipos: `feat`, `fix`, `docs`, `ci`, `test`, `refactor`, `chore`.
- El cuerpo explica el porqué y referencia la tarea: `Refs #12` o `Closes #12`.
- Todos los commits llevan la línea `Signed-off-by` del [Developer Certificate of Origin](https://developercertificate.org/): `git commit -s`. Con ella el autor certifica que tiene derecho a aportar ese código bajo la licencia del proyecto, GPL-3.0 ([ADR 0008](../decisions/0008-licencia.md)).
- Si una IA ayudó a escribir el commit, se indica con `Co-Authored-By:`.

## Pull requests

1. Un PR por tarea, pequeño (idealmente menos de 400 líneas cambiadas, sin contar archivos generados).
2. Se abre como borrador mientras se trabaja y se marca listo cuando el CI está en verde.
3. Usa la [plantilla de PR](../../.github/pull_request_template.md) y marca solo lo que se verificó de verdad, con los comandos y su salida.
4. Revisión: al menos una persona mantenedora que no sea el autor. Si toca servicios, agentes, permisos, red, paquetes, arranque o dependencias, se revisa además con la skill [`revision-seguridad`](../../.claude/skills/revision-seguridad/SKILL.md) desde una sesión distinta a la que escribió el código.
5. Se fusiona con *squash*; el título del PR sigue el formato de commits.

## Tareas

Cada tarea, la haga una persona o Claude Code, se escribe con la plantilla [Tarea](../../.github/ISSUE_TEMPLATE/tarea.md) y tiene los 7 campos de la especificación:

1. **Objetivo**: qué se quiere lograr.
2. **Alcance**: qué entra y qué no.
3. **Archivos o módulos afectados**.
4. **Requisitos técnicos**: versiones, APIs y documentación oficial, con enlaces.
5. **Criterios de aceptación**: verificables, en forma de lista.
6. **Pruebas**: qué prueba demuestra cada criterio.
7. **Resultado esperado**.

Título: `S<sprint>-<nn> · <verbo> <qué>`, en el hito del sprint (Sprint N = hito N+1). La skill [`nueva-tarea-adr`](../../.claude/skills/nueva-tarea-adr/SKILL.md) crea tareas y ADR con este formato.
