#!/usr/bin/env bash
# Prueba de distro/installer/disco-en-uso (revisión del PR #85): el instalador
# no debe borrar un disco que tenga algo montado o activo, aunque lo montado
# sea un volumen LUKS o LVM (/dev/mapper/...) encima de una partición del disco.
# Simula lsblk con un guion falso en PATH; no toca discos reales.
# Uso: tests/unit/disco-en-uso.sh
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
comando="$raiz/distro/installer/disco-en-uso"
falsos="$(mktemp -d)"
trap 'rm -rf "$falsos"' EXIT

fallas=0
# caso <nombre> <código esperado> <salida falsa de lsblk -nro TYPE,MOUNTPOINTS>
caso() {
  local nombre="$1" esperado="$2" salida="$3" rc=0
  printf '#!/bin/sh\nprintf "%%s\\n" "%s"\n' "$salida" >"$falsos/lsblk"
  chmod +x "$falsos/lsblk"
  PATH="$falsos:$PATH" "$comando" /dev/vda >/dev/null 2>&1 || rc=$?
  if [ "$rc" = "$esperado" ]; then
    echo "[disco-en-uso] OK: $nombre"
  else
    echo "[disco-en-uso] FALLA: $nombre (código $rc, se esperaba $esperado)"
    fallas=$((fallas + 1))
  fi
}

caso "disco vacío está libre" 1 "disk "
caso "particiones sin montar están libres" 1 "disk 
part 
part "
caso "partición montada" 0 "disk 
part /boot"
caso "LUKS abierto y montado en /dev/mapper" 0 "disk 
part 
crypt /"
caso "LUKS abierto sin montar" 0 "disk 
part 
crypt "
caso "LVM activo" 0 "disk 
part 
lvm "
caso "swap activa" 0 "disk 
part [SWAP]"

[ "$fallas" = 0 ] || { echo "[disco-en-uso] $fallas casos fallaron"; exit 1; }
echo "[disco-en-uso] todos los casos pasaron"
