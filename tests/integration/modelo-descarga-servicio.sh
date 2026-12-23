#!/usr/bin/env bash
# Descarga real del modelo inicial como la hace una persona en Nuxai: con la
# orden nuxai-modelo, el servicio nuxai-modelo@.service y su perfil AppArmor en
# modo enforce (ADR 0022, #208). modelo-descarga.sh corre el mismo servicio sin
# systemd y no ve lo que corta el perfil.
#
# systemd de Ubuntu 26.04 como PID 1 en un contenedor privilegiado con red.
# Comprueba que el modelo queda instalado con su suma, que el servicio corrió
# con su perfil mientras descargaba y que AppArmor no negó nada.
# El perfil se carga en el núcleo del equipo que corre la prueba.
# Necesita red, docker y un núcleo con AppArmor. Baja 1,2 GB.
# Uso: tests/integration/modelo-descarga-servicio.sh
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
imagen="${NUXAI_IMAGEN:-ubuntu:26.04}"
sudo_cmd=()
if ! docker info >/dev/null 2>&1; then sudo_cmd=(sudo); fi
etiqueta=nuxai-prueba-descarga:26.04
nombre=nuxai-prueba-descarga

"${sudo_cmd[@]}" docker build -q -t "$etiqueta" - >/dev/null <<DOCKERFILE
FROM $imagen
RUN apt-get update -qq \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
      systemd systemd-sysv apparmor libapparmor1 python3 ca-certificates procps >/dev/null \
 && rm -rf /var/lib/apt/lists/*
CMD ["/sbin/init"]
DOCKERFILE

"${sudo_cmd[@]}" docker rm -f "$nombre" >/dev/null 2>&1 || true
trap '"${sudo_cmd[@]}" docker rm -f "$nombre" >/dev/null 2>&1 || true' EXIT
"${sudo_cmd[@]}" docker run -d --name "$nombre" --privileged --cgroupns=private \
  --tmpfs /run --tmpfs /run/lock -v "$raiz:/repo:ro" "$etiqueta" >/dev/null

# shellcheck disable=SC2016  # el script corre dentro del contenedor
"${sudo_cmd[@]}" docker exec "$nombre" bash -euo pipefail -c '
  fallas=0
  ok() { echo "[modelo-descarga-servicio] OK: $*"; }
  falla() { echo "[modelo-descarga-servicio] FALLA: $*"; fallas=$((fallas + 1)); }
  for _ in $(seq 100); do
    case "$(systemctl is-system-running 2>/dev/null || true)" in running|degraded) break ;; esac
    sleep 0.2
  done
  if [ "$(cat /sys/module/apparmor/parameters/enabled 2>/dev/null || true)" != Y ]; then
    falla "el núcleo no tiene AppArmor"; exit 1
  fi
  mountpoint -q /sys/kernel/security || mount -t securityfs securityfs /sys/kernel/security
  # El registro del núcleo es el del equipo y guarda negaciones de corridas
  # anteriores: solo cuenta lo que venga después de esta marca.
  marca="modelo-descarga-$(cat /proc/sys/kernel/random/uuid)"
  echo "$marca" >/dev/kmsg

  # Instalación como en la ISO. El gateway no hace falta: va un binario vacío.
  /repo/distro/ia/instalar-ia.sh / /usr/bin/true >/dev/null
  systemd-sysusers
  useradd -m -G nuxai persona
  systemctl daemon-reload
  systemctl start nuxai-modelo.socket

  conf=/usr/lib/nuxai/modelo-inicial.conf
  modelo=/var/lib/nuxai/modelos/$(sed -n "s/^ARCHIVO=//p" "$conf")
  suma=$(sed -n "s/^SHA256=//p" "$conf")
  runuser -u persona -- nuxai-modelo instalar >/tmp/descarga.txt 2>&1 &
  orden=$!
  perfil=
  while kill -0 "$orden" 2>/dev/null; do
    pid=$(pgrep -u nuxai-modelos | head -1 || true)
    if [ -n "$pid" ]; then
      visto=$(cat "/proc/$pid/attr/apparmor/current" 2>/dev/null || true)
      # Antes de ejecutar el programa el proceso todavía no tiene el perfil.
      case "$visto" in nuxai-modelo*) perfil=$visto ;; esac
    fi
    sleep 0.5
  done
  if wait "$orden" && echo "$suma  $modelo" | sha256sum -c --quiet -; then
    ok "una cuenta del grupo nuxai descargó el modelo por internet y su suma coincide"
  else
    falla "no se instaló: $(tail -c 600 /tmp/descarga.txt)"
    journalctl --no-pager -n 30 -u "nuxai-modelo@*" || true
  fi
  # Ubuntu puede apilar el perfil sobre "unconfined"; el perfil manda igual.
  case "$perfil" in
    "nuxai-modelo (enforce)" | "nuxai-modelo//&unconfined (enforce)") ok "perfil AppArmor $perfil durante la descarga" ;;
    *) falla "el servicio no corrió con su perfil: \"$perfil\"" ;;
  esac
  if ! dmesg | grep "$marca" >/dev/null; then # sin -q: con pipefail, cortar dmesg a medias cuenta como fallo
    falla "el registro del núcleo perdió la marca: no se sabe si hubo negaciones"
  elif dmesg | sed "1,/$marca/d" | grep "apparmor=.DENIED" | grep "profile=.nuxai-modelo"; then
    falla "AppArmor negó algo durante la descarga"
  else
    ok "ninguna negación de AppArmor"
  fi
  [ "$fallas" -eq 0 ] || exit 1
'
