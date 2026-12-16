#!/usr/bin/env bash
# Prueba de la custodia compartida de la llave de firma (#161, GOVERNANCE.md).
# Sigue los comandos de docs/security/custodia-llave.md con una llave de usar
# y tirar: la frase de paso se parte con ssss en 3 partes (umbral 2) y:
#   1. con 2 partes cualesquiera se recupera la frase y se firma;
#   2. con 1 parte no se recupera la frase y no se puede firmar;
#   3. el certificado de revocación revoca la llave sin la frase.
# Corre en ubuntu:26.04 (podman o docker); con NUXAI_LOCAL=1, en el equipo,
# si tiene gpg y ssss.
# Uso: tests/unit/custodia-compartida.sh
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"

# shellcheck disable=SC2016  # el script corre en otro shell
dentro='
  set -euo pipefail
  fallas=0
  ok() { echo "[custodia] OK: $*"; }
  falla() { echo "[custodia] FALLA: $*"; fallas=$((fallas + 1)); }
  t=$(mktemp -d)
  export GNUPGHOME="$t/gpg"
  mkdir -m 0700 "$GNUPGHOME"
  frase="prueba-$(od -An -N8 -tx1 /dev/urandom | tr -d " \n")"
  g() { gpg --batch --quiet --pinentry-mode loopback "$@"; }
  echo "default-cache-ttl 0" >"$GNUPGHOME/gpg-agent.conf"
  g --passphrase "$frase" --quick-gen-key "Nuxai prueba <prueba@nuxai.invalid>" ed25519 cert never
  huella=$(gpg --with-colons --list-keys | awk -F: "/^fpr/ { print \$10; exit }")
  g --passphrase "$frase" --quick-add-key "$huella" ed25519 sign 2y
  echo datos >"$t/SHA256SUMS"

  # Partir la frase: 3 partes, hacen falta 2 (custodia-llave.md).
  printf "%s\n" "$frase" | ssss-split -t 2 -n 3 -q >"$t/partes" 2>/dev/null
  [ "$(wc -l <"$t/partes")" -eq 3 ] && ok "3 partes" || falla "no salieron 3 partes"

  for par in "1 2" "1 3" "2 3"; do
    set -- $par
    rec=$(sed -n "${1}p;${2}p" "$t/partes" | ssss-combine -t 2 -q 2>&1 | tail -1)
    if [ "$rec" = "$frase" ] && g --passphrase "$rec" --yes --detach-sign -o "$t/f.gpg" "$t/SHA256SUMS"; then
      ok "partes $1 y $2 recuperan la frase y firman"
    else
      falla "partes $1 y $2 no recuperan la frase"
    fi
  done

  # Sin la frase en la caché del agente: si no, firmaría con cualquier frase.
  gpgconf --reload gpg-agent
  rec=$(sed -n 1p "$t/partes" | ssss-combine -t 1 -q 2>&1 | tail -1 || true)
  if [ "$rec" != "$frase" ] && ! g --passphrase "$rec" --yes --detach-sign -o "$t/g.gpg" "$t/SHA256SUMS" 2>/dev/null; then
    ok "una parte sola no recupera la frase ni firma"
  else
    falla "una parte sola bastó"
  fi

  # El certificado de revocación revoca sin la frase.
  rev="$GNUPGHOME/openpgp-revocs.d/$huella.rev"
  sed "s/^:-----BEGIN/-----BEGIN/" "$rev" >"$t/rev.asc"
  g --import "$t/rev.asc"
  if gpg --with-colons --list-keys "$huella" | grep -q "^pub:r:"; then
    ok "el certificado de revocación revoca la llave sin la frase"
  else
    falla "la llave no quedó revocada"
  fi
  rm -rf "$t"
  [ "$fallas" -eq 0 ] || { echo "[custodia] $fallas fallas"; exit 1; }
  echo "[custodia] todo bien"
'

if [ "${NUXAI_LOCAL:-0}" = 1 ]; then
  exec bash -c "$dentro"
fi
imagen="${NUXAI_IMAGEN:-ubuntu:26.04}"
motor="${NUXAI_MOTOR:-}"
for m in podman docker; do
  [ -n "$motor" ] && break
  if command -v "$m" >/dev/null 2>&1; then motor="$m"; break; fi
done
[ -n "$motor" ] || { echo "Error: hace falta podman o docker (o NUXAI_LOCAL=1)." >&2; exit 1; }
sudo_cmd=()
if [ "$motor" = docker ] && ! docker info >/dev/null 2>&1; then sudo_cmd=(sudo); fi
"${sudo_cmd[@]}" "$motor" run --rm -v "$raiz:/repo:ro" "$imagen" bash -euo pipefail -c "
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq >/dev/null
  apt-get install -y -qq --no-install-recommends gnupg ssss >/dev/null
  $dentro"
