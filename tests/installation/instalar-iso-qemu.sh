#!/usr/bin/env bash
# Prueba de instalación desatendida de la ISO en QEMU (issue #5).
#
# 1. Arranca la ISO con una configuración de instalación por fw_cfg
#    (la lee nuxai-autoinstalar) y espera NUXAI-INSTALL-OK y el apagado.
# 2. Arranca el disco instalado, escribe la frase LUKS2 en la consola serie
#    y espera el marcador NUXAI-BOOT-OK con cifrado=luks2 y raiz=btrfs.
#
# Uso: tests/installation/instalar-iso-qemu.sh <bios|sb> [ruta.iso]
#   bios  BIOS, sin TPM
#   sb    UEFI con Secure Boot (llaves de Microsoft) y TPM 2.0 (swtpm)
#
# Variables: NUXAI_RAM_MB (4096), NUXAI_CPUS (2), NUXAI_TIMEOUT (segundos por fase, 2400).
#   NUXAI_INSTALADOR=calamares  instala con el instalador gráfico (Calamares,
#     issue #93), manejado por accesibilidad; por defecto, nuxai-instalar.
#   NUXAI_SOLO_FASE2=1  repite solo la fase 2 sobre el disco de la ejecución anterior.
# Contraseñas: se generan al azar en cada ejecución y quedan solo en out/ (0600).
# Registros: out/instalar-<modo>-1-live.log y out/instalar-<modo>-2-disco.log.
set -euo pipefail

cd "$(dirname "$0")/../.."
modo="${1:-}"
case "$modo" in bios | sb) ;; *)
  echo "Uso: $0 <bios|sb> [ruta.iso]" >&2
  exit 2
  ;;
esac
iso="${2:-$(find out -maxdepth 1 -name 'nuxai-*.iso' -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -n1 | cut -d' ' -f2-)}"
if [ -z "$iso" ] || [ ! -f "$iso" ]; then
  echo "No encuentro la ISO; constrúyela con scripts/build/build-iso.sh" >&2
  exit 1
fi

for b in qemu-system-x86_64 qemu-img python3; do
  command -v "$b" >/dev/null || { echo "Falta $b" >&2; exit 1; }
done
if [ "$modo" = sb ]; then command -v swtpm >/dev/null || { echo "Falta swtpm" >&2; exit 1; }; fi

ram="${NUXAI_RAM_MB:-4096}"
cpus="${NUXAI_CPUS:-2}"
limite="${NUXAI_TIMEOUT:-2400}"
instalador="${NUXAI_INSTALADOR:-nuxai}"
case "$instalador" in nuxai | calamares) ;; *)
  echo "NUXAI_INSTALADOR debe ser nuxai o calamares" >&2
  exit 2
  ;;
esac
sufijo="$modo"
if [ "$instalador" = calamares ]; then sufijo="calamares-$modo"; fi
trabajo="out/instalar-$sufijo"
disco="$trabajo/disco.qcow2"
conf="$trabajo/instalar.conf"
solo_fase2="${NUXAI_SOLO_FASE2:-0}"
if [ "$solo_fase2" = 1 ]; then
  if [ ! -f "$disco" ] || [ ! -f "$conf" ]; then echo "No hay una instalación anterior en $trabajo" >&2; exit 1; fi
else
  rm -rf "$trabajo"
  mkdir -p "$trabajo"
  chmod 0700 "$trabajo"
  qemu-img create -q -f qcow2 "$disco" 24G
fi

# Valores de prueba generados en el momento (no son credenciales reales).
aleatorio() { python3 -c 'import secrets; print(secrets.token_hex(12))'; }
if [ "$solo_fase2" = 1 ]; then
  frase="$(sed -n 's/^FRASE_LUKS=//p' "$conf")"
else
  frase="$(aleatorio)"
fi
umask 077
[ "$solo_fase2" = 1 ] || cat >"$conf" <<CONF
DISCO=/dev/vda
CONFIRMAR=BORRAR-TODO
USUARIO=prueba
CLAVE=$(aleatorio)
FRASE_LUKS=$frase
CONSOLA_SERIE=1
INSTALADOR=$instalador
CONF
umask 022

maquina=q35
firmware=()
tpm=()
if [ "$modo" = sb ]; then
  maquina=q35,smm=on
  [ "$solo_fase2" = 1 ] || cp /usr/share/OVMF/OVMF_VARS_4M.ms.fd "$trabajo/vars.fd"
  firmware=(-global "driver=cfi.pflash01,property=secure,value=on"
    -drive "if=pflash,format=raw,unit=0,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.secboot.fd"
    -drive "if=pflash,format=raw,unit=1,file=$trabajo/vars.fd")
  mkdir -p "$trabajo/tpm"
  tpm=(-chardev "socket,id=chrtpm,path=$trabajo/tpm/sock"
    -tpmdev "emulator,id=tpm0,chardev=chrtpm" -device "tpm-tis,tpmdev=tpm0")
fi
acel=()
if [ -w /dev/kvm ]; then acel=(-enable-kvm -cpu host); else echo "Aviso: sin KVM, será lento." >&2; fi

qpid=""
terminar() {
  if [ -n "$qpid" ]; then kill "$qpid" 2>/dev/null || true; fi
  if [ -f "$trabajo/tpm/pid" ]; then kill "$(cat "$trabajo/tpm/pid")" 2>/dev/null || true; fi
}
trap terminar EXIT

