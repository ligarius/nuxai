# Cómo contribuir

¡Gracias por tu interés! Puedes aportar código, documentación, traducciones o pruebas en tu hardware.

## Cambios grandes: ADR

Las decisiones de arquitectura se registran como ADR en `docs/decisions/`:

1. Copia `docs/decisions/0000-plantilla.md` a `docs/decisions/NNNN-titulo.md`.
2. Abre un pull request con el ADR.
3. Se discute y, si se aprueba, se implementa.

## Pull requests

- Un cambio por pull request, con descripción clara y pruebas. Usa la plantilla de PR.
- Estándares de código, ramas y commits: [docs/development/standards.md](docs/development/standards.md).
- Si usas IA para escribir código, sigue [docs/development/codigo-generado-por-ia.md](docs/development/codigo-generado-por-ia.md).
- Rust: `cargo fmt` y `cargo clippy` sin avisos. TypeScript: lint y pruebas.
- Commits firmados con `git commit -s` (Developer Certificate of Origin).

## Seguridad

No reportes vulnerabilidades en issues públicos. Lee [SECURITY.md](SECURITY.md).

## Conducta

Este proyecto sigue el [Contributor Covenant 2.1](https://www.contributor-covenant.org/es/version/2/1/code_of_conduct/).
