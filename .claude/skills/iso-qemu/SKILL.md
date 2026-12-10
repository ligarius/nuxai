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

   Hasta que se acepte el ADR 0007 (issue #4, Sprint 3) este script sale con código 2 a propósito. Si eso pasa, dilo y no sigas: no inventes una ISO ni un resultado.

2. Prueba el arranque (sin ventana, con la consola serie en `out/qemu-serial.log`):

   ```bash
   scripts/build/test-iso-qemu.sh                # ISO más reciente en out/
   scripts/build/test-iso-qemu.sh ruta/a.iso     # una ISO concreta
   NUXAI_UEFI=1 scripts/build/test-iso-qemu.sh   # con UEFI (OVMF)
   NUXAI_RAM_MB=8192 scripts/build/test-iso-qemu.sh
   ```

   El script espera el texto `NUXAI-BOOT-OK` en la consola serie. La ISO debe imprimirlo cuando el sistema terminó de arrancar.

3. Prueba al menos dos configuraciones si el cambio afecta al arranque: BIOS con 4096 MB (perfil mínimo sin GPU) y UEFI.

## Cómo reportar

- Pega el comando exacto y las últimas líneas de la salida.
- Si falla, adjunta las últimas 40 líneas de `out/qemu-serial.log` y una hipótesis de la causa, marcada como hipótesis.
- Nunca digas que la ISO arranca si no ejecutaste el script en esta sesión.

## Requisitos

`qemu-system-x86` y, para UEFI, `ovmf`. Con `/dev/kvm` es mucho más rápido.
