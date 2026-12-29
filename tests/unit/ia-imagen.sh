#!/usr/bin/env bash
# El gateway y el motor de IA se instalan en la imagen como espera la distro
# (#123): binario, unidades, sysusers, configuración, carpeta de modelos y
# unidades habilitadas (gateway y socket del motor; el motor no arranca solo).
# El drop-in de la imagen no debilita la unidad del gateway.
# No necesita root: instala sobre una carpeta temporal con un binario falso.
# Uso: tests/unit/ia-imagen.sh
set -euo pipefail

raiz_repo="$(cd "$(dirname "$0")/../.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fallos=0
falla() { echo "[ia-imagen] FALLA: $*"; fallos=$((fallos + 1)); }

printf '#!/bin/sh\nexit 0\n' >"$tmp/nuxai-ai-core"
chmod 0755 "$tmp/nuxai-ai-core"
raiz="$tmp/raiz"
mkdir -p "$raiz"
"$raiz_repo/distro/ia/instalar-ia.sh" "$raiz" "$tmp/nuxai-ai-core" >/dev/null

modo() { stat -c %a "$1" 2>/dev/null || echo falta; }
esperar() { # $1 ruta, $2 modo
  [ "$(modo "$raiz$1")" = "$2" ] || falla "$1: modo $(modo "$raiz$1"), se esperaba $2"
}
esperar /usr/libexec/nuxai/nuxai-ai-core 755
esperar /usr/lib/sysusers.d/nuxai.conf 644
for u in nuxai.slice nuxai-apparmor.service nuxai-ai-core.service nuxai-motor.socket nuxai-motor.service nuxai-motor-proxy.service; do
  esperar "/usr/lib/systemd/system/$u" 644
done
# Perfiles AppArmor: sin ellos las unidades no arrancan.
for p in nuxai-ai-core nuxai-motor nuxai-motor-proxy nuxai-modelo; do
  esperar "/etc/apparmor.d/$p" 644
done
# Instalador del modelo inicial (ADR 0022, #124).
esperar /usr/libexec/nuxai/nuxai-modelo 755
[ "$(readlink "$raiz/usr/bin/nuxai-modelo" || true)" = /usr/libexec/nuxai/nuxai-modelo ] \
  || falla "/usr/bin/nuxai-modelo no apunta a /usr/libexec/nuxai/nuxai-modelo"
for u in nuxai-modelo.socket nuxai-modelo@.service; do
  esperar "/usr/lib/systemd/system/$u" 644
done
esperar /usr/lib/nuxai/modelo-inicial.conf 644
a="$(sed -n 's/^NUXAI_MODELO=.*\///p' "$raiz/etc/nuxai/motor.conf" 2>/dev/null)"
b="$(sed -n 's/^ARCHIVO=//p' "$raiz/usr/lib/nuxai/modelo-inicial.conf" 2>/dev/null)"
if [ -z "$a" ] || [ "$a" != "$b" ]; then
  falla "motor.conf ($a) y modelo-inicial.conf ($b) no hablan del mismo archivo"
fi
dropin=/usr/lib/systemd/system/nuxai-ai-core.service.d/llama-cpp.conf
esperar "$dropin" 644
esperar /etc/nuxai/motor.conf 644
esperar /var/lib/nuxai/modelos 755

# Habilitadas: el gateway y el socket del motor. El motor y su puente, no.
for h in multi-user.target.wants/nuxai-ai-core.service sockets.target.wants/nuxai-motor.socket \
  sockets.target.wants/nuxai-modelo.socket; do
  [ -L "$raiz/etc/systemd/system/$h" ] || falla "no está habilitada: $h"
done
if find "$raiz/etc/systemd/system" -name 'nuxai-motor.service' -o -name 'nuxai-motor-proxy.service' | grep -q .; then
  falla "el motor o su puente quedaron habilitados: deben arrancar solo con una petición"
fi

# El drop-in solo cambia cómo arranca el gateway.
d="$raiz$dropin"
if [ -f "$d" ]; then
  grep -q -- '--engine llama.cpp' "$d" || falla "el drop-in no usa el motor llama.cpp"
  grep -q -- '--motor-socket /run/nuxai/motor.sock' "$d" || falla "el drop-in no usa el socket del motor"
  # shellcheck disable=SC2016 # se busca el texto literal, que expande systemd
  grep -q -- '--modelo-archivo ${NUXAI_MODELO}' "$d" || falla "el drop-in no pasa el archivo del modelo"
  grep -q '^EnvironmentFile=/etc/nuxai/motor.conf' "$d" || falla "el drop-in no lee /etc/nuxai/motor.conf"
  for directiva in User Group Slice IPAddressDeny IPAddressAllow RestrictAddressFamilies MemoryMax \
    NoNewPrivileges CapabilityBoundingSet AmbientCapabilities ProtectSystem PrivateNetwork AppArmorProfile; do
    if grep -q "^$directiva=" "$d"; then falla "el drop-in cambia $directiva="; fi
  done
fi

if [ "$fallos" -gt 0 ]; then exit 1; fi
echo "[ia-imagen] OK: gateway y motor instalados y habilitados como en la distro"
