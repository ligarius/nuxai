#!/usr/bin/env bash
# Prueba de la guardia de tests/performance/presion-memoria.py (issue #61):
# la prueba de presión se detiene antes de que la VM quede atascada
# reclamando memoria (sin swap el núcleo puede tardar decenas de minutos en
# llamar al OOM y la prueba no terminaba).
# Uso: tests/unit/presion-guardia.sh
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
t="$(mktemp -d)"
trap 'rm -rf "$t"' EXIT

cat >"$t/meminfo" <<'M'
MemTotal:        4004512 kB
MemAvailable:      90000 kB
SwapTotal:             0 kB
SwapFree:              0 kB
M
printf 'some avg10=5.00 avg60=1.00 avg300=0.20 total=1\nfull avg10=3.00 avg60=0.50 avg300=0.10 total=1\n' >"$t/psi-baja"
printf 'some avg10=80.00 avg60=40.00 avg300=9.00 total=1\nfull avg10=55.50 avg60=20.00 avg300=4.00 total=1\n' >"$t/psi-alta"

fallas=0
# caso <nombre> <esperado> <expresión python>
caso() {
  local r
  r="$(python3 -I - "$raiz/tests/performance/presion-memoria.py" "$t" <<PY
import importlib.util, sys
spec = importlib.util.spec_from_file_location("pm", sys.argv[1])
pm = importlib.util.module_from_spec(spec); spec.loader.exec_module(pm)
t = sys.argv[2]
print($3)
PY
)" || true
  if [ "$r" = "$2" ]; then
    echo "[presion-guardia] OK: $1"
  else
    echo "[presion-guardia] FALLA: $1 (dio '$r', se esperaba '$2')"
    fallas=$((fallas + 1))
  fi
}
caso "PSI full avg10 leído" "55.5" "pm.psi_full_avg10(t + '/psi-alta')"
caso "sin /proc/pressure no hay PSI" "None" "pm.psi_full_avg10(t + '/no-existe')"
caso "memoria y swap agotadas" "agotada" "pm.motivo_parada(90000, 0, 3.0)"
caso "presión alta" "presion" "pm.motivo_parada(900000, 500000, 55.5)"
caso "con margen y presión baja sigue" "None" "pm.motivo_parada(900000, 0, 3.0)"
caso "poca RAM pero swap libre sigue" "None" "pm.motivo_parada(90000, 800000, 3.0)"
caso "sin PSI decide solo la memoria" "None" "pm.motivo_parada(900000, 0, None)"
caso "lee MemAvailable de un archivo" "90000" "pm.meminfo('MemAvailable', t + '/meminfo')"

if [ "$fallas" -gt 0 ]; then
  echo "[presion-guardia] $fallas caso(s) fallaron"
  exit 1
fi
echo "[presion-guardia] todo OK"
