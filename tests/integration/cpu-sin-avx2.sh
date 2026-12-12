#!/usr/bin/env bash
# Inferencia de llama.cpp en una CPU sin AVX2 (#68), con un modelo real.
#
# 1. Descarga Qwen3.5 0.8B Q4_K_M de Hugging Face de una revisión fijada y
#    verifica su SHA-256 ANTES de usarlo (falla si no coincide).
# 2. En un contenedor ubuntu:26.04 sin red ejecuta llama-completion bajo
#    `qemu-x86_64 -cpu Nehalem` (SSE4.2, sin AVX ni AVX2) y comprueba que
#    ggml carga la variante `sse42` del backend de CPU y que genera tokens.
# No mide rendimiento: es emulación.
#
# Uso: tests/integration/cpu-sin-avx2.sh [SHA256_ESPERADO]
#   Sin argumento usa la suma fijada. Con otra suma la prueba TIENE que fallar
#   en la verificación (el CI lo comprueba).
set -euo pipefail

repo=unsloth/Qwen3.5-0.8B-GGUF
revision=6ab461498e2023f6e3c1baea90a8f0fe38ab64d0
archivo=Qwen3.5-0.8B-Q4_K_M.gguf
suma_fijada=bd258782e35f7f458f8aced1adc053e6e92e89bc735ba3be89d38a06121dc517
suma="${1:-$suma_fijada}"
imagen="${NUXAI_IMAGEN:-ubuntu:26.04}"
cache="${NUXAI_CACHE_MODELOS:-${RUNNER_TEMP:-/tmp}/nuxai-modelos}"
sudo_cmd=()
if ! docker info >/dev/null 2>&1; then sudo_cmd=(sudo); fi

mkdir -p "$cache"
modelo="$cache/$archivo"
if [ ! -f "$modelo" ]; then
  curl -fsSL --retry 3 -o "$modelo.part" \
    "https://huggingface.co/${repo}/resolve/${revision}/${archivo}"
  mv "$modelo.part" "$modelo"
fi
if ! echo "${suma}  ${modelo}" | sha256sum -c --quiet -; then
  echo "[cpu-sin-avx2] FALLA: la suma SHA-256 del modelo no coincide; no se usa"
  exit 1
fi
echo "[cpu-sin-avx2] OK: modelo verificado ($repo@$revision, sha256 $suma)"

etiqueta=nuxai-prueba-avx2:26.04
"${sudo_cmd[@]}" docker build -q -t "$etiqueta" - >/dev/null <<DOCKERFILE
FROM $imagen
RUN apt-get update -qq \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
      llama.cpp qemu-user >/dev/null \
 && rm -rf /var/lib/apt/lists/*
DOCKERFILE

# shellcheck disable=SC2016  # el script corre dentro del contenedor
"${sudo_cmd[@]}" docker run --rm --network none -v "$cache:/modelos:ro" "$etiqueta" \
  bash -euo pipefail -c '
  fallas=0
  ok() { echo "[cpu-sin-avx2] OK: $*"; }
  falla() { echo "[cpu-sin-avx2] FALLA: $*"; fallas=$((fallas + 1)); }
  qemu-x86_64 -cpu Nehalem /usr/bin/llama-completion -m "/modelos/'"$archivo"'" \
    -p "La capital de Francia es" -n 8 -no-cnv --temp 0 -t 2 >/tmp/salida.txt 2>/tmp/log.txt || true
  if grep -q "libggml-cpu-sse42.so" /tmp/log.txt; then
    ok "backend de CPU sse42 cargado bajo -cpu Nehalem"
  else
    falla "no se cargó la variante sse42"; grep -i backend /tmp/log.txt || true
  fi
  if grep -qi "avx2\|haswell" <(grep "load_backend" /tmp/log.txt); then
    falla "se cargó una variante con AVX2"
  fi
  generados=$(sed -n "s/.*eval time = .* \/ *\([0-9]*\) runs.*/\1/p" /tmp/log.txt | tail -1)
  if [ "${generados:-0}" -ge 1 ]; then
    ok "generó ${generados} tokens: $(tr "\n" " " </tmp/salida.txt | head -c 120)"
  else
    falla "no generó tokens"; tail -20 /tmp/log.txt
  fi
  [ "$fallas" -eq 0 ]
'
