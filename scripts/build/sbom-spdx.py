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

Uso: sbom-spdx.py --raiz RUTA --nombre NOMBRE > nombre.spdx.json
"""

import argparse
import datetime
import hashlib
import json
import os
import re
import subprocess
import sys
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


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--raiz", required=True, help="raíz del sistema (la que tiene var/lib/dpkg)")
    p.add_argument("--nombre", required=True, help="nombre del documento, por ejemplo nuxai-20261210-amd64")
    args = p.parse_args()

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
