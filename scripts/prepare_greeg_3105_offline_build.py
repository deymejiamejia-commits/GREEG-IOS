#!/usr/bin/env python3
"""Encrypt the 17 3105 patch packages for inclusion as IPA resources.

Plaintext source packages are consumed only in the disposable Codemagic checkout.
Each resource uses AES-256-GCM with a unique 96-bit nonce and slot-bound AAD.
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import plistlib
import shutil
import uuid
from pathlib import Path

from cryptography.hazmat.primitives.ciphers.aead import AESGCM

MAGIC = b"G3105AESG1"
APP_ID = "3105"
SLOTS = {
    "aim_head": "AIM HEAD.3105",
    "aim_head_sin_antena": "AIM HEAD SIN ANTENA.3105",
    "aim_cuello": "AIM CUELLO.3105",
    "aim_cuello_sin_antena": "AIM CUELLO SIN ANTENA.3105",
    "aim_pecho": "AIM PECHO.3105",
    "aim_pecho_sin_antena": "AIM PECHO SIN ANTENA.3105",
    "aim_drag": "AIM DRAG.3105",
    "aim_drag_sin_antena": "AIM DRAG SIN ANTENA.3105",
    "holo_calavera": "HOLO CALAVERA.3105",
    "holo_fuego": "HOLO FUEGO.3105",
    "holo_hallowen": "HOLO HALLOWEN.3105",
    "holo_sangre": "HOLO SANGRE.3105",
    "holo_neblusa": "HOLO NEBLUSA.3105",
    "holo_tocino": "HOLO TOCINO.3105",
    "holo_relieve": "HOLO RELIEVE.3105",
    "holo_plasmatic": "HOLO PLASMATIC.3105",
    "holo_verde": "HOLO VERDE.3105",
}


def package_id(data: bytes) -> str:
    prefix = b"3105PATCH\\0"
    if not data.startswith(prefix):
        raise ValueError("A package does not have the expected 3105PATCH envelope.")
    envelope = plistlib.loads(data[len(prefix):])
    raw = envelope.get("packageID")
    if isinstance(raw, str):
        return str(uuid.UUID(raw))
    if isinstance(raw, bytes) and len(raw) == 16:
        return str(uuid.UUID(bytes=raw))
    raise ValueError("Could not read the UUID packageID from a .3105 package.")


def prepare(root: Path, key_b64: str, *, disposable: bool) -> int:
    if not disposable:
        raise ValueError("Refusing to touch a persistent checkout; pass --ci-ephemeral.")
    try:
        key = base64.b64decode(key_b64, validate=True)
    except Exception as exc:
        raise ValueError("ITUNES_STORE_3105_PACKAGE_AES_KEY_B64 must be valid base64.") from exc
    if len(key) != 32:
        raise ValueError("The 3105 package AES key must decode to exactly 32 bytes.")

    source_dir = root / "private_packages_3105"
    output_dir = root / "ThreeOneOSFive" / "ProtectedPackages"
    if not source_dir.is_dir():
        raise FileNotFoundError("private_packages_3105 source directory is missing.")
    expected = set(SLOTS.values())
    found = {p.name for p in source_dir.iterdir() if p.is_file()}
    if found != expected:
        raise ValueError(
            f"Expected exactly 17 .3105 inputs; missing={sorted(expected-found)}, "
            f"unexpected={sorted(found-expected)}"
        )
    if output_dir.exists():
        if output_dir.is_symlink():
            raise ValueError("ProtectedPackages must not be a symlink.")
        shutil.rmtree(output_dir)
    output_dir.mkdir(parents=True)

    aes = AESGCM(key)
    manifest: dict[str, dict[str, object]] = {}
    for slot, filename in SLOTS.items():
        source = source_dir / filename
        if source.is_symlink() or not source.is_file():
            raise ValueError(f"Unsafe or missing package: {filename}")
        plaintext = source.read_bytes()
        if not plaintext or len(plaintext) > 32 * 1024 * 1024:
            raise ValueError(f"Invalid package size: {filename}")
        digest = hashlib.sha256(plaintext).hexdigest()
        package_uuid = package_id(plaintext)
        nonce = os.urandom(12)
        aad = f"ITUNES-STORE|{APP_ID}|{slot}|1".encode("utf-8")
        sealed = aes.encrypt(nonce, plaintext, aad)
        ciphertext = MAGIC + nonce + sealed
        target = output_dir / f"{slot}.3105.enc"
        target.write_bytes(ciphertext)
        # Verify every output before allowing the Xcode build to proceed.
        if aes.decrypt(nonce, sealed, aad) != plaintext:
            raise RuntimeError(f"Encryption self-check failed for {filename}")
        manifest[slot] = {
            "resource": f"{slot}.3105",
            "package_id": package_uuid,
            "sha256": digest,
            "size": len(plaintext),
            "format": 1,
        }

    (output_dir / "manifest.json").write_text(
        json.dumps({"app_id": APP_ID, "version": 1, "packages": manifest},
                   sort_keys=True, separators=(",", ":")),
        encoding="utf-8",
    )
    # Plaintext packages are not allowed to reach Xcode's copy-resources phase.
    shutil.rmtree(source_dir)
    if any(root.rglob("*.3105")):
        raise RuntimeError("Plaintext .3105 package remains in the disposable build checkout.")
    if len(list(output_dir.glob("*.3105.enc"))) != 17:
        raise RuntimeError("Protected package resource count is not exactly 17.")
    print("3105 offline packages encrypted and verified: 17 AES-256-GCM resources.")
    print("Plaintext .3105 source files removed from the disposable build checkout.")
    return 17


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, default=Path("."))
    parser.add_argument("--ci-ephemeral", action="store_true")
    parser.add_argument("--key-env", default="ITUNES_STORE_3105_PACKAGE_AES_KEY_B64")
    args = parser.parse_args()
    value = os.environ.get(args.key_env, "")
    if not value:
        raise SystemExit(f"Missing required build secret: {args.key_env}")
    prepare(args.root.resolve(), value, disposable=args.ci_ephemeral)


if __name__ == "__main__":
    main()
