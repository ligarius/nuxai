#!/usr/bin/env bash
# Toda unidad de servicio de Nuxai va en nuxai.slice, sin root, con límite de
# RAM, sin red por defecto (ADR 0014, ADR 0018, issue #64) y con un perfil
# AppArmor propio que existe en distro/apparmor (ADR 0005).
# Excepción: nuxai-apparmor.service, que carga esos perfiles. Es root porque el
# núcleo lo exige, no es un componente de IA y se comprueba aparte.
# Uso: tests/unit/unidades-systemd.sh [directorio]   (por defecto integrations/systemd)
set -euo pipefail

raiz_repo="$(cd "$(dirname "$0")/../.." && pwd)"
dir="${1:-$raiz_repo/integrations/systemd}"
# Servicios con egreso por nombre de host (ADR 0022): sin IPAddressDeny=any,
# pero tienen que restringir las familias de sockets.
mapfile -t por_nombre < <(sed -e 's/#.*//' -e '/^[[:space:]]*$/d' "$raiz_repo/tests/security/egreso-por-nombre.list" | awk '{print $1}')
perfiles="$raiz_repo/distro/apparmor"
cargador=nuxai-apparmor.service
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
  [ "$n" = "$cargador" ] && continue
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
  # Un "-" delante del nombre haría que systemd siga sin el perfil si falta.
  perfil="$(clave "$u" AppArmorProfile)"
  if [ -z "$perfil" ]; then
    falla "$n no declara AppArmorProfile="
  elif ! grep -qE "^profile $perfil( |\$)" "$perfiles/$perfil" 2>/dev/null; then
    falla "$n usa el perfil $perfil, que no está en distro/apparmor"
  elif grep -E "^profile " "$perfiles/$perfil" | grep -qE 'complain|unconfined'; then
    falla "el perfil $perfil no está en modo enforce"
  elif ! grep -E '^ExecStart=' "$dir/$cargador" 2>/dev/null | grep -qE "/etc/apparmor.d/$perfil( |\$)"; then
    falla "$cargador no carga el perfil $perfil"
  fi
  for d in Requires After; do
    sed -n "s/^$d=//p" "$u" | tr ' ' '\n' | grep -qxF "$cargador" || falla "$n no declara $d=$cargador"
  done
done
# El cargador es root: solo ejecuta apparmor_parser, con una sola capacidad y sin red.
c="$dir/$cargador"
if [ -f "$c" ]; then
  [ "$(clave "$c" CapabilityBoundingSet)" = CAP_MAC_ADMIN ] || falla "$cargador con más capacidades que CAP_MAC_ADMIN"
  [ "$(clave "$c" NoNewPrivileges)" = yes ] || falla "$cargador sin NoNewPrivileges=yes"
  [ "$(clave "$c" PrivateNetwork)" = yes ] || falla "$cargador con red"
  if grep -E '^Exec' "$c" | grep -vqE '^ExecStart=/usr/sbin/apparmor_parser '; then
    falla "$cargador ejecuta algo más que apparmor_parser"
  fi
else
  falla "falta $cargador"
fi
s="$dir/nuxai.slice"
[ -f "$s" ] || falla "falta nuxai.slice"
for d in MemoryMax MemorySwapMax ManagedOOMMemoryPressure; do
  [ -n "$(clave "$s" "$d")" ] || falla "nuxai.slice no declara $d="
done

if [ "$fallos" -gt 0 ]; then exit 1; fi
echo "[unidades] OK: $((${#servicios[@]} - 1)) servicio(s) en nuxai.slice, sin root, con MemoryMax=, perfil AppArmor e IPAddressDeny=any (o egreso por nombre con su ADR)"
