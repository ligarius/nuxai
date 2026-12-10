# VM de desarrollo con el escritorio de Nuxai

Sprint 1, tarea [#2](https://github.com/ligarius/nuxai/issues/2). Un comando crea desde cero una VM con Ubuntu 26.04 mínimo y el escritorio base de Nuxai (LXQt sobre labwc en Wayland), con UEFI, Secure Boot y TPM 2.0 virtual. No es la ISO (eso llega en el Sprint 3, ADR 0007).

## Requisitos

El entorno de [setup.md](setup.md) (`scripts/setup/dev-env.sh` instala también `cloud-image-utils`, `ubuntu-cloudimage-keyring`, `gpgv`, `openssh-client` y `curl`), unos 6 GB de disco y conexión a Internet para descargar la imagen y los paquetes. Con KVM tarda minutos; sin KVM funciona, pero puede tardar más de una hora.

## Uso

```sh
scripts/setup/create-dev-vm.sh                # crea la VM y la abre en una ventana
scripts/setup/create-dev-vm.sh --sin-ventana  # sin ventana, entra por SSH
scripts/setup/create-dev-vm.sh --prueba       # prueba automática (ver abajo)
```

Qué hace:

1. Descarga `SHA256SUMS` y su firma de <https://cloud-images.ubuntu.com/minimal/releases/resolute/release/>, verifica la firma con `/usr/share/keyrings/ubuntu-cloudimage-keyring.gpg` y descarga la imagen `ubuntu-26.04-minimal-cloudimg-amd64.img` solo si su suma no coincide.
2. Crea un disco nuevo de 30 GB encima de la imagen, una clave SSH y una contraseña aleatoria, y una semilla cloud-init con las listas de `distro/packages/` y los archivos de `distro/*/etc`.
3. Arranca QEMU. En el primer arranque cloud-init instala el escritorio, aparta la sesión X11 de LXQt (`dpkg-divert`), activa SDDM y reinicia en la pantalla de inicio.

Todo queda en `~/.cache/nuxai/vm/` (variable `NUXAI_VM_DIR`):

| Archivo | Para qué |
|---|---|
| `contrasena` | Contraseña del usuario `nuxai` (modo 0600) |
| `clave_ssh` | Clave para `ssh -i ~/.cache/nuxai/vm/clave_ssh -p 2222 nuxai@127.0.0.1` |
| `serie.log` | Consola serie de la VM |
| `disco.qcow2` | Disco de la VM; se crea de nuevo en cada ejecución |

SSH solo escucha en `127.0.0.1` del host y no acepta contraseñas. Otras variables: `NUXAI_RAM_MB` (4096), `NUXAI_CPUS` (2), `NUXAI_DISCO` (30G), `NUXAI_SSH_PUERTO` (2222).

En la pantalla de inicio, elige la sesión "LXQt (Wayland)" y entra con el usuario `nuxai`. En una terminal, `echo $XDG_SESSION_TYPE` debe devolver `wayland`.

## Prueba automática

`--prueba` arranca sin ventana con inicio de sesión automático en "LXQt (Wayland)", espera a que termine cloud-init y al reinicio, y comprueba por SSH, como el usuario `nuxai` y sin sudo:

- `sddm` activo;
- los servicios esenciales de [`distro/base/servicios.list`](../../distro/base/servicios.list) ([#31](https://github.com/ligarius/nuxai/issues/31)) con [`tests/integration/servicios-base.sh`](../../tests/integration/servicios-base.sh): NetworkManager, AppArmor, SDDM, PipeWire, WirePlumber y el portal activos, y nada escuchando fuera de loopback salvo el SSH de esta VM;
- `labwc`, `lxqt-session` y `lxqt-panel` corriendo como `nuxai`;
- la sesión de logind es de tipo `wayland` y la sesión tiene `XDG_SESSION_TYPE=wayland`;
- el panel no usa el plugin Qt `xcb`;
- no existe la sesión X11 de LXQt ni corre Xorg;
- sin el inicio automático, SDDM muestra el greeter con labwc como usuario `sddm`, sin Xorg (la prueba del ADR 0010).

Solo en `--prueba`, la VM lleva dos archivos más: `/etc/sddm.conf.d/90-nuxai-prueba.conf` (inicio automático) y `/etc/sudoers.d/90-nuxai-prueba`, que deja a `nuxai` ejecutar sin contraseña únicamente el borrado de ese archivo y `systemctl restart sddm.service`.

Al terminar apaga la VM. El tiempo máximo es `NUXAI_ESPERA_MIN` (30 minutos con KVM, 180 sin KVM).

La semilla cloud-init se prueba aparte, sin VM, en el CI: `tests/unit/semilla-cloud-init.sh`.

## Gestor de sesión

SDDM con el greeter en Wayland y labwc como compositor, según el [ADR 0010](../decisions/0010-gestor-de-sesion.md) (aceptado). `--prueba` lo comprueba en cada ejecución.
