#!/usr/bin/env python3
"""Prueba de presión de memoria para decidir zram (issue #61, ADR 0018).

Corre DENTRO del sistema medido, como root, con la sesión gráfica abierta.
Un proceso hijo (oom_score_adj=1000, como el motor de IA del ADR 0018)
reserva memoria anónima en bloques de 64 MiB (y la escribe,
para que cuente de verdad) hasta que el núcleo lo mata o llega al tope. Se
anota cuánto llegó a reservar, cuánto tardó, cuánta swap se usó y si el
escritorio (labwc, lxqt-panel, sddm) sigue vivo con los mismos PID.

Datos:
  aleatorios  bytes de os.urandom: no se comprimen (peor caso para zram).
  mixtos      cada página: 1/4 aleatoria y 3/4 en cero (se comprime ~3:1;
              parecido a estructuras de datos con mucho relleno).

Uso: presion-memoria.py <aleatorios|mixtos> [tope_mib=6144] [limite_s=900]
Salida final:
  NUXAI-PRESION datos=... reservado_mib=... segundos=... fin=<oom|tope|tiempo>
                swap_max_kib=... zram_orig_mib=... zram_comp_mib=...
                escritorio=<vivo|muerto> muertos=<lista>
"""
import os
import signal
import subprocess
import sys
import time

BLOQUE = 64 * 1024 * 1024
PAGINA = 4096
VIGILADOS = ("labwc", "lxqt-panel", "sddm")


def pids_de(nombre):
    salida = subprocess.run(["pgrep", "-x", nombre], capture_output=True, text=True).stdout
    return sorted(int(p) for p in salida.split())


def meminfo(clave):
    with open("/proc/meminfo") as f:
        for linea in f:
            if linea.startswith(clave + ":"):
                return int(linea.split()[1])
    return 0


def zram_mib():
    """(datos sin comprimir, comprimidos) en zram0, en MiB; (0, 0) si no hay."""
    try:
        with open("/sys/block/zram0/mm_stat") as f:
            orig, compr = f.read().split()[:2]
        return int(orig) // 2**20, int(compr) // 2**20
    except (OSError, ValueError):
        return 0, 0


def oom_score_adj(valor):
    """Ajusta la preferencia del OOM del núcleo para este proceso (-1000 a 1000)."""
    with open("/proc/self/oom_score_adj", "w") as f:
        f.write(str(valor))


def hijo(datos, tope_mib):
    """Reserva bloques y escribe en la salida estándar cuántos MiB lleva."""
    # Como el motor de IA según el ADR 0018: el primero en morir.
    oom_score_adj(1000)
    if datos == "aleatorios":
        def bloque():
            return bytearray(os.urandom(BLOQUE))
    else:
        cuarto = PAGINA // 4

        def bloque():
            b = bytearray(BLOQUE)
            semilla = os.urandom(BLOQUE // 4)
            for i in range(BLOQUE // PAGINA):
                b[i * PAGINA:i * PAGINA + cuarto] = semilla[i * cuarto:(i + 1) * cuarto]
            return b
    guardados = []
    while len(guardados) * 64 < tope_mib:
        guardados.append(bloque())
        print(len(guardados) * 64, flush=True)
    time.sleep(5)


def main():
    if len(sys.argv) < 2 or sys.argv[1] not in ("aleatorios", "mixtos"):
        print(__doc__, file=sys.stderr)
        sys.exit(2)
    datos = sys.argv[1]
    tope_mib = int(sys.argv[2]) if len(sys.argv) > 2 else 6144
    limite = int(sys.argv[3]) if len(sys.argv) > 3 else 900
    if "--hijo" in sys.argv:
        hijo(datos, tope_mib)
        return
    # El que mide no debe morir: si el OOM lo elige, la prueba no da resultado.
    oom_score_adj(-1000)

    antes = {n: pids_de(n) for n in VIGILADOS}
    faltan = [n for n, p in antes.items() if not p]
    if faltan:
        print(f"NUXAI-PRESION error=sin-escritorio faltan={','.join(faltan)}")
        sys.exit(1)

    swap_inicial = meminfo("SwapTotal") - meminfo("SwapFree")
    swap_max = swap_inicial
    zram_max = (0, 0)
    inicio = time.monotonic()
    proc = subprocess.Popen([sys.executable, __file__, datos, str(tope_mib), str(limite), "--hijo"],
                            stdout=subprocess.PIPE, text=True)
    os.set_blocking(proc.stdout.fileno(), False)
    reservado = 0
    fin = "tope"
    while True:
        try:
            for linea in proc.stdout:
                reservado = int(linea)
        except (BlockingIOError, TypeError, ValueError):
            pass
        swap_max = max(swap_max, meminfo("SwapTotal") - meminfo("SwapFree"))
        zram_max = max(zram_max, zram_mib())
        rc = proc.poll()
        if rc is not None:
            fin = "oom" if rc == -signal.SIGKILL else "tope"
            break
        if time.monotonic() - inicio > limite:
            proc.kill()
            proc.wait()
            fin = "tiempo"
            break
        time.sleep(0.5)
    segundos = round(time.monotonic() - inicio)
    time.sleep(5)
    muertos = [n for n in VIGILADOS if not set(antes[n]) <= set(pids_de(n))]
    print(f"NUXAI-PRESION datos={datos} reservado_mib={reservado} segundos={segundos} fin={fin} "
          f"swap_max_kib={swap_max} zram_orig_mib={zram_max[0]} zram_comp_mib={zram_max[1]} escritorio={'muerto' if muertos else 'vivo'} "
          f"muertos={','.join(muertos) or '-'}")


if __name__ == "__main__":
    main()
