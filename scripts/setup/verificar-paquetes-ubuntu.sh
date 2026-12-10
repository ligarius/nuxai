#!/usr/bin/env bash
# Comprueba qué versión de cada paquete ofrece una versión de Ubuntu,
# usando su imagen oficial de contenedor. No modifica el host.
#
# Uso: scripts/setup/verificar-paquetes-ubuntu.sh [imagen] [paquete...]
#   imagen:   por defecto ubuntu:26.04
#   paquetes: por defecto, la lista del ADR 0006
set -euo pipefail

imagen="${1:-ubuntu:26.04}"
shift || true

if [ "$#" -eq 0 ]; then
  set -- lxqt lxqt-core lxqt-session lxqt-wayland-session labwc \
    sddm lightdm greetd \
    xdg-desktop-portal xdg-desktop-portal-wlr xdg-desktop-portal-lxqt \
    pipewire wireplumber \
    ollama llama.cpp podman \
    apparmor cryptsetup shim-signed systemd-boot \
    calamares calamares-settings-lubuntu lubuntu-desktop \
    snapper btrfs-progs zfsutils-linux \
    qemu-system-x86 ovmf swtpm shellcheck
fi

motor=""
for m in podman docker; do
  if command -v "$m" >/dev/null 2>&1; then motor="$m"; break; fi
done
if [ -z "$motor" ]; then
  echo "Error: hace falta podman o docker." >&2
  exit 1
fi

# El script interno se pasa por stdin para no montar nada del host.
"$motor" run --rm -i "$imagen" bash -s -- "$@" <<'INTERNO'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null
. /etc/os-release
echo "# $PRETTY_NAME ($VERSION_CODENAME)"
printf '%-30s %-42s %s\n' PAQUETE VERSION SECCION
for p in "$@"; do
  v=$(apt-cache policy "$p" 2>/dev/null | awk '/Candidate:/{print $2}' || true)
  if [ -z "$v" ] || [ "$v" = "(none)" ]; then v=NO_DISPONIBLE; fi
  s=$(apt-cache show "$p" 2>/dev/null | awk -F': ' '/^Section:/{print $2; exit}' || true)
  printf '%-30s %-42s %s\n' "$p" "$v" "${s:--}"
done
INTERNO
