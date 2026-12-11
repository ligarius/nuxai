#!/usr/bin/env bash
# Firma una release de Nuxai con la llave OpenPGP de la mantenedora (ADR 0017).
#
# Escribe SHA256SUMS con las sumas de la ISO, su .manifest y su SBOM, y la
# firma separada SHA256SUMS.gpg. Se corre en el equipo de la mantenedora con
# el token conectado: gpg pide el PIN y la llave privada nunca sale del token.
# Nunca en el CI: la llave no debe estar ahí.
#
# Uso: scripts/release/firmar.sh <carpeta-de-la-release>
#      NUXAI_LLAVE=<huella o correo>   llave a usar (por defecto, la de gpg)
set -euo pipefail

if [ -n "${CI:-}" ] || [ -n "${GITHUB_ACTIONS:-}" ]; then
  echo "firmar.sh no corre en el CI: la llave privada vive en el token de la mantenedora." >&2
  exit 1
fi
dir="${1:-}"
[ -d "$dir" ] || { echo "Uso: $0 <carpeta-de-la-release>" >&2; exit 2; }
command -v gpg >/dev/null || { echo "Falta gpg (paquete gnupg)." >&2; exit 1; }

cd "$dir"
shopt -s nullglob
archivos=(nuxai-*.iso nuxai-*.manifest nuxai-*.spdx.json)
[ "${#archivos[@]}" -gt 0 ] || { echo "No hay archivos nuxai-* en $dir" >&2; exit 1; }
isos=(nuxai-*.iso)
[ "${#isos[@]}" -gt 0 ] || { echo "No hay ninguna ISO en $dir" >&2; exit 1; }

LC_ALL=C sha256sum "${archivos[@]}" | LC_ALL=C sort -k2 >SHA256SUMS
llave=()
[ -n "${NUXAI_LLAVE:-}" ] && llave=(--local-user "$NUXAI_LLAVE")
gpg --batch --yes "${llave[@]}" --armor --detach-sign --output SHA256SUMS.gpg SHA256SUMS
echo "Firmado: $dir/SHA256SUMS.gpg"
cat SHA256SUMS
