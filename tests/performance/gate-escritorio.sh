#!/usr/bin/env bash
# Gate de escritorio (#138): ¿cuánto cuesta la interfaz del asistente con
# Tauri 2 (WebKitGTK) frente a la misma interfaz en Qt 6/QML?
#
# En un contenedor ubuntu:26.04 arranca labwc sin pantalla (backend headless
# de wlroots, como tests/performance/webkit-pss.sh), compila la app Tauri de
# tests/fixtures/gate-escritorio/tauri con el cargo de Ubuntu y abre, una
# detrás de otra, la app Tauri y la app QML equivalente (qml/main.qml, con el
# visor qml de qml-qt6). Las dos muestran 20 mensajes y una respuesta de 300
# fragmentos en streaming simulado (uno cada 10 ms).
#
# Por cada app y repetición mide:
#   - primer_render_ms: desde el lanzamiento hasta la línea
#     NUXAI-PRIMER-RENDER (Tauri: la página terminó de cargar; QML: primer
#     cuadro dibujado).
#   - pss_mib: suma del PSS (/proc/<pid>/smaps_rollup) de los procesos de la
#     app tras NUXAI_ESPERA_S segundos (el streaming ya terminó).
#   - pico_rss_mib: suma de VmHWM (pico de RSS) de esos procesos. Es RSS, no
#     PSS: cuenta entera cada biblioteca compartida.
#
# Límites, para leer bien las cifras:
#   - Contenedor en el runner, no la VM de 4 GB: el PSS de un proceso no
#     depende de la RAM total, pero lo que comparte con el resto del
#     escritorio sí cambia el reparto.
#   - Render por software (pixman) y sin el sandbox de bubblewrap de WebKit,
#     que no funciona en un contenedor sin privilegios.
#   - Interfaz de ejemplo, no AI Desktop: una interfaz React real suma su
#     JavaScript.
#
# Imprime una línea NUXAI-GATE por app y repetición.
# Uso: tests/performance/gate-escritorio.sh
# Variables: NUXAI_IMAGEN (ubuntu:26.04), NUXAI_MOTOR (podman o docker),
#   NUXAI_ESPERA_S (15), NUXAI_REPETICIONES (3), NUXAI_CA_EXTRA (certificado
#   de un proxy con inspección TLS, para que cargo baje de crates.io).
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
imagen="${NUXAI_IMAGEN:-ubuntu:26.04}"
espera="${NUXAI_ESPERA_S:-15}"
repeticiones="${NUXAI_REPETICIONES:-3}"
motor="${NUXAI_MOTOR:-}"
for m in podman docker; do
  [ -n "$motor" ] && break
  if command -v "$m" >/dev/null 2>&1; then motor="$m"; break; fi
done
[ -n "$motor" ] || { echo "Error: hace falta podman o docker." >&2; exit 1; }
extra=()
if [ -n "${NUXAI_CA_EXTRA:-}" ]; then
  extra=(-v "$NUXAI_CA_EXTRA:/ca-extra.crt:ro" -e CARGO_HTTP_CAINFO=/ca-extra.crt)
fi

