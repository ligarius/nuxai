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
#   5. labwc expone una salida (wlr-randr);
#   6. los atajos de labwc lanzan programas instalados, y funcionan el
#      portapapeles, las capturas, las notificaciones y el bloqueo (#37);
#   7. existen los portales de archivos, captura, pantalla y preferencias, y
#      el apagado de pantallas no usa xset (#41);
#   8. la apariencia "Noche" (iconos, temas, fondo, SDDM) está instalada;
#   9. el fondo animado ASCII corre, se mueve, se puede pausar y se mide
#      su consumo de CPU y memoria (#81).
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
# Fondo animado siempre activo en la prueba, para no depender de la RAM del equipo.
sed -i 's/^animado=.*/animado=si/' /etc/xdg/nuxai/fondo.conf 2>/dev/null || true

useradd -m -s /bin/bash "$usuario"
uid="$(id -u "$usuario")"
runtime="/run/user/$uid"
install -d -m 700 -o "$usuario" -g "$usuario" "$runtime"

# XDG_CURRENT_DESKTOP=LXQt: lo pone SDDM desde DesktopNames de
# lxqt-wayland.desktop; sin él los portales no saben qué escritorio es.
runuser -u "$usuario" -- env -i \
  HOME="/home/$usuario" USER="$usuario" PATH=/usr/bin:/bin LANG=C.UTF-8 \
  XDG_RUNTIME_DIR="$runtime" XDG_CURRENT_DESKTOP=LXQt \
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

if pgrep -f lxqt-config-session >/dev/null || grep -q 'No compositor configured' "$log"; then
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

# Componentes básicos del escritorio (S2-02, issue #37). Los comandos corren
# como el usuario con el mismo entorno que el panel (Wayland y D-Bus).
entorno=()
[ -n "$panel" ] && mapfile -d "" entorno < <(runuser -u "$usuario" -- cat "/proc/$panel/environ")
en_sesion() { runuser -u "$usuario" -- env -i "${entorno[@]}" "$@"; }

rc="/home/$usuario/.config/labwc/rc.xml"
if [ -f "$rc" ] && cmp -s "$rc" /etc/skel/.config/labwc/rc.xml; then
  ok "la configuración de labwc de Nuxai llegó desde /etc/skel"
else
  falla "falta ~/.config/labwc/rc.xml de /etc/skel"
fi
if [ -f "$rc" ]; then
  # Cada programa que lanza un atajo debe estar instalado.
  mapfile -t programas < <(
    { grep -o 'command="[^"]*"' "$rc" | sed 's/^command="//; s/"$//'
      grep -o '<command>[^<]*</command>' "$rc" | sed 's/<[^>]*>//g'; } \
      | sed 's/^lxqt-qdbus run //' | awk '{print $1}' | sort -u)
  for programa in "${programas[@]}"; do
    if command -v "$programa" >/dev/null; then
      ok "atajo de labwc: $programa instalado"
    else
      falla "atajo de labwc: falta $programa"
    fi
  done
fi

# lxqt-qdbus (atajos de menú, volumen y apps) depende de qdbus6 y notify-send.
if grep -q 'lxqt-qdbus' "$rc" 2>/dev/null; then
  for dep in qdbus6 notify-send; do
    if command -v "$dep" >/dev/null; then
      ok "lxqt-qdbus: $dep instalado"
    else
      falla "lxqt-qdbus: falta $dep (los atajos de labwc no funcionan)"
    fi
  done
fi

if pgrep -u "$usuario" -x swayidle >/dev/null; then
  ok "swayidle vigila la inactividad"
else
  falla "swayidle no corre (autostart de labwc)"
fi

if en_sesion sh -c 'printf nuxai-portapapeles | wl-copy' 2>/dev/null \
  && [ "$(en_sesion wl-paste --no-newline 2>/dev/null)" = nuxai-portapapeles ]; then
  ok "portapapeles: copiar y pegar con wl-clipboard"
else
  falla "portapapeles: wl-paste no devolvió lo copiado"
fi

if en_sesion grim /tmp/captura-prueba.png 2>/dev/null \
  && [ "$(head -c 8 /tmp/captura-prueba.png | od -An -tx1 | tr -d ' \n')" = 89504e470d0a1a0a ]; then
  ok "captura de pantalla con grim (wlr-screencopy)"
else
  falla "no se pudo capturar la pantalla"
fi

if en_sesion dbus-send --session --print-reply --dest=org.freedesktop.Notifications \
  /org/freedesktop/Notifications org.freedesktop.Notifications.GetServerInformation 2>/dev/null \
  | grep -qi lxqt; then
  ok "notificaciones: lxqt-notificationd responde por D-Bus"
else
  falla "notificaciones: nadie responde en org.freedesktop.Notifications"
fi

