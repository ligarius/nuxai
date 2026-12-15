#!/usr/bin/env bash
# Toda unidad de servicio de Nuxai va en nuxai.slice, sin root, con límite de
# RAM y sin red por defecto (ADR 0014, ADR 0018, issue #64).
# Uso: tests/unit/unidades-systemd.sh [directorio]   (por defecto integrations/systemd)
set -euo pipefail

raiz_repo="$(cd "$(dirname "$0")/../.." && pwd)"
dir="${1:-$raiz_repo/integrations/systemd}"
# Servicios con egreso por nombre de host (ADR 0022): sin IPAddressDeny=any,
# pero tienen que restringir las familias de sockets.
mapfile -t por_nombre < <(sed -e 's/#.*//' -e '/^[[:space:]]*$/d' "$raiz_repo/tests/security/egreso-por-nombre.list" | awk '{print $1}')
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
  if printf '%s\n' "${por_nombre[@]}" | grep -qxF "$n"; then
    [ -n "$(clave "$u" RestrictAddressFamilies)" ] || falla "$n (egreso por nombre) no declara RestrictAddressFamilies="
    [ "$(clave "$u" User)" != "" ] || falla "$n (egreso por nombre) sin User= propio"
  else
    [ "$(clave "$u" IPAddressDeny)" = any ] || falla "$n no declara IPAddressDeny=any"
  fi
  usuario="$(clave "$u" User)"
  if [ -z "$usuario" ] && ! grep -q '^DynamicUser=yes' "$u"; then
    falla "$n no declara User= ni DynamicUser=yes (correría como root)"
  fi
  case "$usuario" in root | 0) falla "$n corre como root" ;; esac
  [ "$(clave "$u" NoNewPrivileges)" = yes ] || falla "$n sin NoNewPrivileges=yes"
done
s="$dir/nuxai.slice"
[ -f "$s" ] || falla "falta nuxai.slice"
for d in MemoryMax MemorySwapMax ManagedOOMMemoryPressure; do
  [ -n "$(clave "$s" "$d")" ] || falla "nuxai.slice no declara $d="
done

if [ "$fallos" -gt 0 ]; then exit 1; fi
echo "[unidades] OK: ${#servicios[@]} servicio(s) en nuxai.slice, sin root, con MemoryMax= e IPAddressDeny=any (o egreso por nombre con su ADR)"
