# ADR 0007: Construcción de la ISO, sistema de archivos y snapshots

- Estado: aceptado (2026-12-10, Liga)
- Fecha: 2026-12-10
- Issue: #4

## Contexto

El Sprint 3 (H1) entrega la primera ISO instalable. Su criterio de aceptación: instalar sin intervención en una VM limpia con BIOS y con UEFI + Secure Boot + TPM, con LUKS2; snapshot antes de actualizar y vuelta atrás probados; ISO reproducible en el CI y firmada. El ADR 0003 eligió APT con snapshots para el MVP, sin decir con qué sistema de archivos ni con qué herramienta.

Restricciones:

- Solo paquetes de Ubuntu 26.04 "resolute" (ADR 0006).
- Secure Boot sin pedir al usuario que enrole llaves: la ISO tiene que arrancar con el shim firmado por Microsoft y el GRUB firmado por Canonical.
- Construcción en el CI, en un contenedor, sin infraestructura de Launchpad.
- Instalador gráfico para personas y modo desatendido para el CI.

Todo lo que sigue se comprobó el 2026-12-10 en el contenedor `ubuntu:26.04` (Ubuntu 26.04.1 LTS) con `apt-cache policy`, `dpkg -L` y la lectura del código de cada paquete.

| Paquete | Versión en 26.04 |
|---|---|
| `mkosi` | 26-3 (universe) |
| `livecd-rootfs` | 26.04.37 |
| `live-build` | 3.0~a57-1ubuntu54 |
| `mmdebstrap` | 1.5.7-3 (universe) |
| `casper` | 26.04.2 |
| `calamares` | 3.3.14-0ubuntu25.26.04.1 (universe) |
| `calamares-settings-lubuntu` | 1:26.04.12 (universe) |
| `shim-signed` | 1.59+15.8-0ubuntu2 |
| `grub-efi-amd64-signed` | 1.215+2.14-2ubuntu1 |
| `xorriso` | 1:1.5.6-1.1ubuntu4 |
| `snapper` | 0.10.6-1.3 (universe) |
| `btrfs-progs` | 6.17.1-1build1 |
| `cryptsetup` | 2:2.8.4-1ubuntu4 |

## Opciones para construir la ISO

| Criterio | mkosi 26 | livecd-rootfs + live-build (Ubuntu) | Script propio: mmdebstrap + casper + xorriso |
|---|---|---|---|
| Genera una ISO | No. `OutputFormat` admite `confext`, `cpio`, `directory`, `disk`, `esp`, `none`, `portable`, `sysext`, `tar`, `uki`, `oci` y `addon`; no hay ISO (código de `mkosi/config.py`) | Sí. Desde 26.04 trae `isobuilder`, que arma la ISO con xorriso | Sí, con las mismas opciones de xorriso que usa `isobuilder` |
| Modo live + instalador | No: produce imágenes de disco, no un sistema live con casper | Sí, es lo que usan Lubuntu y Kubuntu | Sí: casper (live) + Calamares (instalador) |
| Secure Boot sin enrolar llaves | No directamente: `Bootloader=grub-signed` encadena UKIs, que el GRUB firmado de Canonical no acepta si no están firmados con una llave enrolada (MOK); `SecureBoot=` firma con llaves propias | Sí: shim y GRUB firmados de los paquetes | Sí: copia `shimx64.efi.signed.latest` y `gcdx64.efi.signed` de los paquetes de la misma instantánea |
| Soporte de Ubuntu LTS | Sí (universe) | Sí, oficial | Sí, todo sale de main/universe |
| Uso en el CI | Bueno | Malo: atado a los sabores oficiales (`PROJECT=lubuntu`, semillas de germinate, `build-livefs`); un sabor nuevo obliga a mantener un fork de livecd-rootfs | Bueno: un script de shell en un contenedor `--privileged` |
| Reproducibilidad | Buena | Pensada para Launchpad | Paquetes fijados por instantánea de `snapshot.ubuntu.com`; `SOURCE_DATE_EPOCH` para squashfs y xorriso |
| Camino a imágenes inmutables | El mejor (UKI, sysext, particiones verity) | No | Se puede pasar a mkosi más adelante para la imagen del sistema instalado, sin cambiar la ISO |
| Mantenimiento | Bajo | Alto (fork) | Medio: unas 150 líneas de shell propias |

## Decisión

### 1. ISO con un script propio

`scripts/build/build-iso.sh` lanza `distro/image-build/construir-iso.sh` en un contenedor `ubuntu:26.04`:

1. `mmdebstrap` crea la raíz con las listas de `distro/packages/` y `distro/image-build/live.list`, desde una instantánea fija de `snapshot.ubuntu.com` (`NUXAI_SNAPSHOT`). Misma instantánea, mismos paquetes.
2. Se aplica la configuración de `distro/` con `distro/aplicar-config.sh`, igual que en la VM de desarrollo.
3. casper arranca el sistema live desde `casper/filesystem.squashfs`.
4. Arranque híbrido BIOS + UEFI con el shim de Microsoft y el GRUB de Canonical, ambos firmados y tomados de los `.deb` de la misma instantánea; opciones de xorriso iguales a las del `isobuilder` de livecd-rootfs 26.04.
5. Salida: `out/nuxai-<versión>-amd64.iso`, su `.sha256` y la lista de paquetes (`.manifest`).

