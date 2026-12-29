#!/usr/bin/env python3
"""SBOM SPDX 2.3 (JSON) de los paquetes Debian instalados en una raíz.

Lee la base de datos de dpkg de la raíz (dpkg-query --admindir, sin chroot)
y escribe por la salida estándar un documento SPDX con un paquete por cada
paquete de dpkg: nombre, versión, arquitectura, paquete fuente y purl
pkg:deb/ubuntu. Las licencias quedan como NOASSERTION: los archivos de
copyright de Debian no siempre son legibles por máquina.

Es determinista: la fecha sale de SOURCE_DATE_EPOCH y el namespace de la
lista de paquetes, así que dos ejecuciones sobre la misma raíz dan el mismo
archivo (ADR 0017, issue #63).

Con --gateway se añade el AI Gateway (#123), que no es un paquete de dpkg:
su binario dentro de la raíz con su SHA-256, versión y licencia de Cargo, y
cada crate de --crates (salida de `cargo tree --prefix none --format {p}`)
con purl pkg:cargo y la suma SHA-256 de --cargo-lock.

Con --asistente se añade el asistente de escritorio (#182), compilado con
CMake al construir la imagen: su binario con su SHA-256, la versión de
applications/ai-desktop/CMakeLists.txt y la licencia del workspace.

Uso: sbom-spdx.py --raiz RUTA --nombre NOMBRE
                  [--gateway RUTA_EN_LA_RAIZ --cargo-lock Cargo.lock --crates LISTA]
                  [--asistente RUTA_EN_LA_RAIZ --cargo-lock Cargo.lock] > nombre.spdx.json
"""

import argparse
import datetime
import hashlib
import json
import os
import re
import subprocess
import sys
import tomllib
import urllib.parse

CAMPOS = "${binary:Package}\t${Version}\t${Architecture}\t${source:Package}\t${source:Version}\t${db:Status-Abbrev}\n"


