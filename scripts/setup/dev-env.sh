#!/usr/bin/env bash
# Prepara un host Ubuntu 24.04 o 26.04 para desarrollar Nuxai.
# Idempotente: solo instala lo que falta. Pide sudo solo para apt.
#
# Uso:
#   scripts/setup/dev-env.sh            instala lo que falta y verifica
#   scripts/setup/dev-env.sh --check    solo verifica, no instala nada
set -euo pipefail

PAQUETES=(
  git gh shellcheck
  qemu-system-x86 qemu-utils ovmf
  swtpm swtpm-tools
  cpu-checker
  cloud-image-utils ubuntu-cloudimage-keyring gpgv openssh-client curl
)
FIRMWARE_CODE=/usr/share/OVMF/OVMF_CODE_4M.secboot.fd
FIRMWARE_VARS=/usr/share/OVMF/OVMF_VARS_4M.ms.fd

solo_verificar=0
case "${1:-}" in
  --check) solo_verificar=1 ;;
  "") ;;
  -h | --help) sed -n '2,8p' "$0"; exit 0 ;;
  *) echo "Opción desconocida: $1" >&2; exit 2 ;;
esac

info() { printf '[dev-env] %s\n' "$*"; }
fallo() { printf '[dev-env] ERROR: %s\n' "$*" >&2; }

# 1. Sistema soportado
if [ ! -r /etc/os-release ]; then
  fallo "no encuentro /etc/os-release"; exit 1
fi
# shellcheck disable=SC1091
. /etc/os-release
if [ "${ID:-}" != "ubuntu" ]; then
  fallo "host no soportado: ${PRETTY_NAME:-desconocido}. Se necesita Ubuntu 24.04 o 26.04."
  exit 1
fi
case "${VERSION_ID:-}" in
  24.04 | 26.04) info "host: $PRETTY_NAME" ;;
  *) fallo "versión no soportada: $VERSION_ID. Se necesita Ubuntu 24.04 o 26.04."; exit 1 ;;
esac

# 2. Paquetes
faltan=()
for p in "${PAQUETES[@]}"; do
  estado_pkg="$(dpkg-query -W -f='${Status}' "$p" 2>/dev/null || true)"
  if [ "$estado_pkg" != "install ok installed" ]; then
    faltan+=("$p")
  fi
done

if [ "${#faltan[@]}" -eq 0 ]; then
  info "todos los paquetes están instalados"
elif [ "$solo_verificar" -eq 1 ]; then
  fallo "faltan paquetes: ${faltan[*]}"
  exit 1
else
  info "instalando: ${faltan[*]}"
  sudo_cmd=()
  if [ "$(id -u)" -ne 0 ]; then sudo_cmd=(sudo); fi
  "${sudo_cmd[@]}" apt-get update -qq
  "${sudo_cmd[@]}" env DEBIAN_FRONTEND=noninteractive \
    apt-get install -y -qq --no-install-recommends "${faltan[@]}"
fi

# 3. Verificaciones
estado=0
for b in git gh shellcheck qemu-system-x86_64 qemu-img swtpm cloud-localds gpgv ssh curl; do
  if ! command -v "$b" >/dev/null 2>&1; then
    fallo "no se encuentra el comando $b"; estado=1
  fi
done
for f in "$FIRMWARE_CODE" "$FIRMWARE_VARS"; do
  if [ ! -r "$f" ]; then
    fallo "no se encuentra el firmware UEFI $f"; estado=1
  fi
done

# 4. KVM: aviso, no error. Sin KVM las VM funcionan, pero muy lentas.
if [ -e /dev/kvm ] && [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
  info "KVM disponible"
elif [ -e /dev/kvm ]; then
  info "AVISO: /dev/kvm existe pero tu usuario no tiene acceso."
  info "       Ejecuta: sudo usermod -aG kvm \"\$USER\" y vuelve a iniciar sesión."
else
  info "AVISO: KVM no disponible (¿virtualización desactivada en la BIOS o estás en una VM?)."
  info "       Las VM funcionarán con emulación (TCG), mucho más lentas."
fi

if [ "$estado" -ne 0 ]; then
  fallo "el entorno no está completo"
  exit 1
fi
info "entorno listo"
