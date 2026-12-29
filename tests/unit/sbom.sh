#!/usr/bin/env bash
# Prueba del SBOM de la ISO (issue #63, ADR 0017).
# En un contenedor ubuntu:26.04 genera el SBOM SPDX de los paquetes instalados
# en el propio contenedor con scripts/build/sbom-spdx.py y comprueba que:
#   1. pyspdxtools (python3-spdx-tools del archivo) lo valida como SPDX 2.3;
#   2. lista cada paquete de dpkg con su versión y su purl pkg:deb/ubuntu;
#   3. dos ejecuciones con el mismo SOURCE_DATE_EPOCH dan el mismo archivo;
#   4. con --gateway, el AI Gateway (binario que no es de dpkg, #123) aparece
#      con su versión, licencia y suma, y sus crates con purl pkg:cargo y la
#      suma de Cargo.lock;
#   5. con --asistente, el asistente de escritorio (#182) aparece con su
#      versión, licencia y suma.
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

  # 4. Gateway: /usr/bin/true hace de binario; lista de crates como la que da cargo tree.
  printf "%s\n" "nuxai-ai-core v0.1.0 (/nuxai/services/ai-core)" "axum v0.8.9" "serde_derive v1.0.230 (proc-macro)" "axum v0.8.9 (*)" >"$t/crates.txt"
  python3 /repo/scripts/build/sbom-spdx.py --raiz / --nombre nuxai-prueba \
    --gateway /usr/bin/true --cargo-lock /repo/Cargo.lock --crates "$t/crates.txt" >"$t/g.spdx.json"
  pyspdxtools -i "$t/g.spdx.json" >"$t/valida-g.txt" 2>&1 || { falla "pyspdxtools no valida el SBOM con gateway:"; cat "$t/valida-g.txt"; }
  python3 - "$t/g.spdx.json" /repo/Cargo.lock <<PY && ok "el gateway y sus crates están en el SBOM" || falla "falta el gateway o sus crates en el SBOM"
import hashlib, json, sys, tomllib
doc = json.load(open(sys.argv[1]))
lock = {(p["name"], p["version"]): p for p in tomllib.load(open(sys.argv[2], "rb"))["package"]}
por_nombre = {p["name"]: p for p in doc["packages"]}
gw = por_nombre["nuxai-ai-core"]
assert gw["versionInfo"] == "0.1.0", gw
assert gw["licenseDeclared"] == "GPL-3.0-only", gw
suma = hashlib.sha256(open("/usr/bin/true", "rb").read()).hexdigest()
assert {"algorithm": "SHA256", "checksumValue": suma} in gw["checksums"], gw
ax = por_nombre["axum"]
assert ax["externalRefs"][0]["referenceLocator"] == "pkg:cargo/axum@0.8.9", ax
assert ax["checksums"] == [{"algorithm": "SHA256", "checksumValue": lock[("axum", "0.8.9")]["checksum"]}], ax
assert "serde_derive" in por_nombre
assert sum(1 for p in doc["packages"] if p["name"] == "axum") == 1
rel = {(r["spdxElementId"], r["relationshipType"], r["relatedSpdxElement"]) for r in doc["relationships"]}
assert ("SPDXRef-Sistema", "CONTAINS", gw["SPDXID"]) in rel
assert (gw["SPDXID"], "DEPENDS_ON", ax["SPDXID"]) in rel
PY

  # 5. Asistente (#182): binario propio que no es de dpkg; versión del CMakeLists.
  python3 /repo/scripts/build/sbom-spdx.py --raiz / --nombre nuxai-prueba \
    --asistente /usr/bin/false --cargo-lock /repo/Cargo.lock >"$t/as.spdx.json"
  pyspdxtools -i "$t/as.spdx.json" >"$t/valida-as.txt" 2>&1 || { falla "pyspdxtools no valida el SBOM con asistente:"; cat "$t/valida-as.txt"; }
  python3 - "$t/as.spdx.json" <<PY && ok "el asistente está en el SBOM" || falla "falta el asistente en el SBOM"
import hashlib, json, re, sys
doc = json.load(open(sys.argv[1]))
a = [p for p in doc["packages"] if p["name"] == "nuxai-asistente"][0]
v = re.search(r"project\(nuxai-asistente VERSION ([0-9.]+)", open("/repo/applications/ai-desktop/CMakeLists.txt").read()).group(1)
assert a["versionInfo"] == v, a
assert a["licenseDeclared"] == "GPL-3.0-only", a
suma = hashlib.sha256(open("/usr/bin/false", "rb").read()).hexdigest()
assert {"algorithm": "SHA256", "checksumValue": suma} in a["checksums"], a
rel = {(r["spdxElementId"], r["relationshipType"], r["relatedSpdxElement"]) for r in doc["relationships"]}
assert ("SPDXRef-Sistema", "CONTAINS", a["SPDXID"]) in rel
PY

  if cmp -s "$t/a.spdx.json" "$t/b.spdx.json"; then
    ok "dos ejecuciones dan el mismo archivo"
  else
    falla "el SBOM cambia entre ejecuciones"; diff "$t/a.spdx.json" "$t/b.spdx.json" | head
  fi

  [ "$fallas" = 0 ] || { echo "[sbom] $fallas comprobaciones fallaron"; exit 1; }
  echo "[sbom] todo correcto"
'
