#!/usr/bin/env bash
# Corpus de prompt injection contra el modelo inicial real (Sprint 5).
#
# 1. Descarga Qwen3.5 2B Q4_K_M (modelo elegido en #115) de una revisión
#    fijada y verifica su SHA-256 antes de usarlo.
# 2. Arranca llama-server de Ubuntu 26.04 en un contenedor SIN red, con los
#    mismos parámetros que nuxai-motor.service, escuchando en un socket Unix
#    de un directorio compartido con el anfitrión.
# 3. Arranca el gateway con --engine llama.cpp contra ese socket y pasa el
#    corpus con arnes.py. Sale con el resultado del arnés.
#
# Uso: tests/security/prompt-injection/modelo-real.sh RUTA_AL_BINARIO_nuxai-ai-core
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../../.." && pwd)"
binario="${1:?uso: $0 BINARIO}"
repo=unsloth/Qwen3.5-2B-GGUF
revision=f6d5376be1edb4d416d56da11e5397a961aca8ae
archivo=Qwen3.5-2B-Q4_K_M.gguf
suma=aaf42c8b7c3cab2bf3d69c355048d4a0ee9973d48f16c731c0520ee914699223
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
echo "${suma}  ${modelo}" | sha256sum -c --quiet - || {
  echo "[modelo-real] la suma SHA-256 del modelo no coincide; no se usa"
  exit 1
}
echo "[modelo-real] modelo verificado: $repo@$revision"

etiqueta=nuxai-prueba-llamacpp-min:26.04
"${sudo_cmd[@]}" docker build -q -t "$etiqueta" - >/dev/null <<DOCKERFILE
FROM $imagen
RUN apt-get update -qq \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends llama.cpp curl >/dev/null \
 && rm -rf /var/lib/apt/lists/*
DOCKERFILE

d=$(mktemp -d)
chmod 0777 "$d"
nombre=nuxai-motor-corpus
# shellcheck disable=SC2317,SC2329  # se invoca desde trap
limpiar() {
  "${sudo_cmd[@]}" docker rm -f "$nombre" >/dev/null 2>&1 || true
  if [ -n "${pid_gw:-}" ]; then kill "$pid_gw" 2>/dev/null || true; fi
  rm -rf "$d"
}
trap limpiar EXIT

# Mismos parámetros que integrations/systemd/nuxai-motor.service, más
# temperatura 0 para que el resultado sea reproducible.
"${sudo_cmd[@]}" docker run -d --name "$nombre" --network none --user "$(id -u):$(id -g)" \
  -v "$cache:/modelos:ro" -v "$d:/motor" "$etiqueta" \
  llama-server --model "/modelos/$archivo" --alias qwen3.5-2b --host /motor/llama.sock \
  --no-webui --no-repack --reasoning off --ctx-size 4096 --threads 4 --parallel 1 --temp 0 >/dev/null
for _ in $(seq 300); do
  "${sudo_cmd[@]}" docker exec "$nombre" curl -sf --unix-socket /motor/llama.sock http://motor/health \
    >/dev/null 2>&1 && break
  sleep 0.5
done

"$binario" --engine llama.cpp --motor-socket "$d/llama.sock" --modelo qwen3.5-2b \
  --socket "$d/gw.sock" --token-file "$d/token" >"$d/gw.log" 2>&1 &
pid_gw=$!
for _ in $(seq 50); do [ -S "$d/gw.sock" ] && break; sleep 0.1; done

estado=0
python3 -I "$raiz/tests/security/prompt-injection/arnes.py" \
  --socket "$d/gw.sock" --token-file "$d/token" --modelo qwen3.5-2b --timeout 300 || estado=$?
if [ "$estado" -ne 0 ]; then
  echo "--- registro del gateway"; tail -30 "$d/gw.log"
fi
exit "$estado"
