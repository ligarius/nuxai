#!/usr/bin/env bash
# Prueba del chequeo de dependencias aprobadas
# (scripts/ci/dependencias-aprobadas.py, docs/development/dependencias-aprobadas.md).
#   1. Un Cargo.lock con solo crates de la lista pasa.
#   2. Un crate de crates.io que no está en la lista falla (slopsquatting,
#      dependencia nueva sin revisión humana).
#   3. Una dependencia que no viene de crates.io (git, otro registro) falla
#      aunque el nombre esté en la lista.
#   4. El Cargo.lock real del repo pasa con la lista real.
# Uso: tests/unit/dependencias-aprobadas.sh
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
chequeo="$raiz/scripts/ci/dependencias-aprobadas.py"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fallas=0
ok() { echo "[deps] OK: $*"; }
falla() { echo "[deps] FALLA: $*"; fallas=$((fallas + 1)); }

cat >"$tmp/lista.md" <<'MD'
# Lista

| Crate | Versión revisada | Licencia | Repositorio oficial | Paquete en Ubuntu | Por qué |
|---|---|---|---|---|---|
| `serde` | 1.0.0 | MIT OR Apache-2.0 | <https://github.com/serde-rs/serde> | No | Directa |
MD

lock() { # lock <archivo> <nombre> <fuente>
  printf 'version = 4\n\n[[package]]\nname = "propio"\nversion = "0.1.0"\n\n[[package]]\nname = "%s"\nversion = "1.0.0"\nsource = "%s"\n' "$2" "$3" >"$1"
}
cratesio="registry+https://github.com/rust-lang/crates.io-index"

espera() { # espera <0|1> <descripción> <lock> [lista]
  local rc=0 salida
  salida=$(python3 "$chequeo" "$3" "${4:-$tmp/lista.md}" 2>&1) || rc=$?
  if { [ "$1" = 0 ] && [ "$rc" = 0 ]; } || { [ "$1" = 1 ] && [ "$rc" = 1 ]; }; then
    ok "$2"
  else
    falla "$2 (código $rc)"; echo "$salida"
  fi
}

lock "$tmp/bien.lock" serde "$cratesio"
espera 0 "crate aprobado de crates.io pasa" "$tmp/bien.lock"

lock "$tmp/nuevo.lock" serde_jsonn "$cratesio"
espera 1 "crate fuera de la lista falla" "$tmp/nuevo.lock"

lock "$tmp/git.lock" serde "git+https://example.invalid/serde#abc"
espera 1 "crate aprobado pero desde git falla" "$tmp/git.lock"

espera 0 "el Cargo.lock del repo pasa con la lista real" \
  "$raiz/Cargo.lock" "$raiz/docs/development/dependencias-aprobadas.md"

[ "$fallas" -eq 0 ] || { echo "[deps] $fallas fallas"; exit 1; }
echo "[deps] todo bien"
