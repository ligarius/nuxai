#!/usr/bin/env bash
# Verificación pendiente P11 (auditoría del estándar): ¿cabe WebKitGTK, el
# motor web de Tauri 2 en Linux, en el presupuesto del equipo de 4 GB?
#
# En un contenedor ubuntu:26.04 arranca labwc sin pantalla (backend headless
# de wlroots, como tests/integration/sesion-wayland-headless.sh), abre una
# ventana GTK 3 con un WebView de WebKitGTK 4.1 que muestra una página local
# mínima (tests/performance/webkit-pss.py), espera a que se asiente y suma el
# PSS de sus procesos (proceso principal, WebKitWebProcess y
# WebKitNetworkProcess) leyendo /proc/<pid>/smaps_rollup.
#
# Límites de la medición, para leer bien la cifra:
#   - Es un contenedor en el runner, no la VM de 4 GB: el PSS de un proceso no
#     depende de la RAM total, pero las bibliotecas compartidas con el resto
#     del escritorio sí cambian el reparto del PSS.
#   - El proceso principal es Python + PyGObject, no Rust: Tauri ahorra el
#     intérprete y añade su propio binario.
#   - Página vacía: una interfaz React real suma su montón de JavaScript y DOM.
#   - Sin el sandbox de bubblewrap de WebKit, que no funciona dentro de un
#     contenedor sin privilegios.
#
# Imprime una línea NUXAI-WEBKIT con las cifras en MiB.
# Uso: tests/performance/webkit-pss.sh
# Variables: NUXAI_IMAGEN (ubuntu:26.04), NUXAI_MOTOR (podman o docker),
#   NUXAI_ESPERA_S (20, segundos de reposo antes de medir).
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
imagen="${NUXAI_IMAGEN:-ubuntu:26.04}"
espera="${NUXAI_ESPERA_S:-20}"
motor="${NUXAI_MOTOR:-}"
for m in podman docker; do
  [ -n "$motor" ] && break
  if command -v "$m" >/dev/null 2>&1; then motor="$m"; break; fi
done
[ -n "$motor" ] || { echo "Error: hace falta podman o docker." >&2; exit 1; }

# shellcheck disable=SC2016  # el script corre dentro del contenedor
"$motor" run --rm -e ESPERA="$espera" -v "$raiz:/nuxai:ro" "$imagen" bash -euo pipefail -c '
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq >/dev/null
  apt-get install -y -qq --no-install-recommends labwc dbus python3-gi \
    gir1.2-gtk-3.0 gir1.2-webkit2-4.1 >/tmp/apt.log 2>&1 \
    || { tail -n 30 /tmp/apt.log; echo "[webkit] FALLA: apt"; exit 1; }
  echo "[webkit] WebKitGTK: $(dpkg-query -W -f "\${Version}" libwebkit2gtk-4.1-0)"

  useradd -m -s /bin/bash medidor
  uid=$(id -u medidor); rt=/run/user/$uid
  install -d -m 700 -o medidor -g medidor "$rt"
  entorno=(HOME=/home/medidor USER=medidor PATH=/usr/bin:/bin LANG=C.UTF-8
    XDG_RUNTIME_DIR="$rt" WLR_BACKENDS=headless WLR_RENDERER=pixman
    WLR_LIBINPUT_NO_DEVICES=1)
  runuser -u medidor -- env -i "${entorno[@]}" setsid dbus-run-session labwc \
    >/tmp/labwc.log 2>&1 &
  for _ in $(seq 30); do [ -S "$rt/wayland-0" ] && break; sleep 1; done
  [ -S "$rt/wayland-0" ] || { cat /tmp/labwc.log; echo "[webkit] FALLA: labwc"; exit 1; }

  runuser -u medidor -- env -i "${entorno[@]}" WAYLAND_DISPLAY=wayland-0 \
    GDK_BACKEND=wayland WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1 \
    python3 /nuxai/tests/performance/webkit-pss.py >/tmp/app.log 2>&1 &
  for _ in $(seq 60); do pgrep -u medidor -f WebKitWebProcess >/dev/null && break; sleep 1; done
  pgrep -u medidor -f WebKitWebProcess >/dev/null \
    || { cat /tmp/app.log; echo "[webkit] FALLA: no arrancó WebKitWebProcess"; exit 1; }
  sleep "$ESPERA"

  # Como el propio usuario: root sin CAP_SYS_PTRACE no puede leer smaps de otro.
  pss() { runuser -u medidor -- awk "/^Pss:/ {s+=\$2} END {print s+0}" "/proc/$1/smaps_rollup" 2>/dev/null || echo 0; }
  suma() { local t=0 p; for p in $(pgrep -u medidor -f "$1" || true); do t=$((t + $(pss "$p"))); done; echo "$t"; }
  principal=$(suma "webkit-pss.py"); web=$(suma WebKitWebProcess); red=$(suma WebKitNetworkProcess)
  total=$((principal + web + red))
  mib() { echo $(( ($1 + 512) / 1024 )); }
  echo "NUXAI-WEBKIT pss_total_mib=$(mib $total) principal_mib=$(mib $principal) web_mib=$(mib $web) red_mib=$(mib $red) reposo_s=$ESPERA"
  if [ "$web" -eq 0 ] || [ "$principal" -eq 0 ]; then
    echo "[webkit] FALLA: la ventana o el proceso web no siguen vivos"
    ps -u medidor -o pid,rss,args || true
    tail -n 40 /tmp/app.log
    exit 1
  fi
'
