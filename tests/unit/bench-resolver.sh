#!/usr/bin/env bash
# Prueba de scripts/bench/resolver-hf.py (ADR 0020, issue de medición de candidatos).
# Con una respuesta de la API de Hugging Face de ejemplo (?blobs=true, formato que
# usa huggingface_hub: siblings[].lfs.sha256, sha, cardData.license) comprueba que:
#   1. elige el único .gguf que contiene el patrón y da revisión, suma y licencia;
#   2. falla si el patrón es ambiguo o no encuentra nada;
#   3. falla si la API no da el SHA-256 (sin suma no se usa un modelo).
# Uso: tests/unit/bench-resolver.sh
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
resolver="$raiz/scripts/bench/resolver-hf.py"
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
fallas=0
ok() { echo "[bench-resolver] OK: $*"; }
falla() { echo "[bench-resolver] FALLA: $*"; fallas=$((fallas + 1)); }

suma=$(printf 'a%.0s' $(seq 64))
cat >"$t/api.json" <<JSON
{
  "id": "ejemplo/Modelo-GGUF",
  "sha": "0123456789abcdef0123456789abcdef01234567",
  "cardData": {"license": "apache-2.0", "base_model": "ejemplo/Modelo"},
  "siblings": [
    {"rfilename": "README.md", "size": 10},
    {"rfilename": "Modelo-Q4_K_M.gguf", "size": 1000,
     "lfs": {"sha256": "$suma", "size": 1000, "pointerSize": 130}},
    {"rfilename": "Modelo-Q8_0.gguf", "size": 2000,
     "lfs": {"sha256": "$suma", "size": 2000, "pointerSize": 130}},
    {"rfilename": "Modelo-Q5_K_M.gguf", "size": 1500}
  ]
}
JSON

if python3 -I "$resolver" "$t/api.json" Q4_K_M >"$t/meta.env"; then
  # shellcheck disable=SC1091
  . "$t/meta.env"
  if [ "$ARCHIVO" = Modelo-Q4_K_M.gguf ] && [ "$SHA256" = "$suma" ] &&
    [ "$REVISION" = 0123456789abcdef0123456789abcdef01234567 ] &&
    [ "$LICENCIA" = apache-2.0 ] && [ "$TAMANO" = 1000 ]; then
    ok "elige el archivo y da revisión, suma, tamaño y licencia"
  else
    falla "valores inesperados: $(tr '\n' ' ' <"$t/meta.env")"
  fi
else
  falla "no resolvió un patrón con un único archivo"
fi

if python3 -I "$resolver" "$t/api.json" .gguf >/dev/null 2>&1; then
  falla "aceptó un patrón ambiguo"
else
  ok "rechaza un patrón ambiguo"
fi

if python3 -I "$resolver" "$t/api.json" Q2_K >/dev/null 2>&1; then
  falla "aceptó un patrón sin archivos"
else
  ok "rechaza un patrón sin archivos"
fi

if python3 -I "$resolver" "$t/api.json" Q5_K_M >/dev/null 2>&1; then
  falla "aceptó un archivo sin SHA-256"
else
  ok "rechaza un archivo sin SHA-256"
fi

[ "$fallas" -eq 0 ] || exit 1
