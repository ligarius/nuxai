#!/usr/bin/env bash
# Compila y prueba el núcleo del asistente (ADR 0033, #182) en ubuntu:26.04
# con Qt 6 de Ubuntu: formato (clang-format), avisos como errores y QTest
# (cliente del gateway por socket Unix, SSE y QML sin red).
#
# Uso: tests/unit/asistente-nucleo.sh   (necesita podman o docker)
#   NUXAI_FORMATEAR=1  reescribe el formato en vez de solo comprobarlo.
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
imagen="${NUXAI_IMAGEN:-ubuntu:26.04}"
motor="${NUXAI_MOTOR:-}"
for m in podman docker; do
  [ -n "$motor" ] && break
  if command -v "$m" >/dev/null 2>&1; then motor="$m"; break; fi
done
[ -n "$motor" ] || { echo "Error: hace falta podman o docker." >&2; exit 1; }
sudo_cmd=()
if [ "$motor" = docker ] && ! docker info >/dev/null 2>&1; then sudo_cmd=(sudo); fi
montaje=ro
if [ "${NUXAI_FORMATEAR:-0}" = 1 ]; then montaje=rw; fi

# shellcheck disable=SC2016  # el script corre dentro del contenedor
"${sudo_cmd[@]}" "$motor" run --rm -e NUXAI_FORMATEAR="${NUXAI_FORMATEAR:-0}" \
  -v "$raiz/applications/ai-desktop:/src:$montaje" "$imagen" bash -euo pipefail -c '
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq >/dev/null
  apt-get install -y -qq --no-install-recommends cmake g++ make clang-format \
    qt6-base-dev qt6-declarative-dev qml6-module-qtquick qml6-module-qtquick-controls \
    qml6-module-qtquick-layouts qml6-module-qtquick-templates qml6-module-qtqml-workerscript \
    qml6-module-qtquick-window >/dev/null
  echo "[asistente] $(g++ --version | head -n1); Qt $(dpkg-query -W -f "\${Version}" qt6-base-dev); $(clang-format --version)"
  mapfile -t fuentes < <(find /src/src /src/tests -name "*.cpp" -o -name "*.h" | sort)
  if [ "$NUXAI_FORMATEAR" = 1 ]; then
    clang-format -i "${fuentes[@]}"
  elif ! clang-format --dry-run --Werror "${fuentes[@]}"; then
    echo "[asistente] FALLA: formato (NUXAI_FORMATEAR=1 tests/unit/asistente-nucleo.sh lo corrige)"; exit 1
  fi
  echo "[asistente] OK: formato"
  cmake -S /src -B /tmp/b -DCMAKE_BUILD_TYPE=Debug >/dev/null
  cmake --build /tmp/b -j"$(nproc)" >/tmp/build.log 2>&1 || { cat /tmp/build.log; echo "[asistente] FALLA: compilación"; exit 1; }
  echo "[asistente] OK: compila con -Wall -Wextra -Wpedantic -Werror"
  QT_QPA_PLATFORM=offscreen /tmp/b/prueba_nucleo
  QT_QPA_PLATFORM=offscreen /tmp/b/prueba_ventana
  echo "[asistente] todo correcto"
'
