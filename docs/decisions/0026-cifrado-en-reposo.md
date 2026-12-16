# ADR 0026: Cifrado en reposo de los datos de IA

- Estado: aceptado (2026-12-15, Liga)
- Fecha: 2026-12-15
- Issue: #151

## Contexto

Revisión externa, hallazgo 2.4. El roadmap promete "memoria cifrada" en el Sprint 13 y el índice del Sprint 12 guardará en SQLite + FTS5 el texto de los documentos, pero no hay ADR de claves. Lo que ya hay:

- Raíz y `/home` en btrfs dentro de LUKS2 ([ADR 0007](0007-construccion-iso.md)); `/boot` sin cifrar ([modelo de amenazas](../security/threat-model.md)). Con el equipo apagado, todo está cifrado; encendido y desbloqueado, cualquier proceso con permisos de Unix lee en claro.
- Swap: solo zram, en RAM (`systemd-zram-generator`, `distro/packages/base.list`); no hay swap en disco. Por eso hoy no hay hibernación.
- Ubuntu 26.04 trae `sqlcipher` 4.13.0, `fscrypt` 0.3.5, `systemd-homed`, `systemd-cryptsetup` y `tpm2-tools` (índice de `resolute`, 2026-12-15).
- Varias cuentas por equipo, adversarias entre sí ([ADR 0023](0023-multiusuario-local.md)).

## Decisión

Una sola política para índice, memoria, historial y swap: **el disco cifrado (LUKS2) protege contra el robo del equipo apagado y los permisos de Unix por cuenta protegen entre personas**; no se añade una segunda capa de cifrado por archivo en la beta.

1. **Dónde viven los datos:** índice, memoria e historial en el `$HOME` de cada cuenta ([ADR 0023](0023-multiusuario-local.md)), modo 0700, nunca en `/var` ni en una base compartida.
2. **Claves:** las de LUKS2. Desbloqueo por frase en el arranque; con TPM2 + PIN según el [ADR 0028](0028-arranque-medido-y-sellado-tpm.md). Recuperación: la frase de LUKS2 y una clave de recuperación que el instalador muestra una vez (`systemd-cryptenroll --recovery-key`, a comprobar en systemd 259). Rotación: `cryptsetup luksChangeKey` / `systemd-cryptenroll`, documentada.
3. **Swap:** se mantiene solo zram (en RAM, se pierde al apagar). Si algún día hay swap en disco, va dentro de LUKS2.
4. **Hibernación:** no se ofrece en la beta (sin swap en disco no hay dónde escribir la RAM). Si se añade, la imagen va dentro de LUKS2 y se pide la frase o el TPM al volver.
5. **"Memoria cifrada" (S13) significa esto**, y el criterio del roadmap se reescribe así: memoria en el disco cifrado, solo legible por su cuenta, y borrable de verdad (borrado completo del archivo y de sus copias en snapshots de btrfs según la política de snapshots de `/home`).
6. **Revisión:** si la beta añade cuentas que comparten equipo sin confiar entre sí con el equipo encendido (por ejemplo, root no confiable), se evalúa cifrado por cuenta con `systemd-homed` o `fscrypt` en un ADR nuevo.

## Consecuencias

- Buenas: una sola clave que la persona ya conoce; sin coste de CPU extra en equipos modestos; sin una segunda contraseña que olvidar.
- Malas: con el equipo encendido y la sesión de otra cuenta comprometida como root, los datos se leen; los snapshots de btrfs pueden guardar copias de datos borrados (hay que definir su política para `/home`).
- RAM: ninguna.
- Seguridad: protege contra el robo del equipo apagado y contra otras cuentas sin privilegios; no contra root ni contra el equipo robado encendido y desbloqueado.

## Alternativas consideradas

- **SQLCipher para índice y memoria:** cifra la base con una clave propia; la clave tiene que vivir en algún sitio (llavero de la sesión), añade una dependencia en C y no protege más que LUKS2 cuando la sesión está abierta.
- **`systemd-homed` con `/home` LUKS por cuenta:** cifra cada cuenta con su contraseña; mejor aislamiento entre cuentas con el equipo encendido, pero cambia la gestión de usuarios, SDDM y Calamares en plena fase 1. Candidata para después de la beta.
- **`fscrypt` por carpeta:** necesita soporte del sistema de archivos; en btrfs el cifrado nativo no está en el kernel de 26.04 (a comprobar), así que no aplica hoy.

## Verificaciones pendientes

- `systemd-cryptenroll --help | grep recovery` en `ubuntu:26.04`.
- Snapshots de `/home`: si snapper los toma y cuánto tiempo guardan copias (#160).
