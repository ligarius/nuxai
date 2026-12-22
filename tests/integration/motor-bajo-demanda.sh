#!/usr/bin/env bash
# Ciclo de vida del motor (#67, ADR 0019) con systemd 259 de Ubuntu 26.04
# como PID 1 en un contenedor privilegiado (necesita cgroup v2, como el
# runner del CI). Instala gateway, slice, sysusers y las unidades del motor
# como en la distro, con un GGUF generado (sin descargas ni red), y comprueba:
#   0. sin el archivo del modelo el gateway responde 503 model_not_installed
#      sin despertar al motor (drop-in de la distro, #123);
#   0b. una cuenta del grupo nuxai instala el modelo con `nuxai-modelo
#      instalar --desde` (ADR 0022): queda de nuxai-modelos, 0644, y el
#      servicio no queda residente; una cuenta fuera del grupo no puede;
#   1. al arrancar no hay motor: solo el socket nuxai-motor.socket escucha;
#   2. la primera petición al gateway arranca el motor y responde 200;
#   3. con varias peticiones a la vez hay un solo llama-server;
#   4. tras la inactividad configurada el motor se detiene y su RAM vuelve
#      (no queda proceso y el cgroup del motor desaparece);
#   5. la siguiente petición lo vuelve a arrancar;
#   6. ningún proceso escucha en TCP.
# Uso: tests/integration/motor-bajo-demanda.sh RUTA_AL_BINARIO_nuxai-ai-core
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
binario="$(cd "$(dirname "${1:?uso: $0 BINARIO}")" && pwd)/$(basename "$1")"
imagen="${NUXAI_IMAGEN:-ubuntu:26.04}"
sudo_cmd=()
if ! docker info >/dev/null 2>&1; then sudo_cmd=(sudo); fi
etiqueta=nuxai-prueba-motor:26.04
nombre=nuxai-prueba-motor

