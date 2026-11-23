"""One-time staged migration into the private Storage bucket.
The exact source packages are hash-checked both before and after upload.
Run in an ephemeral Render build; never commit generated content to Git.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path

from services.greeg_3105_private.bridge import signed_request, download_private


def migrate(manifest: Path, app_id: str) -> int:
    manifest = manifest.resolve()
    catalog = json.loads(manifest.read_text(encoding="utf-8"))
    slots = catalog.get("slots")
    if not isinstance(slots, dict) or len(slots) < 10:
        raise ValueError("Refusing partial or invalid private package migration.")
    count = 0
    for name, meta in sorted(slots.items()):
        filename = meta["file"]
        expected = meta["sha256"]
        path = (manifest.parent / filename).resolve()
        if not path.is_relative_to(manifest.parent) or not path.is_file():
            raise ValueError("Unsafe or missing private package.")
        blob = path.read_bytes()
        digest = hashlib.sha256(blob).hexdigest()
        if digest != expected or not blob.startswith(b"3105PATCH\\x00"):
            raise ValueError("Local private package failed integrity check.")
        result = signed_request(app_id, name, "upload", data=blob, sha256=expected)
        parsed = result.json()
        if parsed.get("ok") is not True or parsed.get("sha256") != digest:
            raise ValueError("Private storage rejected package migration.")
        retrieved = download_private(app_id, name)
        if hashlib.sha256(retrieved).hexdigest() != expected:
            raise ValueError("Private storage retrieval failed integrity check.")
        count += 1
    print(f"Verified {count} migrated private packages for app {app_id}.")
    return count


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--app-id", choices=["3105", "3106"], required=True)
    parser.add_argument("--manifest", type=Path, required=True)
    args = parser.parse_args()
    migrate(args.manifest, args.app_id)


if __name__ == "__main__":
    main()
