# Puerta de seguridad de la fase 0

La fase 0 (Sprints 0 a 3) no se cierra hasta que todos los puntos estén marcados con su evidencia. La verificación de Secure Boot y LUKS2 en la ISO se hace en la puerta del Sprint 3. Issue: #8.

Estado al 2026-12-10: **abierta**.

## Sprint 0: repositorio y CI

| Control | Estado | Evidencia |
|---|---|---|
| Modelo de amenazas revisado con lo aprendido en el sprint | Hecho en este PR | [threat-model.md](threat-model.md) v0.2 |
| CI con lint de Markdown y shell | PR #22 | Workflow `CI` |
| Búsqueda de secretos en cada PR | PR #22 | Job `gitleaks`; un PR de prueba con una clave RSA falsa falló (regla `private-key`) |
| Análisis estático (CodeQL) | PR #22 | Job `CodeQL (workflows de Actions)` |
| Acciones fijadas por SHA y permisos mínimos | PR #22 | `grep` de `uses:` sin SHA: 0 resultados; `permissions: {}` por defecto |
| Dependabot para GitHub Actions | PR #22 | `.github/dependabot.yml` |
| Secret scanning y push protection de GitHub | Activo | `GET /repos/ligarius/nuxai` → `secret_scanning` y `secret_scanning_push_protection`: `enabled` |
| Rama `main` protegida: PR obligatorio, checks del CI requeridos, sin force push ni borrado | **Pendiente** (decisión de Liga) | Ver "Configuración en GitHub" |
| Revisión obligatoria antes de fusionar | **Pendiente** (decisión de Liga) | Ver "Configuración en GitHub" |
| Reporte privado de vulnerabilidades habilitado | **Pendiente** | `GET /repos/ligarius/nuxai/private-vulnerability-reporting` → `enabled: false`; `SECURITY.md` ya lo anuncia |
| 2FA obligatorio para mantenedores | **Pendiente** (lo confirma Liga) | Solo se puede comprobar desde la cuenta de cada mantenedor |
| Push directo a `main` rechazado | **Pendiente** | Prueba de la issue, tras activar la protección |

## Sprint 3: arranque y disco

| Control | Estado |
|---|---|
| La ISO arranca con Secure Boot (shim firmado de Ubuntu) | Pendiente (S3) |
| El instalador cifra el disco con LUKS2 por defecto | Pendiente (S3) |
| Build de la ISO solo en el CI, reproducible | Pendiente (S3) |
| Modelo de amenazas revisado al cierre de la fase | Pendiente (S3) |

## Configuración en GitHub

Ajustes recomendados para `main` (con un ruleset o con la protección de rama clásica):

- Exigir pull request antes de fusionar.
- Exigir que pasen los checks `Lint de Markdown`, `ShellCheck`, `Búsqueda de secretos (gitleaks)` y `CodeQL (workflows de Actions)` (existen cuando se fusione #22).
- Bloquear force push y borrado de la rama.
- Revisión aprobada: mientras Liga sea la única persona mantenedora, GitHub no deja aprobar un PR propio. Hay que elegir entre exigir 1 aprobación con bypass para la administradora, o no exigir aprobación numérica y que la revisión sea la de Liga al fusionar. Al entrar una segunda persona mantenedora se exige 1 aprobación sin bypass.

Reporte privado: **Settings → Code security → Private vulnerability reporting → Enable**.

2FA: cada mantenedor lo activa en **Settings → Password and authentication** de su cuenta.

## Cómo probarlo

```sh
# Debe ser rechazado una vez activa la protección:
git push origin HEAD:main
```
