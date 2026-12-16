#!/usr/bin/env bash
# La llave pública de releases (distro/keys/nuxai-release.asc, ADR 0017 y
# 0030) es la que documenta release.md: misma huella primaria, solo de
# certificación, y con una subllave de firma vigente.
# Uso: tests/unit/llave-publicada.sh
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
llave="$raiz/distro/keys/nuxai-release.asc"
doc="$raiz/docs/development/release.md"
GNUPGHOME="$(mktemp -d)"
export GNUPGHOME
trap 'rm -rf "$GNUPGHOME"' EXIT
fallas=0
ok() { echo "[llave] OK: $*"; }
falla() { echo "[llave] FALLA: $*"; fallas=$((fallas + 1)); }

[ -s "$llave" ] || { echo "[llave] FALLA: no existe $llave"; exit 1; }
datos="$(gpg --show-keys --with-colons --with-subkey-fingerprints "$llave" 2>/dev/null)"
huella="$(awk -F: '/^pub/ { p = 1; next } p && /^fpr/ { print $10; exit }' <<<"$datos")"
if [ "$(grep -c '^pub' <<<"$datos")" -eq 1 ]; then ok "una sola llave primaria"; else falla "el archivo no tiene una sola llave primaria"; fi
if grep -q "\`$huella\`" "$doc"; then ok "la huella $huella está en release.md"; else falla "release.md no documenta la huella $huella"; fi
capac="$(awk -F: '/^pub/ { print $12; exit }' <<<"$datos")"
if [[ "$capac" != *s* ]]; then ok "la primaria no firma (capacidades: $capac)"; else falla "la primaria también firma"; fi
ahora="$(date +%s)"
vigente="$(awk -F: -v t="$ahora" '/^sub/ && $12 ~ /s/ && $2 != "r" && ($7 == "" || $7 > t) { n++ } END { print n + 0 }' <<<"$datos")"
if [ "$vigente" -ge 1 ]; then ok "hay una subllave de firma vigente"; else falla "no hay subllave de firma vigente"; fi

[ "$fallas" -eq 0 ] || { echo "[llave] $fallas fallas"; exit 1; }
echo "[llave] todo bien"