La firma de la ISO con llave en hardware y la prueba de reproducibilidad bit a bit también son del Sprint 3 (criterio de aceptación del roadmap), pero van en su propia tarea (#63, ADR 0017), no en esta.

### 2. Instalador: Calamares con la configuración de Lubuntu como base

- Calamares 3.3.14 de Ubuntu, con configuración propia en `distro/installer/`.
- Cifrado por defecto con `luksGeneration: luks2` y una partición `/boot` ext4 sin cifrar. Es lo que hace Lubuntu 26.04 (`partitionLayout` con `noEncrypt: true` para `/boot`). Motivo: el GRUB firmado no abre de forma fiable LUKS2 con Argon2id, y un `/boot` cifrado dentro de LUKS2 deja el sistema sin arrancar con Secure Boot ([hilo en Ubuntu Discourse](https://discourse.ubuntu.com/t/fixing-a-broken-fde-encrypted-boot-on-k-ubuntu-26-04/82326)). Con `/boot` aparte, el initramfs desbloquea la raíz con cryptsetup.
- Modo desatendido para el CI: se decide en la tarea de instalación automática (Calamares no tiene un modo sin interfaz documentado). Si no hay forma fiable, la instalación del CI usa los mismos pasos que Calamares desde un script y se documenta la diferencia.

### 3. Sistema de archivos: btrfs sobre LUKS2, con snapper

- Raíz en btrfs dentro de LUKS2, con subvolúmenes `@` (raíz), `@home`, `@snapshots` (montado en `/.snapshots`) y `@var_log`. Así una vuelta atrás no toca los datos del usuario ni los registros.
- `snapper` con la configuración `root`. El paquete trae `/etc/apt/apt.conf.d/80snapper`, que crea un snapshot antes y otro después de cada operación de APT.
- Vuelta atrás: un comando de Nuxai (`nuxai-rollback`) crea un snapshot escribible del snapshot elegido (los de snapper son de solo lectura), lo deja como el nuevo `@` (renombrando subvolúmenes desde la raíz de btrfs) y pide reiniciar. Ubuntu monta la raíz con `rootflags=subvol=@`, así que basta con cambiar qué subvolumen se llama `@`. La prueba de rollback se escribe antes de implementarlo.
- `/boot` queda fuera de los snapshots (está en ext4 sin cifrar). Riesgo: tras volver atrás, el núcleo más nuevo de `/boot` puede no tener sus módulos en la raíz restaurada. Mitigación a probar: el comando de vuelta atrás deja como entrada por defecto de GRUB el núcleo cuyos módulos existen en el snapshot.

## Consecuencias

- La ISO se construye igual en el CI y en cualquier equipo con podman o docker.
- Mantener nuestro script significa seguir los cambios de casper y de los nombres de archivos de shim y GRUB en cada versión de Ubuntu. Se mitiga con la prueba de arranque en QEMU en cada PR (issue #7).
- Las imágenes inmutables (mkosi, UKI, sysext) quedan para después del MVP, como dice el ADR 0003.
- El modelo de amenazas suma el riesgo de `/boot` sin cifrar (núcleo e initrd manipulables con acceso físico). Secure Boot verifica el núcleo pero no el initrd; medir el arranque con el TPM se evalúa en una tarea aparte.

## Alternativas consideradas

- **mkosi**: descartado para la ISO porque no la genera y su Secure Boot pide llaves propias. Buena opción futura para imágenes inmutables.
- **livecd-rootfs + live-build**: descartado porque está atado a los sabores oficiales de Ubuntu y a Launchpad.
- **ext4 + Timeshift** (`timeshift` 25.12.4-1 está en universe): más simple de explicar, pero sus snapshots en ext4 son copias con rsync, lentas y grandes; con btrfs Timeshift usa la misma idea de subvolúmenes que snapper.
- **ZFS**: el núcleo de Ubuntu trae el módulo, pero la licencia CDDL choca con la GPL-3.0 de Nuxai (ADR 0008) y suma complejidad.

## Referencias

- ADR 0003, 0005, 0006 y 0008.
- Código de `isobuilder` en `/usr/share/livecd-rootfs/live-build/isobuilder/` del paquete `livecd-rootfs` 26.04.37.
- Manual de mkosi 26: opciones `Bootloader=`, `ShimBootloader=` y `SecureBoot=` (`mkosi/resources/man/mkosi.1.md`).
- Configuración de Calamares de Lubuntu: `/etc/calamares/modules/partition.conf` del paquete `calamares-settings-lubuntu` 1:26.04.12.
