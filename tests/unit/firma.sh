#!/usr/bin/env bash
# Prueba de la firma de releases (issue #63, ADR 0017).
# En un contenedor ubuntu:26.04 crea una llave OpenPGP de usar y tirar (en
# software: la de verdad vive en el token de la mantenedora) y comprueba que:
#   1. scripts/release/firmar.sh escribe SHA256SUMS y SHA256SUMS.gpg;
#   2. scripts/release/verificar.sh acepta la release con la llave pública;
#   3. verificar.sh rechaza una ISO alterada y una firma de otra llave;
#   3b. acepta la firma de una subllave de firma y la rechaza si la llave
#       está revocada (gpgv solo no mira la revocación);
#   4. firmar.sh se niega a correr en el CI (CI=true).
# Uso: tests/unit/firma.sh
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
imagen="${NUXAI_IMAGEN:-ubuntu:26.04}"
motor="${NUXAI_MOTOR:-}"
for m in podman docker; do
  [ -n "$motor" ] && break
  if command -v "$m" >/dev/null 2>&1; then motor="$m"; break; fi
done
[ -n "$motor" ] || { echo "Error: hace falta podman o docker." >&2; exit 1; }
sudo_cmd=()
if [ "$motor" = docker ] && ! docker info >/dev/null 2>&1; then sudo_cmd=(sudo); fi

