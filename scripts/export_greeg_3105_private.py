#!/usr/bin/env python3
"""Verify private Supabase Storage without staging package bytes on Render disk.

No original packages, AES key, package UUIDs, SHA mapping or original target
paths are stored in GitHub. An unavailable bucket fails the deployment closed.
"""
from __future__ import annotations

import argparse
import json
import hashlib
import os
import uuid
import sys
from pathlib import Path

# python scripts/export_*.py starts with scripts/ as sys.path[0].
# Add the checkout root so the isolated services package resolves on Render.
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from services.greeg_3105_private.bridge import download_private, signed_request, upload_private

APP_ID = "3105"
SLOTS = (
    # INICIO: eight independent selections, including antenna variants.
    "head", "neck", "chest", "drag",
    "head_antena", "body_antena", "neck_antena", "drag_antena",
    # HOLOGRAMAS: each card resolves to its own private package.
    "bubbles", "nexus_logo", "holo_personaje", "pablo",
    "mencho", "holo_morty", "holo_bicho_verde", "holo_gregg",
    # CIELO MOD and TEXTURAS.
    "sky_mia", "sky_scarface", "sky_nexus",
    "texture_goku", "texture_gordo", "texture_javier_miller",
    "texture_maduro_nike", "texture_maduro_normal", "texture_maduro_preso_2",
    "texture_presidente_el_salvador", "texture_zelika_gordo", "texture_zelika_normal",
)


def export(root: Path, output: Path, *, disposable_build: bool = False) -> dict:
    root, output = root.resolve(), output.resolve()
    allowed = root / "services" / "greeg_3105_private" / "_private_payloads"
    if output == root or (output.is_relative_to(root)
            and not (disposable_build and output == allowed)):
        raise ValueError("Private cache output must be outside Git, or the ignored Render checkout directory.")
    flag = root / "private_patch_updates" / "hologram_replacements" / "UPLOAD_ONCE.flag"
    if flag.is_file():
        manifest = json.loads((flag.parent / "manifest.json").read_text(encoding="utf-8"))
        for slot in ("mencho", "tocino"):
            entry = manifest["slots"][slot]
            payload = (flag.parent / entry["payload_file"]).read_bytes()
            digest = hashlib.sha256(payload).hexdigest()
            if (digest != entry["sha256"] or len(payload) != entry["size_bytes"]
                    or not payload.startswith(b"3105PATCH\x00")):
                raise ValueError("Replacement package failed local integrity checks.")
            upload_private(APP_ID, slot, payload, entry["packageID"], digest)
            verified = download_private(APP_ID, slot)
            if hashlib.sha256(verified).hexdigest() != digest:
                raise ValueError("Private Storage did not return the replacement package.")
            del payload, verified
        print("Verified Bicho Raro and Morty replacements in private Storage.")
    # Verify private Storage using transient memory only.
    # No .3105 packages or manifests are written to Render deployment disk.
    count = 0
    for slot in SLOTS:
        payload = download_private(APP_ID, slot)
        if not payload.startswith(b"3105PATCH\x00") or len(payload) > 32 * 1024 * 1024:
            raise ValueError("Invalid package delivered by private Storage.")
        count += 1
        del payload
    if count != len(SLOTS):
        raise ValueError("Private package catalog incomplete.")
    # Fail a new Render deployment if signed global throttling is broken.
    # A random synthetic identity is never associated with any real key.
    if os.environ.get("VM_DISTRIBUTED_QUOTA_ENABLED") == "1":
        identity = hashlib.sha256(("build-health:" + uuid.uuid4().hex).encode()).hexdigest()
        reply = signed_request(APP_ID, "security", "quota", metadata={
            "kind": "ip", "subject_hash": identity, "limit": 1
        })
        if reply.json().get("allowed") is not True:
            raise RuntimeError("Distributed security gate did not pass its health check.")
        print("Signed distributed quota check passed.")
    if os.environ.get("VM_SECURITY_ALERT_SMOKE_TEST") == "1":
        import httpx
        from urllib.parse import urlsplit
        destination = os.environ.get("VM_SECURITY_ALERT_WEBHOOK_URL", "")
        credential = os.environ.get("VM_SECURITY_ALERT_WEBHOOK_TOKEN", "")
        parsed = urlsplit(destination)
        if parsed.scheme != "https" or not parsed.hostname or len(credential) < 48:
            raise RuntimeError("Telegram security alert destination is not configured.")
        try:
            response = httpx.post(
                destination, json={
                    "app_id": APP_ID,
                    "severity": "warning",
                    "event_code": "test_notification"
                }, headers={"Authorization": "Bearer " + credential},
                timeout=12.0, follow_redirects=False,
            )
            response.raise_for_status()
            answer = response.json()
            if not (answer.get("delivered") is True or answer.get("deduplicated") is True):
                raise RuntimeError("Alert receiver did not confirm message delivery.")
        except (httpx.HTTPError, ValueError):
            raise RuntimeError("Telegram security alert delivery test failed.") from None
        print(f"Telegram administrator security alert confirmed for {APP_ID}.")
    print(f"Verified {count} private packages for {APP_ID} in memory; no files staged.")
    return {"verified": count}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, default=Path("."))
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--ci-ephemeral", action="store_true")
    args = parser.parse_args()
    export(args.root, args.output, disposable_build=args.ci_ephemeral)


if __name__ == "__main__":
    main()
