#!/usr/bin/env bash
# Prueba de scripts/release/preparar.sh (issue #63, ADR 0017).
# Arma carpetas de release falsas y comprueba que preparar.sh:
#   1. acepta una carpeta completa y escribe SHA256SUMS igual que firmar.sh;
#   2. rechaza una ISO que no coincide con su .sha256;
#   3. rechaza una carpeta sin SBOM o sin .manifest;
#   4. rechaza dos ISO en la misma carpeta;
#   5. rechaza un SBOM que no es JSON.
# Uso: tests/unit/preparar-release.sh
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
preparar="$raiz/scripts/release/preparar.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fallas=0
ok() { echo "[preparar] OK: $*"; }
falla() { echo "[preparar] FALLA: $*"; fallas=$((fallas + 1)); }

carpeta() { # carpeta <dir>: release completa y coherente
  local d="$1" n="nuxai-0.1.0-amd64"
  mkdir -p "$d"
  printf 'iso falsa\n' >"$d/$n.iso"
  (cd "$d" && sha256sum "$n.iso" >"$n.iso.sha256")
  printf 'bash 5.3-1\n' >"$d/$n.manifest"
  printf '{"spdxVersion": "SPDX-2.3"}\n' >"$d/$n.spdx.json"
}

espera() { # espera <0|1> <descripción> <dir>
  local quiere="$1" desc="$2" dir="$3" rc=0 salida
  salida=$(bash "$preparar" "$dir" 2>&1) || rc=$?
  if { [ "$quiere" = 0 ] && [ "$rc" = 0 ]; } || { [ "$quiere" = 1 ] && [ "$rc" != 0 ]; }; then
    ok "$desc"
  else
    falla "$desc (código $rc)"; echo "$salida"
  fi
}

# 1. Carpeta completa.
carpeta "$tmp/buena"
espera 0 "carpeta completa" "$tmp/buena"
esperado=$(cd "$tmp/buena" && LC_ALL=C sha256sum nuxai-*.iso nuxai-*.manifest nuxai-*.spdx.json | LC_ALL=C sort -k2)
if [ -f "$tmp/buena/SHA256SUMS" ] && [ "$(cat "$tmp/buena/SHA256SUMS")" = "$esperado" ]; then
  ok "SHA256SUMS igual al de firmar.sh"
else
  falla "SHA256SUMS distinto del de firmar.sh"
fi

# 2. ISO alterada después de calcular su suma.
carpeta "$tmp/alterada"
printf 'otra cosa\n' >"$tmp/alterada/nuxai-0.1.0-amd64.iso"
espera 1 "ISO que no coincide con su .sha256" "$tmp/alterada"

# 3. Falta el SBOM o el .manifest.
carpeta "$tmp/sin-sbom"; rm "$tmp/sin-sbom/nuxai-0.1.0-amd64.spdx.json"
espera 1 "carpeta sin SBOM" "$tmp/sin-sbom"
carpeta "$tmp/sin-manifest"; rm "$tmp/sin-manifest/nuxai-0.1.0-amd64.manifest"
espera 1 "carpeta sin .manifest" "$tmp/sin-manifest"

# 4. Dos ISO.
carpeta "$tmp/dos"
cp "$tmp/dos/nuxai-0.1.0-amd64.iso" "$tmp/dos/nuxai-0.2.0-amd64.iso"
espera 1 "dos ISO en la misma carpeta" "$tmp/dos"

# 5. SBOM que no es JSON.
carpeta "$tmp/sbom-roto"; printf 'no es json\n' >"$tmp/sbom-roto/nuxai-0.1.0-amd64.spdx.json"
espera 1 "SBOM que no es JSON" "$tmp/sbom-roto"

if [ "$fallas" -gt 0 ]; then
  echo "[preparar] $fallas fallas"; exit 1
fi
echo "[preparar] todo bien"
