# Gobierno del proyecto Nuxai

Quién decide, cómo se acepta una decisión y qué pasa si la mantenedora no está. Issue #161.

## Roles

| Rol | Quién | Qué puede hacer |
| --- | --- | --- |
| Mantenedora | Liga (`@ligarius`) | Acepta o rechaza ADR, fusiona PR, publica y firma releases, administra el repositorio |
| Persona de custodia | Dos personas de confianza que designa la mantenedora (por designar) | Guardan una parte de la frase de la llave de firma, una copia cifrada de la llave y el certificado de revocación ([custodia-llave.md](docs/security/custodia-llave.md)). No deciden sobre el proyecto |
| Contribuidor | Cualquiera, también agentes de código como Claude Code | Abre issues y PR, propone ADR. No acepta ADR ni fusiona |

## Cómo se decide

- **Arquitectura:** cada decisión es un ADR propuesto en un PR ([CONTRIBUTING.md](CONTRIBUTING.md)). La especificación maestra y los ADR aceptados mandan ([CLAUDE.md](CLAUDE.md)). Un ADR pasa a aceptado solo cuando lo acepta la mantenedora.
- **Código:** un cambio pequeño por PR, con el CI en verde. Quien escribe un cambio no lo aprueba. Solo la mantenedora fusiona en `main` (rama protegida: PR obligatorio y cuatro chequeos requeridos).
- **Seguridad:** los reportes van por el canal privado de [SECURITY.md](SECURITY.md), nunca en issues públicos.

## Si la mantenedora no responde

1. **Aviso de seguridad sin respuesta en 14 días** (plazo propuesto; lo fija la mantenedora): las dos personas de custodia, juntas, pueden reconstruir la frase y firmar una corrección de seguridad o revocar la llave. Lo publican con un aviso de seguridad del repositorio que explica por qué actuaron.
2. **Sin respuesta en 90 días** (plazo propuesto): la cuenta de GitHub de la mantenedora tiene designada una persona sucesora ([continuidad de repositorios de una cuenta personal](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/repository-access-and-collaboration/maintaining-ownership-continuity-of-your-personal-accounts-repositories)), que puede transferir el repositorio a quien siga el proyecto. Hasta que se designe, este punto no existe.
3. La nueva mantenedora crea su propia subllave de firma desde la primaria (o una llave nueva) siguiendo [custodia-llave.md](docs/security/custodia-llave.md), y lo anuncia en la release siguiente.

## Cambios a este documento

Por PR, aceptados por la mantenedora. Cuando haya una segunda persona mantenedora, este documento se revisa para que las decisiones no dependan de una sola persona.
