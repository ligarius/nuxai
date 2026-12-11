#!/usr/bin/env bash
# Prueba de tests/performance/comprobar-presupuesto.sh (issue #61): el
# presupuesto de RAM hace fallar el CI cuando la mediana lo supera.
# Uso: tests/unit/presupuesto-ram.sh
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
comando="$raiz/tests/performance/comprobar-presupuesto.sh"
t="$(mktemp -d)"
trap 'rm -rf "$t"' EXIT
echo "NUXAI-RAM-MEDIANA corridas=5 pss_total_kib=300000 usuario_kib=1 sistema_kib=1 init_kib=1 usada_kib=500000 swap_usada_kib=0 total_kib=4004512" >"$t/res.txt"

fallas=0
# caso <nombre> <código esperado> <contenido de presupuestos.env>
caso() {
  local rc=0
  printf '%s\n' "$3" >"$t/p.env"
  "$comando" "$t/res.txt" "$t/p.env" >/dev/null 2>&1 || rc=$?
  if [ "$rc" = "$2" ]; then
    echo "[presupuesto-ram] OK: $1"
  else
    echo "[presupuesto-ram] FALLA: $1 (código $rc, se esperaba $2)"
    fallas=$((fallas + 1))
  fi
}
caso "dentro del presupuesto" 0 $'RAM_USADA_REPOSO_KIB=600000\nRAM_PSS_REPOSO_KIB=350000'
caso "justo en el presupuesto" 0 $'RAM_USADA_REPOSO_KIB=500000\nRAM_PSS_REPOSO_KIB=300000'
caso "RAM usada por encima" 1 $'RAM_USADA_REPOSO_KIB=499999\nRAM_PSS_REPOSO_KIB=350000'
caso "PSS por encima" 1 $'RAM_USADA_REPOSO_KIB=600000\nRAM_PSS_REPOSO_KIB=299999'
caso "falta una clave" 2 'RAM_USADA_REPOSO_KIB=600000'
caso "línea que intenta ejecutar algo" 2 $'RAM_USADA_REPOSO_KIB=$(touch '"$t"'/pwn)\nRAM_PSS_REPOSO_KIB=350000'
[ ! -e "$t/pwn" ] || { echo "[presupuesto-ram] FALLA: se ejecutó el archivo de presupuestos"; fallas=$((fallas + 1)); }
caso "el presupuesto del repo es válido" 0 "$(cat "$raiz/tests/performance/presupuestos.env")"

[ "$fallas" = 0 ] || { echo "[presupuesto-ram] $fallas falla(s)"; exit 1; }
echo "[presupuesto-ram] todo correcto"
