#!/usr/bin/env bash
# Arranca una ISO de Nuxai en QEMU sin ventana y comprueba que llega al sistema.
#
# Uso: scripts/build/test-iso-qemu.sh [ruta.iso]
#   Sin argumento usa la ISO más reciente en out/.
#
# Variables opcionales:
#   NUXAI_RAM_MB    memoria de la VM (por defecto 4096, el perfil mínimo sin GPU)
#   NUXAI_CPUS      CPUs de la VM (por defecto 2)
#   NUXAI_TIMEOUT   segundos máximos de espera (por defecto 600)
#   NUXAI_MARKER    texto que indica arranque correcto en la consola serie
#                   (por defecto "NUXAI-BOOT-OK", que la ISO debe imprimir en ttyS0)
#   NUXAI_UEFI=1    arrancar con OVMF (UEFI) en vez de BIOS
#   NUXAI_SB=1      UEFI con Secure Boot activo y las llaves de Microsoft enroladas
#                   (OVMF_CODE_4M.secboot.fd + OVMF_VARS_4M.ms.fd). Exige que la
#                   ISO informe secureboot=on en el marcador.
#   NUXAI_SIN_IA=1  no exigir el AI Gateway en el marcador (ISO anterior a #123).
#                   Por defecto se exige ia=sin-modelo motor=parado grupo-ia=si.
#
# Salida: 0 si aparece el marcador, 1 si falla o se agota el tiempo.
# El registro completo queda en out/qemu-serial.log.
set -euo pipefail

cd "$(dirname "$0")/../.."
mkdir -p out

iso="${1:-}"
if [[ -z "$iso" ]]; then
  # La ISO más reciente por fecha de modificación.
  iso="$(find out -maxdepth 1 -name '*.iso' -printf '%T@ %p\n' 2>/dev/null |
    sort -rn | head -n1 | cut -d' ' -f2- || true)"
fi
if [[ -z "$iso" || ! -f "$iso" ]]; then
  echo "No encuentro la ISO. Constrúyela con scripts/build/build-iso.sh o pasa la ruta." >&2
  exit 1
fi

ram="${NUXAI_RAM_MB:-4096}"
cpus="${NUXAI_CPUS:-2}"
timeout_s="${NUXAI_TIMEOUT:-600}"
marker="${NUXAI_MARKER:-NUXAI-BOOT-OK}"
log="out/qemu-serial.log"
: > "$log"

command -v qemu-system-x86_64 >/dev/null || { echo "Falta qemu-system-x86_64 (apt install qemu-system-x86)." >&2; exit 1; }

sb="${NUXAI_SB:-0}"
maquina=q35
if [[ "$sb" == "1" ]]; then maquina=q35,smm=on; fi
accel=(-machine "$maquina")
if [[ -w /dev/kvm ]]; then
  accel+=(-enable-kvm -cpu host)
else
  echo "Aviso: sin KVM, el arranque será lento." >&2
fi

firmware=()
if [[ "$sb" == "1" ]]; then
  ovmf="/usr/share/OVMF/OVMF_CODE_4M.secboot.fd"
  vars_plantilla="/usr/share/OVMF/OVMF_VARS_4M.ms.fd"
  [[ -f "$ovmf" && -f "$vars_plantilla" ]] || { echo "Falta OVMF con Secure Boot. Instala el paquete ovmf." >&2; exit 1; }
  # Copia propia de las variables: la VM no toca el archivo del sistema.
  cp "$vars_plantilla" out/qemu-ovmf-vars.fd
  firmware=(-global "driver=cfi.pflash01,property=secure,value=on"
    -drive "if=pflash,format=raw,unit=0,readonly=on,file=$ovmf"
    -drive "if=pflash,format=raw,unit=1,file=out/qemu-ovmf-vars.fd")
elif [[ "${NUXAI_UEFI:-0}" == "1" ]]; then
  ovmf="/usr/share/OVMF/OVMF_CODE_4M.fd"
  [[ -f "$ovmf" ]] || { echo "Falta OVMF ($ovmf). Instala el paquete ovmf." >&2; exit 1; }
  firmware=(-drive "if=pflash,format=raw,readonly=on,file=$ovmf")
fi

echo "Arrancando $iso (RAM ${ram} MB, ${cpus} CPU, límite ${timeout_s}s)..."
qemu-system-x86_64 "${accel[@]}" "${firmware[@]}" \
  -m "$ram" -smp "$cpus" \
  -cdrom "$iso" -boot d \
  -display none -serial "file:$log" \
  -nic user,model=virtio-net-pci \
  -no-reboot &
qpid=$!
trap 'kill "$qpid" 2>/dev/null || true' EXIT

for ((i = 0; i < timeout_s; i += 5)); do
  if grep -q -- "NUXAI-BOOT-FAIL" "$log"; then
    echo "FALLO: la ISO informó un error de arranque:" >&2
    grep -a -- "NUXAI-BOOT-FAIL" "$log" >&2
    exit 1
  fi
  if grep -q -- "$marker" "$log"; then
    linea="$(grep -a -o -m1 -- "$marker.*" "$log" | tr -d '\r')"
    if [[ "$sb" == "1" && "$linea" != *"secureboot=on"* ]]; then
      echo "FALLO: se pidió Secure Boot pero la ISO informa: $linea" >&2
      exit 1
    fi
    # AI Gateway (#123): responde, sin modelo en la ISO, el motor no arrancó
    # solo y el usuario de la sesión live puede usarlo.
    if [[ "${NUXAI_SIN_IA:-0}" != "1" ]]; then
      for esperado in "ia=sin-modelo" "motor=parado" "grupo-ia=si"; do
        if [[ " $linea " != *" $esperado "* ]]; then
          echo "FALLO: falta \"$esperado\" en el marcador: $linea" >&2
          exit 1
        fi
      done
    fi
    echo "OK: la ISO arrancó en ${i}s: $linea"
    exit 0
  fi
  if ! kill -0 "$qpid" 2>/dev/null; then
    echo "FALLO: QEMU terminó antes de arrancar. Revisa $log." >&2
    exit 1
  fi
  sleep 5
done

echo "FALLO: no apareció \"$marker\" en ${timeout_s}s. Revisa $log." >&2
tail -n 40 "$log" >&2 || true
exit 1