def paquetes(raiz):
    admindir = os.path.join(raiz, "var/lib/dpkg")
    salida = subprocess.run(
        ["dpkg-query", f"--admindir={admindir}", "-W", "-f", CAMPOS],
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    lista = []
    for linea in salida.splitlines():
        nombre, version, arq, fuente, version_fuente, estado = linea.split("\t")
        # Solo lo instalado ("ii"); dpkg-query también lista paquetes borrados con configuración.
        if not estado.startswith("ii"):
            continue
        lista.append((nombre.split(":")[0], version, arq, fuente, version_fuente))
    return sorted(set(lista))


def spdx_id(texto):
    return "SPDXRef-Paquete-" + re.sub(r"[^A-Za-z0-9.-]", "-", texto)


def purl(nombre, version, arq):
    v = urllib.parse.quote(version, safe="")
    return f"pkg:deb/ubuntu/{nombre}@{v}?arch={arq}&distro=ubuntu-26.04"


def crates(lista_path, lock_path):
    """(nombre, versión, suma, es_raíz) de cada crate de la lista, sin repetir."""
    with open(lock_path, "rb") as f:
        lock = {(p["name"], p["version"]): p for p in tomllib.load(f)["package"]}
    vistos = {}
    with open(lista_path, encoding="utf-8") as f:
        for linea in f:
            partes = linea.split()
            if len(partes) < 2 or not partes[1].startswith("v"):
                continue
            nombre, version = partes[0], partes[1][1:]
            entrada = lock.get((nombre, version))
            if entrada is None:
                raise SystemExit(f"{nombre} {version} no está en {lock_path}")
            vistos[(nombre, version)] = (entrada.get("checksum"), "source" not in entrada)
    return sorted((n, v, suma, raiz) for (n, v), (suma, raiz) in vistos.items())


def licencia_workspace(lock_path):
    with open(os.path.join(os.path.dirname(os.path.abspath(lock_path)), "Cargo.toml"), "rb") as f:
        return tomllib.load(f).get("workspace", {}).get("package", {}).get("license", "NOASSERTION")


def paquetes_gateway(raiz, binario, lock_path, lista_path):
    """Paquetes SPDX y relaciones del gateway y sus crates."""
    lista = crates(lista_path, lock_path)
    raices = [c for c in lista if c[3]]
    if len(raices) != 1:
        raise SystemExit(f"se esperaba un crate propio en {lista_path} y hay {len(raices)}")
    nombre, version, _, _ = raices[0]
    with open(os.path.join(raiz, binario.lstrip("/")), "rb") as f:
        suma_binario = hashlib.sha256(f.read()).hexdigest()
    ident_gw = "SPDXRef-Rust-" + re.sub(r"[^A-Za-z0-9.-]", "-", nombre)
    gw = {
        "SPDXID": ident_gw,
        "name": nombre,
        "versionInfo": version,
        "downloadLocation": "https://github.com/ligarius/nuxai",
        "filesAnalyzed": False,
        "licenseConcluded": "NOASSERTION",
        "licenseDeclared": licencia_workspace(lock_path),
        "copyrightText": "NOASSERTION",
        "checksums": [{"algorithm": "SHA256", "checksumValue": suma_binario}],
        "sourceInfo": f"binario {binario} compilado al construir la imagen con el cargo de Ubuntu y Cargo.lock",
        "primaryPackagePurpose": "APPLICATION",
    }
    docs = [gw]
    relaciones = [{"spdxElementId": "SPDXRef-Sistema", "relationshipType": "CONTAINS", "relatedSpdxElement": ident_gw}]
    for n, v, suma, es_raiz in lista:
        if es_raiz:
            continue
        ident = "SPDXRef-Crate-" + re.sub(r"[^A-Za-z0-9.-]", "-", f"{n}-{v}")
        paquete = {
            "SPDXID": ident,
            "name": n,
            "versionInfo": v,
            "downloadLocation": f"https://crates.io/api/v1/crates/{n}/{v}/download",
            "filesAnalyzed": False,
            "licenseConcluded": "NOASSERTION",
            "licenseDeclared": "NOASSERTION",
            "copyrightText": "NOASSERTION",
            "externalRefs": [
                {"referenceCategory": "PACKAGE-MANAGER", "referenceType": "purl", "referenceLocator": f"pkg:cargo/{n}@{v}"}
            ],
        }
        if suma:
            paquete["checksums"] = [{"algorithm": "SHA256", "checksumValue": suma}]
        docs.append(paquete)
        relaciones.append({"spdxElementId": ident_gw, "relationshipType": "DEPENDS_ON", "relatedSpdxElement": ident})
    return docs, relaciones


def paquete_asistente(raiz, binario, lock_path):
    """Paquete SPDX y relación del asistente de escritorio."""
    repo = os.path.dirname(os.path.abspath(lock_path))
    with open(os.path.join(repo, "applications/ai-desktop/CMakeLists.txt"), encoding="utf-8") as f:
        m = re.search(r"project\(nuxai-asistente VERSION ([0-9.]+)", f.read())
    if not m:
        raise SystemExit("no encuentro la versión del asistente en applications/ai-desktop/CMakeLists.txt")
    with open(os.path.join(raiz, binario.lstrip("/")), "rb") as f:
        suma = hashlib.sha256(f.read()).hexdigest()
    ident = "SPDXRef-App-nuxai-asistente"
    paquete = {
        "SPDXID": ident,
        "name": "nuxai-asistente",
        "versionInfo": m.group(1),
        "downloadLocation": "https://github.com/ligarius/nuxai",
        "filesAnalyzed": False,
        "licenseConcluded": "NOASSERTION",
        "licenseDeclared": licencia_workspace(lock_path),
        "copyrightText": "NOASSERTION",
        "checksums": [{"algorithm": "SHA256", "checksumValue": suma}],
        "sourceInfo": f"binario {binario} compilado al construir la imagen con CMake y Qt 6 de Ubuntu",
        "primaryPackagePurpose": "APPLICATION",
    }
    return paquete, {"spdxElementId": "SPDXRef-Sistema", "relationshipType": "CONTAINS", "relatedSpdxElement": ident}


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--raiz", required=True, help="raíz del sistema (la que tiene var/lib/dpkg)")
    p.add_argument("--nombre", required=True, help="nombre del documento, por ejemplo nuxai-20261210-amd64")
    p.add_argument("--gateway", help="ruta del binario del AI Gateway dentro de la raíz")
    p.add_argument("--cargo-lock", help="Cargo.lock con que se compiló el gateway")
    p.add_argument("--crates", help="lista de crates del gateway (cargo tree --prefix none --format {p})")
    p.add_argument("--asistente", help="ruta del binario del asistente de escritorio dentro de la raíz")
    args = p.parse_args()
    if args.gateway and not (args.cargo_lock and args.crates):
        p.error("--gateway necesita --cargo-lock y --crates")
    if args.asistente and not args.cargo_lock:
        p.error("--asistente necesita --cargo-lock (para ubicar el repo y su licencia)")

    epoch = int(os.environ.get("SOURCE_DATE_EPOCH", "0"))
    creado = datetime.datetime.fromtimestamp(epoch, datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    lista = paquetes(args.raiz)
    huella = hashlib.sha256("\n".join("\t".join(x) for x in lista).encode()).hexdigest()[:16]

    sistema = {
        "SPDXID": "SPDXRef-Sistema",
        "name": args.nombre,
        "downloadLocation": "NOASSERTION",
        "filesAnalyzed": False,
        "licenseConcluded": "NOASSERTION",
        "licenseDeclared": "NOASSERTION",
        "copyrightText": "NOASSERTION",
        "primaryPackagePurpose": "OPERATING-SYSTEM",
    }
    docs_paquetes = [sistema]
    relaciones = [
        {"spdxElementId": "SPDXRef-DOCUMENT", "relationshipType": "DESCRIBES", "relatedSpdxElement": "SPDXRef-Sistema"}
    ]
    vistos = set()
    for nombre, version, arq, fuente, version_fuente in lista:
        ident = spdx_id(f"{nombre}-{arq}")
        if ident in vistos:  # mismo paquete en dos arquitecturas con nombre saneado igual
            ident = spdx_id(f"{nombre}-{arq}-{version}")
        vistos.add(ident)
        docs_paquetes.append(
            {
                "SPDXID": ident,
                "name": nombre,
                "versionInfo": version,
                "downloadLocation": "NOASSERTION",
                "filesAnalyzed": False,
                "licenseConcluded": "NOASSERTION",
                "licenseDeclared": "NOASSERTION",
                "copyrightText": "NOASSERTION",
                "sourceInfo": f"paquete binario construido desde el fuente {fuente} {version_fuente}",
                "externalRefs": [
                    {
                        "referenceCategory": "PACKAGE-MANAGER",
                        "referenceType": "purl",
                        "referenceLocator": purl(nombre, version, arq),
                    }
                ],
            }
        )
        relaciones.append(
            {"spdxElementId": "SPDXRef-Sistema", "relationshipType": "CONTAINS", "relatedSpdxElement": ident}
        )

    if args.gateway:
        extra, extra_rel = paquetes_gateway(args.raiz, args.gateway, args.cargo_lock, args.crates)
        docs_paquetes += extra
        relaciones += extra_rel
    if args.asistente:
        paquete, relacion = paquete_asistente(args.raiz, args.asistente, args.cargo_lock)
        docs_paquetes.append(paquete)
        relaciones.append(relacion)

    doc = {
        "spdxVersion": "SPDX-2.3",
        "dataLicense": "CC0-1.0",
        "SPDXID": "SPDXRef-DOCUMENT",
        "name": args.nombre,
        "documentNamespace": f"https://github.com/ligarius/nuxai/spdx/{args.nombre}-{huella}",
        "creationInfo": {"created": creado, "creators": ["Tool: nuxai-sbom-spdx"]},
        "packages": docs_paquetes,
        "relationships": relaciones,
    }
    json.dump(doc, sys.stdout, ensure_ascii=False, indent=1, sort_keys=True)
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
