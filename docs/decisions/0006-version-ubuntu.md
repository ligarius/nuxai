# ADR 0006: Ubuntu 26.04 LTS como versión base

- Estado: propuesto
- Fecha: 2026-12-10
- Issue: #1

## Contexto

El ADR 0001 eligió Ubuntu LTS como base, con 26.04 como propuesta. Falta fijar la
versión exacta y comprobar que sus repositorios traen lo que necesita el MVP:
escritorio LXQt sobre labwc (ADR 0002), portales de Wayland, audio, cifrado,
contenedores, instalador y runtimes de IA (entonces el ADR 0004, hoy reemplazado por el ADR 0009).

## Decisión

Nuxai se basa en **Ubuntu 26.04 LTS "Resolute Raccoon"** (serie `resolute`),
arquitectura x86-64 (amd64).

Fechas de soporte, tomadas de `distro-info-data` 2026.10.12 dentro de la imagen
`ubuntu:26.04`:

| Hito | Fecha |
|---|---|
| Publicación | 2026-04-23 |
| Fin de soporte estándar | 2031-05-29 |
| Fin de ESM (Ubuntu Pro) | 2036-04-23 |
| Fin de Legacy | 2041-04-30 |

Ubuntu 24.04 LTS acaba su soporte estándar el 2029-05-31, dos años antes, por
eso se descarta como base.

## Paquetes verificados

Verificado el 2026-12-10 sobre Ubuntu 26.04.1 LTS (imagen `ubuntu:26.04`,
digest `sha256:a8417def3fc37c2d8cf513fe69ef871d415a45a27847779fae461c5047710edd`),
arquitectura amd64.

| Necesidad | Paquete | Versión candidata | Sección |
|---|---|---|---|
| Escritorio | `lxqt` | 32ubuntu2 | universe/metapackages |
| Escritorio | `lxqt-core` | 32ubuntu2 | universe/metapackages |
| Escritorio | `lxqt-session` | 2.3.0-0ubuntu1 | universe/x11 |
| Sesión Wayland de LXQt | `lxqt-wayland-session` | 0.3.1-0ubuntu1 | universe/x11 |
| Compositor | `labwc` | 0.9.3-1 | universe/x11 |
| Gestor de sesión | `sddm` | 0.21.0+git20250502.4fe234b-2ubuntu3 | universe/kde |
| Gestor de sesión (alternativa) | `lightdm` | 1.32.0-6ubuntu4 | universe/x11 |
| Gestor de sesión (alternativa) | `greetd` | 0.10.3-5 | universe/misc |
| Portales | `xdg-desktop-portal` | 1.21.1+ds-1ubuntu3.1 | admin (main) |
| Portales | `xdg-desktop-portal-wlr` | 0.8.1-1 | universe/x11 |
| Portales | `xdg-desktop-portal-lxqt` | 1.3.0-0ubuntu1 | universe/libs |
| Audio | `pipewire` | 1.6.2-1ubuntu1.3 | libs (main) |
| Audio | `wireplumber` | 0.5.13-1ubuntu1.1 | video (main) |
| Runtime de IA | `ollama` | **no disponible** | — |
| Runtime de IA (alternativa) | `llama.cpp` | 8681+dfsg-1 | universe/science |
| Contenedores | `podman` | 5.7.0+ds2-3build1 | universe/admin |
| Seguridad | `apparmor` | 5.0.2-0ubuntu1~26.04.1 | admin (main) |
| Cifrado | `cryptsetup` | 2:2.8.4-1ubuntu4 | admin (main) |
| Arranque seguro | `shim-signed` | 1.59+15.8-0ubuntu2 | utils (main) |
| Arranque | `systemd-boot` | 259.9-0ubuntu0.1 | universe/admin |
| Instalador | `calamares` | 3.3.14-0ubuntu25.26.04.1 | universe/utils |
| Instalador | `calamares-settings-lubuntu` | 1:26.04.12 | universe/devel |
| Referencia | `lubuntu-desktop` | 26.04.3 | universe/metapackages |
| Snapshots (decisión en Sprint 3) | `snapper` | 0.10.6-1.3 | universe/utils |
| Snapshots | `btrfs-progs` | 6.17.1-1build1 | admin (main) |
| Snapshots | `zfsutils-linux` | 2.4.1-1ubuntu5.1 | admin (main) |
| Desarrollo | `qemu-system-x86` | 1:10.2.1+ds-1ubuntu3.4 | misc (main) |
| Desarrollo | `ovmf` | 2025.11-3ubuntu7.4 | misc (main) |
| Desarrollo | `swtpm` | 0.10.1+ds-1ubuntu3 | misc (main) |
| Desarrollo | `shellcheck` | 0.11.0-2 | universe/devel |

Las versiones candidatas cambian con cada actualización de seguridad; la tabla es
una foto del día de la verificación. Lo que se fija es la serie (`resolute`), no
cada versión.

## Paquetes faltantes y alternativas

- **`ollama`** no está en los repositorios de Ubuntu 26.04. Alternativas, en
  orden de preferencia:
  1. Empaquetarlo en el repositorio APT propio de Nuxai a partir del archivo
     oficial `ollama-linux-amd64.tar.zst` (instalación manual documentada en
     <https://docs.ollama.com/linux>), comprobando su suma y con el servicio
     corriendo como usuario `ollama`, nunca como root (ADR 0005). Se decide en
     el sprint que integre el runtime.
  2. `llama.cpp`, que sí está en universe (8681+dfsg-1), como runtime alternativo
     ya previsto en el ADR 0004 (reemplazado por el ADR 0009, que lo hace el motor
     por defecto), útil también en equipos sin GPU.
  - Se descarta el instalador `curl | sh` de Ollama dentro de la imagen: no es
    reproducible ni verificable.

Ningún otro paquete de la lista falta.

## Consecuencias

- La mayoría del escritorio (LXQt, labwc, portales, Calamares, SDDM, podman)
  está en **universe**. Canonical solo da parches de seguridad de universe
  dentro de Ubuntu Pro (ESM Apps). Nuxai tendrá que seguir los avisos de
  seguridad de esos paquetes y, si hace falta, reconstruirlos en su repositorio
  APT. Esto entra en la puerta de seguridad de cada fase.
- `lxqt-wayland-session` está en 0.3.1: la sesión Wayland de LXQt es reciente.
  El Sprint 1 debe probarla en la VM antes de construir encima.
- Lubuntu 26.04 ya combina LXQt, SDDM y Calamares, así que sirve de referencia
  para la imagen y el instalador.
- La migración a la siguiente LTS (28.04) se planificará antes del fin del
  soporte estándar (2031-05-29).

## Alternativas consideradas

- **Ubuntu 24.04 LTS**: más probada, pero termina su soporte estándar en 2029,
  trae LXQt 1.4 (`lxqt-session` 1.4.0-0ubuntu6) y labwc 0.7.1, y no tiene
  `lxqt-wayland-session`, así que no ofrece la sesión LXQt sobre Wayland
  (verificado con el mismo script sobre `ubuntu:24.04`, 24.04.5 LTS).
- **Ubuntu no LTS (26.10)**: soporte de 9 meses, incompatible con una distro de
  escritorio estable.

## Cómo reproducir la verificación

Requiere podman o docker en el host:

```sh
scripts/setup/verificar-paquetes-ubuntu.sh ubuntu:26.04
```

Fechas de soporte:

```sh
docker run --rm ubuntu:26.04 bash -c \
  'apt-get update -qq && apt-get install -y -qq distro-info-data >/dev/null &&
   grep -E "^version|resolute" /usr/share/distro-info/ubuntu.csv'
```
