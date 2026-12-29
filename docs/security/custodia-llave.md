# Custodia de la llave de firma de releases

Procedimiento de respaldo, rotación y revocación de la llave OpenPGP que firma las releases de Nuxai (ADR 0017, #63). Se aplica **antes** de la primera release firmada. Firmar y verificar está en [release.md](../development/release.md).

## Estructura de la llave

| Parte | Para qué | Dónde vive | Caducidad |
|---|---|---|---|
| Llave primaria (solo certificar, `cert`) | Crear, extender y revocar subllaves; es la identidad del proyecto | Fuera de línea: dos copias cifradas en soportes distintos, nunca en el token ni en un equipo conectado | Sin caducidad |
| Subllave de firma (`sign`) | Firmar `SHA256SUMS` de cada release | En el token OpenPGP (YubiKey u otro), movida con `keytocard` | 2 años, se extiende antes de vencer |
| Certificado de revocación de la primaria | Anular la llave entera si se pierde o se compromete la primaria | Fuera de línea, **separado** de las copias de la llave | — |

Así, perder o comprometer el token solo obliga a revocar y cambiar la subllave: la identidad del proyecto (la huella de la primaria que publica `distro/keys/nuxai-release.asc`) se conserva. `tests/unit/firma.sh` comprueba que `verificar.sh` acepta firmas de una subllave de firma.

## Crear la llave (una vez)

En un equipo sin red (por ejemplo una sesión live sin conexión), con `GNUPGHOME` en un directorio temporal en memoria:

```sh
export GNUPGHOME="$(mktemp -d)"
gpg --quick-gen-key "Nuxai Release <correo-del-proyecto>" ed25519 cert never
huella="$(gpg --with-colons --list-keys "Nuxai Release" | awk -F: '/^fpr/ { print $10; exit }')"   # solo la llave de Nuxai, aunque haya otras
gpg --quick-add-key "$huella" ed25519 sign 2y
```

Antes de mover nada al token:

1. **Respaldo de la llave completa** (primaria y subllave), protegido con la frase de la llave: `gpg --armor --export-secret-keys "$huella" > nuxai-release-secreta.asc`. Se guardan dos copias en dos soportes distintos (por ejemplo dos memorias USB cifradas), en dos lugares físicos distintos.
2. **Respaldo en papel** opcional con `paperkey` (paquete `paperkey` de Ubuntu): `gpg --export-secret-keys "$huella" | paperkey > nuxai-release-papel.txt`, impreso y sin copia digital.
3. **Certificado de revocación:** gpg lo deja al crear la llave en `$GNUPGHOME/openpgp-revocs.d/<huella>.rev`. Se copia a un tercer soporte, guardado lejos de las copias de la llave: quien tenga solo este archivo puede anular la llave, pero no firmar.
4. **Llave pública:** `gpg --armor --export "$huella" > distro/keys/nuxai-release.asc` y la huella completa en [release.md](../development/release.md), en un PR propio.

Mover la subllave de firma al token: `gpg --edit-key "$huella"`, `key 1`, `keytocard`, elegir la ranura de firma y `save`. Después se borra `GNUPGHOME`: en el equipo de trabajo queda solo un "stub" que apunta al token (`gpg --card-status` lo muestra).

PIN del token: se cambian el PIN y el PIN de administración de fábrica (`gpg --card-edit`, `admin`, `passwd`). El token debe admitir ed25519; si no, se usa `rsa4096` en los dos comandos de arriba.

## Excepción: llave en software hasta tener un token (ADR 0030, propuesto)

Mientras no haya token, el [ADR 0030](../decisions/0030-llave-de-firma-en-software.md) (propuesto) deja la llave en el `~/.gnupg` del computador de la mantenedora. Pasos, en una terminal y con la red desconectada si se puede:

```sh
gpg --quick-gen-key "Nuxai Release <correo-del-proyecto>" ed25519 cert never   # pide la frase de paso
huella="$(gpg --with-colons --list-keys "Nuxai Release" | awk -F: '/^fpr/ { print $10; exit }')"   # solo la llave de Nuxai, aunque haya otras
gpg --quick-add-key "$huella" ed25519 sign 2y
gpg --armor --export "$huella" > nuxai-release.asc        # pública: va a distro/keys/ en un PR
gpg --armor --export-secret-keys "$huella" > nuxai-privada.asc
```

1. **Frase de paso:** larga (cinco o seis palabras al azar), guardada solo en el gestor de contraseñas de la mantenedora.
2. **Respaldo:** el contenido de `nuxai-privada.asc` y el del certificado de revocación (`~/.gnupg/openpgp-revocs.d/<huella>.rev`) van como dos notas seguras en el gestor de contraseñas. Después se borra el archivo: `shred -u nuxai-privada.asc` (en macOS, `rm -P nuxai-privada.asc`).
3. **Firmar:** igual que con token, `NUXAI_LLAVE=<huella> scripts/release/firmar.sh carpeta-release/`; gpg pide la frase en lugar del PIN.
4. **Cuando llegue el token:** se crea en él una subllave de firma nueva (`gpg --quick-add-key "$huella" ed25519 sign 2y` y `keytocard`), se revoca la subllave en software (`revkey`), se publica la llave pública actualizada y se borra la llave privada del disco dejando solo el stub del token.

El calendario y los pasos de pérdida o compromiso de abajo valen igual; "perder el token" se lee como "perder o comprometer el computador".

## Calendario

| Cuándo | Qué |
|---|---|
| Cada release | Firmar con el token y verificar con `verificar.sh` antes de publicar |
| Cada año | Simulacro: comprobar que las dos copias y el certificado de revocación se leen y que la frase se recuerda; anotarlo en el issue de la release |
| 3 meses antes de que caduque la subllave | Extenderla desde la primaria (`gpg --quick-set-expire <huella> 2y <huella-subllave>`) y volver a publicar la llave pública |

La extensión necesita la primaria: se hace en el equipo sin red con una de las copias.

## Si se pierde o se compromete el token

1. Desde una copia de la primaria, en el equipo sin red, revocar la subllave: `gpg --edit-key <huella>`, `key 1`, `revkey`, motivo "la llave está comprometida" o "ya no se usa", `save`.
2. Crear una subllave de firma nueva y moverla a un token nuevo (pasos de arriba).
3. Publicar en un PR la llave pública actualizada (con la subllave revocada y la nueva) en `distro/keys/nuxai-release.asc`.
4. Comunicarlo en las notas de la release siguiente y en un aviso de seguridad del repositorio, con la fecha desde la que no hay que confiar en firmas de la subllave vieja.
5. Volver a firmar con la subllave nueva las releases que sigan publicadas.

## Si se compromete la llave primaria

1. Importar el certificado de revocación y publicar la llave revocada en `distro/keys/nuxai-release.asc` (en el archivo `.rev` hay que quitar el `:` del comienzo de la línea `-----BEGIN` antes de importarlo).
2. Crear una llave nueva con este mismo procedimiento y publicarla con su huella en un PR, junto con un aviso de seguridad.
3. Volver a firmar las releases publicadas con la llave nueva.

`verificar.sh` rechaza las firmas de una llave revocada o caducada (`gpgv` por sí solo no lo hace): lo comprueba `tests/unit/firma.sh`.

## Custodia compartida (GOVERNANCE.md, #161)

Para que alguien pueda firmar una corrección de seguridad o revocar la llave si la mantenedora no está ([GOVERNANCE.md](../../GOVERNANCE.md)), la frase de paso se parte en tres partes con `ssss` (paquete `ssss` de Ubuntu, universe) y hacen falta dos cualesquiera. `ssss` admite secretos de hasta 128 caracteres: se parte la frase, no la llave.

| Quién | Qué guarda |
| --- | --- |
| Mantenedora | Parte 1, la llave en su equipo (o en el token) y su copia de respaldo |
| Persona de custodia A | Parte 2, una copia de la llave privada exportada en armor (cifrada con la frase) y el certificado de revocación |
| Persona de custodia B | Parte 3, lo mismo que A |

Partir la frase, en el equipo de la mantenedora y sin red:

```sh
ssss-split -t 2 -n 3 -q   # pide la frase; escribe 3 líneas, una por persona
```

Cada parte se entrega en persona o por un canal cifrado, nunca por correo sin cifrar ni en el repositorio. Reconstruir (dos personas juntas): `ssss-combine -t 2 -q` y pegar dos partes. Con una sola parte no se obtiene la frase.

Si una persona de custodia sale: la mantenedora cambia la frase (`gpg --passwd <huella>`), vuelve a partirla, entrega las partes nuevas y una copia nueva de la llave cifrada con la frase nueva, y pide destruir las viejas. La copia vieja de quien sale sigue cifrada con la frase vieja, que necesita otra parte vieja: si hay dudas, se revoca la subllave de firma y se crea otra (arriba).

`tests/unit/custodia-compartida.sh` lo prueba con una llave de usar y tirar: dos partes cualesquiera recuperan la frase y firman, una sola no, y el certificado de revocación revoca sin la frase.

## Una sola custodia

Hasta que las dos personas de custodia reciban sus partes, la llave la custodia solo Liga y, si falta, nadie puede firmar ni revocar. Cuando haya una segunda persona mantenedora se le entrega un token propio con otra subllave de firma de la misma primaria.
