#!/usr/bin/env bash
# Prueba scripts/setup/dev-env.sh y scripts/setup/vm-vacia.sh en hosts limpios:
# contenedores oficiales ubuntu:24.04 y ubuntu:26.04 (sin KVM, usa TCG).
# Comprueba: --check falla en un host limpio, la instalación funciona,
# una segunda ejecución no instala nada (idempotencia) y la VM vacía arranca.
#
# Uso: tests/installation/dev-env-contenedor.sh [versión...]
set -euo pipefail
cd "$(dirname "$0")/../.."

motor=""
for m in podman docker; do
  if command -v "$m" >/dev/null 2>&1; then motor="$m"; break; fi
done
[ -n "$motor" ] || { echo "Hace falta podman o docker." >&2; exit 1; }

versiones=("$@")
[ "${#versiones[@]}" -gt 0 ] || versiones=(24.04 26.04)

fallos=0
for v in "${versiones[@]}"; do
  echo "=== ubuntu:$v"
  if "$motor" run --rm -v "$PWD:/repo:ro" -w /repo "ubuntu:$v" bash -c '
    set -uo pipefail
    if scripts/setup/dev-env.sh --check >/dev/null 2>&1; then
      echo "FALLO: --check pasó en un host limpio"; exit 1
    fi
    scripts/setup/dev-env.sh >/tmp/1.log 2>&1 || { cat /tmp/1.log; echo "FALLO: 1ª ejecución"; exit 1; }
    scripts/setup/dev-env.sh >/tmp/2.log 2>&1 || { cat /tmp/2.log; echo "FALLO: 2ª ejecución"; exit 1; }
    grep -q "todos los paquetes están instalados" /tmp/2.log || { echo "FALLO: la 2ª ejecución no es idempotente"; exit 1; }
    scripts/setup/dev-env.sh --check >/dev/null || { echo "FALLO: --check tras instalar"; exit 1; }
    scripts/setup/vm-vacia.sh 40 | tail -2 || { echo "FALLO: vm-vacia"; exit 1; }
    echo "OK"
  '; then
    echo "=== ubuntu:$v OK"
  else
    echo "=== ubuntu:$v FALLO"; fallos=1
  fi
done
exit "$fallos"
