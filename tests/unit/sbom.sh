#!/usr/bin/env bash
# Prueba del SBOM de la ISO (issue #63, ADR 0017).
# En un contenedor ubuntu:26.04 genera el SBOM SPDX de los paquetes instalados
# en el propio contenedor con scripts/build/sbom-spdx.py y comprueba que:
#   1. pyspdxtools (python3-spdx-tools del archivo) lo valida como SPDX 2.3;
#   2. lista cada paquete de dpkg con su versión y su purl pkg:deb/ubuntu;
#   3. dos ejecuciones con el mismo SOURCE_DATE_EPOCH dan el mismo archivo.
# Uso: tests/unit/sbom.sh
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
imagen="${NUXAI_IMAGEN:-ubuntu:26.04}"
motor="${NUXAI_MOTOR:-}"
for m in podman docker; do
  [ -n "$motor" ] && break
  if command -v "$m" >/dev/null 2>&1; then motor="$m"; break; fi
done
[ -n "$motor" ] || { echo "Error: hace falta podman o docker." >&2; exit 1; }
sudo_cmd=()
if [ "$motor" = docker ] && ! docker info >/dev/null 2>&1; then sudo_cmd=(sudo); fi

# shellcheck disable=SC2016  # el script corre dentro del contenedor
"${sudo_cmd[@]}" "$motor" run --rm -v "$raiz:/repo:ro" "$imagen" bash -euo pipefail -c '
  fallas=0
  ok() { echo "[sbom] OK: $*"; }
  falla() { echo "[sbom] FALLA: $*"; fallas=$((fallas + 1)); }
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq >/dev/null
  apt-get install -y -qq --no-install-recommends python3-spdx-tools >/dev/null
  t=$(mktemp -d)
  export SOURCE_DATE_EPOCH=1765324800
  python3 /repo/scripts/build/sbom-spdx.py --raiz / --nombre nuxai-prueba >"$t/a.spdx.json"
  python3 /repo/scripts/build/sbom-spdx.py --raiz / --nombre nuxai-prueba >"$t/b.spdx.json"

  if pyspdxtools -i "$t/a.spdx.json" >"$t/valida.txt" 2>&1; then
    ok "pyspdxtools valida el documento"
  else
    falla "pyspdxtools no lo valida:"; cat "$t/valida.txt"
  fi

  esperados=$(dpkg-query -W -f "\${binary:Package}\n" | wc -l)
  python3 - "$t/a.spdx.json" "$esperados" <<PY && ok "un paquete SPDX por paquete de dpkg, con versión y purl" || falla "paquetes o purl incorrectos"
import json, subprocess, sys
doc = json.load(open(sys.argv[1]))
paquetes = [p for p in doc["packages"] if p["SPDXID"] != "SPDXRef-Sistema"]
assert len(paquetes) == int(sys.argv[2]), (len(paquetes), sys.argv[2])
v = subprocess.run(["dpkg-query", "-W", "-f", "\${Version}", "bash"], capture_output=True, text=True).stdout
bash = [p for p in paquetes if p["name"] == "bash"][0]
assert bash["versionInfo"] == v, bash
refs = [r["referenceLocator"] for r in bash["externalRefs"] if r["referenceType"] == "purl"]
assert refs and refs[0].startswith("pkg:deb/ubuntu/bash@"), refs
assert doc["creationInfo"]["created"] == "2025-12-10T00:00:00Z", doc["creationInfo"]
PY

  if cmp -s "$t/a.spdx.json" "$t/b.spdx.json"; then
    ok "dos ejecuciones dan el mismo archivo"
  else
    falla "el SBOM cambia entre ejecuciones"; diff "$t/a.spdx.json" "$t/b.spdx.json" | head
  fi

  [ "$fallas" = 0 ] || { echo "[sbom] $fallas comprobaciones fallaron"; exit 1; }
  echo "[sbom] todo correcto"
'
