#!/usr/bin/env python3
"""Verify private Supabase Storage without staging package bytes on Render disk.

No original packages, AES key, package UUIDs, SHA mapping or original target
paths are stored in GitHub. An unavailable bucket fails the deployment closed.
"""
from __future__ import annotations

import argparse
import base64
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat
import json
import hashlib
import os
import httpx
import uuid
import sys
from pathlib import Path

# python scripts/export_*.py starts with scripts/ as sys.path[0].
# Add the checkout root so the isolated services package resolves on Render.
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from services.greeg_3105_private.bridge import download_private, signed_request, upload_private

APP_ID = "3105"
SLOTS = (
    "head", "neck", "chest", "drag", "magic", "neck_antena",
    "body_antena", "drag_antena", "pablo", "morty", "bicho_verde", "neblusa",
    "cuadros", "gregg_personalizado"
)
LEGACY_RECEIPT_SLOTS = (
    "morado", "celeste", "mia", "scarface", "cartas", "mencho", "tocino"
)


def export(root: Path, output: Path, *, disposable_build: bool = False) -> dict:
    root, output = root.resolve(), output.resolve()
    allowed = root / "services" / "greeg_3105_private" / "_private_payloads"
    if output == root or (output.is_relative_to(root)
            and not (disposable_build and output == allowed)):
        raise ValueError("Private cache output must be outside Git, or the ignored Render checkout directory.")
    # Publish the two new slots and extend the authorised catalog without
    # deleting legacy receipt identities. Old slot names remain metadata-only.
    staging = root / "private_patch_updates" / "hologram_replacements"
    manifest = json.loads((staging / "manifest.json").read_text(encoding="utf-8"))
    seed_text = os.environ.get("VM_PRIVATE_STORAGE_SIGNING_SEED_B64", "").strip()
    if seed_text:
        seed = base64.b64decode(seed_text, validate=True)
        public_key = Ed25519PrivateKey.from_private_bytes(seed).public_key().public_bytes(
            Encoding.Raw, PublicFormat.Raw
        )
        print("3105 bridge signer public key:", base64.b64encode(public_key).decode("ascii"), flush=True)
    for slot in ("morty", "bicho_verde"):
        entry = manifest["slots"][slot]
        payload = (staging / entry["payload_file"]).read_bytes()
        digest = hashlib.sha256(payload).hexdigest()
        if (digest != entry["sha256"] or len(payload) != entry["size_bytes"]
                or not payload.startswith(b"3105PATCH" + bytes([0]))):
            raise ValueError("Replacement package failed local integrity checks.")
        try:
            current = download_private(APP_ID, slot)
        except httpx.HTTPError:
            current = b""
        if hashlib.sha256(current).hexdigest() != digest:
            upload_private(APP_ID, slot, payload, entry["packageID"], digest)
        verified = download_private(APP_ID, slot)
        if hashlib.sha256(verified).hexdigest() != digest:
            raise ValueError("Private Storage did not return the replacement package.")
        del payload, verified, current

    catalog_raw = download_private(APP_ID, "catalog_metadata_v2")
    catalog = json.loads(catalog_raw)
    if (not isinstance(catalog, dict) or catalog.get("version") != 2
            or catalog.get("app_id") != APP_ID or not isinstance(catalog.get("slots"), dict)):
        raise ValueError("Existing private catalog is malformed.")
    for slot in ("morty", "bicho_verde"):
        entry = manifest["slots"][slot]
        catalog["slots"][slot] = {
            "packageID": entry["packageID"],
            "sha256": entry["sha256"],
        }
    expected_slots = set(SLOTS) | set(LEGACY_RECEIPT_SLOTS)
    if set(catalog["slots"]) != expected_slots:
        raise ValueError("Private catalog slots do not match the 3105 allowlist.")
    updated_catalog = json.dumps(
        catalog, sort_keys=True, separators=(",", ":")
    ).encode("utf-8")
    catalog_digest = hashlib.sha256(updated_catalog).hexdigest()
    if updated_catalog != catalog_raw:
        upload_private(
            APP_ID, "catalog_metadata_v2", updated_catalog,
            "catalog_metadata_v2", catalog_digest
        )
    verified_catalog = download_private(APP_ID, "catalog_metadata_v2")
    if hashlib.sha256(verified_catalog).hexdigest() != catalog_digest:
        raise ValueError("Private Storage did not confirm the updated catalog.")
    print("Verified Morty and Bicho Verde in private Storage and authorised catalog.")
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
