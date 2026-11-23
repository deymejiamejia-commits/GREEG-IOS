#!/usr/bin/env python3
"""Prepare Render's ephemeral cache only from signed private Supabase Storage.

No original packages, AES key, package UUIDs, SHA mapping or original target
paths are stored in GitHub. An unavailable bucket fails the deployment closed.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path

# python scripts/export_*.py starts with scripts/ as sys.path[0].
# Add the checkout root so the isolated services package resolves on Render.
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from services.greeg_3105_private.bridge import download_private

APP_ID = "3105"
SLOTS = (
    "head", "neck", "chest", "drag", "magic", "neck_antena",
    "body_antena", "drag_antena", "pablo", "mencho", "neblusa",
    "cuadros", "tocino", "gregg_personalizado"
)


def export(root: Path, output: Path, *, disposable_build: bool = False) -> dict:
    root, output = root.resolve(), output.resolve()
    allowed = root / "services" / "greeg_3105_private" / "_private_payloads"
    if output == root or (output.is_relative_to(root)
            and not (disposable_build and output == allowed)):
        raise ValueError("Private cache output must be outside Git, or the ignored Render checkout directory.")
    # Validate all objects before creating or replacing anything.
    verified = {}
    for slot in SLOTS:
        data = download_private(APP_ID, slot)
        if not data.startswith(b"3105PATCH\x00") or len(data) > 32 * 1024 * 1024:
            raise ValueError("Private Storage returned an invalid package.")
        verified[slot] = data
    if len(verified) != len(SLOTS):
        raise ValueError("Private Storage catalog is incomplete.")
    original_umask = os.umask(0o077)
    try:
        output.mkdir(parents=True, exist_ok=True)
        mapping = {}
        for slot, data in verified.items():
            filename = slot + ".3105"
            path = output / filename
            path.write_bytes(data)
            path.chmod(0o600)
            mapping[slot] = {
                "file": filename, "sha256": hashlib.sha256(data).hexdigest()
            }
        catalog = output / "manifest.json"
        catalog.write_text(json.dumps({"slots": mapping}, indent=2) + "\n", encoding="utf-8")
        catalog.chmod(0o600)
    finally:
        os.umask(original_umask)
    print(f"Verified {len(verified)} packages for app {APP_ID} from private Supabase Storage.")
    return mapping


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, default=Path("."))
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--ci-ephemeral", action="store_true")
    args = parser.parse_args()
    export(args.root, args.output, disposable_build=args.ci_ephemeral)
    # One-time historical archive. Disable this after verifying the private
    # bucket and before removing original binary assets from the repository.
    if os.environ.get("VM_ARCHIVE_HISTORIC_SOURCES") == "1":
        subprocess.run([sys.executable, "-m", "scripts.archive_source_assets",
                        "--root", str(args.root.resolve())], check=True)


if __name__ == "__main__":
    main()
