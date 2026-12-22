#!/usr/bin/env bash
# nuxai-modelo (ADR 0022, #124) sin systemd ni red, como usuario normal:
#   1. desde un archivo correcto instala el modelo (0644) y no deja temporales;
#      un archivo previo con otra suma no cuenta como instalado;
#   2. con otra suma, o si no es GGUF, lo rechaza y no queda en la carpeta;
#   3. falla antes de copiar si el archivo pasa del máximo o no hay espacio;
#   4. no descarga de un host que no es de Hugging Face (ni por redirección);
#   5. el comando habla con el servicio por un socket con una conexión por
#      instancia, como nuxai-modelo.socket (systemd-socket-activate --inetd).
# Uso: tests/unit/nuxai-modelo.sh
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
prog="$raiz/distro/ia/nuxai-modelo"
t="$(mktemp -d)"
pid_activa=""
limpiar() {
  if [ -n "$pid_activa" ]; then kill "$pid_activa" 2>/dev/null || true; fi
  rm -rf "$t"
}
trap limpiar EXIT
fallos=0
ok() { echo "[nuxai-modelo] OK: $*"; }
falla() { echo "[nuxai-modelo] FALLA: $*"; fallos=$((fallos + 1)); }
contiene() { # $1 patrón, $2 texto, $3 qué se comprueba
  if grep -q -- "$1" <<<"$2"; then ok "$3"; else falla "$3: $2"; fi
}

# Modelo de prueba: cabecera GGUF v3 y relleno.
modelo="$t/modelo.gguf"
{ printf 'GGUF\003\000\000\000'; head -c 300000 /dev/zero; } >"$modelo"
suma="$(sha256sum "$modelo" | cut -d' ' -f1)"
conf="$t/modelo-inicial.conf"
escribir_conf() { # $1 suma, $2 tamaño máximo
  cat >"$conf" <<CONF
REPO=prueba/Modelo-GGUF
REVISION=0123456789abcdef0123456789abcdef01234567
ARCHIVO=modelo.gguf
SHA256=$1
LICENCIA=Apache-2.0
TAMANO_MAXIMO=$2
CONF
}
escribir_conf "$suma" 1000000
export NUXAI_MODELO_CONF="$conf" NUXAI_MODELO_DIR="$t/modelos"

