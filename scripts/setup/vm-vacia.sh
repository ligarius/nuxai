#!/usr/bin/env bash
# Arranca una VM vacía con UEFI (Secure Boot, claves de Microsoft) y TPM 2.0
# virtual, y comprueba que el firmware arranca y detecta el TPM.
# No necesita root. Todo se crea en un directorio temporal que se borra al salir.
#
# Uso: scripts/setup/vm-vacia.sh [segundos]   (por defecto 60)
set -euo pipefail

segundos="${1:-60}"
FIRMWARE_CODE=/usr/share/OVMF/OVMF_CODE_4M.secboot.fd
FIRMWARE_VARS=/usr/share/OVMF/OVMF_VARS_4M.ms.fd

for b in qemu-system-x86_64 qemu-img swtpm; do
  command -v "$b" >/dev/null 2>&1 || { echo "Falta $b. Ejecuta scripts/setup/dev-env.sh" >&2; exit 1; }
done

dir="$(mktemp -d)"
swtpm_pid=""
# shellcheck disable=SC2317,SC2329  # se invoca desde trap
limpiar() {
  if [ -n "$swtpm_pid" ]; then kill "$swtpm_pid" 2>/dev/null || true; fi
  rm -rf "$dir"
}
trap limpiar EXIT

cp "$FIRMWARE_VARS" "$dir/vars.fd"
qemu-img create -q -f qcow2 "$dir/disco.qcow2" 8G
mkdir -p "$dir/tpm"

swtpm socket --tpm2 \
  --tpmstate dir="$dir/tpm" \
  --ctrl type=unixio,path="$dir/tpm.sock" \
  --log file="$dir/tpm.log",level=20 \
  --terminate &
swtpm_pid=$!
for _ in $(seq 50); do [ -S "$dir/tpm.sock" ] && break; sleep 0.1; done

acel=(-accel tcg)
if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then acel=(-accel kvm -cpu host); fi

echo "[vm-vacia] arrancando (${acel[1]}), máximo ${segundos}s..."
set +e
timeout "$segundos" qemu-system-x86_64 \
  "${acel[@]}" \
  -machine q35,smm=on \
  -global driver=cfi.pflash01,property=secure,value=on \
  -m 1024 \
  -drive if=pflash,format=raw,unit=0,readonly=on,file="$FIRMWARE_CODE" \
  -drive if=pflash,format=raw,unit=1,file="$dir/vars.fd" \
  -chardev socket,id=chrtpm,path="$dir/tpm.sock" \
  -tpmdev emulator,id=tpm0,chardev=chrtpm \
  -device tpm-tis,tpmdev=tpm0 \
  -drive file="$dir/disco.qcow2",if=virtio,format=qcow2 \
  -nic none \
  -display none -serial file:"$dir/serie.log" -monitor none \
  -no-reboot
codigo=$?
set -e

echo "[vm-vacia] qemu terminó con código $codigo (124 = se agotó el tiempo, lo normal sin sistema)"
echo "----- salida serie (sin códigos de terminal) -----"
sed 's/\x1b\[[0-9;=]*[A-Za-z]//g' "$dir/serie.log"
echo "---------------------------------------------------"

resultado=0
if grep -q 'BdsDxe' "$dir/serie.log"; then
  echo "[vm-vacia] OK: el firmware UEFI arrancó"
else
  echo "[vm-vacia] FALLO: no hay salida del firmware UEFI" >&2
  resultado=1
fi
# Comando TPM2_Startup que el firmware envía al TPM: etiqueta 0x8001
# (TPM_ST_NO_SESSIONS), tamaño 12 y código 0x144 (TPM_CC_Startup).
lecturas_tpm="$(grep -A1 'SWTPM_IO_Read' "$dir/tpm.log" 2>/dev/null || true)"
if grep -q '80 01 00 00 00 0C 00 00 01 44' <<<"$lecturas_tpm"; then
  echo "[vm-vacia] OK: el firmware inicializó el TPM 2.0 virtual"
else
  echo "[vm-vacia] FALLO: el firmware no inicializó el TPM" >&2
  resultado=1
fi
exit "$resultado"
