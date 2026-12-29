#!/usr/bin/env bash
# conversar-vm.sh acepta otro modelo por variables (ADR 0032, #194) y rechaza
# valores que acabarían en una orden de la VM: nombre con "/" o caracteres
# raros, id raro, suma que no son 64 hex. Con valores válidos sigue y
# se detiene en la falta del GGUF (no arranca ninguna VM).
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 1
s=tests/integration/conversar-vm.sh
buena=00fe7986ff5f6b463e62455821146049db6f9313603938a70800d1fb69ef11a4
fallos=0

espera() { # código esperado, texto esperado, variables...
  local codigo="$1" texto="$2"
  shift 2
  local salida real
  salida="$(env -u NUXAI_MODELO_GGUF "$@" bash "$s" bios 2>&1)"
  real=$?
  if [ "$real" -eq "$codigo" ] && grep -q -- "$texto" <<<"$salida"; then
    echo "[conversar-vm] OK: $* -> $codigo"
  else
    echo "[conversar-vm] FALLO: $* -> $real ($salida), se esperaba $codigo y '$texto'"
    fallos=$((fallos + 1))
  fi
}

espera 2 "Nombre de modelo no válido" NUXAI_MODELO_ARCHIVO="../x.gguf"
espera 2 "Nombre de modelo no válido" NUXAI_MODELO_ARCHIVO='a;b.gguf'
espera 2 "Id de modelo no válido" NUXAI_MODELO_ID='qwen 4b'
espera 2 "Suma no válida" NUXAI_MODELO_SUMA=abc
espera 2 "Suma no válida" NUXAI_MODELO_SUMA="${buena%a4}zz"
espera 1 "falta NUXAI_MODELO_GGUF con la ruta de Qwen3.5-4B-Q4_K_M.gguf" \
  NUXAI_MODELO_ARCHIVO=Qwen3.5-4B-Q4_K_M.gguf NUXAI_MODELO_SUMA="$buena" NUXAI_MODELO_ID=qwen3.5-4b
espera 1 "falta NUXAI_MODELO_GGUF con la ruta de Qwen3.5-2B-Q4_K_M.gguf"

[ "$fallos" -eq 0 ] && echo "[conversar-vm] todo bien"
exit "$fallos"
