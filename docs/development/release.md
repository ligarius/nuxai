# Firmar y verificar una release de Nuxai

Cómo se firma la ISO con la llave en hardware de la mantenedora (ADR 0017, #63). La llave privada vive en un token OpenPGP (por ejemplo una YubiKey) y nunca entra al CI.

## Qué se firma

Una carpeta de release tiene la ISO, su `.manifest` y su SBOM (`.spdx.json`), tal como los deja el CI. `scripts/release/firmar.sh` escribe `SHA256SUMS` con sus sumas y la firma separada `SHA256SUMS.gpg`. Es el mismo esquema que usan Ubuntu y Debian.

## Firmar (mantenedora, con el token conectado)

```sh
# 1. Bajar el artefacto "nuxai-iso" del workflow ISO y comprobar su suma.
# 2. Firmar: gpg pide el PIN del token.
NUXAI_LLAVE=<huella-de-la-llave> scripts/release/firmar.sh carpeta-release/
# 3. Comprobar antes de publicar.
scripts/release/verificar.sh carpeta-release/ distro/keys/nuxai-release.asc
```

`firmar.sh` se niega a correr si `CI` o `GITHUB_ACTIONS` están definidas.

## Verificar (cualquier persona)

```sh
scripts/release/verificar.sh carpeta-release/ nuxai-release.asc
```

O a mano, con `gpg` y `sha256sum`:

```sh
gpg --dearmor -o anillo.gpg nuxai-release.asc
gpgv --keyring ./anillo.gpg SHA256SUMS.gpg SHA256SUMS
sha256sum --check SHA256SUMS
```

## La llave

- Se genera dentro del token (`gpg --card-edit`, `admin`, `generate`) o se crea fuera y se mueve con `keytocard`, guardando antes una copia cifrada fuera de línea.
- La llave pública se publica en `distro/keys/nuxai-release.asc` con su huella en este documento.
- Respaldo y revocación: certificado de revocación (`gpg --gen-revoke`) guardado fuera de línea, separado del respaldo de la llave.

Herramienta elegida: OpenPGP (ADR 0017, aceptado el 2026-12-11). Pendiente: Liga crea la llave en su token y publica la parte pública en `distro/keys/nuxai-release.asc`.

## Prueba

`tests/unit/firma.sh` firma una release falsa con una llave de usar y tirar y comprueba que la verificación acepta la buena y rechaza una ISO alterada o una firma de otra llave.
