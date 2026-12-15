# Código generado por IA: cómo evitamos alucinaciones

En Nuxai gran parte del código lo escribe Claude Code. Un agente puede inventar una función, una librería, una opción de un comando o un resultado de prueba. Por eso ningún cambio se acepta porque "parece correcto": se acepta porque pasó por estas capas, y cada una atrapa lo que la anterior dejó pasar.

## Capa 1. Tarea bien definida antes de escribir código

Cada tarea usa la plantilla [Tarea](../../.github/ISSUE_TEMPLATE/tarea.md) e indica objetivo, alcance, archivos afectados, criterios de aceptación y pruebas esperadas. Si la tarea no dice algo, el agente pregunta en vez de suponer.

## Capa 2. Reglas para el agente

Las reglas viven en [CLAUDE.md](../../CLAUDE.md). Las más importantes contra alucinaciones:

- Antes de usar una API, librería o comando, comprobar que existe leyendo el código del repo o la documentación oficial de la versión que usamos.
- No inventar resultados: solo se escribe "las pruebas pasan" si se ejecutaron, y se pega la salida.
- Si algo no se pudo verificar, decirlo en el PR.

## Capa 3. Pruebas primero

- Primero se escribe una prueba que falla y muestra el problema o el comportamiento pedido; después el código que la hace pasar.
- Cada criterio de aceptación de la tarea tiene al menos una prueba.
- Las pruebas van en `tests/` o junto al código (`#[cfg(test)]` en Rust).

## Capa 4. CI estricto (se configura en la tarea S0-06)

El CI es el juez, no el agente. En cada PR:

| Control | Qué atrapa |
|---|---|
| Compilar sin avisos (`cargo build`, `tsc --noEmit`, `mypy --strict`) | Funciones o tipos que no existen |
| Lint (`cargo clippy -D warnings`, `ruff`, `eslint`) | Código dudoso o sin usar |
| Formato (`cargo fmt --check`, `ruff format --check`, `prettier --check`) | Cambios desordenados |
| Pruebas unitarias e integración, con cobertura mínima en código nuevo | Lógica incorrecta |
| Verificación de dependencias | Paquetes inventados o con nombre parecido a uno real (*slopsquatting*) |
| Escaneo de seguridad (CodeQL, gitleaks, `cargo audit`, `pip-audit`, `npm audit`) | Vulnerabilidades y secretos |

Estado del CI (2026-12-15): CodeQL, gitleaks y `cargo audit` (workflow `Auditoría de dependencias`, también semanal) corren hoy. `pip-audit` y `npm audit` se añaden en la tarea que cree el primer `uv.lock` o `package-lock.json`. La cobertura mínima todavía no se mide: #141.
| Archivos de bloqueo obligatorios (`Cargo.lock`, `uv.lock`, `package-lock.json`) | Versiones que cambian solas |

### Dependencias nuevas

Las alucinaciones de paquetes son un riesgo de seguridad: alguien puede registrar el nombre inventado con código malicioso. Por eso:

- Toda dependencia nueva se declara en el PR, con enlace a su repositorio oficial.
- El CI rechaza dependencias que no estén en la [lista aprobada](dependencias-aprobadas.md) hasta que una persona las revise (job `Dependencias aprobadas`; hoy cubre el `Cargo.lock`).
- Se prefieren paquetes de Ubuntu o crates/paquetes con mantenimiento activo y muchos usuarios.

## Capa 5. Revisión independiente

- El agente que escribió el código no lo aprueba. Lo revisa una sesión distinta de Claude Code con la skill `revision-seguridad` y, antes de fusionar, una persona.
- La rama `main` está protegida: requiere CI en verde y una aprobación humana.
- Los cambios en seguridad, permisos, agentes o arranque del sistema requieren revisión de un mantenedor con conocimiento de seguridad.

## Capa 6. Pruebas en el sistema real

Desde el Sprint 3, cada ISO se arranca e instala en QEMU de forma automática. Un cambio que compila pero rompe el sistema se detecta ahí, antes de llegar a usuarios.

## Capa 7. Aprender de los errores

Cuando un error llega a `main`, se agrega una prueba que lo reproduce y, si fue un patrón de alucinación, una regla nueva en `CLAUDE.md`.