# Portales (#41): captura y compartir pantalla por wlr; preferencias (modo
# oscuro) y acceso por un backend que los implemente.
# En el contenedor no hay systemd --user: se arranca PipeWire a mano (el
# portal wlr lo necesita para compartir pantalla) y se reinicia el portal
# para que D-Bus lo active con PipeWire y WAYLAND_DISPLAY ya disponibles.
# En la VM lo hace systemd.
en_sesion setsid pipewire >/tmp/pipewire.log 2>&1 &
sleep 2
pkill -u "$usuario" -f '^/usr/libexec/xdg-desktop-portal' || true
sleep 2
interfaces="$(en_sesion timeout 60 dbus-send --session --print-reply --dest=org.freedesktop.portal.Desktop \
  /org/freedesktop/portal/desktop org.freedesktop.DBus.Introspectable.Introspect 2>/dev/null || true)"
for i in FileChooser ScreenCast Screenshot Settings; do
  if grep -q "interface name=\"org.freedesktop.portal.$i\"" <<<"$interfaces"; then
    ok "portal $i disponible"
  else
    falla "falta el portal $i"
  fi
done
apagado="$(sed -n 's/^monitorOffCommand=//p' /etc/xdg/lxqt/power.conf 2>/dev/null)"
if [ -n "$apagado" ] && [ "${apagado%% *}" != xset ] && command -v "${apagado%% *}" >/dev/null; then
  ok "lxqt-powermanagement apaga pantallas con: $apagado"
else
  falla "monitorOffCommand no sirve en Wayland: '${apagado:-xset (por defecto)}'"
fi

# Apariencia "Noche" (Sprint 2): cada tema, icono e imagen que pide la
# configuración está instalado.
tema_iconos="$(sed -n "s/^icon_theme=//p" /etc/xdg/lxqt/lxqt.conf 2>/dev/null || true)"
if [ -n "$tema_iconos" ] && [ -f "/usr/share/icons/$tema_iconos/index.theme" ]; then
  ok "tema de iconos instalado: $tema_iconos"
else
  falla "el tema de iconos '${tema_iconos:-?}' de lxqt.conf no está instalado"
fi
tema_lxqt="$(sed -n "s/^theme=//p" /etc/xdg/lxqt/lxqt.conf 2>/dev/null || true)"
[ -n "$tema_lxqt" ] && [ -d "/usr/share/lxqt/themes/$tema_lxqt" ] \
  && ok "tema de LXQt instalado: $tema_lxqt" || falla "el tema de LXQt '${tema_lxqt:-?}' no existe"
tema_labwc="$(sed -n 's|.*<name>\(.*\)</name>.*|\1|p' "$rc" 2>/dev/null | head -1)"
[ -n "$tema_labwc" ] && [ -f "/usr/share/themes/$tema_labwc/openbox-3/themerc" ] \
  && ok "tema de ventanas de labwc instalado: $tema_labwc" || falla "el tema de labwc '${tema_labwc:-?}' no existe"
for archivo in \
  "$(sed -n 's/^icon=//p' /etc/xdg/lxqt/panel.conf 2>/dev/null)" \
  "$(sed -n 's/^Wallpaper=//p' /etc/xdg/pcmanfm-qt/lxqt/settings.conf 2>/dev/null)" \
  $(sed -n 's/^lock_command_wayland=//p' /etc/xdg/lxqt/session.conf | grep -o '/[^ ]*'); do
  if [ -n "$archivo" ] && [ -f "$archivo" ]; then
    ok "existe $archivo"
  else
    falla "falta un archivo de la apariencia: '${archivo}'"
  fi
done
# Fondo animado (#81): qml6 dibuja el ojo ASCII bajo las ventanas.
# vivos: PID de procesos del usuario que no son zombis (en el contenedor nadie
# recoge a los hijos de setsid -f).
vivos() {
  local p
  for p in $(pgrep -u "$usuario" "$@" || true); do
    [ "$(awk '{print $3}' "/proc/$p/stat" 2>/dev/null)" = Z ] || echo "$p"
  done
}
fondo_qml='qml6 .*/usr/share/nuxai/fondo/main.qml'
fondo_pid="$(vivos -f "$fondo_qml" | head -1)"
if [ -n "$fondo_pid" ]; then
  ok "el fondo animado corre como $usuario"
else
  falla "no corre el fondo animado ($fondo_qml)"
fi
pgrep -u root -f "$fondo_qml" >/dev/null && falla "el fondo animado corre como root"
[ -n "$(vivos -x swaybg)" ] && falla "swaybg corre junto al fondo animado"
en_sesion grim -g '200,200 400x300' /tmp/fondo-1.png 2>/dev/null || true
sleep 1
en_sesion grim -g '200,200 400x300' /tmp/fondo-2.png 2>/dev/null || true
if [ -s /tmp/fondo-1.png ] && [ -s /tmp/fondo-2.png ] && ! cmp -s /tmp/fondo-1.png /tmp/fondo-2.png; then
  ok "el fondo se mueve (dos capturas seguidas son distintas)"
