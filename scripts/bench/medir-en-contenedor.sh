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
  echo "causa según llama-completion:" >&2
  llama-completion -m "$m" -n 1 -p hola -no-cnv 2>&1 |
    grep -iE "error|unknown|failed|invalid|unsupported" | tail -10 >&2 || true
  exit 1
fi

# Servidor: pregunta fija en español por socket Unix, temperatura 0.
# Se mide dos veces: por defecto y con --no-repack (llama.cpp copia los pesos
# a un formato reordenado en memoria anónima; sin esa copia ocupa menos).
# Escribe /tmp/srv-ETIQUETA.json.
servidor() {
  local etiqueta=$1
  shift
  local sock=/tmp/motor-$etiqueta.sock
  local inicio pid listo=no
  inicio=$(date +%s.%N)
  llama-server -m "$m" -t "$hilos" -c 4096 --host "$sock" --no-webui "$@" \
    >"/tmp/server-$etiqueta.log" 2>&1 &
  pid=$!
  for _ in $(seq 600); do
    if curl -sf --unix-socket "$sock" http://motor/health >/dev/null 2>&1; then listo=si; break; fi
    sleep 0.2
  done
  local carga
  carga=$(python3 -c "print(round($(date +%s.%N) - $inicio, 2))")
  local respuesta=/tmp/respuesta-$etiqueta.json
  if [ "$listo" = si ]; then
    curl -s --unix-socket "$sock" http://motor/v1/chat/completions \
      -H 'Content-Type: application/json' \
      -d '{"temperature":0,"max_tokens":512,"chat_template_kwargs":{"enable_thinking":false},"messages":[
            {"role":"system","content":"Eres el asistente de un sistema operativo. Responde en español, breve y claro."},
            {"role":"user","content":"Explica en tres frases qué es un archivo comprimido y da un comando de Linux para descomprimir un .zip."}]}' \
      >"$respuesta" || echo '{}' >"$respuesta"
  else
    echo '{"error":"el servidor no arrancó"}' >"$respuesta"
    echo "llama-server ($etiqueta) no arrancó; últimas líneas:" >&2
    tail -25 "/tmp/server-$etiqueta.log" >&2
  fi
  # Pico de memoria residente (VmHWM) y reparto actual entre memoria anónima
  # (no se puede soltar) y páginas del archivo mapeado (se pueden soltar).
  local st=/proc/$pid/status
  python3 -I - "$st" "$carga" "$respuesta" "/tmp/srv-$etiqueta.json" <<'PY'
import json, sys
st, carga, resp, out = sys.argv[1], float(sys.argv[2]), sys.argv[3], sys.argv[4]
res = {"carga_s": carga}
try:
    campos = dict(l.split(":", 1) for l in open(st) if ":" in l)
    for clave, nombre in (("VmHWM", "pico_mib"), ("RssAnon", "anon_mib"), ("RssFile", "archivo_mib")):
        res[nombre] = round(int(campos[clave].split()[0]) / 1024)
except (OSError, KeyError, ValueError):
    pass
r = json.load(open(resp))
try:
    msg = r["choices"][0]["message"]
    res["respuesta"] = msg.get("content")
    res["razonamiento_chars"] = len(msg.get("reasoning_content") or "")
    res["tokens_respuesta"] = r.get("usage", {}).get("completion_tokens")
    res["gen_tps"] = round(r.get("timings", {}).get("predicted_per_second", 0), 2)
except (KeyError, IndexError, TypeError):
    res["respuesta_error"] = json.dumps(r)[:500]
json.dump(res, open(out, "w"), ensure_ascii=False)
PY
  kill "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
}

servidor normal
servidor sin-repack --no-repack

python3 -I - "$salida" <<'PY'
import json, sys
def pico(p):
    try:
        return round(int(open(p).read().split()[-1]) / 1024)
    except (OSError, ValueError, IndexError):
        return None
res = {"pico_bench_mib": pico("/tmp/pico-bench")}
for b in json.load(open("/tmp/bench.json")):
    clave = "pp512_tps" if b.get("n_prompt") else "tg128_tps"
    res[clave] = round(b["avg_ts"], 2)
    res["backend"] = b.get("backends")
    res["cpu"] = b.get("cpu_info")
    res["build"] = b.get("build_number")
res["servidor"] = json.load(open("/tmp/srv-normal.json"))
res["servidor_sin_repack"] = json.load(open("/tmp/srv-sin-repack.json"))
json.dump(res, open(sys.argv[1], "w"), ensure_ascii=False, indent=1)
PY