# shellcheck disable=SC2016  # el script corre dentro del contenedor
"$motor" run --rm -e ESPERA="$espera" -e REPETICIONES="$repeticiones" \
  "${extra[@]}" -v "$raiz:/nuxai:ro" "$imagen" bash -euo pipefail -c '
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq >/dev/null
  apt-get install -y -qq --no-install-recommends labwc dbus ca-certificates \
    cargo rustc pkg-config gcc libc6-dev libwebkit2gtk-4.1-dev libgtk-3-dev \
    libsoup-3.0-dev qml-qt6 qml6-module-qtquick qml6-module-qtquick-controls \
    qml6-module-qtquick-layouts qml6-module-qtquick-window \
    qml6-module-qtquick-templates qml6-module-qtqml-workerscript \
    qt6-wayland procps >/tmp/apt.log 2>&1 \
    || { tail -n 30 /tmp/apt.log; echo "[gate] FALLA: apt"; exit 1; }
  echo "[gate] WebKitGTK $(dpkg-query -W -f "\${Version}" libwebkit2gtk-4.1-0)," \
    "Qt $(dpkg-query -W -f "\${Version}" libqt6core6t64 2>/dev/null || dpkg-query -W -f "\${Version}" libqt6core6)," \
    "$(rustc --version)"

  cp -r /nuxai/tests/fixtures/gate-escritorio /tmp/gate
  ( cd /tmp/gate/tauri && CARGO_TARGET_DIR=/tmp/target cargo build --release --locked -q ) \
    >/tmp/cargo.log 2>&1 || { tail -n 40 /tmp/cargo.log; echo "[gate] FALLA: cargo build"; exit 1; }
  install -m 755 /tmp/target/release/nuxai-gate-tauri /usr/local/bin/

  useradd -m -s /bin/bash medidor
  uid=$(id -u medidor); rt=/run/user/$uid
  install -d -m 700 -o medidor -g medidor "$rt"
  entorno=(HOME=/home/medidor USER=medidor PATH=/usr/local/bin:/usr/bin:/bin
    LANG=C.UTF-8 XDG_RUNTIME_DIR="$rt" WLR_BACKENDS=headless
    WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1)
  runuser -u medidor -- env -i "${entorno[@]}" setsid dbus-run-session labwc \
    >/tmp/labwc.log 2>&1 &
  for _ in $(seq 30); do [ -S "$rt/wayland-0" ] && break; sleep 1; done
  [ -S "$rt/wayland-0" ] || { cat /tmp/labwc.log; echo "[gate] FALLA: labwc"; exit 1; }
  app_env=("${entorno[@]}" WAYLAND_DISPLAY=wayland-0 GDK_BACKEND=wayland
    QT_QPA_PLATFORM=wayland WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1)

  # Como el propio usuario: root sin CAP_SYS_PTRACE no lee smaps de otro.
  campo() { runuser -u medidor -- awk -v c="$2" "\$1 == c {s+=\$2} END {print s+0}" "$1" 2>/dev/null || echo 0; }
  suma() { # $1 = campo, resto = patrones de pgrep -f
    local c=$1 t=0 p pat; shift
    for pat in "$@"; do
      for p in $(pgrep -u medidor -f "$pat" || true); do
        if [ "$c" = Pss: ]; then t=$((t + $(campo "/proc/$p/smaps_rollup" Pss:)))
        else t=$((t + $(campo "/proc/$p/status" VmHWM:))); fi
      done
    done
    echo "$t"
  }
  mib() { echo $(( ($1 + 512) / 1024 )); }

  medir() { # $1 = nombre, $2 = orden, resto = patrones de sus procesos
    local nombre=$1 orden=$2 i t0 render pss pico; shift 2
    for i in $(seq "$REPETICIONES"); do
      : >/tmp/app.log
      t0=$(date +%s%3N)
      runuser -u medidor -- env -i "${app_env[@]}" sh -c "exec $orden" >/tmp/app.log 2>&1 &
      render=""
      for _ in $(seq 600); do
        render=$(grep -o "NUXAI-PRIMER-RENDER [0-9]*" /tmp/app.log | head -n 1 | cut -d" " -f2 || true)
        [ -n "$render" ] && break
        sleep 0.1
      done
      if [ -z "$render" ]; then
        tail -n 40 /tmp/app.log; echo "[gate] FALLA: $nombre no dibujó en 60 s"; exit 1
      fi
      sleep "$ESPERA"
      pss=$(suma Pss: "$@"); pico=$(suma VmHWM: "$@")
      if [ "$pss" -eq 0 ]; then
        tail -n 40 /tmp/app.log; echo "[gate] FALLA: $nombre no sigue viva"; exit 1
      fi
      echo "NUXAI-GATE app=$nombre rep=$i primer_render_ms=$((render - t0)) pss_mib=$(mib "$pss") pico_rss_mib=$(mib "$pico") reposo_s=$ESPERA"
      pkill -u medidor -f "$1" || true
      for pat in "$@"; do pkill -u medidor -f "$pat" || true; done
      sleep 2
    done
  }

  medir tauri /usr/local/bin/nuxai-gate-tauri nuxai-gate-tauri WebKitWebProcess WebKitNetworkProcess
  medir qml "/usr/lib/qt6/bin/qml /tmp/gate/qml/main.qml" "qml /tmp/gate/qml/main.qml"
'
