#!/usr/bin/env bash
# Compara la mediana de RAM en reposo (salida de ram-vm.sh) con los
# presupuestos de tests/performance/presupuestos.env (ADR 0018, issue #61).
# Uso: comprobar-presupuesto.sh [resultado.txt] [presupuestos.env]
# Sale con 1 si alguna cifra supera su presupuesto.
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
resultado="${1:-$raiz/out/ram-vm/resultado.txt}"
presupuestos="${2:-$raiz/tests/performance/presupuestos.env}"
[ -f "$resultado" ] || { echo "No encuentro $resultado" >&2; exit 2; }

# Lee CLAVE=valor sin ejecutar nada del archivo.
declare -A p=()
while IFS= read -r linea || [ -n "$linea" ]; do
  case "$linea" in '' | '#'*) continue ;; esac
  clave="${linea%%=*}"
  valor="${linea#*=}"
  [[ "$clave" =~ ^[A-Z_]+$ && "$valor" =~ ^[0-9]+$ ]] || { echo "Línea inválida en $presupuestos: $linea" >&2; exit 2; }
  p["$clave"]="$valor"
done <"$presupuestos"

mediana="$(grep -a -m1 '^NUXAI-RAM-MEDIANA ' "$resultado")" || { echo "Sin NUXAI-RAM-MEDIANA en $resultado" >&2; exit 2; }
campo() { tr ' ' '\n' <<<"$mediana" | sed -n "s/^$1=//p"; }

fallas=0
comparar() {
  local nombre="$1" medido="$2" tope="${p[$3]:-}"
  [ -n "$tope" ] || { echo "Falta $3 en $presupuestos" >&2; exit 2; }
  [ -n "$medido" ] || { echo "Falta $nombre en $resultado" >&2; exit 2; }
  if [ "$medido" -le "$tope" ]; then
    echo "OK: $nombre $((medido / 1024)) MiB <= $((tope / 1024)) MiB ($3)"
  else
    echo "FALLA: $nombre $((medido / 1024)) MiB > $((tope / 1024)) MiB ($3)"
    fallas=$((fallas + 1))
  fi
}
comparar "RAM usada en reposo (mediana)" "$(campo usada_kib)" RAM_USADA_REPOSO_KIB
comparar "PSS total en reposo (mediana)" "$(campo pss_total_kib)" RAM_PSS_REPOSO_KIB
[ "$fallas" = 0 ]
