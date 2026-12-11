#!/usr/bin/env bash
# Prueba de la regla del fondo animado (issue #81): nuxai-fondo decidir
# responde "animado" o "fijo" según /etc/xdg/nuxai/fondo.conf, la RAM y la
# batería. Usa archivos falsos de meminfo y power_supply; no necesita sesión.
# Uso: tests/unit/fondo-decision.sh
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
script="$raiz/distro/fondo/usr/share/nuxai/fondo/nuxai-fondo"
tmp="$(mktemp -d)"
# shellcheck disable=SC2317,SC2329  # se invoca desde trap
limpiar() { rm -rf "$tmp"; }
trap limpiar EXIT
fallas=0

caso() { # caso <esperado> <modo> <MemTotal kB> <estado batería o "-"> <descripción>
  local esperado="$1" modo="$2" mem="$3" bat="$4" desc="$5" d="$tmp/$RANDOM"
  mkdir -p "$d/ps"
  printf 'animado=%s\nfps=12\n' "$modo" > "$d/fondo.conf"
  printf 'MemTotal:       %s kB\n' "$mem" > "$d/meminfo"
  if [ "$bat" != "-" ]; then
    mkdir -p "$d/ps/BAT0"
    echo Battery > "$d/ps/BAT0/type"
    echo "$bat" > "$d/ps/BAT0/status"
  fi
  local obtenido
  obtenido="$(NUXAI_FONDO_CONF="$d/fondo.conf" NUXAI_MEMINFO="$d/meminfo" \
    NUXAI_POWER_SUPPLY="$d/ps" sh "$script" decidir 2>&1 || true)"
  if [ "$obtenido" = "$esperado" ]; then
    echo "[fondo] OK: $desc -> $obtenido"
  else
    echo "[fondo] FALLA: $desc: se esperaba $esperado y salió '$obtenido'"
    fallas=$((fallas + 1))
  fi
}

caso fijo    auto 3900000  -           "auto con 4 GB"
caso animado auto 8000000  -           "auto con 8 GB, sin batería"
caso animado auto 8000000  Charging    "auto con 8 GB, cargando"
caso fijo    auto 8000000  Discharging "auto con 8 GB, a batería"
caso animado si   3900000  Discharging "si fuerza la animación"
caso fijo    no   16000000 -           "no la apaga siempre"
caso fijo    raro 16000000 -           "valor desconocido cae en fijo"

[ "$fallas" -eq 0 ] && echo "[fondo] todas las comprobaciones pasaron" || exit 1
