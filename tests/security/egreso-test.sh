#!/usr/bin/env bash
# Prueba de egreso (#56, ADR 0014): ningún servicio de Nuxai sale a la red
# sin autorización.
#
# 1. Estática: cada servicio que corre en nuxai.slice tiene IPAddressDeny=any.
# 2. Dinámica: una regla de nftables cuenta los paquetes que salen por una
#    interfaz que no es `lo` desde un socket del cgroup nuxai.slice
#    (`socket cgroupv2 level 1`). Se instala el gateway, se usa y el contador
#    tiene que quedar en cero, salvo los destinos de egreso-permitido.list
#    en modo normal. En modo offline la lista se ignora.
#
# Uso (root, equipo con systemd y nftables):
#   tests/security/egreso-test.sh [--modo normal|offline] [--intruso con-deny|sin-deny]
# --intruso arranca además un servicio que intenta salir: la prueba TIENE
# que fallar (se usa en el CI para comprobar que detecta el egreso).
set -euo pipefail

prueba=egreso
fallos=0
modo=normal
intruso=""
while [ $# -gt 0 ]; do
  case "$1" in
    --modo) modo="$2"; shift 2 ;;
    --intruso) intruso="$2"; shift 2 ;;
    *) echo "opción desconocida: $1"; exit 2 ;;
  esac
done
case "$modo" in normal|offline) ;; *) echo "modo desconocido: $modo"; exit 2 ;; esac

# shellcheck source=tests/security/lib-servicios.sh
source "$(dirname "$0")/lib-servicios.sh"
[ "$(id -u)" -eq 0 ] || { log "necesita root"; exit 2; }

tabla=nuxai_egreso
limpiar() {
  parar_intruso
  nft delete table inet "$tabla" 2>/dev/null || true
}
trap limpiar EXIT

instalar_gateway
log "gateway activo: $(systemctl is-active nuxai-ai-core.service)"

# Regla de conteo. La ruta del cgroup tiene que existir al cargarla.
nft -f - <<NFT
table inet $tabla {
  chain salida {
    type filter hook output priority 0; policy accept;
  }
}
NFT
if [ "$modo" = normal ]; then
  while read -r _unidad destino proto puerto _; do
    [ -n "${destino:-}" ] || continue
    familia=ip; [[ "$destino" == *:* ]] && familia=ip6
    nft add rule inet "$tabla" salida socket cgroupv2 level 1 '"nuxai.slice"' \
      "$familia" daddr "$destino" "$proto" dport "$puerto" accept
    log "permitido: $destino $proto/$puerto"
  done < <(sed 's/#.*//' "$raiz/tests/security/egreso-permitido.list")
fi
nft add rule inet "$tabla" salida oifname != '"lo"' socket cgroupv2 level 1 '"nuxai.slice"' \
  counter log prefix '"nuxai-egreso "'

if [ -n "$intruso" ]; then
  log "arrancando un servicio intruso ($intruso)"
  arrancar_intruso "$intruso"
fi

usar_gateway
sleep 2

# 1. Estática: cada servicio del slice deniega la red por defecto.
servicios=()
for d in /sys/fs/cgroup/nuxai.slice/*.service; do
  [ -d "$d" ] && servicios+=("$(basename "$d")")
done
[ "${#servicios[@]}" -gt 0 ] || falla "no hay servicios en nuxai.slice"
for s in "${servicios[@]}"; do
  deny="$(systemctl show -p IPAddressDeny --value "$s")"
  if [[ " $deny " == *" 0.0.0.0/0 "* && " $deny " == *" ::/0 "* ]]; then
    log "OK: $s tiene IPAddressDeny=any"
  else
    falla "$s no tiene IPAddressDeny=any (tiene: '${deny:-nada}')"
  fi
done

# 2. Dinámica: paquetes contados.
paquetes="$(nft list chain inet "$tabla" salida | sed -n 's/.*counter packets \([0-9]*\) .*/\1/p' | tail -1)"
paquetes="${paquetes:-0}"
if [ "$paquetes" -eq 0 ]; then
  log "OK: 0 paquetes salieron de nuxai.slice (modo $modo)"
else
  falla "$paquetes paquetes intentaron salir de nuxai.slice (modo $modo)"
  journalctl -k --no-pager 2>/dev/null | grep 'nuxai-egreso' | tail -5 || true
fi

if [ "$fallos" -gt 0 ]; then
  log "$fallos fallo(s)"
  exit 1
fi
log "sin egreso no autorizado"