"${sudo_cmd[@]}" docker build -q -t "$etiqueta" - >/dev/null <<DOCKERFILE
FROM $imagen
RUN apt-get update -qq \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
      systemd systemd-sysv llama.cpp python3-gguf python3-numpy curl iproute2 procps >/dev/null \
 && rm -rf /var/lib/apt/lists/*
CMD ["/sbin/init"]
DOCKERFILE

"${sudo_cmd[@]}" docker rm -f "$nombre" >/dev/null 2>&1 || true
trap '"${sudo_cmd[@]}" docker rm -f "$nombre" >/dev/null 2>&1 || true' EXIT
"${sudo_cmd[@]}" docker run -d --name "$nombre" --privileged --cgroupns=private \
  --network none --tmpfs /run --tmpfs /run/lock \
  -v "$raiz:/repo:ro" -v "$binario:/repo-bin/nuxai-ai-core:ro" "$etiqueta" >/dev/null

# shellcheck disable=SC2016  # el script corre dentro del contenedor
"${sudo_cmd[@]}" docker exec "$nombre" bash -euo pipefail -c '
  fallas=0
  ok() { echo "[motor-bajo-demanda] OK: $*"; }
  falla() { echo "[motor-bajo-demanda] FALLA: $*"; fallas=$((fallas + 1)); }
  for _ in $(seq 100); do
    estado=$(systemctl is-system-running 2>/dev/null || true)
    case "$estado" in running|degraded) break ;; esac
    sleep 0.2
  done
  echo "systemd: $(systemctl --version | head -1), estado $estado"

  # Instalación como en la ISO (#123): distro/ia/instalar-ia.sh y sysusers.
  /repo/distro/ia/instalar-ia.sh / /repo-bin/nuxai-ai-core >/dev/null
  systemd-sysusers
  # Modelo de prueba y una inactividad corta para la prueba. El GGUF se
  # instala con nuxai-modelo después del paso 0 (sin modelo).
  sed -i -e "s|^NUXAI_MODELO=.*|NUXAI_MODELO=/var/lib/nuxai/modelos/prueba.gguf|" \
         -e "s|^NUXAI_MODELO_ID=.*|NUXAI_MODELO_ID=prueba|" \
         -e "s|^NUXAI_CONTEXTO=.*|NUXAI_CONTEXTO=2048|" \
         -e "s|^NUXAI_INACTIVIDAD=.*|NUXAI_INACTIVIDAD=8s|" /etc/nuxai/motor.conf
  python3 -I /repo/tests/fixtures/gguf-minimo.py /tmp/prueba.gguf --embd 1024 --capas 6
  chmod 0644 /tmp/prueba.gguf
  cat >/etc/nuxai/modelo-inicial.conf <<CONF
REPO=prueba/Prueba-GGUF
REVISION=0000000000000000000000000000000000000000
ARCHIVO=prueba.gguf
SHA256=$(sha256sum /tmp/prueba.gguf | cut -d" " -f1)
LICENCIA=Apache-2.0
TAMANO_MAXIMO=2147483648
CONF
  useradd -m -G nuxai persona
  systemctl daemon-reload
  systemctl start nuxai-motor.socket nuxai-modelo.socket nuxai-ai-core.service
  for _ in $(seq 50); do [ -S /run/nuxai/ai-core/gateway.sock ] && break; sleep 0.1; done
  token=$(cat /run/nuxai/ai-core/token)
  pedir() {
    curl -s -o /tmp/resp -w "%{http_code}" --max-time 120 --unix-socket /run/nuxai/ai-core/gateway.sock \
      -H "Authorization: Bearer $token" -H "Content-Type: application/json" \
      -d "{\"model\":\"prueba\",\"max_tokens\":8,\"messages\":[{\"role\":\"user\",\"content\":\"hola\"}]}" \
      http://localhost/v1/chat/completions
  }
  diagnostico() {
    systemctl --no-pager status nuxai-motor.socket nuxai-motor-proxy.service nuxai-motor.service || true
    journalctl --no-pager -n 40 -u nuxai-motor.service -u nuxai-motor-proxy.service -u nuxai-ai-core.service || true
  }

  # 0. Sin el archivo del modelo: 503 model_not_installed y el motor no arranca.
  codigo=$(pedir)
  if [ "$codigo" = 503 ] && grep -q model_not_installed /tmp/resp \
    && [ "$(systemctl is-active nuxai-motor.service || true)" != active ] && ! pgrep -x llama-server >/dev/null; then
    ok "sin modelo: 503 model_not_installed y el motor no arrancó"
  else
    falla "sin modelo: $codigo $(head -c 300 /tmp/resp)"; diagnostico
  fi
  # 0b. La persona instala el modelo con nuxai-modelo (ADR 0022, #124), sin sudo.
  if runuser -u persona -- nuxai-modelo instalar --desde /tmp/prueba.gguf >/tmp/modelo.txt 2>&1 \
    && [ "$(stat -c "%U %a" /var/lib/nuxai/modelos/prueba.gguf)" = "nuxai-modelos 644" ]; then
    ok "nuxai-modelo instaló el modelo como nuxai-modelos (0644) a pedido de una cuenta del grupo nuxai"
  else
    falla "nuxai-modelo: $(cat /tmp/modelo.txt)"; journalctl --no-pager -n 30 -u "nuxai-modelo@*" || true
  fi
  if ! runuser -u nobody -- nuxai-modelo estado >/tmp/modelo.txt 2>&1 && grep -q "grupo nuxai" /tmp/modelo.txt; then
    ok "una cuenta fuera del grupo nuxai no puede usar nuxai-modelo"
  else
    falla "nobody pudo usar nuxai-modelo: $(cat /tmp/modelo.txt)"
  fi
  # El cliente termina al leer la última línea; la instancia del servicio
  # sale justo después. Se le dan hasta 10 s para irse. Se busca por usuario:
  # con -f el patrón coincidiría con la línea de órdenes de este mismo script.
  for _ in $(seq 1 20); do pgrep -u nuxai-modelos >/dev/null || break; sleep 0.5; done
  if pgrep -a -u nuxai-modelos; then
    falla "nuxai-modelo sigue corriendo 10 s después"; systemctl list-units --no-pager --all "nuxai-modelo@*" || true
  else
    ok "nuxai-modelo no queda residente"
  fi

  # 1. Sin peticiones no hay motor.
  if [ "$(systemctl is-active nuxai-motor.service || true)" != active ] && ! pgrep -x llama-server >/dev/null; then
    ok "al arrancar no hay motor (socket: $(systemctl is-active nuxai-motor.socket))"
  else
    falla "el motor está activo sin peticiones"
  fi

  # 2. La primera petición arranca el motor.
  t0=$(date +%s.%N)
  codigo=$(pedir)
  t=$(python3 -c "print(round($(date +%s.%N) - $t0, 2))")
  if [ "$codigo" = 200 ] && [ "$(systemctl is-active nuxai-motor.service)" = active ]; then
    ok "primera petición: 200 en ${t} s con arranque del motor"
  else
    falla "primera petición: $codigo $(head -c 300 /tmp/resp)"; diagnostico
  fi
  pid=$(pgrep -x llama-server | head -1 || true)
  if [ -n "$pid" ]; then
    pss=$(awk "/^Pss:/{print int(\$2/1024)}" "/proc/$pid/smaps_rollup")
    echo "llama-server: PSS ${pss} MiB, usuario $(ps -o user= -p "$pid")"
    [ "$(ps -o user= -p "$pid")" = nuxai-motor ] && ok "el motor corre como nuxai-motor" || falla "usuario del motor"
  fi

  # 3. Peticiones a la vez: un solo motor.
  for _ in 1 2 3; do pedir >/dev/null & done
  sleep 0.5
  n=$(pgrep -cx llama-server || true)
  wait
  [ "$n" = 1 ] && ok "un solo llama-server con 3 peticiones a la vez" || falla "$n procesos llama-server"

  # 6. Nada escucha en TCP.
  if ss -Hltn | grep -q .; then falla "puertos TCP: $(ss -Hltn)"; else ok "ningún puerto TCP"; fi

  # 4. Inactividad: el motor se detiene y libera la RAM.
  parado=no
  for _ in $(seq 60); do
    if [ "$(systemctl is-active nuxai-motor.service || true)" != active ] && ! pgrep -x llama-server >/dev/null; then
      parado=si; break
    fi
    sleep 0.5
  done
  if [ "$parado" = si ] && [ ! -d /sys/fs/cgroup/nuxai.slice/nuxai-motor.service ]; then
    ok "tras la inactividad el motor se detuvo y su cgroup desapareció"
  else
    falla "el motor sigue activo tras la inactividad"; diagnostico
  fi
  if [ -r /sys/fs/cgroup/nuxai.slice/memory.current ]; then
    echo "memoria del slice nuxai: $(( $(cat /sys/fs/cgroup/nuxai.slice/memory.current) / 1048576 )) MiB"
  fi

  # 5. La siguiente petición lo vuelve a arrancar.
  codigo=$(pedir)
  if [ "$codigo" = 200 ]; then ok "tras parar, la siguiente petición responde 200"; else falla "rearranque: $codigo"; diagnostico; fi

  # 7. Si el núcleo mata al motor por falta de memoria (SIGKILL), la
  # siguiente petición lo vuelve a arrancar (#186: con OOMScoreAdjust=1000
  # el motor murió y la recarga falló).
  pid=$(pgrep -x llama-server || true)
  if [ -z "$pid" ]; then
    falla "no hay llama-server que matar tras el rearranque"; diagnostico
  else
    kill -KILL "$pid"
    for _ in $(seq 40); do kill -0 "$pid" 2>/dev/null || break; sleep 0.25; done
    sleep 1
    codigo=$(pedir)
    if [ "$codigo" = 200 ] && pgrep -x llama-server >/dev/null; then
      ok "tras matar el motor con SIGKILL, la siguiente petición lo arranca y responde 200"
    else
      falla "tras SIGKILL del motor: $codigo $(head -c 300 /tmp/resp)"; diagnostico
    fi
  fi

  [ "$fallas" -eq 0 ] || exit 1
'
