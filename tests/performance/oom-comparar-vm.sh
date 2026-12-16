#!/usr/bin/env bash
# Comparar mecanismos de OOM en Nuxai instalado, en la VM de 4 GB, sin red
# (#137, M1.3 de la ruta demo). Prepara la decisión de Liga con datos; no
# cambia la imagen.
#
# Escenario: la persona conversa con el modelo (el motor genera sin parar) y
# otra app reserva memoria incompresible hasta que algo muere o pasa el
# tiempo límite. Criterio (ruta demo): el ESCRITORIO sobrevive; el motor es la
# víctima designada, muere y se recarga con la siguiente petición; la memoria
# disponible vuelve a la de reposo.
#
# Mecanismos:
#   kernel      la imagen tal cual: MemoryMax en nuxai.slice y OOM del núcleo.
#   kernel-adj  igual, más OOMScoreAdjust=1000 en nuxai-motor.service (drop-in
#               solo en la capa de prueba): el motor como víctima designada.
#   oomd        systemd-oomd instalado desde los .deb de NUXAI_OOMD_DEBS (misma
#               versión de systemd que la imagen) con sus valores por defecto
#               del paquete y ManagedOOMMemoryPressure=kill del slice.
#
# Uso: NUXAI_MODELO_GGUF=ruta/Qwen3.5-2B-Q4_K_M.gguf [NUXAI_OOMD_DEBS=dir] \
#        tests/performance/oom-comparar-vm.sh <kernel|kernel-adj|oomd>
# Resultado: out/oom-comparar/<mecanismo>/resultado.txt con NUXAI-OOMCMP.
set -euo pipefail

cd "$(dirname "$0")/../.."
mecanismo="${1:-}"
case "$mecanismo" in kernel | kernel-adj | oomd) ;; *)
  echo "Uso: $0 <kernel|kernel-adj|oomd>" >&2
  exit 2
  ;;
esac
debs_dir=""
if [ "$mecanismo" = oomd ]; then
  debs_dir="${NUXAI_OOMD_DEBS:?falta NUXAI_OOMD_DEBS con los .deb de systemd-oomd}"
  ls "$debs_dir"/systemd-oomd_*.deb >/dev/null || { echo "No hay systemd-oomd_*.deb en $debs_dir" >&2; exit 1; }
fi
modo=bios
archivo=Qwen3.5-2B-Q4_K_M.gguf
suma=aaf42c8b7c3cab2bf3d69c355048d4a0ee9973d48f16c731c0520ee914699223
modelo="${NUXAI_MODELO_GGUF:?falta NUXAI_MODELO_GGUF con la ruta de $archivo}"
base="out/instalar-$modo"
if [ ! -f "$base/disco.qcow2" ] || [ ! -f "$base/instalar.conf" ]; then
  echo "Falta un disco instalado: corre antes tests/installation/instalar-iso-qemu.sh $modo" >&2
  exit 1
fi
for b in qemu-system-x86_64 qemu-img python3 sha256sum tar; do
  command -v "$b" >/dev/null || { echo "Falta $b" >&2; exit 1; }
done
echo "${suma}  ${modelo}" | sha256sum -c --quiet - || { echo "La suma del modelo no coincide: no se usa" >&2; exit 1; }
tamano="$(stat -c %s "$modelo")"

rm -rf "out/oom-comparar/$mecanismo"
mkdir -p out/oom-comparar
trabajo="out/oom-comparar/$mecanismo"
mkdir -p "$trabajo"
chmod 0700 "$trabajo"
disco="$trabajo/disco.qcow2"
qemu-img create -q -f qcow2 -b "$(realpath "$base/disco.qcow2")" -F qcow2 "$disco"
# Disco del modelo: el GGUF tal cual, alargado a un múltiplo de 512 bytes
# (tamaño de sector); dentro se leen solo sus $tamano bytes.
cp --reflink=auto "$modelo" "$trabajo/modelo.raw"
truncate -s $(((tamano + 511) / 512 * 512)) "$trabajo/modelo.raw"
# Disco de paquetes: un tar con los .deb de systemd-oomd (solo en modo oomd;
# en los otros, vacío) para instalar sin red.
tar -C "${debs_dir:-/nonexistent}" -cf "$trabajo/debs.tar" . 2>/dev/null || tar -cf "$trabajo/debs.tar" -T /dev/null
tamano_debs="$(stat -c %s "$trabajo/debs.tar")"
cp "$trabajo/debs.tar" "$trabajo/debs.raw"
truncate -s $(((tamano_debs + 511) / 512 * 512)) "$trabajo/debs.raw"
log="$trabajo/serie.log"
: >"$log"

