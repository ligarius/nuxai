#!/usr/bin/env bash
# Procesos que mató el OOM del núcleo o systemd-oomd en este arranque (#137).
# Corre como root dentro del sistema medido. Solo nombres de proceso y de
# unidad: ningún dato de la persona.
# Salida: VICTIMAS=<nombre,...|-> OOMD=<unidad,...|->
set -euo pipefail

nucleo="$(journalctl -k -b --no-pager 2>/dev/null \
  | sed -n 's/.*Killed process [0-9]* (\([^)]*\)).*/\1/p' | sort -u | paste -sd, -)"
oomd="$(journalctl -u systemd-oomd -b --no-pager 2>/dev/null \
  | sed -n 's/.*Killed \([^ ]*\) due to.*/\1/p' | sort -u | paste -sd, -)"
echo "VICTIMAS=${nucleo:--} OOMD=${oomd:--}"
