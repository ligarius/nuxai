#!/usr/bin/env bash
# Prueba de distro/image-build/espejo-anclado.py (issue #63) sin red: dos
# servidores HTTP locales hacen de instantánea y de espejo rápido.
# Comprueba que:
#   1. /dists/ sale siempre de la instantánea, aunque el espejo rápido lo tenga;
#   2. /pool/ sale del espejo rápido cuando lo tiene;
#   3. /pool/ que el espejo rápido ya no tiene (404) sale de la instantánea;
#   4. rutas fuera de /dists/ y /pool/, o con "..", se rechazan (403).
# Uso: tests/unit/espejo-anclado.sh
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
t="$(mktemp -d)"
pids=()
terminar() {
  for p in "${pids[@]}"; do kill "$p" 2>/dev/null || true; done
  rm -rf "$t"
}
trap terminar EXIT

mkdir -p "$t/inst/dists/resolute" "$t/inst/pool/main/a" "$t/rapido/dists/resolute" "$t/rapido/pool/main/a"
echo "release de la instantánea" >"$t/inst/dists/resolute/InRelease"
echo "release que NO vale" >"$t/rapido/dists/resolute/InRelease"
echo "deb desde la instantánea" >"$t/inst/pool/main/a/viejo.deb"
echo "deb desde la instantánea" >"$t/inst/pool/main/a/actual.deb"
echo "deb desde el espejo rápido" >"$t/rapido/pool/main/a/actual.deb"
echo "secreto" >"$t/secreto.txt"

libre() { python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'; }
p_inst="$(libre)"
p_rap="$(libre)"
p_esp="$(libre)"
python3 -m http.server -b 127.0.0.1 -d "$t/inst" "$p_inst" >/dev/null 2>&1 &
pids+=($!)
python3 -m http.server -b 127.0.0.1 -d "$t/rapido" "$p_rap" >/dev/null 2>&1 &
pids+=($!)
python3 "$raiz/distro/image-build/espejo-anclado.py" "$p_esp" "http://127.0.0.1:$p_inst" "http://127.0.0.1:$p_rap" >"$t/espejo.log" 2>&1 &
pids+=($!)
for _ in $(seq 1 50); do
  if python3 -c "import socket; socket.create_connection(('127.0.0.1', $p_esp), 1)" 2>/dev/null; then break; fi
  sleep 0.2
done

# pedir <ruta> -> imprime "código cuerpo"
pedir() {
  python3 - "http://127.0.0.1:$p_esp$1" <<'PY'
import sys, urllib.request, urllib.error
try:
    with urllib.request.urlopen(sys.argv[1], timeout=10) as r:
        print(r.status, r.read().decode().strip())
except urllib.error.HTTPError as e:
    print(e.code)
PY
}

fallas=0
esperar() {
  local nombre="$1" ruta="$2" esperado="$3" obtenido
  obtenido="$(pedir "$ruta")"
  if [ "$obtenido" = "$esperado" ]; then
    echo "[espejo-anclado] OK: $nombre"
  else
    echo "[espejo-anclado] FALLA: $nombre: \"$obtenido\" (se esperaba \"$esperado\")"
    fallas=$((fallas + 1))
  fi
}

esperar "índices desde la instantánea" /dists/resolute/InRelease "200 release de la instantánea"
esperar "paquete desde el espejo rápido" /pool/main/a/actual.deb "200 deb desde el espejo rápido"
esperar "paquete que ya no está en el espejo rápido" /pool/main/a/viejo.deb "200 deb desde la instantánea"
esperar "paquete que no existe" /pool/main/a/nada.deb "404"
esperar "ruta fuera del archivo" /secreto.txt "403"
esperar "ruta con .." /pool/../secreto.txt "403"

kill -TERM "${pids[2]}"
wait "${pids[2]}" 2>/dev/null || true
if grep -q "espejo rápido: 1, desde la instantánea: 1" "$t/espejo.log"; then
  echo "[espejo-anclado] OK: cuenta de orígenes al terminar"
else
  echo "[espejo-anclado] FALLA: cuenta de orígenes: $(cat "$t/espejo.log")"
  fallas=$((fallas + 1))
fi

[ "$fallas" = 0 ] || { echo "[espejo-anclado] $fallas falla(s)"; exit 1; }
echo "[espejo-anclado] todo correcto"