maquina=q35
firmware=()
tpm=()
if [ "$modo" = sb ]; then
  maquina=q35,smm=on
  cp "$base/vars.fd" "$trabajo/vars.fd"
  cp -a "$base/tpm" "$trabajo/tpm"
  firmware=(-global "driver=cfi.pflash01,property=secure,value=on"
    -drive "if=pflash,format=raw,unit=0,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.secboot.fd"
    -drive "if=pflash,format=raw,unit=1,file=$trabajo/vars.fd")
  tpm=(-chardev "socket,id=chrtpm,path=$trabajo/tpm/sock"
    -tpmdev "emulator,id=tpm0,chardev=chrtpm" -device "tpm-tis,tpmdev=tpm0")
fi
acel=()
if [ -w /dev/kvm ]; then acel=(-enable-kvm -cpu host); else echo "Aviso: sin KVM, será muy lento." >&2; fi

qpid=""
terminar() {
  if [ -n "$qpid" ]; then kill "$qpid" 2>/dev/null || true; fi
  if [ -f "$trabajo/tpm/pid" ]; then kill "$(cat "$trabajo/tpm/pid")" 2>/dev/null || true; fi
}
trap terminar EXIT
if [ "$modo" = sb ]; then
  rm -f "$trabajo/tpm/sock" "$trabajo/tpm/pid"
  swtpm socket --tpm2 --tpmstate "dir=$trabajo/tpm" \
    --ctrl "type=unixio,path=$trabajo/tpm/sock" --daemon --pid "file=$trabajo/tpm/pid"
fi

# Sin -nic: QEMU no crea ninguna tarjeta de red (-nic none).
qemu-system-x86_64 -machine "$maquina" "${acel[@]}" "${firmware[@]}" "${tpm[@]}" \
  -m "${NUXAI_RAM_MB:-4096}" -smp "${NUXAI_CPUS:-2}" \
  -drive "file=$disco,if=virtio,format=qcow2" \
  -drive "file=$trabajo/modelo.raw,if=virtio,format=raw,readonly=on" \
  -drive "file=$trabajo/debs.raw,if=virtio,format=raw,readonly=on" -boot c \
  -vga std -display none -nic none \
  -chardev "socket,id=s0,path=$trabajo/serie.sock,server=on,wait=off,logfile=$log" \
  -serial chardev:s0 &
qpid=$!
sleep 2

NUXAI_CONF="$base/instalar.conf" NUXAI_TAMANO="$tamano" NUXAI_SUMA="$suma" NUXAI_ARCHIVO="$archivo" \
  NUXAI_MECANISMO="$mecanismo" NUXAI_TAMANO_DEBS="$tamano_debs" \
  python3 - "$trabajo/serie.sock" "${NUXAI_TIMEOUT:-1800}" "$trabajo/resultado.txt" <<'PY'
import base64, os, re, socket, sys, time

ruta, limite, salida = sys.argv[1], int(sys.argv[2]), sys.argv[3]
conf = dict(l.split("=", 1) for l in open(os.environ["NUXAI_CONF"]).read().splitlines() if "=" in l)
frase, usuario, clave = conf["FRASE_LUKS"], conf["USUARIO"], conf["CLAVE"]
tamano, suma, archivo = os.environ["NUXAI_TAMANO"], os.environ["NUXAI_SUMA"], os.environ["NUXAI_ARCHIVO"]
mecanismo, tamano_debs = os.environ["NUXAI_MECANISMO"], os.environ["NUXAI_TAMANO_DEBS"]

s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
for _ in range(30):
    try:
        s.connect(ruta)
        break
    except OSError:
        time.sleep(1)
s.settimeout(0.5)
bufer = ""
resultado = open(salida, "w")

def anotar(linea):
    print(linea, flush=True)
    resultado.write(linea + "\n")
    resultado.flush()

def fallo(msg):
    print(f"FALLO: {msg}", file=sys.stderr)
    sys.exit(1)

def leer():
    global bufer
    try:
        while True:
            d = s.recv(65536)
            if not d:
                break
            bufer += d.decode(errors="replace")
    except OSError:
        pass

def esperar_o_nada(patron, t):
    """Como esperar(), pero devuelve None al vencer el plazo en vez de fallar."""
    global bufer
    fin = time.time() + t
    while time.time() < fin:
        leer()
        m = re.search(patron, bufer)
        if m:
            bufer = bufer[m.end():]
            return m
        time.sleep(0.5)
    return None

def esperar(patron, t=limite):
    global bufer
    fin = time.time() + t
    while time.time() < fin:
        leer()
        m = re.search(patron, bufer)
        if m:
            bufer = bufer[m.end():]
            return m
        time.sleep(0.5)
    fallo(f"no apareció {patron!r} en {t}s")

def enviar(texto):
    s.sendall(texto.encode() + b"\r")

n = 0
def orden(cmd, t=600):
    global n
    n += 1
    fin = f"FIN-{n}-"
    enviar(f"{cmd}; echo {fin}$?")
    return int(esperar(re.escape(fin) + r"(\d+)", t).group(1))

