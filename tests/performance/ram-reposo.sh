#!/usr/bin/env bash
# Mide la RAM del sistema en reposo con el método del ADR 0018 (issue #61).
# Corre DENTRO del sistema medido, como root (para leer smaps_rollup de todos
# los procesos).
#
# Método:
#   - PSS por proceso: campo "Pss:" de /proc/<pid>/smaps_rollup (la memoria
#     compartida se reparte entre los procesos que la usan, así la suma no
#     cuenta dos veces las bibliotecas).
#   - memory.current por cgroup v2: user.slice (la sesión gráfica),
#     system.slice (servicios), init.scope.
#   - Usada = MemTotal - MemAvailable de /proc/meminfo.
#
# Uso: ram-reposo.sh [segundos de reposo antes de medir, 0 por defecto]
# Salida: tabla por proceso (los 15 mayores por PSS) y una línea final
#   NUXAI-RAM pss_total_kib=... usuario_kib=... sistema_kib=... init_kib=... usada_kib=... total_kib=... swap_usada_kib=...
set -euo pipefail

reposo="${1:-0}"
[[ "$reposo" =~ ^[0-9]+$ ]] || { echo "Uso: $0 [segundos]" >&2; exit 2; }
[ "$(id -u)" -eq 0 ] || { echo "Hay que ejecutarlo como root" >&2; exit 2; }
sleep "$reposo"

# PSS por proceso, sin hilos del núcleo (no tienen smaps_rollup con Pss).
tabla="$(
  for d in /proc/[0-9]*; do
    pss="$(awk '/^Pss:/ { print $2; exit }' "$d/smaps_rollup" 2>/dev/null)" || continue
    [ -n "$pss" ] || continue
    comm="$(cat "$d/comm" 2>/dev/null)" || continue
    printf '%s %s %s\n' "$pss" "${d#/proc/}" "$comm"
  done | sort -rn
)"
pss_total="$(awk '{ s += $1 } END { print s + 0 }' <<<"$tabla")"

echo "PSS por proceso (KiB), los 15 mayores:"
head -n 15 <<<"$tabla" | awk '{ printf "  %8d  %-7s %s\n", $1, $2, $3 }'

cgroup_kib() {
  local f="/sys/fs/cgroup/$1/memory.current"
  if [ -r "$f" ]; then echo $(($(cat "$f") / 1024)); else echo 0; fi
}
mem() { awk -v k="$1:" '$1 == k { print $2 }' /proc/meminfo; }
total="$(mem MemTotal)"
disponible="$(mem MemAvailable)"
swap_usada=$(($(mem SwapTotal) - $(mem SwapFree)))

echo "NUXAI-RAM pss_total_kib=$pss_total" \
  "usuario_kib=$(cgroup_kib user.slice)" \
  "sistema_kib=$(cgroup_kib system.slice)" \
  "init_kib=$(cgroup_kib init.scope)" \
  "usada_kib=$((total - disponible))" \
  "total_kib=$total" \
  "swap_usada_kib=$swap_usada"
