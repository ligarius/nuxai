#!/usr/bin/env bash
# Verifica una release de Nuxai: la firma de SHA256SUMS con la llave pública
# de la mantenedora y luego la suma de cada archivo (ADR 0017).
#
# Uso: scripts/release/verificar.sh <carpeta-de-la-release> <llave-publica.asc>
# Sale con 0 solo si la firma es de esa llave y todas las sumas coinciden.
set -euo pipefail

dir="${1:-}"
publica="${2:-}"
if [ ! -d "$dir" ] || [ ! -f "$publica" ]; then
  echo "Uso: $0 <carpeta-de-la-release> <llave-publica.asc>" >&2
  exit 2
fi
for b in gpg gpgv sha256sum; do
  command -v "$b" >/dev/null || { echo "Falta $b." >&2; exit 1; }
done
if [ ! -f "$dir/SHA256SUMS" ] || [ ! -f "$dir/SHA256SUMS.gpg" ]; then
  echo "Faltan SHA256SUMS o SHA256SUMS.gpg en $dir" >&2
  exit 1
fi

# Anillo temporal con solo la llave pública dada: gpgv no confía en nada más.
t="$(mktemp -d)"
trap 'rm -rf "$t"' EXIT
gpg --batch --quiet --dearmor --output "$t/anillo.gpg" "$publica"
gpgv --keyring "$t/anillo.gpg" "$dir/SHA256SUMS.gpg" "$dir/SHA256SUMS"
(cd "$dir" && sha256sum --check --strict SHA256SUMS)
echo "OK: firma válida y sumas correctas"