def sudo(cmd, t=600):
    return orden(f"echo '{clave}' | sudo -S -p '' sh -c '{cmd}'", t)

def copiar(local, remoto):
    """Copia un archivo a la VM por la consola serie, en trozos de 800 caracteres."""
    datos = base64.b64encode(open(local, "rb").read()).decode()
    orden(f": > {remoto}.b64")
    for i in range(0, len(datos), 800):
        orden(f"printf %s '{datos[i:i + 800]}' >> {remoto}.b64", 60)
    if orden(f"base64 -d {remoto}.b64 > {remoto} && chmod +x {remoto}") != 0:
        fallo(f"no se pudo copiar {local}")

def arrancar_y_entrar(etapa):
    esperar(r"Please unlock disk")
    time.sleep(2)
    enviar(frase)
    esperar(r"login:")
    time.sleep(3)
    enviar(usuario)
    esperar(r"[Pp]assword:", 60)
    enviar(clave)
    esperar(r"\$ ", 120)
    enviar("export PS1='$ '")
    print(f"[{etapa}] sesión de consola abierta", flush=True)

def escritorio_vivo():
    return orden("pgrep -x labwc >/dev/null && pgrep -x lxqt-panel >/dev/null", 60) == 0

# Las marcas que se esperan se escriben partidas con comillas vacías: la
# terminal repite la orden y su texto no debe coincidir.

arrancar_y_entrar("preparación")
if orden("test -z \"$(ls /sys/class/net | grep -vx lo)\"", 60) != 0:
    fallo("la VM tiene una interfaz de red además de lo")
destino = f"/var/lib/nuxai/modelos/{archivo}"
if sudo(f"head -c {tamano} /dev/vdb > {destino}.part"
        f" && echo \"{suma}  {destino}.part\" | sha256sum -c --quiet -"
        f" && chmod 0644 {destino}.part && mv {destino}.part {destino}", 900) != 0:
    fallo("no se pudo copiar el modelo o su suma no coincide dentro de la VM")
sudo("sed -i s/^NUXAI_INACTIVIDAD=.*/NUXAI_INACTIVIDAD=30s/ /etc/nuxai/motor.conf")
if mecanismo == "kernel-adj":
    sudo("mkdir -p /etc/systemd/system/nuxai-motor.service.d && printf \"[Service]\\nOOMScoreAdjust=1000\\n\" "
         "> /etc/systemd/system/nuxai-motor.service.d/zz-prueba-oom.conf")
if mecanismo == "oomd":
    if sudo(f"mkdir -p /tmp/debs && head -c {tamano_debs} /dev/vdc | tar -x -C /tmp/debs"
            " && dpkg -i /tmp/debs/*.deb && systemctl enable systemd-oomd.service systemd-oomd.socket", 600) != 0:
        fallo("no se pudo instalar systemd-oomd")
sudo("mkdir -p /etc/sddm.conf.d && printf \"[Autologin]\\nUser=" + usuario +
     "\\nSession=lxqt-wayland.desktop\\n\" > /etc/sddm.conf.d/zz-prueba-autologin.conf")
copiar("tests/integration/conversar-cliente.py", "/tmp/conversar-cliente.py")
copiar("tests/performance/presion-memoria.py", "/tmp/presion-memoria.py")
copiar("tests/performance/victimas-oom.sh", "/tmp/victimas-oom.sh")
sudo("install -m 0755 /tmp/conversar-cliente.py /usr/local/bin/conversar-cliente.py"
     " && install -m 0755 /tmp/presion-memoria.py /tmp/victimas-oom.sh /usr/local/sbin/")
enviar(f"echo '{clave}' | sudo -S -p '' systemctl reboot")

arrancar_y_entrar("medición")
enviar("for i in $(seq 1 120); do pgrep -x labwc >/dev/null && pgrep -x lxqt-panel >/dev/null "
       "&& { echo ESCRI\"\"TORIO=si; break; }; sleep 5; done; pgrep -x labwc >/dev/null || echo ESCRI\"\"TORIO=no")
if esperar(r"ESCRITORIO=(\w+)", 700).group(1) != "si":
    fallo("la sesión gráfica (labwc + lxqt-panel) no arrancó")
orden("sleep 30")
if mecanismo == "oomd":
    enviar("echo OO\"\"MD=$(systemctl is-active systemd-oomd)")
    if esperar(r"OOMD=(\w+)", 60).group(1) != "active":
        fallo("systemd-oomd no está activo")
    orden(f"echo '{clave}' | sudo -S -p '' oomctl | head -40", 60)

def disponible():
    enviar("echo DISPO\"\"NIBLE=$(awk '/^MemAvailable:/{print int($2/1024)}' /proc/meminfo)")
    return int(esperar(r"DISPONIBLE=(\d+)", 60).group(1))

