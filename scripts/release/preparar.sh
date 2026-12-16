#!/usr/bin/env bash
# Prepara una carpeta de release de Nuxai para firmarla (ADR 0017, #63).
#
# Comprueba que la carpeta tiene exactamente una ISO con su .sha256, su
# .manifest y su SBOM (.spdx.json), que la ISO coincide con su suma y que el
# SBOM es JSON, y escribe SHA256SUMS con el mismo formato que firmar.sh.
# No firma: la firma la hace la mantenedora con firmar.sh, fuera del CI.
#
# Uso: scripts/release/preparar.sh <carpeta-de-la-release>
set -euo pipefail

dir="${1:-}"
[ -d "$dir" ] || { echo "Uso: $0 <carpeta-de-la-release>" >&2; exit 2; }
cd "$dir"
shopt -s nullglob

isos=(nuxai-*.iso)
[ "${#isos[@]}" -eq 1 ] || { echo "Tiene que haber exactamente una ISO nuxai-*.iso (hay ${#isos[@]})." >&2; exit 1; }
iso="${isos[0]}"
base="${iso%.iso}"
for f in "$iso.sha256" "$base.manifest" "$base.spdx.json"; do
  [ -s "$f" ] || { echo "Falta $f o está vacío." >&2; exit 1; }
done

sha256sum --quiet --check "$iso.sha256" || { echo "$iso no coincide con $iso.sha256." >&2; exit 1; }
python3 -I -c 'import json, sys; json.load(open(sys.argv[1], encoding="utf-8"))' "$base.spdx.json" \
  || { echo "$base.spdx.json no es JSON válido." >&2; exit 1; }

LC_ALL=C sha256sum "$iso" "$base.manifest" "$base.spdx.json" | LC_ALL=C sort -k2 >SHA256SUMS
echo "Preparado: $dir/SHA256SUMS"
cat SHA256SUMS
