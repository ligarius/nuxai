# ADR 0028: Arranque medido y desbloqueo con TPM

- Estado: aceptado (2026-12-15, Liga)
- Fecha: 2026-12-15
- Issue: #153

## Contexto

Revisión externa, hallazgo 2.6. El [modelo de amenazas](../security/threat-model.md) reconoce que `/boot` va sin cifrar (el GRUB firmado no abre LUKS2 con Argon2id) y que Secure Boot verifica shim, GRUB y el núcleo pero **no el initrd**: con acceso físico se puede cambiar el initrd y capturar la frase de LUKS2. La respuesta quedó como "medir el arranque con el TPM y evaluar un initrd firmado (UKI) en una tarea aparte", sin issue ni fecha. Además:

- La [especificación](../product/spec.md) pide "desbloqueo opcional por TPM2 + PIN".
- El [ADR 0011](0011-capa-de-computo-y-drivers.md) eligió **solo módulos firmados por Canonical**, sin llaves propias ni MOK.
- Ubuntu 26.04 trae `systemd-ukify`, `systemd-cryptsetup` 259 y `tpm2-tools` 5.7 (índice de `resolute`, 2026-12-15).

## Decisión

El desbloqueo de LUKS2 con TPM se **sella a mediciones que cubren el initrd**, siempre **con PIN**, y la frase de LUKS2 sigue siendo el método por defecto y de recuperación.

1. **Qué protege:** que un initrd o un núcleo cambiados no reciban la clave. Sin TPM o si las mediciones no coinciden, se pide la frase.
2. **PCRs:** 7 (estado de Secure Boot y llaves) y el PCR donde quede medido el initrd. Con UKI firmado, el 11 (`systemd-stub` mide el UKI completo); con GRUB + initrd suelto, el 9 si el GRUB firmado de Ubuntu mide los archivos que carga (a comprobar). Se elige la vía que funcione con la cadena firmada sin llaves propias.
3. **UKI sin llaves propias:** un UKI necesita su propia firma para Secure Boot; firmarlo con una llave de Nuxai exige MOK, que el [ADR 0011](0011-capa-de-computo-y-drivers.md) descartó. Por eso la vía preferida es la que no necesite firmar nada nuevo (PCR 9 si el GRUB lo mide). Si no hay ninguna, se abre un ADR que reconsidere la llave propia en hardware (la misma custodia que la de las releases, [ADR 0017](0017-firma-sbom-y-reproducibilidad.md)).
4. **PIN obligatorio** con TPM (`systemd-cryptenroll --tpm2-with-pin=yes`, a comprobar en systemd 259): sin PIN, quien robe el equipo apagado arranca hasta la pantalla de inicio.
5. **Actualizaciones:** una actualización del núcleo o del initrd cambia las mediciones; el resellado se hace con política firmada de PCR (`systemd-measure`/`ukify` con `--pcr-private-key`) o, si no aplica, se pide la frase una vez tras actualizar y se vuelve a sellar. Se prueba en QEMU con `swtpm` (ya está en el entorno de pruebas del ADR 0007).
6. **Calendario:** implementación en el Sprint 18 (endurecimiento), antes de la auditoría externa; el ADR se decide antes.

## Consecuencias

- Buenas: cierra el ataque del initrd cambiado sin cifrar `/boot`; desbloqueo cómodo con PIN.
- Malas: más complejidad en las actualizaciones; un fallo de resellado obliga a escribir la frase; algunos equipos tienen TPM con firmware defectuoso.
- RAM: ninguna.
- Seguridad: mejora frente a acceso físico; la frase de LUKS2 sigue siendo el eslabón de recuperación.

## Alternativas consideradas

- **Cifrar `/boot` con LUKS1 o PBKDF2 para que GRUB lo abra:** pide la frase dos veces y debilita la derivación de clave.
- **TPM sin PIN:** cómodo, pero un equipo robado arranca solo hasta la sesión.
- **No hacer nada y documentarlo:** el criterio de la beta exige cifrado por defecto, y el ataque del initrd lo anula frente a acceso físico.

## Verificaciones pendientes

- Si el `grub-efi-amd64-signed` 2.14 de Ubuntu 26.04 mide núcleo e initrd en el PCR 9: en la VM con `swtpm`, `tpm2_pcrread sha256:9` antes y después de cambiar el initrd.
- `systemd-cryptenroll --help | grep -E 'tpm2-with-pin|tpm2-pcrs'` en `ubuntu:26.04`.
