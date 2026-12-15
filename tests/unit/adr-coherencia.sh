#!/usr/bin/env bash
# Prueba del chequeo de coherencia de ADR (scripts/ci/adr-coherencia.py).
# Construye repos mínimos en un directorio temporal y comprueba que el
# chequeo acepta un repo coherente y rechaza cada incoherencia:
#   1. un documento cita un ADR reemplazado;
#   2. un ADR reemplazado no tiene sucesor que diga "Reemplaza";
#   3. un documento da a un ADR un estado distinto del que tiene;
#   4. un ADR sin estado válido.
# Al final pasa el chequeo sobre el repo real.
# Uso: tests/unit/adr-coherencia.sh
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
chequeo="$raiz/scripts/ci/adr-coherencia.py"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fallas=0
ok() { echo "[adr] OK: $*"; }
falla() { echo "[adr] FALLA: $*"; fallas=$((fallas + 1)); }

# Repo base coherente: 0001 reemplazado por 0002, 0003 propuesto.
base() {
  local d="$1"
  mkdir -p "$d/docs/decisions" "$d/docs/otros"
  printf '# ADR 0001: viejo\n\n- Estado: reemplazado por el ADR 0002\n' >"$d/docs/decisions/0001-viejo.md"
  printf '# ADR 0002: nuevo\n\n- Estado: aceptado (2026-12-10)\n- Reemplaza: ADR 0001 (viejo)\n' >"$d/docs/decisions/0002-nuevo.md"
  printf '# ADR 0003: idea\n\n- Estado: propuesto\n' >"$d/docs/decisions/0003-idea.md"
  printf '# Doc\n\nSegún el [ADR 0002](../decisions/0002-nuevo.md) y el ADR 0003 (propuesto).\n\nEl ADR 0001, reemplazado por el 0002, es historia.\n' >"$d/docs/otros/doc.md"
}

espera() { # espera <0|1> <descripción> <dir>
  local quiere="$1" desc="$2" dir="$3" salida rc=0
  salida=$(python3 "$chequeo" "$dir" 2>&1) || rc=$?
  if { [ "$quiere" = 0 ] && [ "$rc" = 0 ]; } || { [ "$quiere" = 1 ] && [ "$rc" != 0 ]; }; then
    ok "$desc"
  else
    falla "$desc (código $rc)"; echo "$salida"
  fi
}

d="$tmp/bien"; base "$d"
espera 0 "repo coherente pasa" "$d"

d="$tmp/cita"; base "$d"
printf '\nUsamos lo del [ADR 0001](../decisions/0001-viejo.md).\n' >>"$d/docs/otros/doc.md"
espera 1 "documento que enlaza un ADR reemplazado falla" "$d"

d="$tmp/cita-texto"; base "$d"
printf '\nEl runtime es el del ADR 0001.\n' >>"$d/docs/otros/doc.md"
espera 1 "documento que nombra un ADR reemplazado falla" "$d"

d="$tmp/sucesor"; base "$d"
sed -i '/Reemplaza/d' "$d/docs/decisions/0002-nuevo.md"
espera 1 "sucesor sin línea Reemplaza falla" "$d"

d="$tmp/huerfano"; base "$d"
printf '# ADR 0004: x\n\n- Estado: aceptado\n- Reemplaza: ADR 0003\n' >"$d/docs/decisions/0004-x.md"
espera 1 "Reemplaza a un ADR que no está marcado reemplazado falla" "$d"

d="$tmp/estado"; base "$d"
printf '\nEl ADR 0003 (aceptado) ya manda.\n' >>"$d/docs/otros/doc.md"
espera 1 "documento que da un estado falso a un ADR falla" "$d"

d="$tmp/estado-enlace"; base "$d"
printf '\nVer [ADR 0002](../decisions/0002-nuevo.md) (propuesto).\n' >>"$d/docs/otros/doc.md"
espera 1 "estado falso tras un enlace falla" "$d"

d="$tmp/sin-estado"; base "$d"
printf '# ADR 0005: y\n\n- Fecha: hoy\n' >"$d/docs/decisions/0005-y.md"
espera 1 "ADR sin estado válido falla" "$d"

d="$tmp/inexistente"; base "$d"
printf '\nVer el ADR 0099.\n' >>"$d/docs/otros/doc.md"
espera 1 "documento que cita un ADR que no existe falla" "$d"

espera 0 "el repo real es coherente" "$raiz"

if [ "$fallas" -gt 0 ]; then
  echo "[adr] $fallas fallas"; exit 1
fi
echo "[adr] todo bien"
