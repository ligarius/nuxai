#!/usr/bin/env bash
# Prueba de los servicios esenciales del sistema base (S1-04, issue #31).
#
# Corre DENTRO del sistema instalado (la VM de desarrollo la ejecuta con
# scripts/setup/create-dev-vm.sh --prueba), como el usuario de la sesión
# gráfica y sin sudo. Lee distro/base/servicios.list y comprueba que:
#   1. cada unidad "sistema" está activa;
#   2. cada unidad "usuario" está activa en el systemd --user de la sesión;
#   3. ningún socket escucha fuera de loopback salvo los "escucha" de la lista;
#   4. AppArmor está habilitado en el kernel.
#
# Uso: tests/integration/servicios-base.sh [ruta/a/servicios.list]
# NUXAI_ESCUCHA_EXTRA: puertos extra permitidos, p. ej. "tcp/22" para el SSH
#   de la VM de desarrollo, que no forma parte de Nuxai.
set -euo pipefail

lista="${1:-$(cd "$(dirname "$0")/../.." && pwd)/distro/base/servicios.list}"
if [ ! -r "$lista" ]; then
  echo "[servicios] FALLA: no se puede leer $lista"
  exit 1
fi

fallos=0
ok()    { echo "[servicios] OK: $*"; }
falla() { echo "[servicios] FALLA: $*"; fallos=$((fallos + 1)); }

read -r -a permitidos <<<"${NUXAI_ESCUCHA_EXTRA:-}"
while read -r tipo a b _; do
  case "$tipo" in
    sistema)
      if systemctl is-active --quiet "$a"; then ok "$a activo"; else falla "$a no está activo ($(systemctl is-active "$a" || true))"; fi
      ;;
    usuario)
      if systemctl --user is-active --quiet "$a"; then ok "$a activo en la sesión de $USER"; else falla "$a no está activo en la sesión de $USER ($(systemctl --user is-active "$a" || true))"; fi
      ;;
    escucha)
      permitidos+=("$a/$b")
      ;;
    "") ;;
    *) falla "línea desconocida en la lista: $tipo $a" ;;
  esac
done < <(sed 's/#.*//' "$lista")

if [ "$(cat /sys/module/apparmor/parameters/enabled 2>/dev/null)" = Y ]; then
  ok "AppArmor habilitado en el kernel"
else
  falla "AppArmor no está habilitado en el kernel"
fi

# Sockets en escucha: columnas de "ss -H -tuln": Netid State Recv-Q Send-Q Local:Puerto ...
if ! escuchas="$(ss -H -tuln)"; then
  falla "no se pudo ejecutar ss: no se comprobaron los puertos"
  escuchas=""
fi
while read -r proto _ _ _ local _; do
  [ -n "${local:-}" ] || continue
  puerto="${local##*:}"
  direccion="${local%:*}"
  direccion="${direccion%%%*}"   # quita "%interfaz"
  direccion="${direccion#[}"; direccion="${direccion%]}"
  case "$direccion" in
    127.* | ::1) continue ;;     # loopback: no es la red
  esac
  if printf '%s\n' "${permitidos[@]}" | grep -qx "$proto/$puerto"; then
    ok "escucha permitida: $proto $local"
  else
    falla "escucha no permitida: $proto $local"
  fi
done <<<"$escuchas"

if [ "$fallos" -gt 0 ]; then
  echo "[servicios] $fallos comprobaciones fallaron"
  exit 1
fi
echo "[servicios] todas las comprobaciones pasaron"
