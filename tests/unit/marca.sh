#!/usr/bin/env bash
# Prueba de las imágenes de marca (issue #79).
# Regenera el logo y el fondo con scripts/build/generar-fondo.py en un
# contenedor ubuntu:26.04 (Pillow de Ubuntu) y comprueba que:
#   1. logo.svg del repo es idéntico al que genera el script;
#   2. logo.svg es el logo 09J: 21 puntos y nada más que círculos;
#   3. logo.png es 256x256 con transparencia y fondos/noche.png 2560x1440.
# Uso: tests/unit/marca.sh
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
imagen="${NUXAI_IMAGEN:-ubuntu:26.04}"
motor="${NUXAI_MOTOR:-}"
for m in podman docker; do
  [ -n "$motor" ] && break
  if command -v "$m" >/dev/null 2>&1; then motor="$m"; break; fi
done
[ -n "$motor" ] || { echo "Error: hace falta podman o docker." >&2; exit 1; }

# shellcheck disable=SC2016  # el script corre dentro del contenedor
"$motor" run --rm -v "$raiz:/repo:ro" "$imagen" bash -euo pipefail -c '
  fallas=0
  ok() { echo "[marca] OK: $*"; }
  falla() { echo "[marca] FALLA: $*"; fallas=$((fallas + 1)); }
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq >/dev/null
  apt-get install -y -qq --no-install-recommends python3-pil >/dev/null
  salida=$(mktemp -d)
  python3 /repo/scripts/build/generar-fondo.py "$salida" >/dev/null
  repo=/repo/distro/branding/usr/share/nuxai

  if cmp -s "$salida/logo.svg" "$repo/logo.svg"; then
    ok "logo.svg del repo coincide con el script"
  else
    falla "logo.svg del repo no coincide; regenera con scripts/build/generar-fondo.py"
  fi
  puntos=$(grep -o "<circle " "$repo/logo.svg" | wc -l || true)
  otros=$(grep -oE "<(path|rect|line|polyline|polygon|ellipse|image) " "$repo/logo.svg" | wc -l || true)
  if [ "$puntos" -eq 21 ] && [ "$otros" -eq 0 ]; then
    ok "logo.svg tiene los 21 puntos del logo 09J"
  else
    falla "logo.svg tiene $puntos puntos y $otros otras figuras (se esperan 21 y 0)"
  fi
  python3 - "$repo" <<PY || fallas=$((fallas + 1))
import sys
from PIL import Image
repo = sys.argv[1]
logo = Image.open(f"{repo}/logo.png")
fondo = Image.open(f"{repo}/fondos/noche.png")
ok = True
if logo.size != (256, 256) or logo.mode != "RGBA" or logo.getextrema()[3][0] != 0:
    print(f"[marca] FALLA: logo.png es {logo.size} {logo.mode}, se espera 256x256 RGBA con transparencia")
    ok = False
else:
    print("[marca] OK: logo.png 256x256 con transparencia")
if fondo.size != (2560, 1440):
    print(f"[marca] FALLA: noche.png es {fondo.size}, se espera 2560x1440")
    ok = False
else:
    print("[marca] OK: fondos/noche.png 2560x1440")
sys.exit(0 if ok else 1)
PY
  if [ "$fallas" -eq 0 ]; then echo "[marca] todas las comprobaciones pasaron"; else exit 1; fi
'
