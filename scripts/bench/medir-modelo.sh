#!/usr/bin/env bash
# Mide un modelo GGUF candidato con el llama.cpp de Ubuntu 26.04 (ADR 0020).
#
# Uso: medir-modelo.sh REPO PATRON SALIDA_DIR
#   REPO    repositorio de Hugging Face (por ejemplo unsloth/Qwen3.5-0.8B-GGUF)
#   PATRON  fragmento del nombre del archivo (por ejemplo Q4_K_M.gguf)
#
# Qué hace:
#   1. Resuelve con la API de Hugging Face la revisión (commit), el archivo,
#      su SHA-256 y la licencia declarada.
#   2. Descarga el archivo de esa revisión y comprueba la suma antes de usarlo.
#   3. En un contenedor ubuntu:26.04 SIN red, con memoria y CPU limitadas
#      (perfiles 4 GB/2 CPU y 8 GB/4 CPU), corre llama-bench y mide el pico
#      de RAM, y hace una pregunta fija en español a llama-server por socket
#      Unix con temperatura 0 para juzgar la calidad.
#   4. Escribe SALIDA_DIR/<nombre>.json y un resumen en Markdown.
#
# Requisitos en el anfitrión: docker, curl, python3, sha256sum.
set -euo pipefail

if [ "$#" -ne 3 ]; then
  echo "uso: $0 REPO PATRON SALIDA_DIR" >&2
  exit 2
fi
repo=$1
patron=$2
salida=$3
mkdir -p "$salida"
trabajo=$(mktemp -d)
trap 'rm -rf "$trabajo"' EXIT

imagen=nuxai-bench:26.04
aqui=$(cd "$(dirname "$0")" && pwd)

# 1. Resolver revisión, archivo, suma y licencia.
curl -fsSL "https://huggingface.co/api/models/${repo}?blobs=true" -o "$trabajo/api.json"
python3 -I "$aqui/resolver-hf.py" "$trabajo/api.json" "$patron" >"$trabajo/meta.env"
# shellcheck disable=SC1091
. "$trabajo/meta.env"
echo "modelo: $repo@$REVISION $ARCHIVO ($TAMANO bytes, licencia: $LICENCIA)"

# 2. Descargar de la revisión fijada y verificar la suma.
mkdir -p "$trabajo/modelo"
curl -fsSL --retry 3 -o "$trabajo/modelo/m.gguf" \
  "https://huggingface.co/${repo}/resolve/${REVISION}/${ARCHIVO}"
echo "${SHA256}  $trabajo/modelo/m.gguf" | sha256sum -c -

# Imagen con llama.cpp de Ubuntu 26.04 (se construye una vez por runner).
if ! docker image inspect "$imagen" >/dev/null 2>&1; then
  docker build -q -t "$imagen" - <<'DOCKERFILE' >/dev/null
FROM ubuntu:26.04
RUN apt-get update -qq \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
      llama.cpp llama.cpp-tools curl ca-certificates time python3 >/dev/null \
 && rm -rf /var/lib/apt/lists/*
DOCKERFILE
fi

# 3. Medir en cada perfil, sin red.
cp "$aqui/medir-en-contenedor.sh" "$trabajo/"
for perfil in "4g:2" "8g:4"; do
  mem=${perfil%%:*}
  cpus=${perfil##*:}
  echo "perfil ${mem} ${cpus} CPU"
  # Las páginas del archivo que leyó la descarga se cobran al cgroup del
  # anfitrión; se sueltan para que el contenedor pague las suyas y el límite
  # de memoria cuente de verdad (solo si hay sudo sin contraseña, como en el CI).
  if sudo -n true 2>/dev/null; then
    sync
    echo 3 | sudo -n tee /proc/sys/vm/drop_caches >/dev/null
  fi
  if docker run --rm --network none --memory "$mem" --memory-swap "$mem" --cpus "$cpus" \
      -v "$trabajo/modelo:/modelo:ro" -v "$trabajo:/trabajo" "$imagen" \
      bash /trabajo/medir-en-contenedor.sh "$cpus" "/trabajo/res-${mem}.json"; then
    :
  else
    echo "{\"error\": \"falló o se quedó sin memoria (código $?)\"}" >"$trabajo/res-${mem}.json"
  fi
done

# 4. Juntar resultados.
nombre=${ARCHIVO%.gguf}
python3 -I "$aqui/juntar.py" "$trabajo/meta.env" "$repo" \
  "$trabajo/res-4g.json" "$trabajo/res-8g.json" >"$salida/${nombre}.json"
echo "resultado: $salida/${nombre}.json"
