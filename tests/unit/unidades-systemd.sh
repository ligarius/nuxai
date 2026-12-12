#!/usr/bin/env bash
# Toda unidad de servicio de Nuxai va en nuxai.slice, sin root, con límite de
# RAM y sin red por defecto (ADR 0014, ADR 0018, issue #64).
# Uso: tests/unit/unidades-systemd.sh [directorio]   (por defecto integrations/systemd)
set -euo pipefail

dir="${1:-$(cd "$(dirname "$0")/../.." && pwd)/integrations/systemd}"
fallos=0
falla() { echo "[unidades] FALLA: $*"; fallos=$((fallos + 1)); }

clave() { # $1 archivo, $2 directiva -> último valor
  sed -n "s/^$2=\(.*\)$/\1/p" "$1" | tail -1
}

shopt -s nullglob
servicios=("$dir"/*.service)
[ "${#servicios[@]}" -gt 0 ] || { echo "[unidades] no hay servicios en $dir"; exit 1; }
for u in "${servicios[@]}"; do
  n="$(basename "$u")"
  [ "$(clave "$u" Slice)" = nuxai.slice ] || falla "$n no está en nuxai.slice"
  [ -n "$(clave "$u" MemoryMax)" ] || falla "$n no declara MemoryMax="
  [ "$(clave "$u" IPAddressDeny)" = any ] || falla "$n no declara IPAddressDeny=any"
  usuario="$(clave "$u" User)"
  if [ -z "$usuario" ] && ! grep -q '^DynamicUser=yes' "$u"; then
    falla "$n no declara User= ni DynamicUser=yes (correría como root)"
  fi
  [ "$usuario" != root ] && [ "$usuario" != 0 ] || falla "$n corre como root"
  [ "$(clave "$u" NoNewPrivileges)" = yes ] || falla "$n sin NoNewPrivileges=yes"
done
s="$dir/nuxai.slice"
[ -f "$s" ] || falla "falta nuxai.slice"
for d in MemoryMax MemorySwapMax ManagedOOMMemoryPressure; do
  [ -n "$(clave "$s" "$d")" ] || falla "nuxai.slice no declara $d="
done

if [ "$fallos" -gt 0 ]; then exit 1; fi
echo "[unidades] OK: ${#servicios[@]} servicio(s) en nuxai.slice, sin root, con MemoryMax= e IPAddressDeny=any"
