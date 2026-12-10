# Escritorio base: paquetes, configuración y prueba de sesión

Sprint 1, tarea [#29](https://github.com/ligarius/nuxai/issues/29). Define qué se instala sobre Ubuntu 26.04 LTS ([ADR 0006](../decisions/0006-version-ubuntu.md)) para tener LXQt sobre labwc en Wayland ([ADR 0002](../decisions/0002-escritorio-lxqt-labwc.md)), y cómo se prueba.

## Paquetes

| Lista | Contenido |
|---|---|
| [`distro/packages/base.list`](../../distro/packages/base.list) | Sistema mínimo: `ubuntu-minimal`, red, D-Bus de sesión, polkit, AppArmor |
| [`distro/packages/escritorio.list`](../../distro/packages/escritorio.list) | LXQt, labwc, Qt en Wayland, portales, PipeWire, tipografías |

Se instalan con `--no-install-recommends`, así que todo lo necesario está escrito en la lista. Dos paquetes que no son evidentes y que la prueba detectó:

- `lxqt-core`: `lxqt-wayland-session` no depende del panel ni del resto de módulos; sin él la sesión arranca vacía.
- `qt6-wayland`: sin él las apps Qt 6 (panel incluido) corren en X11 sobre Xwayland y el panel usa el backend `xcb`.

El gestor de sesión (pantalla de inicio) se decide en el ADR 0010 ([#30](https://github.com/ligarius/nuxai/issues/30)) y todavía no está en las listas.

## Configuración

`distro/<componente>/etc/` se copia tal cual a `/etc` con [`distro/aplicar-config.sh`](../../distro/aplicar-config.sh) (archivos de root, modo 0644):

```sh
sudo distro/aplicar-config.sh /          # sobre el sistema en uso
sudo distro/aplicar-config.sh /mnt/raiz  # sobre otra raíz
```

Contiene:

- `/etc/xdg/lxqt/session.conf`: la configuración por defecto de `lxqt-session` 2.3.0 con `compositor=labwc`. `startlxqtwayland` busca esa clave en `XDG_CONFIG_DIRS`; si no la encuentra, abre un asistente para elegir compositor en vez del escritorio. Cada usuario puede cambiarla en `~/.config/lxqt/session.conf`.
- `/etc/sddm.conf.d/10-nuxai.conf`: greeter de SDDM en Wayland con labwc (propuesta del ADR 0010, se prueba en la [VM de desarrollo](dev-vm.md)).

La sesión se inicia con `startlxqtwayland` (entrada "LXQt (Wayland)" en `/usr/share/wayland-sessions/lxqt-wayland.desktop`). Al primer inicio copia la configuración de labwc de LXQt a `~/.config/labwc/`.

## Prueba de sesión sin pantalla

```sh
tests/integration/sesion-wayland-headless.sh
```

Requiere podman o docker; no necesita KVM, GPU ni pantalla. En un contenedor `ubuntu:26.04` instala las dos listas, aplica la configuración y arranca `startlxqtwayland` como usuario sin privilegios con el backend headless de wlroots (`WLR_BACKENDS=headless`, `WLR_RENDERER=pixman`). Comprueba que:

1. `labwc`, `lxqt-session` y `lxqt-panel` corren como ese usuario y no como root;
2. no se abre el asistente de primer inicio;
3. el panel usa el backend `wlroots` y no carga el plugin Qt `xcb`;
4. el panel tiene `XDG_SESSION_TYPE=wayland`;
5. labwc expone una salida (`wlr-randr`).

Tarda unos 2 minutos, casi todo en instalar paquetes. Corre en el CI en cada PR (job "Sesión Wayland (contenedor)"). Variables: `NUXAI_MOTOR`, `NUXAI_IMAGEN`, `NUXAI_ESPERA_S` y `NUXAI_CONSERVAR=1` para dejar el contenedor vivo y depurar (el registro de la sesión queda en `/tmp/sesion.log`).

### Qué no prueba

El contenedor no tiene systemd, logind, udev, GPU ni entrada real. Por eso no cubre el gestor de sesión, la entrada de teclado y ratón, la aceleración gráfica, el audio ni los avisos de polkit, UPower o logind que aparecen en el registro. Eso se prueba en la VM de desarrollo ([#2](https://github.com/ligarius/nuxai/issues/2)).
