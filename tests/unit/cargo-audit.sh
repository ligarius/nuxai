#!/usr/bin/env bash
# Prueba del job de cargo audit: un Cargo.lock con una dependencia con aviso
# conocido de RustSec (tests/fixtures/cargo-audit/Cargo.lock, `time` 0.1.43,
# RUSTSEC-2020-0071) tiene que hacer fallar `cargo audit --deny warnings`,
# y el Cargo.lock del repo tiene que pasar.
# Requiere cargo-audit instalado. Uso: tests/unit/cargo-audit.sh
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
fallas=0

if salida=$(cargo audit --deny warnings -f "$raiz/tests/fixtures/cargo-audit/Cargo.lock" 2>&1); then
  echo "[audit] FALLA: el Cargo.lock vulnerable pasó"; fallas=$((fallas + 1))
elif grep -q "RUSTSEC-2020-0071" <<<"$salida"; then
  echo "[audit] OK: el Cargo.lock vulnerable falla con RUSTSEC-2020-0071"
else
  echo "[audit] FALLA: cargo audit falló por otra razón"; echo "$salida"; fallas=$((fallas + 1))
fi

if (cd "$raiz" && cargo audit --deny warnings); then
  echo "[audit] OK: el Cargo.lock del repo no tiene avisos"
else
  echo "[audit] FALLA: el Cargo.lock del repo tiene avisos"; fallas=$((fallas + 1))
fi

[ "$fallas" -eq 0 ] || exit 1
