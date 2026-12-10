#!/usr/bin/env bash
# Prueba de integración del escritorio base (S1-02, issue #29).
#
# En un contenedor ubuntu:26.04 instala las listas de distro/packages/,
# aplica la configuración de distro/ y arranca la sesión LXQt sobre labwc con
# el backend headless de wlroots (sin pantalla ni GPU). Comprueba que:
#   1. labwc, lxqt-session y lxqt-panel arrancan como usuario sin privilegios;
#   2. no se abre el asistente de primer inicio (lxqt-config-session);
#   3. el panel usa el backend wlroots y el plugin Qt de Wayland, no xcb;
#   4. la sesión tiene XDG_SESSION_TYPE=wayland;
#   5. labwc expone una salida (wlr-randr).
#
# No modifica el host: el repositorio se monta en solo lectura.
# Uso: tests/integration/sesion-wayland-headless.sh
# Variables: NUXAI_IMAGEN (ubuntu:26.04), NUXAI_ESPERA_S (60),
#   NUXAI_MOTOR (podman o docker; por defecto el primero que exista),
#   NUXAI_CONSERVAR (si no está vacía, no borra el contenedor al terminar).
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
imagen="${NUXAI_IMAGEN:-ubuntu:26.04}"
espera="${NUXAI_ESPERA_S:-60}"

motor="${NUXAI_MOTOR:-}"
for m in podman docker; do
  [ -n "$motor" ] && break
  if command -v "$m" >/dev/null 2>&1; then motor="$m"; break; fi
done
if [ -z "$motor" ]; then
  echo "Error: hace falta podman o docker." >&2
  exit 1
fi

nombre="nuxai-sesion-$$"
# shellcheck disable=SC2317,SC2329  # se invoca desde trap
limpiar() { [ -n "${NUXAI_CONSERVAR:-}" ] && return; "$motor" rm -f "$nombre" >/dev/null 2>&1 || true; }
trap limpiar EXIT

"$motor" run -d --name "$nombre" -v "$raiz:/nuxai:ro" "$imagen" sleep infinity >/dev/null

"$motor" exec -i "$nombre" bash -s -- "$espera" <<'INTERNO'
set -euo pipefail
espera="$1"
usuario=nuxai-prueba
log=/tmp/sesion.log
fallos=0
ok()    { echo "[sesion] OK: $*"; }
falla() { echo "[sesion] FALLA: $*"; fallos=$((fallos + 1)); }

for lista in base escritorio; do
  if [ ! -f "/nuxai/distro/packages/$lista.list" ]; then
    echo "[sesion] FALLA: falta distro/packages/$lista.list"
    exit 1
  fi
done
mapfile -t paquetes < <(cat /nuxai/distro/packages/base.list /nuxai/distro/packages/escritorio.list \
  | sed -e 's/#.*//' -e 's/[[:space:]]//g' | grep -v '^$')
echo "[sesion] instalando ${#paquetes[@]} paquetes..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null
if ! apt-get install -y -qq --no-install-recommends "${paquetes[@]}" >/tmp/apt.log 2>&1; then
  tail -n 40 /tmp/apt.log
  echo "[sesion] FALLA: la instalación de paquetes falló"
  exit 1
fi
ok "paquetes instalados"

/nuxai/distro/aplicar-config.sh /

useradd -m -s /bin/bash "$usuario"
uid="$(id -u "$usuario")"
runtime="/run/user/$uid"
install -d -m 700 -o "$usuario" -g "$usuario" "$runtime"

runuser -u "$usuario" -- env -i \
  HOME="/home/$usuario" USER="$usuario" PATH=/usr/bin:/bin LANG=C.UTF-8 \
  XDG_RUNTIME_DIR="$runtime" \
  WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 \
  setsid dbus-run-session startlxqtwayland >"$log" 2>&1 &

panel=""
for _ in $(seq "$espera"); do
  panel="$(pgrep -u "$usuario" -x lxqt-panel || true)"
  [ -n "$panel" ] && break
  sleep 1
done
sleep 5  # deja que el panel cargue su backend

for proceso in labwc lxqt-session lxqt-panel; do
  if pgrep -u "$usuario" -x "$proceso" >/dev/null; then
    ok "$proceso corre como $usuario"
  else
    falla "$proceso no arrancó"
  fi
  if pgrep -u root -x "$proceso" >/dev/null; then falla "$proceso corre como root"; fi
done

if pgrep -x lxqt-config-session >/dev/null || grep -q 'No compositor configured' "$log"; then
  falla "se abrió el asistente de primer inicio (falta compositor=labwc)"
else
  ok "sin asistente de primer inicio"
fi

if grep -q 'Panel backend: "libwmbackend_wlroots.so"' "$log"; then
  ok "el panel usa el backend wlroots"
else
  falla "el panel no usa el backend wlroots: $(grep 'Panel backend' "$log" || echo 'sin línea de backend')"
fi

if [ -n "$panel" ]; then
  mapas="$(runuser -u "$usuario" -- cat "/proc/$panel/maps" 2>/dev/null || true)"
  if grep -q 'platforms/libqwayland' <<<"$mapas"; then
    ok "el panel usa el plugin Qt de Wayland"
  else
    falla "el panel no cargó el plugin Qt de Wayland (¿falta qt6-wayland?)"
  fi
  if grep -q 'platforms/libqxcb' <<<"$mapas"; then falla "el panel cargó el plugin xcb (X11)"; fi
  if runuser -u "$usuario" -- cat "/proc/$panel/environ" 2>/dev/null | tr '\0' '\n' | grep -qx 'XDG_SESSION_TYPE=wayland'; then
    ok "XDG_SESSION_TYPE=wayland"
  else
    falla "XDG_SESSION_TYPE no es wayland"
  fi
fi

if runuser -u "$usuario" -- env XDG_RUNTIME_DIR="$runtime" WAYLAND_DISPLAY=wayland-0 wlr-randr 2>/dev/null | grep -q '^HEADLESS-'; then
  ok "labwc expone una salida Wayland"
else
  falla "wlr-randr no ve ninguna salida"
fi

if [ "$fallos" -gt 0 ]; then
  echo "----- últimas líneas de la sesión -----"
  tail -n 40 "$log"
  echo "[sesion] $fallos comprobaciones fallaron"
  exit 1
fi
echo "[sesion] todas las comprobaciones pasaron"
INTERNO
