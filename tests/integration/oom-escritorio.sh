#!/usr/bin/env bash
# El escritorio no es la víctima del OOM (issue #64, ADR 0018).
#
# Corre DENTRO del sistema instalado, como root, con la sesión gráfica
# abierta (tests/performance/ram-vm.sh --oom lo lanza en la VM de 4 GB).
# Instala nuxai.slice, arranca en él un proceso que reserva memoria sin
# parar (como un motor desbocado) y comprueba que:
#   1. el proceso muere por el límite del slice (resultado oom-kill);
#   2. labwc, lxqt-panel y sddm siguen vivos con los mismos PID.
#
# Uso: oom-escritorio.sh <ruta/a/nuxai.slice> [tope_mib=8192]
# Salida: NUXAI-OOM resultado=<...> reservado_mib=<...> escritorio=<vivo|muerto> muertos=<...>
set -euo pipefail

slice="${1:?Uso: $0 <nuxai.slice> [tope_mib]}"
tope="${2:-8192}"
[ "$(id -u)" -eq 0 ] || { echo "necesita root"; exit 2; }

install -D -m 0644 "$slice" /etc/systemd/system/nuxai.slice
systemctl daemon-reload
systemctl start nuxai.slice
echo "[oom] slice: $(systemctl show nuxai.slice -p MemoryMax -p MemorySwapMax | tr '\n' ' ')"

declare -A antes
for p in labwc lxqt-panel sddm; do
  antes[$p]="$(pgrep -xo "$p" || true)"
  [ -n "${antes[$p]}" ] || { echo "[oom] FALLA: $p no corre antes de la prueba"; exit 1; }
done

registro=/run/nuxai-prueba-oom.mib
rm -f "$registro"
# Reserva bloques de 64 MiB de datos aleatorios (incompresibles) y anota
# cuánto lleva, hasta el tope. Lo normal es que el núcleo lo mate antes.
systemd-run --unit=nuxai-prueba-oom --slice=nuxai.slice --wait --collect \
  -p RuntimeMaxSec=600 \
  /usr/bin/python3 -c '
import os, sys
bloque, tope, registro = 64 * 2**20, int(sys.argv[1]), sys.argv[2]
datos = []
while len(datos) * 64 < tope:
    datos.append(bytearray(os.urandom(bloque)))
    with open(registro, "w") as f:
        f.write(str(len(datos) * 64))
' "$tope" "$registro" >/run/nuxai-prueba-oom.log 2>&1 || true
resultado="$(sed -n 's/.*Finished with result: \([a-z-]*\).*/\1/p' /run/nuxai-prueba-oom.log | tail -1)"
reservado="$(cat "$registro" 2>/dev/null || echo 0)"

sleep 5
muertos=()
for p in labwc lxqt-panel sddm; do
  ahora="$(pgrep -xo "$p" || true)"
  [ "$ahora" = "${antes[$p]}" ] || muertos+=("$p")
done
escritorio=vivo
[ "${#muertos[@]}" -eq 0 ] || escritorio=muerto
lista="$(IFS=,; echo "${muertos[*]:-ninguno}")"
echo "NUXAI-OOM resultado=${resultado:-desconocido} reservado_mib=$reservado escritorio=$escritorio muertos=$lista"
[ "$resultado" = oom-kill ] && [ "$escritorio" = vivo ]
