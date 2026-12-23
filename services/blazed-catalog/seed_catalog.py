#!/usr/bin/env python3
"""Upload the existing 3105 package files into the independent BLAZED X catalog."""
import os
import re
import sys
from pathlib import Path

import requests

ROOT = Path(__file__).resolve().parents[2]
PACKAGE_DIR = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "private_packages_3105"
BASE_URL = os.environ["CATALOG_URL"].rstrip("/")
TOKEN = os.environ["CATALOG_ADMIN_TOKEN"]
ENDPOINT = f"{BASE_URL}/v1/admin/packages"

if not PACKAGE_DIR.is_dir():
    raise SystemExit(f"Package directory not found: {PACKAGE_DIR}")

files = sorted(PACKAGE_DIR.glob("*.3105"))
if not files:
    raise SystemExit("No .3105 packages found; nothing was uploaded.")

session = requests.Session()
session.headers.update({"X-Catalog-Admin": TOKEN})
uploaded = 0
for path in files:
    stem = path.stem
    package_id = re.sub(r"[^a-z0-9._-]+", "-", stem.lower()).strip("-")
    if "FF MAX" in stem.upper():
        category = "Free Fire MAX"
    elif stem.upper().startswith("AIM "):
        category = "AIM"
    elif stem.upper().startswith("HOLO "):
        category = "Hologramas"
    else:
        category = "General"
    data = {
        "name": stem,
        "package_id": package_id,
        "version": "3105",
        "category": category,
        "description": f"Paquete BLAZED X 3105 · {category}",
        "enabled": "true",
    }
    with path.open("rb") as package_file:
        response = session.post(
            ENDPOINT,
            data=data,
            files={"file": (path.name, package_file, "application/octet-stream")},
            timeout=(15, 180),
        )
    if response.status_code not in (200, 201):
        raise SystemExit(f"Upload failed for {path.name}: HTTP {response.status_code} {response.text[:500]}")
    result = response.json()
    uploaded += 1
    print(f"OK {path.name} | {result.get('size_bytes')} bytes | SHA256 {result.get('sha256')}")

print(f"UPLOAD_COMPLETE={uploaded}")
