#!/usr/bin/env python3
"""Extract the real payload files (and their destination route) from 3105 packages.

The ITUNES 27.3 build does not use the private catalog and does not ship .3105
packages: it ships the same files, in the clear, each one with the route where
it has to be written inside the game container.

This script is the reproducible bridge between the two worlds. It reads the
unprotected 3105 envelopes (the AES-GCM key travels in the envelope as
`publicContentKey`), authenticates them, and writes:

    <out>/catalog.json          manifest consumed by the app
    <out>/files/<slot>.bin      the replacement bytes, verbatim

When the source is a catalog export, the exported catalog.json provides the
display names, identities and categories so the app shows exactly the same
options as the private catalog did.

Usage:
    python3 scripts/extract_raw_patches.py --export catalog.zip --out DIR
    python3 scripts/extract_raw_patches.py --packages DIR --out DIR
"""
from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import plistlib
import tempfile
import zipfile

from cryptography.hazmat.primitives.ciphers.aead import AESGCM

MAGIC = b"3105PATCH\x00"


def read_envelope(raw: bytes) -> dict:
    if not raw.startswith(MAGIC):
        raise ValueError("not a 3105 package")
    return plistlib.loads(raw[len(MAGIC):])


def decrypt_payload(envelope: dict) -> dict:
    """Authenticate and decrypt an unprotected package payload."""
    if envelope.get("isPasswordProtected"):
        raise ValueError("password-protected packages are not supported")
    key = envelope.get("publicContentKey")
    fingerprint = envelope.get("keyFingerprint")
    if not isinstance(key, bytes) or len(key) != 32:
        raise ValueError("missing public content key")
    if hashlib.sha256(key).digest() != fingerprint:
        raise ValueError("key fingerprint mismatch")
    package_id = str(envelope["packageID"]).upper()
    version = envelope["schemaVersion"]
    aad = f"3105PATCH/v{version}/payload/{package_id}".encode("utf-8")
    sealed = envelope["encryptedPayload"]
    return plistlib.loads(AESGCM(key).decrypt(sealed[:12], sealed[12:], aad))


def extract(packages_dir: pathlib.Path, out_dir: pathlib.Path, catalog: dict | None = None) -> int:
    catalog_slots = (catalog or {}).get("slots", {})
    slots: dict[str, dict] = {}
    files_dir = out_dir / "files"
    files_dir.mkdir(parents=True, exist_ok=True)

    for path in sorted(packages_dir.iterdir()):
        if not path.is_file():
            continue
        raw = path.read_bytes()
        try:
            envelope = read_envelope(raw)
            payload = decrypt_payload(envelope)
        except Exception as exc:  # noqa: BLE001 - report and continue
            print(f"skip {path.name}: {exc}")
            continue
        project = payload["project"]
        rules = project.get("rules") or []
        if len(rules) != 1:
            print(f"skip {path.name}: expected one rule, found {len(rules)}")
            continue
        rule = rules[0]
        replacement = rule["replacementData"]

        slot = path.stem.lower().replace(" ", "_").replace(".3105", "")
        entry = catalog_slots.get(slot, {})
        name = entry.get("displayName") or str(project.get("name", "")).strip() or path.stem

        target = files_dir / (slot + ".bin")
        target.write_bytes(replacement)

        slots[slot] = {
            "displayName": str(name).upper(),
            "packageID": str(entry.get("packageID") or project["id"]).lower(),
            "packageSHA256": hashlib.sha256(raw).hexdigest(),
            "sha256": hashlib.sha256(replacement).hexdigest(),
            "size_bytes": len(replacement),
            "enabled": entry.get("enabled", True),
            "deleted": entry.get("deleted", False),
            "generation": entry.get("generation", 1),
            "category": entry.get("category") or ("hologram" if slot.startswith("holo") else "control"),
            "file": "files/" + target.name,
            "bundleID": rule["bundleID"],
            "relativePath": rule["relativePath"],
            "replacementFilename": rule["replacementFilename"],
            "source_filename": path.name,
        }
        print(f"{slot:16} {name:28} {len(replacement):>9} bytes -> {rule['relativePath']}")

    manifest = {
        "version": 2,
        "app_id": "3105",
        "source": "local",
        "slots": slots,
    }
    (out_dir / "catalog.json").write_text(
        json.dumps(manifest, indent=2, ensure_ascii=False, sort_keys=True) + "\n",
        encoding="utf-8",
    )
    print(f"wrote {out_dir / 'catalog.json'} with {len(slots)} slots")
    return len(slots)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--packages", type=pathlib.Path, help="directory with .3105 packages")
    parser.add_argument("--export", type=pathlib.Path, help="zip exported by the private catalog")
    parser.add_argument("--out", type=pathlib.Path, required=True)
    args = parser.parse_args()

    args.out.mkdir(parents=True, exist_ok=True)
    if args.export:
        with tempfile.TemporaryDirectory() as tmp:
            with zipfile.ZipFile(args.export) as archive:
                archive.extractall(tmp)
            packages = pathlib.Path(tmp) / "packages"
            catalog_path = pathlib.Path(tmp) / "catalog.json"
            catalog = json.loads(catalog_path.read_text(encoding="utf-8")) if catalog_path.exists() else None
            count = extract(packages, args.out, catalog)
    elif args.packages:
        count = extract(args.packages, args.out)
    else:
        parser.error("one of --packages or --export is required")
    if count == 0:
        raise SystemExit("no package could be extracted")


if __name__ == "__main__":
    main()
