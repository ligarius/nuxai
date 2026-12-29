# Motor de IA: llama.cpp detrás del gateway

Sprint 5. Decisiones en los ADR [0012](../decisions/0012-alcance-de-la-beta.md),
[0014](../decisions/0014-politica-de-red-y-modo-offline.md),
[0019](../decisions/0019-ciclo-de-vida-del-motor.md) y
[0021](../decisions/0021-arquitectura-del-ai-gateway.md).

## Cómo se conecta

```text
aplicación ──► /run/nuxai/ai-core/gateway.sock ──► nuxai-ai-core (nuxai-ai)
                                                   │
                                                   ▼
                     /run/nuxai/motor.sock  (nuxai-motor.socket, 0600 nuxai-ai)
                                                   │ primera conexión
                                                   ▼
                     nuxai-motor-proxy.service (systemd-socket-proxyd)
                                                   │ Requires=
                                                   ▼
                     nuxai-motor.service: llama-server en /run/nuxai/motor/llama.sock
```

- Solo el gateway puede abrir el socket del motor: las aplicaciones pasan siempre
  por el token, la limpieza de entrada y el filtro de salida del gateway.
- `llama-server` no acepta un socket heredado de systemd; `systemd-socket-proxyd`
  hace de puente. El modo router de `llama-server` (`--models-dir`) queda
  descartado: sus procesos hijos escuchan en `127.0.0.1` por TCP (ADR 0014).
- Carga bajo demanda: el motor no corre hasta la primera petición. Mientras carga
  el modelo responde 503 y el gateway espera (hasta 180 s) e informa
  `engine_state: "cargando"` en `/health`.
- Descarga por inactividad: tras `NUXAI_INACTIVIDAD` sin conexiones el puente
  termina y, por `StopWhenUnneeded=yes`, systemd detiene el motor. No queda
  memoria del modelo (también se comprobó que `--sleep-idle-seconds` de
  llama-server libera la RAM, de 1030 a 16 MiB de PSS, pero parar el proceso no
  deja nada).
- Un solo motor y un solo modelo: una unidad y `--parallel 1`.

## Configuración

`/etc/nuxai/motor.conf` ([plantilla](../../integrations/systemd/motor.conf)):
modelo, id, contexto, hilos e inactividad. El modelo inicial es Qwen3.5 2B
Q4_K_M, elegido por medición ([#115](https://github.com/ligarius/nuxai/issues/115)).
`--no-repack` está activado: con Qwen3.5 2B la memoria anónima baja de 728 a
237 MiB con la misma velocidad.

## Perfiles AppArmor

Cada servicio de IA tiene su perfil en [`distro/apparmor/`](../../distro/apparmor):
`nuxai-ai-core`, `nuxai-motor`, `nuxai-motor-proxy` y `nuxai-modelo`. Se instalan
en `/etc/apparmor.d/`, los carga `nuxai-apparmor.service` (también en la sesión
live, donde `apparmor.service` de Ubuntu no corre) y cada unidad pide el suyo con
`AppArmorProfile=`. Si el perfil no está cargado, el servicio no arranca.

El motor no puede ejecutar programas, usar la red ni leer fuera de los modelos,
su socket y las bibliotecas del sistema. Para ver si un perfil negó algo:

```bash
sudo journalctl -k --grep 'apparmor="DENIED".*nuxai'
```

Tras cambiar un perfil, recárgalo con `sudo systemctl restart nuxai-apparmor.service`.
Ese reinicio también reinicia los servicios de IA que estén en marcha.

## Pruebas

- `tests/integration/motor-llamacpp.sh`: gateway con el `llama-server` real.
- `tests/integration/motor-bajo-demanda.sh`: systemd 259 en un contenedor
  ubuntu:26.04; arranque con la primera petición, un solo motor, parada por
  inactividad y rearranque. Comprueba también los perfiles AppArmor.
- `tests/integration/modelo-descarga-servicio.sh`: descarga real del modelo con
  el servicio y su perfil AppArmor.
- `scripts/bench/`: medición de candidatos (job `Medir modelos`).
