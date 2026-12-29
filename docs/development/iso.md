# ISO de Nuxai: construir, probar e instalar

Cómo se construye la ISO y cómo se prueba. Las decisiones están en el [ADR 0007](../decisions/0007-construccion-iso.md).

## Construir

```sh
scripts/build/build-iso.sh
```

- Corre dentro de un contenedor `ubuntu:26.04` (podman o docker) con `--privileged`, porque `mmdebstrap` monta `/proc` y `/dev` en la raíz que construye.
- Los paquetes salen de una instantánea fija de `snapshot.ubuntu.com` (`NUXAI_SNAPSHOT`, por defecto en `distro/image-build/construir-iso.sh`). La misma instantánea da los mismos paquetes.
- Resultado en `out/`: `nuxai-<versión>-amd64.iso`, su `.sha256`, la lista de paquetes (`.manifest`) y el SBOM en SPDX 2.3 (`.spdx.json`).

Variables útiles:

| Variable | Para qué |
|---|---|
| `NUXAI_CACHE=out/cache-apt` | Guarda los `.deb` y los reutiliza en la siguiente construcción |
| `NUXAI_MIRROR=http://archive.ubuntu.com/ubuntu` | Usa el archivo normal si la instantánea va lenta. La ISO deja de ser reproducible |
| `NUXAI_DETALLE=1` | Muestra la salida de apt y dpkg al crear la raíz (el CI la usa para ver dónde se queda) |
| `NUXAI_SNAPSHOT=AAAAMMDDTHHMMSSZ` | Otra instantánea |
| `NUXAI_CA_EXTRA=ruta.pem` | Confía en el certificado de un proxy que re-cifra HTTPS (no entra en la ISO) |

En el CI la ISO se construye desde el espejo de Ubuntu en Azure (`azure.archive.ubuntu.com`): `snapshot.ubuntu.com` responde a unos 30 KB/s desde los runners de GitHub y la construcción no termina. El archivo cambia con cada actualización de Ubuntu, así que dos construcciones de días distintos pueden llevar paquetes distintos; la versión exacta de cada paquete queda en el `.manifest` y en el SBOM. Con los mismos paquetes, el resultado es idéntico (ver abajo).

Qué hay en la ISO:

| Pieza | Origen |
|---|---|
| Sistema live | `distro/packages/base.list`, `distro/packages/escritorio.list` y `distro/image-build/live.list`, más la configuración de `distro/` |
| Arranque BIOS | `eltorito.img` y `boot_hybrid.img` de `grub-pc-bin` |
| Arranque UEFI con Secure Boot | `shimx64.efi.signed.latest` (`shim-signed`, firmado por Microsoft) y `gcdx64.efi.signed` (`grub-efi-amd64-signed`, firmado por Canonical) |
| Menú | `distro/image-build/grub.cfg` |

## Reproducibilidad y SBOM

Con los mismos paquetes, dos construcciones dan la misma ISO bit a bit. La prueba construye dos veces y compara las sumas; si difieren, dice qué archivo cambia (en el árbol de la ISO o dentro del squashfs):

```sh
tests/installation/reproducibilidad.sh              # construye dos veces
tests/installation/reproducibilidad.sh a.iso b.iso  # solo compara
```

Corre en el CI en el job "ISO reproducible" del workflow `ISO`. Lo que lo hace posible: `SOURCE_DATE_EPOCH` fijo (fecha de la instantánea) para mmdebstrap, el initramfs, mksquashfs y xorriso; `/etc/hostname` fijo (antes se colaba el nombre del contenedor); y `filesystem.size` como suma de tamaños de archivo en vez de `du`.

El SBOM (`scripts/build/sbom-spdx.py`) sale de la base de datos de dpkg de la imagen: un paquete SPDX por paquete instalado, con versión, paquete fuente y purl `pkg:deb/ubuntu`. Las licencias van como `NOASSERTION`. Se valida con `pyspdxtools` (`python3-spdx-tools` de Ubuntu) en `tests/unit/sbom.sh`.

## Probar en VirtualBox

Ajustes comprobados por Liga el 2026-12-11 (VirtualBox en Windows):

- **Pantalla → Controlador gráfico: VBoxSVGA**, 128 MB de vídeo. Con **VMSVGA** la imagen se queda en la consola: el driver `vmwgfx` del núcleo 7.0 falla al cargar y no queda ningún dispositivo `/dev/dri` para SDDM (reproducido en QEMU con `-vga vmware`).
- 2 a 4 CPU y 4 GB de RAM. Sin aceleración 3D el escritorio se dibuja con la CPU y va lento.
- Si VirtualBox muestra la tortuga verde, Windows tiene Hyper-V activo y todo va mucho más lento.

El mensaje "Sin configuración de instalación desatendida" es normal: `nuxai-autoinstalar` solo actúa en las pruebas automáticas.

## Probar el arranque

