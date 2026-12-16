# Puerta de seguridad de la fase 0

La fase 0 (Sprints 0 a 3) no se cierra hasta que todos los puntos estén marcados con su evidencia. La verificación de Secure Boot y LUKS2 en la ISO se hace en la puerta del Sprint 3. Issue: #8.

Estado al 2026-12-11: **Sprint 0 cumplido; Sprint 3 con una excepción abierta** (reproducibilidad entre máquinas, #101) y dos puntos pendientes (instalador gráfico de punta a punta y revisión del modelo de amenazas). La fase sigue abierta.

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

| Control | Estado | Evidencia |
|---|---|---|
| La ISO arranca con Secure Boot (shim firmado de Ubuntu) | Hecho (2026-12-11) | Workflows `ISO` (live) e `Instalación` (sistema instalado) arrancan con OVMF Secure Boot y el marcador dice `secureboot=on`. PR #85 y #91 |
| El instalador cifra el disco con LUKS2 por defecto | Hecho para `nuxai-instalar`; Calamares en curso | `Instalación` comprueba `cifrado=luks2` con BIOS y con UEFI+SB+TPM. Calamares (PR #94): `tests/unit/calamares-config.sh` comprueba LUKS2 marcado por defecto; falta una instalación gráfica de punta a punta |
| El instalador no borra un disco en uso | Hecho (2026-12-11) | `tests/integration/disco-en-uso-real.sh` (PR #96): LUKS2, LVM, swap y ext4 reales; 30 comprobaciones en el job `disco-en-uso-real` |
| Snapshot antes de actualizar y vuelta atrás probada | Hecho (2026-12-11) | `tests/installation/rollback-test.sh` en el workflow `Instalación` (PR #91) |
| Build de la ISO en el CI, anclado y reproducible | Hecho con **excepción** | El CI construye la ISO anclada a `snapshot.ubuntu.com` (índices firmados de la instantánea, `.deb` de Azure verificados por APT; PR #98) y dos construcciones en el mismo runner dan la misma suma (job `ISO reproducible`). **Excepción:** entre máquinas distintas la suma todavía cambia con los mismos paquetes; se resuelve en #101 con `diffoscope`. Hasta entonces la release publica la suma de la ISO del CI y su `.manifest` |
| SBOM de cada ISO | Hecho (2026-12-11) | `nuxai-<versión>-amd64.spdx.json` validado con `pyspdxtools` (PR #92) |
| Releases firmadas con llave en hardware | Llave en software publicada; falta la primera release | Scripts y prueba (PR #92); `verificar.sh` rechaza llaves revocadas o caducadas y procedimiento de custodia en [custodia-llave.md](custodia-llave.md) (PR #97). Llave creada en software mientras no haya token ([ADR 0030](../decisions/0030-llave-de-firma-en-software.md), propuesto) y publicada en `distro/keys/nuxai-release.asc`; falta firmar la primera ISO (#63) |
| RAM en reposo medida y con presupuesto en el CI | Hecho (2026-12-11) | PR #99: mediana de 5 arranques en VM de 4 GB, 495 MiB usada y 293 MiB de PSS; el workflow `Instalación` falla si se supera `tests/performance/presupuestos.env` (ADR 0018) |
| Swap del sistema instalado decidida con medición | Hecho (2026-12-11) | Liga eligió zram al 50 % sin swap en disco tras la prueba de presión (PR #99); se instala en el PR #102 y la prueba de instalación exige `zram=` en el marcador |
| Modelo de amenazas revisado al cierre de la fase | Pendiente | Se hace al cerrar los puntos anteriores |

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