# shellcheck disable=SC2016  # el script corre dentro del contenedor
"${sudo_cmd[@]}" "$motor" run --rm -v "$raiz:/repo:ro" "$imagen" bash -euo pipefail -c '
  fallas=0
  ok() { echo "[firma] OK: $*"; }
  falla() { echo "[firma] FALLA: $*"; fallas=$((fallas + 1)); }
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq >/dev/null
  apt-get install -y -qq --no-install-recommends gnupg gpgv >/dev/null
  t=$(mktemp -d)
  export GNUPGHOME="$t/gpg"
  mkdir -m 0700 "$GNUPGHOME"
  nueva_llave() { gpg --batch --quiet --passphrase "" --quick-gen-key "$1" ed25519 sign never; }
  nueva_llave "Nuxai prueba <prueba@nuxai.invalid>"
  gpg --batch --armor --export prueba@nuxai.invalid >"$t/publica.asc"

  rel="$t/release"
  mkdir "$rel"
  head -c 4096 /dev/urandom >"$rel/nuxai-20261210-amd64.iso"
  echo "bash 5.3" >"$rel/nuxai-20261210-amd64.manifest"
  echo "{}" >"$rel/nuxai-20261210-amd64.spdx.json"

  if NUXAI_LLAVE=prueba@nuxai.invalid /repo/scripts/release/firmar.sh "$rel" >"$t/firmar.log" 2>&1 \
    && [ -s "$rel/SHA256SUMS" ] && [ -s "$rel/SHA256SUMS.gpg" ]; then
    ok "firmar.sh escribe SHA256SUMS y SHA256SUMS.gpg"
  else
    falla "firmar.sh no firmó"; cat "$t/firmar.log"
  fi
  [ "$(wc -l <"$rel/SHA256SUMS")" = 3 ] && ok "SHA256SUMS lista los 3 archivos" || falla "SHA256SUMS: $(cat "$rel/SHA256SUMS")"

  if env -u GNUPGHOME /repo/scripts/release/verificar.sh "$rel" "$t/publica.asc" >"$t/ver.log" 2>&1; then
    ok "verificar.sh acepta la release"
  else
    falla "verificar.sh rechaza una release buena"; cat "$t/ver.log"
  fi

  # Git Bash para Windows: "mkdir -m 0700" falla y chmod no aplica permisos
  # POSIX. Se simula con un mkdir y un chmod que fallan con -m o con 0700.
  mkdir "$t/win"
  printf "%s\n" "#!/bin/bash" "for a in \"\$@\"; do case \"\$a\" in -m*) echo \"mkdir: -m no soportado\" >&2; exit 1;; esac; done" "exec /usr/bin/mkdir \"\$@\"" >"$t/win/mkdir"
  printf "%s\n" "#!/bin/bash" "echo \"chmod: no soportado\" >&2" "exit 1" >"$t/win/chmod"
  /usr/bin/chmod +x "$t/win/mkdir" "$t/win/chmod"
  if env -u GNUPGHOME PATH="$t/win:$PATH" /repo/scripts/release/verificar.sh "$rel" "$t/publica.asc" >"$t/ver-win.log" 2>&1 \
    && grep -q "^OK: firma válida" "$t/ver-win.log"; then
    ok "verificar.sh funciona sin mkdir -m ni chmod (Git Bash)"
  else
    falla "verificar.sh se corta sin mkdir -m ni chmod"; cat "$t/ver-win.log"
  fi

  cp -a "$rel" "$t/alterada"
  printf x >>"$t/alterada/nuxai-20261210-amd64.iso"
  if env -u GNUPGHOME /repo/scripts/release/verificar.sh "$t/alterada" "$t/publica.asc" >/dev/null 2>&1; then
    falla "verificar.sh acepta una ISO alterada"
  else
    ok "verificar.sh rechaza una ISO alterada"
  fi

  nueva_llave "Otra <otra@nuxai.invalid>"
  cp -a "$rel" "$t/otra"
  gpg --batch --yes --local-user otra@nuxai.invalid --armor --detach-sign -o "$t/otra/SHA256SUMS.gpg" "$t/otra/SHA256SUMS"
  if env -u GNUPGHOME /repo/scripts/release/verificar.sh "$t/otra" "$t/publica.asc" >/dev/null 2>&1; then
    falla "verificar.sh acepta la firma de otra llave"
  else
    ok "verificar.sh rechaza la firma de otra llave"
  fi

  # Esquema recomendado en docs/security/custodia-llave.md: llave primaria solo
  # para certificar (fuera de línea) y subllave de firma en el token.
  gpg --batch --quiet --passphrase "" --quick-gen-key "Nuxai sub <sub@nuxai.invalid>" ed25519 cert never
  huella_sub="$(gpg --with-colons --list-keys sub@nuxai.invalid | awk -F: "/^fpr/ { print \$10; exit }")"
  gpg --batch --quiet --passphrase "" --quick-add-key "$huella_sub" ed25519 sign 2y
  gpg --batch --armor --export sub@nuxai.invalid >"$t/publica-sub.asc"
  cp -a "$rel" "$t/sub"
  rm "$t/sub/SHA256SUMS" "$t/sub/SHA256SUMS.gpg"
  NUXAI_LLAVE=sub@nuxai.invalid /repo/scripts/release/firmar.sh "$t/sub" >/dev/null 2>&1
  if env -u GNUPGHOME /repo/scripts/release/verificar.sh "$t/sub" "$t/publica-sub.asc" >/dev/null 2>&1; then
    ok "verificar.sh acepta la firma de la subllave"
  else
    falla "verificar.sh rechaza la firma de la subllave"
  fi

  # Llave comprometida: se publica la llave con su certificado de revocación.
  # gpgv solo no mira la revocación; verificar.sh tiene que rechazarla.
  sed "s/^:-----/-----/" "$GNUPGHOME/openpgp-revocs.d/$huella_sub.rev" >"$t/revocacion.asc"
  gpg --batch --quiet --import "$t/revocacion.asc"
  gpg --batch --armor --export sub@nuxai.invalid >"$t/publica-revocada.asc"
  if env -u GNUPGHOME /repo/scripts/release/verificar.sh "$t/sub" "$t/publica-revocada.asc" >"$t/rev.log" 2>&1; then
    falla "verificar.sh acepta una firma de una llave revocada"
  else
    ok "verificar.sh rechaza una firma de una llave revocada"
  fi

  if CI=true NUXAI_LLAVE=prueba@nuxai.invalid /repo/scripts/release/firmar.sh "$t/otra" >/dev/null 2>&1; then
    falla "firmar.sh corrió con CI=true"
  else
    ok "firmar.sh se niega a correr en el CI"
  fi

  [ "$fallas" = 0 ] || { echo "[firma] $fallas comprobaciones fallaron"; exit 1; }
  echo "[firma] todo correcto"
'