```sh
scripts/build/test-iso-qemu.sh             # BIOS
NUXAI_SB=1 scripts/build/test-iso-qemu.sh  # UEFI con Secure Boot y llaves de Microsoft
```

La prueba pasa cuando aparece en la consola serie la línea del servicio `nuxai-marcador-arranque`, por ejemplo:

```text
NUXAI-BOOT-OK modo=live firmware=uefi secureboot=on tpm=no raiz=overlay cifrado=no zram=2047 ia=sin-modelo motor=parado grupo-ia=si
```

El servicio solo corre en máquinas virtuales (`ConditionVirtualization=vm`).

## IA en la imagen

La ISO trae el AI Gateway (`nuxai-ai-core`, [ADR 0021](../decisions/0021-arquitectura-del-ai-gateway.md)) y el motor llama.cpp bajo demanda ([ADR 0019](../decisions/0019-ciclo-de-vida-del-motor.md)), instalados por `distro/ia/instalar-ia.sh` (#123):

- El gateway se compila al construir la ISO con el `cargo` y `rustc` de Ubuntu 26.04 y `Cargo.lock`.
- Arrancan solos `nuxai-ai-core.service` y `nuxai-motor.socket`; `llama-server` solo corre mientras hay peticiones.
- La ISO **no lleva el modelo** (#70). Sin él, `/health` informa `engine_state: "sin-modelo"` y `/v1/chat/completions` responde 503 `model_not_installed`. El modelo va en `/var/lib/nuxai/modelos/` (ruta en `/etc/nuxai/motor.conf`).
- Para ponerlo ([ADR 0022](../decisions/0022-instalar-el-modelo-inicial.md)), desde una cuenta del grupo `nuxai` y sin `sudo`:

  ```sh
  nuxai-modelo instalar                  # descarga Qwen3.5 2B Q4_K_M (1,2 GB, Apache 2.0) de la revisión fijada
  nuxai-modelo instalar --desde ARCHIVO  # sin red, por ejemplo desde un pendrive
  nuxai-modelo estado
  ```

  El servicio `nuxai-modelo@.service` (usuario `nuxai-modelos`, sin root) solo acepta el archivo de `/usr/lib/nuxai/modelo-inicial.conf` y lo verifica por SHA-256 antes de dejarlo donde lo lee el motor.
- Pueden usar el gateway las cuentas del grupo `nuxai`: el usuario live (`nuxai-live`) y el que crea el instalador. Por eso el instalador rechaza nombres que ya existen en el sistema, como `nuxai`.
- RAM en reposo: solo el gateway (~4 MB de RSS medidos en #110). El motor no ocupa nada hasta la primera petición y se descarga tras `NUXAI_INACTIVIDAD`.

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

### Instalador gráfico (Calamares)

En la sesión live, el icono **Instalar Nuxai** (escritorio y menú Sistema) abre Calamares 3.3.14 con la configuración propia de `distro/installer/calamares/` (no la de Lubuntu, que usa dracut). Lo que cambia respecto de `nuxai-instalar`:

- "Cifrar el sistema" viene **marcado** y usa LUKS2; sin frase no se puede seguir.
- El esquema de particiones es el mismo (EFI 512 MiB si el equipo arranca con UEFI, `/boot` ext4 2 GiB sin cifrar, resto LUKS2 con btrfs y los mismos cuatro subvolúmenes). Diferencia: con BIOS, Calamares usa tabla MBR sin partición EFI; con UEFI, GPT sin partición de arranque BIOS. El sistema instalado arranca solo con el firmware con el que se instaló.
- Sin geolocalización, sin comprobación de internet y sin envío de registros: Calamares no abre conexiones.
- Los pasos finales (quitar lo de la imagen live, snapper sobre `@snapshots`, initramfs, GRUB con shim firmado) los hace `/usr/lib/nuxai/nuxai-post-instalar`, el mismo script que usa `nuxai-instalar`.

La prueba de la configuración (esquemas del paquete, disco del ADR 0007, local-first y arranque de Calamares sin pantalla):

```sh
tests/unit/calamares-config.sh
```

La instalación completa con Calamares se prueba en QEMU como la desatendida, con `INSTALADOR=calamares` en la configuración por fw_cfg:

```sh
NUXAI_INSTALADOR=calamares tests/installation/instalar-iso-qemu.sh bios
```

`nuxai-autoinstalar` llama entonces a `/usr/lib/nuxai/calamares-desatendido`, que abre Calamares como root en un labwc sin pantalla y lo maneja por accesibilidad (AT-SPI, `python3-pyatspi`): elige "borrar disco", comprueba que el cifrado viene marcado, escribe la frase, el usuario y la contraseña, confirma la instalación y espera la página final. No cambia la configuración de Calamares. Con `CONSOLA_SERIE=1` en esa misma configuración, `nuxai-post-instalar` deja la consola en ttyS0 para que la prueba escriba la frase LUKS. El conductor solo existe en la imagen live y `nuxai-post-instalar` lo borra del sistema instalado.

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
