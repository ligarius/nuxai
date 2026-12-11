---
name: iso-qemu
description: Construir la ISO de Nuxai y probar que arranca en QEMU con un comando. Úsala cuando un cambio toque distro/, el arranque, el instalador o paquetes del sistema, o cuando pidan "probar la ISO".
---

# Construir y probar la ISO en QEMU

## Pasos

1. Construye la ISO:

   ```bash
   scripts/build/build-iso.sh
   ```

   Corre en un contenedor `ubuntu:26.04` con podman o docker y deja la ISO en `out/` (método del ADR 0007). Variables útiles: `NUXAI_CACHE=out/cache-apt` (reutiliza los `.deb` entre construcciones) y `NUXAI_MIRROR=http://archive.ubuntu.com/ubuntu` si `snapshot.ubuntu.com` va lento (la ISO deja de ser reproducible: dilo). Si falla, dilo y no sigas: no inventes una ISO ni un resultado.

2. Prueba el arranque (sin ventana, con la consola serie en `out/qemu-serial.log`):

   ```bash
   scripts/build/test-iso-qemu.sh                # ISO más reciente en out/
   scripts/build/test-iso-qemu.sh ruta/a.iso     # una ISO concreta
   NUXAI_UEFI=1 scripts/build/test-iso-qemu.sh   # con UEFI (OVMF)
   NUXAI_SB=1 scripts/build/test-iso-qemu.sh     # UEFI con Secure Boot (exige secureboot=on)
   NUXAI_RAM_MB=8192 scripts/build/test-iso-qemu.sh
   ```

   El script espera el texto `NUXAI-BOOT-OK` en la consola serie. Lo imprime el servicio `nuxai-marcador-arranque` cuando la sesión gráfica está en marcha, con el firmware, el estado de Secure Boot, el TPM y el tipo de raíz y de cifrado.

3. Si el cambio toca el instalador o el disco, prueba también la instalación desatendida:

   ```bash
   tests/installation/instalar-iso-qemu.sh bios
   tests/installation/instalar-iso-qemu.sh sb    # UEFI + Secure Boot + TPM
   ```

4. Prueba al menos dos configuraciones si el cambio afecta al arranque: BIOS con 4096 MB (perfil mínimo sin GPU) y UEFI.

## Cómo reportar

- Pega el comando exacto y las últimas líneas de la salida.
- Si falla, adjunta las últimas 40 líneas de `out/qemu-serial.log` y una hipótesis de la causa, marcada como hipótesis.
- Nunca digas que la ISO arranca si no ejecutaste el script en esta sesión.

## Requisitos

`qemu-system-x86` y, para UEFI, `ovmf`. Con `/dev/kvm` es mucho más rápido.