# swtpm termina cuando QEMU se desconecta: se arranca uno por cada arranque
# de la VM, con el mismo estado (el TPM "recuerda" entre la instalación y el disco).
iniciar_tpm() {
  rm -f "$trabajo/tpm/sock" "$trabajo/tpm/pid"
  swtpm socket --tpm2 --tpmstate "dir=$trabajo/tpm" \
    --ctrl "type=unixio,path=$trabajo/tpm/sock" --daemon --pid "file=$trabajo/tpm/pid"
}

# Arranca QEMU con la consola serie en un socket (para escribir) y en un archivo.
arrancar() {
  local log="$1"
  shift
  : >"$log"
  if [ "$modo" = sb ]; then iniciar_tpm; fi
  qemu-system-x86_64 -machine "$maquina" "${acel[@]}" "${firmware[@]}" "${tpm[@]}" \
    -m "$ram" -smp "$cpus" \
    -drive "file=$disco,if=virtio,format=qcow2" \
    -display none -no-reboot \
    -chardev "socket,id=s0,path=$trabajo/serie.sock,server=on,wait=off,logfile=$log" \
    -serial chardev:s0 \
    -nic user,model=virtio-net-pci \
    "$@" &
  qpid=$!
}

if [ "$solo_fase2" != 1 ]; then
echo "== Fase 1: instalación desatendida con $instalador desde $iso ($modo)"
log1="out/instalar-$sufijo-1-live.log"
arrancar "$log1" -cdrom "$iso" -boot d -fw_cfg "name=opt/nuxai/autoinstalar,file=$conf"
for ((i = 0; i < limite; i += 5)); do
  if grep -qa "NUXAI-INSTALL-FAIL" "$log1"; then
    echo "FALLO: la instalación falló:" >&2
    tail -n 40 "$log1" >&2
    exit 1
  fi
  if ! kill -0 "$qpid" 2>/dev/null; then break; fi
  sleep 5
done
if kill -0 "$qpid" 2>/dev/null; then
  echo "FALLO: la instalación no terminó en ${limite}s." >&2
  tail -n 40 "$log1" >&2
  exit 1
fi
qpid=""
grep -qa "NUXAI-INSTALL-OK" "$log1" || { echo "FALLO: QEMU se apagó sin NUXAI-INSTALL-OK." >&2; tail -n 40 "$log1" >&2; exit 1; }
echo "OK: instalación terminada en ~${i}s."
fi

echo "== Fase 2: arranque del disco instalado ($modo)"
log2="out/instalar-$sufijo-2-disco.log"
arrancar "$log2" -boot c
sleep 2
# Escribe la frase LUKS cuando el initramfs la pide por la consola serie.
NUXAI_FRASE="$frase" python3 - "$trabajo/serie.sock" "$log2" "$limite" <<'PY'
import os, socket, sys, time
ruta, log, limite = sys.argv[1], sys.argv[2], int(sys.argv[3])
frase = os.environ["NUXAI_FRASE"]
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
for _ in range(30):
    try:
        s.connect(ruta)
        break
    except OSError:
        time.sleep(1)
# Hay que leer lo que QEMU manda por el socket: si nadie lo lee, el búfer se
# llena y la consola serie de la VM se bloquea (el texto ya queda en el log).
s.settimeout(0.5)
inicio = time.time()
enviada = False
while time.time() - inicio < limite:
    try:
        while s.recv(65536):
            pass
    except OSError:
        pass
    with open(log, "rb") as f:
        texto = f.read()
    if not enviada and b"Please unlock disk" in texto:
        time.sleep(2)
        # Enter en una consola serie es \r (con \n la frase no se envía).
        s.sendall(frase.encode() + b"\r")
        enviada = True
        print("frase LUKS enviada por la consola serie")
    if b"NUXAI-BOOT-OK" in texto or b"NUXAI-BOOT-FAIL" in texto:
        break
    time.sleep(1)
PY
linea="$(grep -a -o -m1 "NUXAI-BOOT-.*" "$log2" | tr -d '\r' || true)"
if [[ "$linea" != NUXAI-BOOT-OK* ]]; then
  echo "FALLO: el sistema instalado no llegó al entorno gráfico: ${linea:-sin marcador}" >&2
  tail -n 60 "$log2" >&2
  exit 1
fi
# AI Gateway instalado y sin modelo, motor parado y el usuario en el grupo nuxai (#123).
esperado=(modo=instalado raiz=btrfs cifrado=luks2 ia=sin-modelo motor=parado grupo-ia=si)
if [ "$modo" = sb ]; then esperado+=(firmware=uefi secureboot=on tpm=si); else esperado+=(firmware=bios); fi
for e in "${esperado[@]}"; do
  [[ " $linea " == *" $e "* ]] || { echo "FALLO: falta \"$e\" en: $linea" >&2; exit 1; }
done
# zram de la mitad de la RAM (tope 4 GiB), decisión de Liga del 2026-12-11 (#61).
zram="$(grep -o 'zram=[^ ]*' <<<"$linea" | cut -d= -f2)"
mitad=$((${NUXAI_RAM_MB:-4096} / 2))
if ! [[ "$zram" =~ ^[0-9]+$ ]] || [ "$zram" -lt $((mitad * 9 / 10)) ] || [ "$zram" -gt 4096 ]; then
  echo "FALLO: se esperaba zram de ~${mitad} MiB y hay zram=${zram:-?}" >&2
  exit 1
fi
echo "OK: $linea"
