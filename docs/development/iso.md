# ISO de Nuxai: construir, probar e instalar

Cómo se construye la ISO y cómo se prueba. Las decisiones están en el [ADR 0007](../decisions/0007-construccion-iso.md).

## Construir

```sh
scripts/build/build-iso.sh
```

- Corre dentro de un contenedor `ubuntu:26.04` (podman o docker) con `--privileged`, porque `mmdebstrap` monta `/proc` y `/dev` en la raíz que construye.
- Los paquetes salen de una instantánea fija de `snapshot.ubuntu.com` (`NUXAI_SNAPSHOT`, por defecto en `distro/image-build/construir-iso.sh`). La misma instantánea da los mismos paquetes.
- Resultado en `out/`: `nuxai-<versión>-amd64.iso`, su `.sha256` y la lista de paquetes (`.manifest`).

Variables útiles:

| Variable | Para qué |
|---|---|
| `NUXAI_CACHE=out/cache-apt` | Guarda los `.deb` y los reutiliza en la siguiente construcción |
| `NUXAI_MIRROR=http://archive.ubuntu.com/ubuntu` | Usa el archivo normal si la instantánea va lenta. La ISO deja de ser reproducible |
| `NUXAI_DETALLE=1` | Muestra la salida de apt y dpkg al crear la raíz (el CI la usa para ver dónde se queda) |
| `NUXAI_SNAPSHOT=AAAAMMDDTHHMMSSZ` | Otra instantánea |
| `NUXAI_CA_EXTRA=ruta.pem` | Confía en el certificado de un proxy que re-cifra HTTPS (no entra en la ISO) |

En el CI la ISO se construye desde el espejo de Ubuntu en Azure (`azure.archive.ubuntu.com`): `snapshot.ubuntu.com` responde a unos 30 KB/s desde los runners de GitHub y la construcción no termina. Esa ISO no es reproducible; la versión exacta de cada paquete queda en el `.manifest`. La construcción reproducible desde la instantánea es la tarea #63.

Qué hay en la ISO:

| Pieza | Origen |
|---|---|
| Sistema live | `distro/packages/base.list`, `distro/packages/escritorio.list` y `distro/image-build/live.list`, más la configuración de `distro/` |
| Arranque BIOS | `eltorito.img` y `boot_hybrid.img` de `grub-pc-bin` |
| Arranque UEFI con Secure Boot | `shimx64.efi.signed.latest` (`shim-signed`, firmado por Microsoft) y `gcdx64.efi.signed` (`grub-efi-amd64-signed`, firmado por Canonical) |
| Menú | `distro/image-build/grub.cfg` |

## Probar el arranque

```sh
scripts/build/test-iso-qemu.sh             # BIOS
NUXAI_SB=1 scripts/build/test-iso-qemu.sh  # UEFI con Secure Boot y llaves de Microsoft
```

La prueba pasa cuando aparece en la consola serie la línea del servicio `nuxai-marcador-arranque`, por ejemplo:

```text
NUXAI-BOOT-OK modo=live firmware=uefi secureboot=on tpm=no raiz=overlay cifrado=no
```

El servicio solo corre en máquinas virtuales (`ConditionVirtualization=vm`).

## Instalar

En la sesión live, como root:

```sh
nuxai-instalar /ruta/instalar.conf
```

El instalador **borra el disco** indicado y crea:

| Partición | Tamaño | Contenido |
|---|---|---|
| 1 | 1 MiB | Arranque BIOS de GRUB |
| 2 | 512 MiB | EFI (vfat) |
| 3 | 2 GiB | `/boot` (ext4, sin cifrar: el GRUB firmado no abre LUKS2) |
| 4 | Resto | LUKS2 con btrfs: subvolúmenes `@`, `@home`, `@snapshots` y `@var_log` |

GRUB queda para BIOS y para UEFI con shim (Secure Boot), y snapper con la configuración `root` (snapshot antes y después de cada operación de APT). Las claves del archivo de configuración están al principio de `distro/installer/nuxai-instalar`.

El instalador gráfico (Calamares) llega en una tarea aparte con el mismo esquema.

### Instalación desatendida en VM

Si la VM recibe la configuración por fw_cfg, el servicio `nuxai-autoinstalar` instala sin preguntar y apaga:

```sh
qemu-system-x86_64 ... -fw_cfg name=opt/nuxai/autoinstalar,file=instalar.conf
```

La prueba completa (instalar, arrancar el disco, escribir la frase LUKS por la consola serie y comprobar el marcador):

```sh
tests/installation/instalar-iso-qemu.sh bios
tests/installation/instalar-iso-qemu.sh sb   # UEFI + Secure Boot + TPM (swtpm)
```

Las contraseñas de prueba se generan al azar en cada ejecución y solo quedan en `out/`.

## Volver atrás después de una actualización

`snapper` crea un snapshot antes y otro después de cada operación de APT (`/etc/apt/apt.conf.d/80snapper`). Si una actualización rompe el sistema:

```sh
sudo nuxai-rollback --lista   # snapshots disponibles
sudo nuxai-rollback           # vuelve al último snapshot "pre" (pide escribir "si")
sudo reboot
```

Qué hace: monta la raíz de btrfs, crea un snapshot **escribible** del snapshot elegido (los de snapper son de solo lectura), renombra el `@` actual a `@roto-<fecha>` y el nuevo a `@`. Ubuntu monta la raíz con `rootflags=subvol=@`, así que al reiniciar arranca el sistema anterior. `@home`, `@var_log` y `/boot` no cambian. El `@roto-<fecha>` queda para revisar y se borra a mano (`btrfs subvolume delete`).

Límite conocido: `/boot` no entra en los snapshots. Si la actualización instaló un núcleo nuevo, el comando avisa cuando sus módulos no existen en el snapshot; en ese caso elige en GRUB el núcleo anterior.

Prueba en QEMU (parte del disco que dejó la prueba de instalación del mismo modo):

```sh
tests/installation/instalar-iso-qemu.sh bios
tests/installation/rollback-test.sh bios
```

La prueba instala con APT un paquete que rompe SDDM, comprueba que hay snapshots de APT y que SDDM ya no arranca, corre `nuxai-rollback --si` y comprueba que tras reiniciar SDDM vuelve.