def pid_motor():
    enviar("echo MOTOR\"\"PID=$(pgrep -x llama-server | head -1)x")
    return esperar(r"MOTORPID=(\d*)x", 60).group(1)

base_mib = disponible()
enviar("/usr/local/bin/conversar-cliente.py --timeout 900")
m = esperar(r"NUXAI-CONVERSAR ([^\r\n]+)", 1200)
if "completa=ok" not in m.group(1):
    fallo("el modelo no respondió antes de la presión")
pid_antes = pid_motor()
if not pid_antes:
    fallo("no hay llama-server después de conversar")
con_motor_mib = disponible()

# Inferencia continua mientras otra app reserva memoria.
enviar("( while :; do /usr/local/bin/conversar-cliente.py --timeout 300 >/dev/null 2>&1; done ) & echo BUCLE=$!")
bucle = esperar(r"BUCLE=(\d+)", 60).group(1)
orden("sleep 5")
enviar(f"echo '{clave}' | sudo -S -p '' env NUXAI_HIJO_ADJ=0 NUXAI_RESERVA_MIB=0 NUXAI_PSI_MAX=90 "
       "/usr/local/sbin/presion-memoria.py aleatorios 6144 600")
pres_m = esperar_o_nada(r"NUXAI-PRESION ([^\r\n]+)", 1500)
if pres_m is None:
    # La VM no terminó la presión en 25 min: ¿responde la consola?
    n += 1
    enviar(f"echo VIVA-{n}-$((1+1))")
    responde = esperar_o_nada(rf"VIVA-{n}-2", 300) is not None
    anotar(f"NUXAI-OOMCMP mecanismo={mecanismo} escritorio=atascado consola={'responde' if responde else 'sin-respuesta'} "
           f"disponible_reposo_mib={base_mib} disponible_con_motor_mib={con_motor_mib} presion=[sin-fin-en-1500s]")
    resultado.close()
    sys.exit(0)
pres = pres_m.group(1).strip()
orden(f"kill {bucle} 2>/dev/null; pkill -f conversar-cliente.py; true", 60)
orden("sleep 10")

pid_despues = pid_motor()
motor = "vivo" if pid_despues == pid_antes else "muerto"
# Quién murió: OOM del núcleo y systemd-oomd (solo nombres de proceso y unidad).
enviar(f"echo '{clave}' | sudo -S -p '' /usr/local/sbin/victimas-oom.sh")
m = esperar(r"VICTIMAS=(\S+) OOMD=(\S+)", 120)
victimas, oomd_mato = m.group(1), m.group(2)
escritorio = "vivo" if escritorio_vivo() else "muerto"

# El motor se recarga con la siguiente petición.
enviar("t0=$(date +%s); /usr/local/bin/conversar-cliente.py --timeout 900; "
       "echo RECAR\"\"GA_S=$(( $(date +%s) - t0 ))")
recarga_linea = esperar(r"NUXAI-CONVERSAR ([^\r\n]+)", 1200).group(1)
recarga_s = esperar(r"RECARGA_S=(\d+)", 120).group(1)
recarga = "ok" if "completa=ok" in recarga_linea else "falla"
enviar(f"echo '{clave}' | sudo -S -p '' sh -c 'p=$(pgrep -x llama-server | head -1); "
       "echo PSS_MIB=$(awk \"/^Pss:/{{print int(\\$2/1024)}}\" /proc/$p/smaps_rollup 2>/dev/null)x'")
pss_recargado = esperar(r"PSS_MIB=(\d*)x", 60).group(1) or "-"

# Tras la inactividad (30 s) el motor se detiene y la memoria vuelve.
enviar("for i in $(seq 1 36); do pgrep -x llama-server >/dev/null || { echo PARA\"\"DO=si; break; }; "
       "sleep 5; done; pgrep -x llama-server >/dev/null && echo PARA\"\"DO=no")
parado = esperar(r"PARADO=(\w+)", 300).group(1)
orden("sleep 20")
final_mib = disponible()
anotar(f"NUXAI-OOMCMP mecanismo={mecanismo} escritorio={escritorio} motor={motor} victimas={victimas} oomd_mato={oomd_mato} "
       f"recarga={recarga} recarga_s={recarga_s} pss_motor_recargado_mib={pss_recargado} parado_por_inactividad={parado} "
       f"disponible_reposo_mib={base_mib} disponible_con_motor_mib={con_motor_mib} "
       f"disponible_final_mib={final_mib} presion=[{pres}]")
resultado.close()
PY
sed -i -E "s/^NUXAI-OOMCMP /NUXAI-OOMCMP ram_mb=${NUXAI_RAM_MB:-4096} /" "$trabajo/resultado.txt"
echo "Resultado en $trabajo/resultado.txt"
