#!/usr/bin/env bash
# Corre dentro del contenedor de medición (sin red). Uso: HILOS SALIDA.json
set -euo pipefail
hilos=$1
salida=$2
m=/modelo/m.gguf
log=/tmp/bench.log

# Rendimiento: 512 tokens de prompt y 128 de generación, 3 repeticiones.
# GNU time da el pico de memoria residente (maxresident, en KB).
if ! /usr/bin/time -f '%M' -o /tmp/pico-bench \
  llama-bench -m "$m" -t "$hilos" -p 512 -n 128 -r 3 -o json >/tmp/bench.json 2>"$log"; then
  echo "llama-bench falló; últimas líneas:" >&2
  tail -25 "$log" >&2
  exit 1
fi

# Calidad y servidor: pregunta fija en español por socket Unix, temperatura 0.
sock=/tmp/motor.sock
llama-server -m "$m" -t "$hilos" -c 4096 --host "$sock" --no-webui >/tmp/server.log 2>&1 &
pid=$!
inicio=$(date +%s.%N)
listo=no
for _ in $(seq 600); do
  if curl -sf --unix-socket "$sock" http://motor/health >/dev/null 2>&1; then listo=si; break; fi
  sleep 0.2
done
carga=$(python3 -c "import sys; print(round($(date +%s.%N) - $inicio, 2))")
respuesta=/tmp/respuesta.json
if [ "$listo" = si ]; then
  curl -s --unix-socket "$sock" http://motor/v1/chat/completions \
    -H 'Content-Type: application/json' \
    -d '{"temperature":0,"max_tokens":512,"chat_template_kwargs":{"enable_thinking":false},"messages":[
          {"role":"system","content":"Eres el asistente de un sistema operativo. Responde en español, breve y claro."},
          {"role":"user","content":"Explica en tres frases qué es un archivo comprimido y da un comando de Linux para descomprimir un .zip."}]}' \
    >"$respuesta" || echo '{}' >"$respuesta"
else
  echo '{"error":"el servidor no arrancó"}' >"$respuesta"
fi
# Pico de memoria residente del servidor (VmHWM, en kB) antes de pararlo, y
# reparto actual entre memoria anónima (no se puede soltar) y páginas del
# archivo mapeado (el núcleo las puede soltar bajo presión).
awk '/^VmHWM:/{print $2}' "/proc/$pid/status" >/tmp/pico-server 2>/dev/null || true
awk '/^RssAnon:/{print $2}' "/proc/$pid/status" >/tmp/anon-server 2>/dev/null || true
awk '/^RssFile:/{print $2}' "/proc/$pid/status" >/tmp/file-server 2>/dev/null || true
if [ "$listo" != si ]; then
  echo "llama-server no arrancó; últimas líneas:" >&2
  tail -25 /tmp/server.log >&2
fi
kill "$pid" 2>/dev/null || true
wait "$pid" 2>/dev/null || true

python3 -I - "$salida" "$carga" <<'PY'
import json, sys
salida, carga = sys.argv[1], float(sys.argv[2])
bench = json.load(open("/tmp/bench.json"))
def pico(p):
    try:
        return round(int(open(p).read().split()[-1]) / 1024)
    except Exception:
        return None
res = {"carga_s": carga, "pico_bench_mib": pico("/tmp/pico-bench"),
       "pico_server_mib": pico("/tmp/pico-server"),
       "anon_server_mib": pico("/tmp/anon-server"),
       "archivo_server_mib": pico("/tmp/file-server")}
for b in bench:
    clave = "pp512_tps" if b.get("n_prompt") else "tg128_tps"
    res[clave] = round(b["avg_ts"], 2)
    res["backend"] = b.get("backends")
    res["cpu"] = b.get("cpu_info")
    res["build"] = b.get("build_number")
r = json.load(open("/tmp/respuesta.json"))
try:
    msg = r["choices"][0]["message"]
    res["respuesta"] = msg.get("content")
    res["razonamiento_chars"] = len(msg.get("reasoning_content") or "")
    res["tokens_respuesta"] = r.get("usage", {}).get("completion_tokens")
    res["gen_tps_server"] = round(r.get("timings", {}).get("predicted_per_second", 0), 2)
except (KeyError, IndexError, TypeError):
    res["respuesta_error"] = json.dumps(r)[:500]
json.dump(res, open(salida, "w"), ensure_ascii=False, indent=1)
PY
