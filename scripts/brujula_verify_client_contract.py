#!/usr/bin/env python3
"""Comprueba que el servidor propio de Brújula sirve lo que exige el cliente.

Extrae el conjunto de slots obligatorios del validador Swift
(ThreeOneOSFive/DRTBundledPatchService.swift) y lo compara con lo publicado
en el servidor. El cliente descarta el catalogo entero si le falta un solo
slot obligatorio, asi que esta comprobacion vale por la instalacion completa.

    BRUJULA_CATALOG_ADMIN_TOKEN=... python3 scripts/brujula_verify_client_contract.py
"""
from __future__ import annotations

import json
import os
import re
import sys
import urllib.request
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
SWIFT = REPO / "ThreeOneOSFive" / "DRTBundledPatchService.swift"
API_URL = os.environ.get("BRUJULA_CATALOG_API_URL", "https://brujula.damiantorresmojica10.workers.dev")


def required_slots() -> set[str]:
    source = SWIFT.read_text(encoding="utf-8")
    block = re.search(r"let requiredSlots: Set<String> = \[(.*?)\]", source, re.S)
    if not block:
        raise SystemExit("No se pudo localizar requiredSlots en el cliente Swift.")
    return set(re.findall(r'"([a-z][a-z0-9_]*)"', block.group(1)))


def main() -> int:
    token = os.environ["BRUJULA_CATALOG_ADMIN_TOKEN"]
    req = urllib.request.Request(
        f"{API_URL}/internal/private-storage/LUCIO/status",
        headers={"Authorization": "Bearer " + token},
    )
    with urllib.request.urlopen(req, timeout=60) as resp:
        status = json.load(resp)

    stored = set(status.get("stored_slots", []))
    required = required_slots()
    faltan = sorted(required - stored)
    sobran = sorted(stored - required)

    print(f"servidor        : {API_URL}")
    print(f"slots servidos  : {len(stored)}  (stored={status.get('stored')}, "
          f"missing={status.get('missing')}, drifted={status.get('drifted')})")
    print(f"exigidos por el cliente: {len(required)}")
    if faltan:
        print(f"FALTAN          : {', '.join(faltan)}")
        return 1
    print("FALTAN          : (ninguno)")
    print(f"adicionales     : {', '.join(sobran) if sobran else '(ninguno)'}")
    print("RESULTADO       : OK - el cliente de Brújula acepta el catalogo")
    return 0


if __name__ == "__main__":
    sys.exit(main())
