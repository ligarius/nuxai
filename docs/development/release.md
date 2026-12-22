# Firmar y verificar una release de Nuxai

Cómo se firma la ISO con la llave en hardware de la mantenedora (ADR 0017, #63). La llave privada vive en un token OpenPGP (por ejemplo una YubiKey) y nunca entra al CI.

## Qué se firma

Una carpeta de release tiene la ISO, su `.manifest` y su SBOM (`.spdx.json`), tal como los deja el CI. `scripts/release/firmar.sh` escribe `SHA256SUMS` con sus sumas y la firma separada `SHA256SUMS.gpg`. Es el mismo esquema que usan Ubuntu y Debian.

## Preparar el borrador (CI)

1. Elegir una ejecución correcta del workflow **ISO** sobre `main` (la nocturna o la de un push) y copiar su ID.
2. Lanzar el workflow **Release (borrador)** (`.github/workflows/release.yml`) con la etiqueta (por ejemplo `v0.1.0-m1`) y ese ID. El workflow comprueba que la ejecución es de `main` y terminó bien, baja la ISO, corre `scripts/release/preparar.sh` (una sola ISO, su suma, su `.manifest` y su SBOM JSON) y crea una release **en borrador** con la ISO, el `.manifest`, el SBOM y `SHA256SUMS`. No firma.
3. El artefacto de la ISO dura 7 días: preparar el borrador dentro de ese plazo.

## Firmar (mantenedora)

```sh
# 1. Bajar del borrador la ISO, el .manifest y el .spdx.json a carpeta-release/.
# 2. Firmar: gpg pide el PIN del token o, con la llave en software (ADR 0030), la frase de paso.
NUXAI_LLAVE=<huella-de-la-llave> scripts/release/firmar.sh carpeta-release/
# 3. Comprobar antes de publicar.
scripts/release/verificar.sh carpeta-release/ distro/keys/nuxai-release.asc
# 4. Subir SHA256SUMS.gpg al borrador y publicarlo.
```

`firmar.sh` recalcula `SHA256SUMS` desde los archivos bajados: tiene que salir idéntico al del borrador; si no, no se publica.

## Prueba de verificación por otra persona

Antes de anunciar la primera release, alguien que no sea la mantenedora ni quien preparó el borrador la verifica en su equipo siguiendo solo la sección "Verificar" y deja en el issue de la release el comando y su salida (debe decir `Good signature` y `OK` para los tres archivos).

`firmar.sh` se niega a correr si `CI` o `GITHUB_ACTIONS` están definidas.

## Verificar (cualquier persona)

```sh
scripts/release/verificar.sh carpeta-release/ nuxai-release.asc
```

O a mano, con `gpg` y `sha256sum` (no con `gpgv` solo: da por buena la firma de una llave revocada):

```sh
export GNUPGHOME="$(mktemp -d)"
gpg --import nuxai-release.asc
gpg --verify SHA256SUMS.gpg SHA256SUMS   # debe decir "Good signature" y ningún aviso de revocación
sha256sum --check SHA256SUMS
```

## La llave

Estructura (primaria fuera de línea, subllave de firma en el token), respaldo, calendario y qué hacer si se pierde o se compromete: [custodia-llave.md](../security/custodia-llave.md). Se sigue antes de la primera release firmada.

Herramienta elegida: OpenPGP (ADR 0017, aceptado el 2026-12-11). Mientras no haya token, la llave vive en software en el equipo de la mantenedora ([ADR 0030](../decisions/0030-llave-de-firma-en-software.md), propuesto).

Llave pública: [`distro/keys/nuxai-release.asc`](../../distro/keys/nuxai-release.asc).

| | Huella | Tipo | Uso | Caducidad |
|---|---|---|---|---|
| Primaria | `41D393221D67BFBE202438B2D261D00C0660A4AE` | ed25519 | Solo certificar | Sin caducidad |
| Subllave | `02E44024F4732F617FA7AA659156FCB19A76BF74` | ed25519 | Firmar releases | 2028-12-15 |

Identidad: `Nuxai Release <8144194+ligarius@users.noreply.github.com>`. Quien verifica compara la huella primaria con la de esta tabla (`gpg --show-keys nuxai-release.asc`) antes de confiar en la llave. `tests/unit/llave-publicada.sh` comprueba en el CI que el archivo y esta tabla coinciden.

### Firmar desde Windows

La mantenedora firma en Windows con el GnuPG 2.4.5 que trae Git for Windows. Los scripts son de bash: se corren en **Git Bash**, que trae `bash`, `sha256sum` y ese `gpg`.

```sh
cd /c/Users/<usuario>/nuxai            # el clon del repositorio
NUXAI_LLAVE=02E44024F4732F617FA7AA659156FCB19A76BF74! scripts/release/firmar.sh /c/Users/<usuario>/Downloads/release-v0.1.0-m1
scripts/release/verificar.sh /c/Users/<usuario>/Downloads/release-v0.1.0-m1 distro/keys/nuxai-release.asc
```

El `!` al final de la huella obliga a gpg a usar esa subllave. gpg pide la frase de paso en una ventana (pinentry de Git for Windows). Si `verificar.sh` no dice `Good signature` y `OK` para los tres archivos, no se publica.

`verificar.sh` crea su carpeta temporal de gpg con `mkdir` y luego `chmod`, porque en Git Bash `mkdir -m 0700` falla y cortaba el script antes de revisar la firma (lo vio la firma de v0.1.0-m1). Si `chmod` no puede aplicar los permisos, gpg puede avisar de permisos inseguros en esa carpeta temporal: es solo un aviso y la verificación sigue. Con una versión anterior del script, verifica en Linux o en WSL.

## Prueba

`tests/unit/firma.sh` firma una release falsa con llaves de usar y tirar y comprueba que la verificación acepta la buena y la firmada con una subllave, y rechaza una ISO alterada, una firma de otra llave y una firma de una llave revocada.
