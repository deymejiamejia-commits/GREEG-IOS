#!/usr/bin/env python3
"""Restaura el comando de arranque original del servidor de Brújula.

Mientras la rama con el fix no este publicada, el servicio arranca con un
parche en memoria que habilita holo_borde (misma semantica que la linea del
repo, sin depender de un push). Cuando la rama real este publicada, este
script deja el arranque limpio:

    uvicorn services.greeg_3105_private.main:app --host 0.0.0.0 --port $PORT

    RENDER_API_KEY=... python3 scripts/brujula_restore_start_command.py
"""
from __future__ import annotations

import argparse
import copy
import json
import os
import urllib.error
import urllib.request

SERVICE_ID = "srv-dcksfsvlot8c73cfimo0"
DEFAULT_START = "uvicorn services.greeg_3105_private.main:app --host 0.0.0.0 --port $PORT"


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
    parser = argparse.ArgumentParser()
    parser.add_argument("--branch", default="feature/brujula-catalog-service",
                        help="rama desde la que se construira el servicio")
    parser.add_argument("--no-deploy", action="store_true")
    args = parser.parse_args()

    payload = call("GET", f"/services/{SERVICE_ID}")
    service = payload.get("service", payload)
    details = copy.deepcopy(service["serviceDetails"])
    details.pop("ipAllowList", None)
    details["envSpecificDetails"]["startCommand"] = DEFAULT_START
    call("PATCH", f"/services/{SERVICE_ID}", {"serviceDetails": details, "branch": args.branch})
    print(f"startCommand restaurado; rama: {args.branch}")
    if not args.no_deploy:
        call("POST", f"/services/{SERVICE_ID}/deploys", {"clearCache": "do_not_clear"})
        print("redespliego lanzado")


if __name__ == "__main__":
    main()
