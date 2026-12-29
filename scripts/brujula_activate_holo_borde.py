#!/usr/bin/env python3
"""Activa el slot holo_borde en el servidor propio de Brújula.

El servicio filtra los slots por su allowlist compilada
(CATALOG_REQUIRED_SLOTS | CATALOG_OPTIONAL_SLOTS). Mientras la rama publicada
no incluya "holo_borde", el servidor lo descarta en silencio al subir y al
servir. Este script:

  1. Apunta el servicio de Render a la rama que ya lleva el fix.
  2. Espera al redespliego.
  3. Republica el catalogo completo (22 slots) y sube el paquete holo_borde.
  4. Verifica stored=22, missing=0, drifted=0.

Requiere RENDER_API_KEY, BRUJULA_CATALOG_ADMIN_TOKEN y que la rama exista
en GitHub.
"""
from __future__ import annotations

import argparse
import copy
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def render(method: str, path: str, body: dict | None = None) -> dict:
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
        raise RuntimeError(f"Render {method} {path} -> HTTP {exc.code}: {exc.read().decode()[:400]}")


def wait_live(service_id: str, timeout: int = 1800) -> None:
    deadline = time.time() + timeout
    while time.time() < deadline:
        deploys = render("GET", f"/services/{service_id}/deploys?limit=1")
        if deploys:
            deploy = deploys[0].get("deploy", deploys[0])
            status = deploy.get("status")
            print(time.strftime("%H:%M:%S"), "deploy:", status, flush=True)
            if status == "live":
                return
            if status == "failed":
                raise RuntimeError("El redespliego del servicio fallo.")
        time.sleep(10)
    raise RuntimeError("El servicio no quedo live a tiempo.")


def build_catalog(catalog: Path, staging: Path) -> None:
    subprocess.run([
        sys.executable, str(REPO / "scripts" / "build_private_catalog.py"),
        "--app-id", "LUCIO", "--output", str(catalog), "--staging-dir", str(staging),
    ], check=True, cwd=REPO)


def upload(api_url: str, catalog: Path, staging: Path) -> None:
    env = dict(os.environ)
    env["ITUNES_STORE_PRIVATE_ADMIN_TOKEN"] = os.environ["BRUJULA_CATALOG_ADMIN_TOKEN"]
    subprocess.run([
        sys.executable, str(REPO / "scripts" / "upload_itunes_private_packages.py"),
        "--app-id", "LUCIO", "--api-url", api_url,
        "--catalog", str(catalog), "--packages-dir", str(staging),
    ], check=True, env=env, cwd=REPO)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--service-id", default="srv-dcksfsvlot8c73cfimo0")
    parser.add_argument("--branch", default="feature/brujula-catalog-service")
    parser.add_argument("--api-url", default="https://brujula.damiantorresmojica10.workers.dev")
    parser.add_argument("--catalog", default="/tmp/catalog_brujula.json")
    parser.add_argument("--packages-dir", default="/tmp/staging_brujula")
    parser.add_argument("--skip-branch-switch", action="store_true")
    args = parser.parse_args()

    catalog = Path(args.catalog)
    staging = Path(args.packages_dir)
    if not catalog.exists():
        build_catalog(catalog, staging)

    if not args.skip_branch_switch:
        print(f"== apuntando el servicio a {args.branch} ==", flush=True)
        # Se reenvia la configuracion completa del servicio (menos el allow list,
        # que la API rechaza fuera de Enterprise) para que el cambio de rama no
        # pierda el disco, las variables de entorno ni el comando de arranque.
        payload = render("GET", f"/services/{args.service_id}")
        service = payload.get("service", payload)
        details = copy.deepcopy(service["serviceDetails"])
        details.pop("ipAllowList", None)
        render("PATCH", f"/services/{args.service_id}",
               {"serviceDetails": details, "branch": args.branch})
        print("== esperando redespliego ==", flush=True)
        wait_live(args.service_id)

    print("== subiendo catalogo completo + holo_borde ==", flush=True)
    upload(args.api_url, catalog, staging)
    return 0


if __name__ == "__main__":
    sys.exit(main())
