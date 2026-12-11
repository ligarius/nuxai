# Puerta de seguridad de la fase 0

La fase 0 (Sprints 0 a 3) no se cierra hasta que todos los puntos estén marcados con su evidencia. La verificación de Secure Boot y LUKS2 en la ISO se hace en la puerta del Sprint 3. Issue: #8.

Estado al 2026-12-10: **parte del Sprint 0 cumplida**. La fase sigue abierta hasta la parte del Sprint 3.

## Sprint 0: repositorio y CI

| Control | Estado | Evidencia |
|---|---|---|
| Modelo de amenazas revisado con lo aprendido en el sprint | Hecho (PR #27) | [threat-model.md](threat-model.md) v0.2 |
| CI con lint de Markdown y shell | Hecho (PR #22) | Workflow `CI` |
| Búsqueda de secretos en cada PR | Hecho (PR #22) | Job `gitleaks`; un PR de prueba con una clave RSA falsa falló (regla `private-key`) |
| Análisis estático (CodeQL) | Hecho (PR #22) | Job `CodeQL (workflows de Actions)` |
| Acciones fijadas por SHA y permisos mínimos | Hecho (PR #22) | `grep` de `uses:` sin SHA: 0 resultados; `permissions: {}` por defecto |
| Dependabot para GitHub Actions | Hecho (PR #22) | `.github/dependabot.yml` |
| Secret scanning y push protection de GitHub | Activo | `GET /repos/ligarius/nuxai` → `secret_scanning` y `secret_scanning_push_protection`: `enabled` |
| Rama `main` protegida: PR obligatorio, checks del CI requeridos, sin force push ni borrado | Hecho | Ruleset `proteger-main`. `GET /repos/ligarius/nuxai/rules/branches/main` → `deletion`, `non_fast_forward`, `pull_request` y `required_status_checks` con los 4 jobs del CI |
| Revisión obligatoria antes de fusionar | Aceptado con 0 aprobaciones mientras Liga sea la única mantenedora | Decisión de Liga; pasa a 1 aprobación al entrar otra persona mantenedora |
| Reporte privado de vulnerabilidades habilitado | Hecho | `GET /repos/ligarius/nuxai/private-vulnerability-reporting` → `enabled: true` |
| 2FA obligatorio para mantenedores | Hecho | Liga confirmó 2FA activo en su cuenta (2026-12-10). Cada mantenedor nuevo lo confirma al entrar |
| Push directo a `main` rechazado | Hecho por configuración | La regla `pull_request` del ruleset rechaza todo push directo. No se hizo un push de prueba para no arriesgar un commit en `main` |

## Sprint 3: arranque y disco

| Control | Estado |
|---|---|
| La ISO arranca con Secure Boot (shim firmado de Ubuntu) | Hecho (2026-12-11): workflows `ISO` (live) e `Instalación` (sistema instalado) arrancan con OVMF Secure Boot y el marcador dice `secureboot=on`. PR #85 y #91 |
| El instalador cifra el disco con LUKS2 por defecto | Hecho (2026-12-11) para el instalador desatendido (`nuxai-instalar`): el workflow `Instalación` comprueba `cifrado=luks2` con BIOS y con UEFI+SB+TPM. El instalador gráfico (Calamares) sigue pendiente |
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
