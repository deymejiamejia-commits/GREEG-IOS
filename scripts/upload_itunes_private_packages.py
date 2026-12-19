#!/usr/bin/env python3
"""Upload an ITUNES STORE private catalog and package set to Render's disk.

Expected input:
  catalog_metadata_v2.json
  packages/<slot>.3105
  packages/<slot>.3106

The catalog JSON must contain app_id, version=2, and a slots object. Each
slot entry must include packageID (UUID) and sha256 (hex SHA-256). The script
never writes package bytes to the repository.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path


def request(url: str, token: str, method: str, data: bytes | None = None,
            extra_headers: dict[str, str] | None = None) -> dict:
    headers = {"Authorization": "Bearer " + token, "Accept": "application/json"}
    if extra_headers:
        headers.update(extra_headers)
    if data is not None:
        headers["Content-Type"] = "application/json" if method == "PUT" and url.endswith("/catalog") else "application/octet-stream"
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=90) as response:
            raw = response.read()
    except urllib.error.HTTPError as exc:
        detail = exc.read(2048).decode("utf-8", "replace")
        raise RuntimeError(f"HTTP {exc.code}: {detail}") from exc
    try:
        return json.loads(raw.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        raise RuntimeError("Server returned a non-JSON response.")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--app-id", choices=("3105", "3106"), required=True)
    parser.add_argument("--catalog", type=Path, required=True)
    parser.add_argument("--packages-dir", type=Path, required=True)
    parser.add_argument("--api-url", default="https://itunes-store-private-api.onrender.com")
    args = parser.parse_args()

    token = os.environ.get("ITUNES_STORE_PRIVATE_ADMIN_TOKEN", "").strip()
    if len(token) < 48:
        parser.error("Set ITUNES_STORE_PRIVATE_ADMIN_TOKEN in your environment first.")

    raw_catalog = args.catalog.read_bytes()
    catalog = json.loads(raw_catalog)
    if catalog.get("app_id") != args.app_id or catalog.get("version") != 2:
        parser.error("Catalog app_id/version does not match --app-id.")
    slots = catalog.get("slots")
    if not isinstance(slots, dict) or not slots:
        parser.error("Catalog has no slots.")

    packages: list[tuple[str, bytes, str]] = []
    for slot, entry in sorted(slots.items()):
        if not re.fullmatch(r"[a-z][a-z0-9_]{1,49}", slot) or not isinstance(entry, dict):
            parser.error(f"Invalid catalog slot: {slot}")
        expected = entry.get("sha256")
        package_id = entry.get("packageID")
        if not isinstance(package_id, str) or not re.fullmatch(r"[0-9a-fA-F-]{36}", package_id):
            parser.error(f"Invalid packageID for slot {slot}")
        if not isinstance(expected, str) or not re.fullmatch(r"[a-f0-9]{64}", expected):
            parser.error(f"Invalid sha256 for slot {slot}")
        path = args.packages_dir / f"{slot}.{args.app_id}"
        if not path.is_file():
            parser.error(f"Missing package file: {path}")
        payload = path.read_bytes()
        if not payload or len(payload) > 32 * 1024 * 1024:
            parser.error(f"Invalid package size: {path.name}")
        actual = hashlib.sha256(payload).hexdigest()
        if actual != expected:
            parser.error(f"SHA-256 mismatch: {path.name}")
        packages.append((slot, payload, actual))

    base = args.api_url.rstrip("/")
    catalog_url = f"{base}/internal/private-storage/{args.app_id}/catalog"
    result = request(catalog_url, token, "PUT", raw_catalog)
    if result.get("ok") is not True:
        raise RuntimeError("Catalog upload was not confirmed.")

    for index, (slot, payload, digest) in enumerate(packages, 1):
        url = f"{base}/internal/private-storage/{args.app_id}/packages/{urllib.parse.quote(slot, safe='')}"
        result = request(url, token, "PUT", payload, {"X-Package-SHA256": digest})
        if result.get("ok") is not True or result.get("sha256") != digest:
            raise RuntimeError(f"Upload not confirmed for {slot}")
        print(f"[{index}/{len(packages)}] uploaded {slot}")

    status_url = f"{base}/internal/private-storage/{args.app_id}/status"
    status = request(status_url, token, "GET")
    print(json.dumps(status, indent=2, ensure_ascii=False))
    if status.get("missing") != 0:
        return 2
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, ValueError, RuntimeError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        raise SystemExit(1)