servicio() { # $1 = JSON de la petición, resto: archivo a enviar
  local pedido="$1"; shift
  # El servicio puede cortar antes de leerlo todo (SIGPIPE en cat).
  { printf "%s\n" "$pedido"; [ $# -eq 0 ] || cat "$1" 2>/dev/null || true; } | python3 -I "$prog" servicio
}
tam="$(stat -c %s "$modelo")"

# 1. Archivo correcto.
salida="$(servicio "{\"orden\":\"importar\",\"tamano\":$tam}" "$modelo" || true)"
if grep -q '^OK instalado' <<<"$salida" && cmp -s "$modelo" "$t/modelos/modelo.gguf" \
  && [ "$(stat -c %a "$t/modelos/modelo.gguf")" = 644 ] && [ -z "$(ls -A "$t/modelos/.parcial")" ]; then
  ok "instala desde un archivo, 0644 y sin temporales"
else
  falla "instalar desde archivo: $salida"
fi
salida="$(servicio '{"orden":"estado"}')"
contiene 'modelo.gguf instalado' "$salida" "estado: instalado"
salida="$(servicio "{\"orden\":\"importar\",\"tamano\":$tam}" "$modelo")"
contiene 'ya estaba instalado (SHA-256 verificado)' "$salida" "no reinstala lo que ya está"
# 1b. Un archivo previo dañado en el destino no cuenta como instalado: se
#     comprueba su suma y se reemplaza por el bueno.
printf 'GGUF\003\000\000\000dañado' >"$t/modelos/modelo.gguf"
salida="$(servicio "{\"orden\":\"importar\",\"tamano\":$tam}" "$modelo" || true)"
if grep -q '^OK instalado' <<<"$salida" && cmp -s "$modelo" "$t/modelos/modelo.gguf"; then
  ok "reemplaza un archivo previo que no tiene la suma del modelo"
else
  falla "archivo previo dañado: $salida"
fi
rm -f "$t/modelos/modelo.gguf"

# 2. Otra suma / no es GGUF.
escribir_conf "$(printf '0%.0s' $(seq 64))" 1000000
salida="$(servicio "{\"orden\":\"importar\",\"tamano\":$tam}" "$modelo" || true)"
if grep -q '^ERROR la suma SHA-256 no coincide' <<<"$salida" && [ ! -e "$t/modelos/modelo.gguf" ] \
  && [ -z "$(ls -A "$t/modelos/.parcial")" ]; then
  ok "otra suma: rechazado y borrado"
else
  falla "otra suma: $salida"
fi
otro="$t/otro.bin"
head -c "$tam" /dev/zero >"$otro"
escribir_conf "$(sha256sum "$otro" | cut -d' ' -f1)" 1000000
salida="$(servicio "{\"orden\":\"importar\",\"tamano\":$tam}" "$otro" || true)"
if grep -q '^ERROR el archivo no es un modelo GGUF' <<<"$salida" && [ ! -e "$t/modelos/modelo.gguf" ]; then
  ok "no GGUF: rechazado aunque la suma coincida"
else
  falla "no GGUF: $salida"
fi

# 3. Tamaño y espacio.
escribir_conf "$suma" 1000
salida="$(servicio "{\"orden\":\"importar\",\"tamano\":$tam}" "$modelo" || true)"
contiene '^ERROR el archivo mide' "$salida" "rechaza un archivo mayor que el máximo"
grande=$((1 << 60))
escribir_conf "$suma" "$grande"
salida="$(servicio "{\"orden\":\"importar\",\"tamano\":$grande}" "$modelo" || true)"
contiene '^ERROR no hay espacio' "$salida" "sin espacio: falla antes de copiar"
escribir_conf "$suma" 1000000

# 4. Hosts.
salida="$(NUXAI_MODELO_URL_BASE=https://127.0.0.1:8443 servicio '{"orden":"descargar"}' || true)"
contiene '^ERROR destino no permitido' "$salida" "no descarga de otro host"
salida="$(NUXAI_MODELO_URL_BASE=http://huggingface.co servicio '{"orden":"descargar"}' || true)"
contiene '^ERROR destino no permitido' "$salida" "no descarga sin HTTPS"
if python3 -I - "$prog" <<'PY'
import importlib.machinery, importlib.util, sys
cargador = importlib.machinery.SourceFileLoader("nuxai_modelo", sys.argv[1])
m = importlib.util.module_from_spec(importlib.util.spec_from_loader("nuxai_modelo", cargador))
cargador.exec_module(m)
assert m.host_permitido("https://huggingface.co/a/b")
assert m.host_permitido("https://cas-bridge.xethub.hf.co/x")
# El CDN cambia según la región: la descarga real en CI fue a us.aws.cdn.hf.co.
assert m.host_permitido("https://us.aws.cdn.hf.co/x")
assert not m.host_permitido("https://hf.co.example.com/x")
assert not m.host_permitido("https://evilhf.co/x")
assert not m.host_permitido("https://huggingface.co.example.com/x")
assert not m.host_permitido("https://huggingface.co:8443/x")
assert not m.host_permitido("http://cdn-lfs.hf.co/x")
try:
    m.SoloHostsPermitidos().redirect_request(None, None, 302, "", {}, "https://example.com/x")
    raise SystemExit("la redirección a otro host pasó")
except m.Error:
    pass
PY
then ok "las redirecciones solo van a hosts de Hugging Face"; else falla "lista de hosts"; fi

# 5. Comando y servicio por socket, una instancia por conexión.
if command -v systemd-socket-activate >/dev/null; then
  sock="$t/modelo.sock"
  systemd-socket-activate --listen="$sock" --accept --inetd \
    -E NUXAI_MODELO_CONF -E NUXAI_MODELO_DIR python3 -I "$prog" servicio >/dev/null 2>&1 &
  pid_activa=$!
  for _ in $(seq 50); do [ -S "$sock" ] && break; sleep 0.1; done
  export NUXAI_MODELO_SOCKET="$sock"
  if python3 -I "$prog" instalar --desde "$modelo" >"$t/c.txt" 2>&1 && cmp -s "$modelo" "$t/modelos/modelo.gguf"; then
    ok "nuxai-modelo instalar --desde por el socket"
  else
    falla "comando por socket: $(cat "$t/c.txt")"
  fi
  contiene 'instalado' "$(python3 -I "$prog" estado)" "nuxai-modelo estado"
  rm -f "$t/modelos/modelo.gguf"
  if ! python3 -I "$prog" instalar --desde "$otro" >"$t/c.txt" 2>&1 && grep -q '^ERROR' "$t/c.txt"; then
    ok "el comando sale con error si el servicio rechaza el archivo"
  else
    falla "rechazo por socket: $(cat "$t/c.txt")"
  fi
else
  echo "[nuxai-modelo] sin systemd-socket-activate: se salta la prueba por socket"
fi
if NUXAI_MODELO_SOCKET="$t/no-existe.sock" python3 -I "$prog" estado 2>"$t/e.txt"; then
  falla "sin servicio salió bien"
else
  contiene 'no responde' "$(cat "$t/e.txt")" "sin servicio: error claro"
fi

if [ "$fallos" -gt 0 ]; then exit 1; fi
echo "[nuxai-modelo] todo correcto"
