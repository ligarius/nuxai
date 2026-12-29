#!/usr/bin/env python3
"""Prueba de presión de memoria para decidir zram (issue #61, ADR 0018).

Corre DENTRO del sistema medido, como root, con la sesión gráfica abierta.
Un proceso hijo (oom_score_adj=1000, como el motor de IA del ADR 0018)
reserva memoria anónima en bloques de 64 MiB (y la escribe,
para que cuente de verdad) hasta que el núcleo lo mata, llega al tope o
salta la guardia: memoria y swap casi agotadas, o presión de memoria
alta (PSI "full avg10" de /proc/pressure/memory). Sin la guardia, sin
swap, el núcleo podía pasar más de 20 minutos reclamando páginas antes
de llamar al OOM y la VM no respondía. Se
anota cuánto llegó a reservar, cuánto tardó, cuánta swap se usó y si el
escritorio (labwc, lxqt-panel, sddm) sigue vivo con los mismos PID.

Datos:
  aleatorios  bytes de os.urandom: no se comprimen (peor caso para zram).
  mixtos      cada página: 1/4 aleatoria y 3/4 en cero (se comprime ~3:1;
              parecido a estructuras de datos con mucho relleno).

Uso: presion-memoria.py <aleatorios|mixtos> [tope_mib=6144] [limite_s=900]
Variables (para comparar mecanismos de OOM, #137):
  NUXAI_HIJO_ADJ     oom_score_adj del proceso que reserva (1000: él es la
                     víctima, como el motor; 0: una app cualquiera).
  NUXAI_RESERVA_MIB  guardia "agotada" en MiB (128; 0 la desactiva).
  NUXAI_PSI_MAX      guardia "presion", PSI full avg10 en % (25).
Salida final:
  NUXAI-PRESION datos=... reservado_mib=... segundos=... fin=<oom|agotada|presion|tope|tiempo>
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
# Guardia: se para si quedan menos de RESERVA_KIB entre RAM disponible y
# swap libre, o si PSI "full avg10" (porcentaje de tiempo en que todas las
# tareas esperaban memoria) pasa de PSI_MAX.
RESERVA_KIB = int(os.environ.get("NUXAI_RESERVA_MIB", "128")) * 1024
PSI_MAX = float(os.environ.get("NUXAI_PSI_MAX", "25"))
HIJO_ADJ = int(os.environ.get("NUXAI_HIJO_ADJ", "1000"))
SALIDA_GUARDIA = {3: "agotada", 4: "presion"}


def pids_de(nombre):
    salida = subprocess.run(["pgrep", "-x", nombre], capture_output=True, text=True).stdout
    return sorted(int(p) for p in salida.split())


def meminfo(clave, ruta="/proc/meminfo"):
    with open(ruta) as f:
        for linea in f:
            if linea.startswith(clave + ":"):
                return int(linea.split()[1])
    return 0


def psi_full_avg10(ruta="/proc/pressure/memory"):
    """PSI "full avg10" de memoria, o None si el núcleo no lo expone."""
    try:
        with open(ruta) as f:
            for linea in f:
                if linea.startswith("full "):
                    campos = dict(c.split("=") for c in linea.split()[1:])
                    return float(campos["avg10"])
    except (OSError, ValueError, KeyError):
        pass
    return None


def motivo_parada(disponible_kib, swap_libre_kib, psi):
    """Por qué parar de reservar ("agotada", "presion") o None para seguir."""
    if RESERVA_KIB > 0 and disponible_kib < RESERVA_KIB and swap_libre_kib < RESERVA_KIB:
        return "agotada"
    if psi is not None and psi > PSI_MAX:
        return "presion"
    return None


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
    # Por defecto, como el motor de IA según el ADR 0018: el primero en morir.
    oom_score_adj(HIJO_ADJ)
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
        motivo = motivo_parada(meminfo("MemAvailable"), meminfo("SwapFree"), psi_full_avg10())
        if motivo:
            time.sleep(5)
            sys.exit({v: k for k, v in SALIDA_GUARDIA.items()}[motivo])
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
            fin = "oom" if rc == -signal.SIGKILL else SALIDA_GUARDIA.get(rc, "tope")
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
