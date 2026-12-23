#!/usr/bin/env bash
# Instala el AI Gateway y el motor de IA bajo demanda sobre una raíz de
# sistema de archivos (#123): la usan la construcción de la ISO y sus pruebas.
#
#   /usr/libexec/nuxai/nuxai-ai-core              gateway (ADR 0021)
#   /usr/lib/systemd/system/nuxai*.{slice,service,socket}  unidades (ADR 0014, 0018, 0019)
#   /usr/lib/systemd/system/nuxai-ai-core.service.d/llama-cpp.conf  gateway con llama.cpp
#   /usr/lib/sysusers.d/nuxai.conf                usuarios nuxai-ai, nuxai-motor y grupo nuxai
#   /etc/apparmor.d/nuxai-*                       perfiles AppArmor de los servicios
#   /etc/nuxai/motor.conf                         modelo y parámetros del motor
#   /var/lib/nuxai/modelos/                       modelos (vacía: la ISO no lleva modelos, #70)
#   /usr/libexec/nuxai/nuxai-modelo y /usr/bin/nuxai-modelo  instalador del modelo inicial (ADR 0022)
#   /usr/lib/nuxai/modelo-inicial.conf            modelo inicial: revisión y SHA-256 fijos
#
# Habilita el gateway y el socket del motor; el motor arranca con la primera
# petición y se detiene por inactividad (ADR 0019). No crea los usuarios:
# systemd-sysusers lo hace al construir la imagen (o al arrancar).
#
# Uso: distro/ia/instalar-ia.sh <raíz> <binario nuxai-ai-core>
set -euo pipefail

if [ "$#" -ne 2 ] || [ ! -d "$1" ] || [ ! -x "$2" ]; then
  echo "Uso: $0 <raíz> <binario nuxai-ai-core>" >&2
  exit 2
fi
raiz="$1"
binario="$2"
repo="$(cd "$(dirname "$0")/../.." && pwd)"
s="$repo/integrations/systemd"
unidades=/usr/lib/systemd/system

poner() { # $1 modo, $2 origen, $3 destino
  install -D -m "$1" "$2" "$raiz$3"
  echo "[instalar-ia] $3"
}

poner 0755 "$binario" /usr/libexec/nuxai/nuxai-ai-core
poner 0644 "$s/nuxai-sysusers.conf" /usr/lib/sysusers.d/nuxai.conf
for u in nuxai.slice nuxai-apparmor.service nuxai-ai-core.service nuxai-motor.socket nuxai-motor.service nuxai-motor-proxy.service \
  nuxai-modelo.socket nuxai-modelo@.service; do
  poner 0644 "$s/$u" "$unidades/$u"
done
poner 0644 "$s/nuxai-ai-core.service.d/llama-cpp.conf" "$unidades/nuxai-ai-core.service.d/llama-cpp.conf"
for p in nuxai-ai-core nuxai-motor nuxai-motor-proxy nuxai-modelo; do
  poner 0644 "$repo/distro/apparmor/$p" "/etc/apparmor.d/$p"
done
poner 0644 "$s/motor.conf" /etc/nuxai/motor.conf
poner 0755 "$repo/distro/ia/nuxai-modelo" /usr/libexec/nuxai/nuxai-modelo
install -d -m 0755 "$raiz/usr/bin"
ln -sfn /usr/libexec/nuxai/nuxai-modelo "$raiz/usr/bin/nuxai-modelo"
echo "[instalar-ia] /usr/bin/nuxai-modelo"
poner 0644 "$s/modelo-inicial.conf" /usr/lib/nuxai/modelo-inicial.conf
install -d -m 0755 "$raiz/var/lib/nuxai" "$raiz/var/lib/nuxai/modelos"
echo "[instalar-ia] /var/lib/nuxai/modelos/"

# Habilitar sin systemd en marcha: los mismos enlaces que crea
# `systemctl enable` según la sección [Install] de cada unidad.
habilitar() { # $1 unidad, $2 objetivo
  install -d -m 0755 "$raiz/etc/systemd/system/$2.wants"
  ln -sfn "$unidades/$1" "$raiz/etc/systemd/system/$2.wants/$1"
  echo "[instalar-ia] habilitada $1 ($2)"
}
grep -qx 'WantedBy=multi-user.target' "$s/nuxai-ai-core.service"
grep -qx 'WantedBy=sockets.target' "$s/nuxai-motor.socket"
grep -qx 'WantedBy=sockets.target' "$s/nuxai-modelo.socket"
habilitar nuxai-ai-core.service multi-user.target
habilitar nuxai-motor.socket sockets.target
habilitar nuxai-modelo.socket sockets.target