else
  falla "el fondo no cambia entre dos capturas"
fi
if [ -n "$fondo_pid" ]; then
  tic="$(getconf CLK_TCK)"
  cpu0="$(awk '{print $14 + $15}' "/proc/$fondo_pid/stat")"
  sleep 10
  cpu1="$(awk '{print $14 + $15}' "/proc/$fondo_pid/stat")"
  rss="$(awk '/^VmRSS:/ {print $2}' "/proc/$fondo_pid/status")"
  pct="$(awk -v a="$cpu0" -v b="$cpu1" -v t="$tic" 'BEGIN {printf "%.1f", (b - a) / t / 10 * 100}')"
  echo "[sesion] MEDIDA: fondo animado, CPU ${pct} % de un núcleo durante 10 s, RSS $((rss / 1024)) MiB ($(nproc) núcleos, renderizador pixman, $(sed -n 's/^fps=//p' /etc/xdg/nuxai/fondo.conf) fps)"
fi
en_sesion sh /usr/share/nuxai/fondo/nuxai-fondo alternar >/dev/null 2>&1 || true
sleep 2
if [ -z "$(vivos -f "$fondo_qml")" ] && [ -n "$(vivos -f 'swaybg .*/usr/share/nuxai/fondos/')" ]; then
  ok "nuxai-fondo alternar pausa: queda el fondo fijo con swaybg"
else
  falla "nuxai-fondo alternar no pasó al fondo fijo"
fi
en_sesion sh /usr/share/nuxai/fondo/nuxai-fondo alternar >/dev/null 2>&1 || true
sleep 3
if [ -n "$(vivos -f "$fondo_qml")" ] && [ -z "$(vivos -x swaybg)" ]; then
  ok "nuxai-fondo alternar reanuda la animación"
else
  falla "nuxai-fondo alternar no volvió a la animación"
fi
plugin=""
for _ in $(seq 15); do
  fondo_pid="$(vivos -f "$fondo_qml" | head -1)"
  plugin="$(runuser -u "$usuario" -- cat "/proc/${fondo_pid:-0}/maps" 2>/dev/null | grep -o 'platforms/lib[a-z-]*' | sort -u | tr '\n' ' ' || true)"
  [ -n "$plugin" ] && break
  sleep 1
done
if grep -q 'platforms/libqwayland' <<<"$plugin"; then
  ok "el fondo animado usa el plugin Qt de Wayland"
else
  falla "el fondo animado no usa el plugin Qt de Wayland (plugins: ${plugin:-ninguno})"
fi
tema_sddm="$(sed -n "s/^Current=//p" /etc/sddm.conf.d/10-nuxai.conf 2>/dev/null || true)"
meta="/usr/share/sddm/themes/$tema_sddm/metadata.desktop"
if [ -n "$tema_sddm" ] && [ -f "$meta" ] \
  && [ -f "/usr/share/sddm/themes/$tema_sddm/$(sed -n 's/^MainScript=//p' "$meta")" ] \
  && grep -qx 'QtVersion=6' "$meta"; then
  ok "tema de SDDM instalado: $tema_sddm (Qt 6)"
else
  falla "el tema de SDDM '${tema_sddm:-?}' no está completo"
fi

# Bloqueo: lo último, porque deja la sesión bloqueada.
bloqueo="$(sed -n 's/^lock_command_wayland=//p' /etc/xdg/lxqt/session.conf)"
if [ -n "$bloqueo" ] && command -v "${bloqueo%% *}" >/dev/null; then
  ok "bloqueador de Wayland configurado: $bloqueo"
else
  falla "lock_command_wayland vacío o sin instalar: '$bloqueo'"
fi
en_sesion timeout 20 lxqt-leave --lockscreen >/dev/null 2>&1 || true
for _ in $(seq 10); do pgrep -u "$usuario" -x swaylock >/dev/null && break; sleep 1; done
if pgrep -u "$usuario" -x swaylock >/dev/null; then
  ok "lxqt-leave --lockscreen bloquea la sesión con swaylock"
else
  falla "lxqt-leave --lockscreen no arrancó el bloqueador"
fi
pgrep -u "$usuario" -x labwc >/dev/null || falla "labwc terminó al bloquear"

if [ "$fallos" -gt 0 ]; then
  echo "----- últimas líneas de la sesión -----"
  tail -n 40 "$log"
  echo "[sesion] $fallos comprobaciones fallaron"
  exit 1
fi
echo "[sesion] todas las comprobaciones pasaron"
INTERNO
