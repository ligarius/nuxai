#!/usr/bin/env bash
# Prueba de escucha (#65, ADR 0014): ningún servicio de Nuxai escucha fuera
# de loopback. Instala el gateway, lista los sockets en escucha de los
# procesos de nuxai.slice y falla con cualquiera fuera de 127.0.0.0/8 o ::1,
# salvo los de escucha-permitida.list. Los sockets Unix no cuentan.
#
# Uso (root, equipo con systemd):
#   tests/security/escucha-test.sh [--intruso]
# --intruso arranca en el slice `python3 -m http.server --bind 0.0.0.0`:
# la prueba TIENE que fallar.
set -euo pipefail

prueba=escucha
fallos=0
intruso=no
[ "${1:-}" = --intruso ] && intruso=si

# shellcheck source=tests/security/lib-servicios.sh
source "$(dirname "$0")/lib-servicios.sh"
[ "$(id -u)" -eq 0 ] || { log "necesita root"; exit 2; }

limpiar() { systemctl stop nuxai-prueba-escucha.service 2>/dev/null || true; }
trap limpiar EXIT

instalar_gateway
usar_gateway

if [ "$intruso" = si ]; then
  log "arrancando un servidor en 0.0.0.0:8765 dentro de nuxai.slice"
  systemd-run --unit=nuxai-prueba-escucha -p Slice=nuxai.slice --collect \
    /usr/bin/python3 -m http.server --bind 0.0.0.0 8765 >/dev/null
  for _ in $(seq 50); do
    ss -H -tln 'sport = :8765' | grep -q . && break
    sleep 0.1
  done
fi

permitidos=()
while read -r proto puerto _; do
  [ -n "${proto:-}" ] && permitidos+=("$proto/$puerto")
done < <(sed 's/#.*//' "$raiz/tests/security/escucha-permitida.list")

mapfile -t pids < <(pids_del_slice)
[ "${#pids[@]}" -gt 0 ] || falla "no hay procesos en nuxai.slice"
log "procesos en nuxai.slice: ${pids[*]}"

# Columnas de "ss -H -tulnp": Netid State Recv-Q Send-Q Local Peer Proceso
revisados=0
while read -r proto _ _ _ local _ proceso; do
  [ -n "${local:-}" ] || continue
  del_slice=no
  for p in "${pids[@]}"; do
    [[ "$proceso" == *"pid=$p,"* ]] && del_slice=si && break
  done
  [ "$del_slice" = si ] || continue
  revisados=$((revisados + 1))
  puerto="${local##*:}"
  direccion="${local%:*}"
  direccion="${direccion%%%*}"
  direccion="${direccion#[}"; direccion="${direccion%]}"
  case "$direccion" in
    127.*|::1) log "OK: $proto $local en loopback ($proceso)"; continue ;;
  esac
  if [[ " ${permitidos[*]:-} " == *" $proto/$puerto "* ]]; then
    log "OK: $proto/$puerto permitido en la lista"
  else
    falla "$proto $local escucha fuera de loopback ($proceso)"
  fi
done < <(ss -H -tulnp)
log "sockets de red en escucha del slice: $revisados"

# El gateway solo debe tener su socket Unix.
if ss -H -xlp | grep -q "$socket"; then
  log "OK: el gateway escucha en $socket"
else
  falla "el gateway no escucha en $socket"
fi

if [ "$fallos" -gt 0 ]; then
  log "$fallos fallo(s)"
  exit 1
fi
log "nada de nuxai.slice escucha fuera de loopback"
