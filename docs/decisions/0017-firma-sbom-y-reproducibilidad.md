# ADR 0017: Firma de releases con llave en hardware, SBOM y reproducibilidad

- Estado: aceptado (2026-12-11, Liga eligió OpenPGP en token)
- Fecha: 2026-12-10
- Issue: #63

## Contexto

El roadmap exige que la ISO del Sprint 3 sea reproducible y esté firmada con llave en hardware (puerta de la fase 0). El método de construcción se decide en el ADR 0007 (#4). Falta decidir cómo se firma, qué SBOM se publica y cómo se mide la reproducibilidad.

Comprobado en `ubuntu:26.04` el 2026-12-10: `cosign` 2.6.2, `diffoscope` 314, `reprotest` 0.7.32 y `python3-spdx-tools` 0.8.3 están en el archivo; `syft`, `trivy` y `cyclonedx-cli` no.

## Decisión

1. **Firma:** cada release (ISO, `SHA256SUMS` y repositorio APT) se firma con una llave guardada en un token de hardware que custodia la mantenedora, fuera del CI. El CI produce los artefactos y sus sumas; la firma se hace en un paso manual documentado. Herramienta: **OpenPGP** con la llave en un token (`gpg`), firma separada `SHA256SUMS.gpg` como en Ubuntu y Debian. Se verifica con `gpgv` y `sha256sum` sin instalar nada más. Procedimiento en `docs/development/release.md`; scripts `scripts/release/firmar.sh` y `verificar.sh`.
2. **SBOM:** la ISO publica la lista de paquetes Debian instalados con versión y origen, en SPDX, generada desde la base de datos de `dpkg` de la imagen.
3. **Reproducibilidad:** el CI construye dos veces el mismo commit y compara sumas; si difieren, `diffoscope` lista las diferencias y cada una tiene issue. La meta es suma idéntica; mientras no se logre, la release dice qué no es reproducible.
4. **Nada de `curl | sh`:** todo binario descargado en el build o el CI se verifica por suma fijada en el repo.

## Consecuencias

- La llave no puede filtrarse desde el CI, a cambio de un paso manual por release.
- Una sola custodia (Liga): el procedimiento de respaldo, rotación y revocación está en `docs/security/custodia-llave.md`.

## Alternativas consideradas

- **Firma sin llave (Sigstore keyless) en el CI:** depende de la identidad de GitHub y del servicio público; el roadmap pide llave en hardware.
- **Llave en un secreto de GitHub Actions:** una cuenta o una acción comprometida la expone.
- **`cosign` con llave PIV en hardware:** válido, pero menos habitual para verificar ISO de Linux; quien baja una ISO ya espera `SHA256SUMS.gpg`.
