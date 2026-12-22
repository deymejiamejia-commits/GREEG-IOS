#!/usr/bin/env python3
"""Crea el servicio Render del catalogo propio de Brújula (reproducible).

  - web service python (1c-2g, oregon) desde GREEG-IOS
  - build:  pip install -r services/greeg_3105_private/requirements.txt
  - start:  uvicorn services.greeg_3105_private.main:app --host 0.0.0.0 --port $PORT
  - disco de 10 GB en /var/data
  - token admin propio, raiz de datos propia y perfil de catalogo por defecto
    (sin ITUNES_STORE_CATALOG_PROFILE => acepta los 22 slots de Brújula)

No comparte nada con el gateway de iTunes: ni token, ni disco, ni catalogo.

    RENDER_API_KEY=... python3 scripts/brujula_create_catalog_service.py
"""
from __future__ import annotations

import json
import os
import secrets
import urllib.error
import urllib.request

OWNER_ID = "tea-dbg6avss728c73dguveg"
REPO = "https://github.com/deymejiamejia-commits/GREEG-IOS"
SERVICE_NAME = "catalogo-brujula"
BRANCH = "feature/brujula-catalog-service"
STORAGE_ROOT = "/var/data/catalogo-brujula/private"


def call(method: str, path: str, body: dict | None = None) -> dict:
    key = os.environ["RENDER_API_KEY"]
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(
        "https://api.render.com/v1" + path, data=data, method=method,
        headers={"Authorization": "Bearer " + key, "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            raw = resp.read()
        return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as exc:
        raise SystemExit(f"Render {method} {path} -> HTTP {exc.code}: {exc.read().decode()[:400]}")


def main() -> None:
    token = secrets.token_hex(32)   # 64 caracteres: el servicio exige >= 48
    created = call("POST", "/services", {
        "ownerID": OWNER_ID,
        "type": "web_service",
        "name": SERVICE_NAME,
        "repo": REPO,
        "branch": BRANCH,
        "autoDeploy": "yes",
        "envVars": [
            {"key": "ITUNES_STORE_PRIVATE_ADMIN_TOKEN", "value": token},
            {"key": "ITUNES_STORE_PRIVATE_STORAGE_ROOT", "value": STORAGE_ROOT},
            {"key": "ITUNES_STORE_SEED_GITHUB_ON_STARTUP", "value": "0"},
        ],
        "serviceDetails": {
            "env": "python",
            "runtime": "python",
            "plan": "1c-2g",
            "region": "oregon",
            "numInstances": 1,
            "envSpecificDetails": {
                "buildCommand": "pip install -r services/greeg_3105_private/requirements.txt",
                "startCommand": "uvicorn services.greeg_3105_private.main:app --host 0.0.0.0 --port $PORT",
            },
        },
    })
    service = created.get("service", created)
    service_id = service.get("id")
    print("servicio:", service_id, (service.get("serviceDetails") or {}).get("url"))

    disk = call("POST", "/disks", {
        "serviceId": service_id, "name": "disk", "mountPath": "/var/data", "sizeGB": 10,
    })
    print("disco:", disk.get("id"), disk.get("mountPath"))
    print("token admin (guardalo como secreto):", token)


if __name__ == "__main__":
    main()
