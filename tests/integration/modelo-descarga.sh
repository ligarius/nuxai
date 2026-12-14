#!/usr/bin/env bash
# Descarga real del modelo inicial con nuxai-modelo (ADR 0022, #124): de la
# revisión fijada de Hugging Face, verificada por SHA-256 y solo por HTTPS a
# huggingface.co y sus CDN. Corre el servicio directamente (sin systemd),
# como un usuario normal, sobre una carpeta temporal. Necesita red.
# Uso: tests/integration/modelo-descarga.sh [carpeta]   (por defecto una temporal)
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
conf="$raiz/integrations/systemd/modelo-inicial.conf"
dir="${1:-$(mktemp -d)}"
archivo="$(sed -n 's/^ARCHIVO=//p' "$conf")"
suma="$(sed -n 's/^SHA256=//p' "$conf")"

t0=$(date +%s)
salida="$(printf '{"orden":"descargar"}\n' |
  NUXAI_MODELO_CONF="$conf" NUXAI_MODELO_DIR="$dir" python3 -I "$raiz/distro/ia/nuxai-modelo" servicio || true)"
echo "$salida" | grep -v '^…' || true
t=$(($(date +%s) - t0))
if ! grep -q '^OK instalado' <<<"$salida"; then
  echo "[modelo-descarga] FALLA: no se instaló"
  exit 1
fi
echo "${suma}  ${dir}/${archivo}" | sha256sum -c --quiet - || { echo "[modelo-descarga] FALLA: suma"; exit 1; }
echo "[modelo-descarga] OK: $archivo descargado y verificado en ${t} s ($(du -m "$dir/$archivo" | cut -f1) MiB)"
