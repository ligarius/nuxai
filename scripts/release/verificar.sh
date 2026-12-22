#!/usr/bin/env bash
# Verifica una release de Nuxai: la firma de SHA256SUMS con la llave pública
# de la mantenedora y luego la suma de cada archivo (ADR 0017).
#
# Uso: scripts/release/verificar.sh <carpeta-de-la-release> <llave-publica.asc>
# Sale con 0 solo si la firma es de esa llave, la llave no está revocada ni
# caducada y todas las sumas coinciden.
set -euo pipefail

dir="${1:-}"
publica="${2:-}"
if [ ! -d "$dir" ] || [ ! -f "$publica" ]; then
  echo "Uso: $0 <carpeta-de-la-release> <llave-publica.asc>" >&2
  exit 2
fi
for b in gpg sha256sum; do
  command -v "$b" >/dev/null || { echo "Falta $b." >&2; exit 1; }
done
if [ ! -f "$dir/SHA256SUMS" ] || [ ! -f "$dir/SHA256SUMS.gpg" ]; then
  echo "Faltan SHA256SUMS o SHA256SUMS.gpg en $dir" >&2
  exit 1
fi

# Directorio de gpg temporal con solo la llave pública dada: no confía en nada
# más. Se usa gpg --verify y no gpgv porque gpgv da por buena la firma de una
# llave revocada o caducada; aquí se exige GOODSIG y ningún aviso de revocación
# ni de caducidad (líneas de estado de gpg, doc/DETAILS de GnuPG).
t="$(mktemp -d)"
trap 'rm -rf "$t"' EXIT
export GNUPGHOME="$t/gpg"
# mkdir y chmod por separado: en Git Bash para Windows "mkdir -m" falla y
# chmod no aplica permisos POSIX. La carpeta es temporal y solo guarda la
# llave pública, así que se sigue aunque chmod no pueda (gpg solo avisa).
mkdir "$GNUPGHOME"
chmod 0700 "$GNUPGHOME" 2>/dev/null || true
gpg --batch --quiet --import "$publica" 2>/dev/null
estado="$(gpg --batch --status-fd 1 --verify "$dir/SHA256SUMS.gpg" "$dir/SHA256SUMS" 2>"$t/gpg.log")" || {
  cat "$t/gpg.log" >&2
  echo "ERROR: la firma de SHA256SUMS no es válida para esta llave" >&2
  exit 1
}
if ! grep -q '^\[GNUPG:\] GOODSIG ' <<<"$estado" ||
  grep -Eq '^\[GNUPG:\] (REVKEYSIG|EXPKEYSIG|EXPSIG|KEYREVOKED|KEYEXPIRED|BADSIG|ERRSIG)( |$)' <<<"$estado"; then
  grep -E '^\[GNUPG:\] (GOODSIG|REVKEYSIG|EXPKEYSIG|EXPSIG|KEYREVOKED|KEYEXPIRED|BADSIG|ERRSIG)' <<<"$estado" >&2 || true
  echo "ERROR: la llave que firmó está revocada o caducada, o la firma no es buena" >&2
  exit 1
fi
grep -m1 '^\[GNUPG:\] VALIDSIG ' <<<"$estado" | awk '{ print "Firma de la llave " $NF " (subllave " $3 ")" }'
(cd "$dir" && sha256sum --check --strict SHA256SUMS)
echo "OK: firma válida y sumas correctas"
