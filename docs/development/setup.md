# Preparar el entorno de desarrollo

Esta guía deja un equipo listo para desarrollar Nuxai y probar imágenes en máquinas virtuales con UEFI, Secure Boot y TPM 2.0. La VM con escritorio llega en el Sprint 1; aquí solo se prepara el host y se comprueba que una VM vacía arranca.

## Requisitos

- Ubuntu 24.04 LTS o 26.04 LTS en x86-64 (la base de Nuxai es 26.04, ver [ADR 0006](../decisions/0006-version-ubuntu.md)).
- Un usuario con `sudo` (solo se usa para `apt-get`).
- Virtualización activada en la BIOS/UEFI (Intel VT-x o AMD-V) para tener KVM. Sin KVM todo funciona, pero las VM van mucho más lentas.
- Unos 2 GB libres de disco.

## 1. Clonar el repositorio

```sh
git clone https://github.com/ligarius/nuxai.git
cd nuxai
```

## 2. Instalar las herramientas

```sh
scripts/setup/dev-env.sh
```

El script:

1. Comprueba que el host es Ubuntu 24.04 o 26.04.
2. Instala solo los paquetes que falten, todos desde los repositorios de Ubuntu: `git`, `gh`, `shellcheck`, `qemu-system-x86`, `qemu-utils`, `ovmf`, `swtpm`, `swtpm-tools` y `cpu-checker`.
3. Verifica que existen los comandos y el firmware UEFI con Secure Boot (`/usr/share/OVMF/OVMF_CODE_4M.secboot.fd` y `/usr/share/OVMF/OVMF_VARS_4M.ms.fd`).
4. Dice si KVM está disponible para tu usuario.

Se puede ejecutar las veces que quieras: si todo está instalado no cambia nada. Para comprobar sin instalar:

```sh
scripts/setup/dev-env.sh --check
```

### Acceso a KVM

Si el script avisa de que `/dev/kvm` existe pero no tienes acceso, añade tu usuario al grupo `kvm` y vuelve a iniciar sesión:

```sh
sudo usermod -aG kvm "$USER"
```

El script no lo hace solo para no cambiar grupos sin que lo decidas. Para saber si el procesador admite KVM: `kvm-ok`.

## 3. Arrancar una VM vacía con UEFI y TPM

```sh
scripts/setup/vm-vacia.sh        # 60 segundos por defecto
scripts/setup/vm-vacia.sh 30     # o los que indiques
```

Arranca, sin ventana y sin red, una VM `q35` con firmware OVMF con Secure Boot y las claves de Microsoft, un TPM 2.0 virtual (`swtpm`) y un disco vacío de 8 GB. Como no hay sistema, el firmware no encuentra nada que arrancar y la VM se apaga al agotar el tiempo. El script da por buena la prueba si:

- el firmware escribe en la consola serie (líneas `BdsDxe: ...`), y
- el firmware envía al TPM el comando `TPM2_Startup`.

Salida esperada (con KVM pone `kvm` en lugar de `tcg`):

```text
[vm-vacia] arrancando (tcg), máximo 40s...
[vm-vacia] qemu terminó con código 124 (124 = se agotó el tiempo, lo normal sin sistema)
----- salida serie (sin códigos de terminal) -----
BdsDxe: failed to load Boot0002 "UEFI Misc Device" from PciRoot(0x0)/Pci(0x2,0x0): Not Found
BdsDxe: No bootable option or device was found.
BdsDxe: Press any key to enter the Boot Manager Menu.
---------------------------------------------------
[vm-vacia] OK: el firmware UEFI arrancó
[vm-vacia] OK: el firmware inicializó el TPM 2.0 virtual
```

Todo se crea en un directorio temporal que se borra al terminar. No necesita root.

## Problemas frecuentes

| Síntoma | Causa probable | Solución |
|---|---|---|
| `host no soportado` | No es Ubuntu 24.04 ni 26.04 | Usa una de esas versiones, aunque sea en una VM |
| `KVM no disponible` | Virtualización desactivada o estás dentro de otra VM | Actívala en la BIOS o activa la virtualización anidada |
| `no se encuentra el firmware UEFI` | Falta el paquete `ovmf` | Vuelve a ejecutar `scripts/setup/dev-env.sh` |
| La VM no termina nunca | Se lanzó `qemu` a mano sin `timeout` | Usa el script o cierra con `Ctrl+A X` si usas `-nographic` |

## Siguiente paso

Cuando exista la ISO (Sprint 3), `scripts/build/test-iso-qemu.sh` la arranca en QEMU con estas mismas herramientas.
