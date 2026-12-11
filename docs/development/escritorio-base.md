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

El gestor de sesión es SDDM con el greeter en Wayland ([ADR 0010](../decisions/0010-gestor-de-sesion.md)), en `escritorio.list`.

## Configuración

`distro/<componente>/etc/` se copia tal cual a `/etc` con [`distro/aplicar-config.sh`](../../distro/aplicar-config.sh) (archivos de root, modo 0644):

```sh
sudo distro/aplicar-config.sh /          # sobre el sistema en uso
sudo distro/aplicar-config.sh /mnt/raiz  # sobre otra raíz
```

Contiene:

- `/etc/xdg/lxqt/session.conf`: la configuración por defecto de `lxqt-session` 2.3.0 con `compositor=labwc`. `startlxqtwayland` busca esa clave en `XDG_CONFIG_DIRS`; si no la encuentra, abre un asistente para elegir compositor en vez del escritorio. Cada usuario puede cambiarla en `~/.config/lxqt/session.conf`.
- `/etc/sddm.conf.d/10-nuxai.conf`: greeter de SDDM en Wayland con labwc (ADR 0010, probado en la [VM de desarrollo](dev-vm.md)).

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

## RAM en reposo y presión de memoria (#61, ADR 0018)

Medido el 2026-12-11 en el CI (workflow `Instalación`, PR #99): sistema instalado con LUKS2 y btrfs, VM con KVM, 4 GB y 2 CPU, sesión LXQt + labwc abierta con inicio automático y 120 s de reposo antes de medir. Hubo 5 arranques. Comando:

```sh
tests/installation/instalar-iso-qemu.sh bios
tests/performance/ram-vm.sh --presion bios
tests/performance/comprobar-presupuesto.sh out/ram-vm/resultado.txt
```

| Cifra (5 arranques) | Mediana | Máximo |
|---|---|---|
| RAM usada (`MemTotal - MemAvailable`) | 495 MiB | 502 MiB |
| Suma de PSS de todos los procesos | 293 MiB | 300 MiB |
| `memory.current` de `user.slice` (sesión, con caché de archivos) | 376 MiB | 425 MiB |
| `memory.current` de `system.slice` | 155 MiB | 157 MiB |

Proceso mayor: `labwc` con ~98 MiB de PSS. En la VM dibuja por software sobre la VGA emulada, así que en hardware con GPU la cifra puede cambiar. Le siguen `pcmanfm-qt` (21 MiB) y `lxqt-panel` (15 MiB). Una corrida local sin KVM dio lo mismo: 499 MiB usada y 299 MiB de PSS.

Presupuesto en `tests/performance/presupuestos.env`: la mediana más ~15 % (587 MiB usada, 352 MiB PSS). El workflow falla si se supera.

### Presión de memoria: sin swap y con zram

Un proceso reserva memoria anónima en bloques de 64 MiB hasta que el OOM del núcleo lo mata o salta la guardia: menos de 128 MiB entre RAM disponible y swap libre, o presión de memoria PSI "full avg10" por encima de 25 % (`tests/performance/presion-memoria.py`). Sin la guardia, sin swap, la VM llegó a quedarse más de 20 minutos reclamando páginas sin que el OOM actuara. zram se configura como lo deja systemd-zram-generator por defecto: la mitad de la RAM (1,9 GiB), compresor por defecto del núcleo (`lzo-rle`) y prioridad 100.

| Swap | Datos | Llegó a reservar | zram: datos → comprimidos | Escritorio |
|---|---|---|---|---|
| Ninguna | mixtos (~3:1) | 3520 MiB | — | vivo |
| Ninguna | aleatorios | 3456 MiB | — | vivo |
| zram 50 % | mixtos (~3:1) | 4928 MiB (+40 %) | 1954 → 516 MiB | vivo |
| zram 50 % | aleatorios | 3392 MiB (−64 MiB) | 1955 → 1947 MiB | vivo |

En los cuatro casos el OOM mató al proceso que reservaba (en 5 a 11 s, sin bloqueo) y labwc, lxqt-panel y sddm siguieron vivos con el mismo PID. zram no gasta nada en reposo, porque reserva memoria solo al usarse. Con datos comprimibles da un 40 % más de margen. Con datos que no se comprimen pierde un bloque de 64 MiB. Los pesos de un modelo cargado con `mmap` son memoria de archivo y no pasan por zram.

**Decisión (Liga, 2026-12-11):** el sistema lleva zram al 50 % de la RAM (tope 4 GiB) con `systemd-zram-generator` y su configuración por defecto, sin swap en disco. El marcador de arranque informa `zram=<MiB>` y `tests/installation/instalar-iso-qemu.sh` comprueba que esté activo. Como no hay swap en disco, nada de la memoria sale sin cifrar fuera de LUKS2.
