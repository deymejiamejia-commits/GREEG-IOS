#!/usr/bin/env python3
"""Encrypt the 17 3105 source packages for inclusion as IPA resources.

The plaintext .3105 files are read from private_packages_3105 only in the
disposable Codemagic checkout. AES-256-GCM ciphertext is copied into the
Xcode ProtectedPackages folder. Plaintext source files are then removed
before Xcode starts, so they cannot enter the IPA.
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
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat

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
    prefix = b"3105PATCH\0"
    if not data.startswith(prefix):
        raise ValueError("A source package does not have the expected 3105PATCH envelope.")
    envelope = plistlib.loads(data[len(prefix):])
    raw = envelope.get("packageID")
    if isinstance(raw, str):
        return str(uuid.UUID(raw))
    if isinstance(raw, bytes) and len(raw) == 16:
        return str(uuid.UUID(bytes=raw))
    raise ValueError("Could not read the UUID packageID from a .3105 package.")


def prepare(root: Path, key_b64: str, signing_seed_b64: str, *, disposable: bool) -> int:
    if not disposable:
        raise ValueError("Refusing to touch a persistent checkout; pass --ci-ephemeral.")
    try:
        key = base64.b64decode(key_b64, validate=True)
    except Exception as exc:
        raise ValueError("ITUNES_STORE_3105_PACKAGE_AES_KEY_B64 must be valid base64.") from exc
    if len(key) != 32:
        raise ValueError("The 3105 package AES key must decode to exactly 32 bytes.")

    signing_seed = base64.b64decode(signing_seed_b64, validate=True)
    if len(signing_seed) != 32:
        raise ValueError("Ed25519 signing seed must be exactly 32 bytes.")
    signing_key = Ed25519PrivateKey.from_private_bytes(signing_seed)
    public_key_b64 = base64.b64encode(signing_key.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)).decode("ascii")

    source_dir = root / "private_packages_3105"
    output_dir = root / "ThreeOneOSFive" / "ProtectedPackages"
    if not source_dir.is_dir() or source_dir.is_symlink():
        raise FileNotFoundError("private_packages_3105 plaintext source directory is missing or unsafe.")
    expected = set(SLOTS.values())
    found = {p.name for p in source_dir.iterdir() if p.is_file()}
    if found != expected:
        raise ValueError(
            f"Expected exactly 17 source packages; missing={sorted(expected-found)}, "
            f"unexpected={sorted(found-expected)}"
        )
    if any(p.is_symlink() or not p.is_file() for p in source_dir.iterdir()):
        raise ValueError("Unsafe or non-file entry in private_packages_3105.")
    if output_dir.exists():
        if output_dir.is_symlink():
            raise ValueError("ProtectedPackages must not be a symlink.")
        shutil.rmtree(output_dir)
    output_dir.mkdir(parents=True)

    aes = AESGCM(key)
    manifest: dict[str, dict[str, object]] = {}
    for slot, original_name in SLOTS.items():
        source = source_dir / original_name
        plaintext = source.read_bytes()
        if not plaintext or len(plaintext) > 32 * 1024 * 1024:
            raise ValueError(f"Invalid source package size: {original_name}")
        digest = hashlib.sha256(plaintext).hexdigest()
        package_uuid = package_id(plaintext)
        nonce = os.urandom(12)
        aad = f"ITUNES-STORE|{APP_ID}|{slot}|1".encode("utf-8")
        sealed = aes.encrypt(nonce, plaintext, aad)
        ciphertext = MAGIC + nonce + sealed
        target = output_dir / f"{slot}.3105.enc"
        target.write_bytes(ciphertext)
        # Verify the exact bytes copied to the Xcode resource folder.
        raw = target.read_bytes()
        if not raw.startswith(MAGIC):
            raise RuntimeError(f"Encrypted resource magic mismatch: {target.name}")
        recovered = aes.decrypt(raw[len(MAGIC):len(MAGIC)+12],
                                raw[len(MAGIC)+12:], aad)
        if recovered != plaintext:
            raise RuntimeError(f"AES-GCM round-trip failed: {target.name}")
        manifest[slot] = {
            "resource": f"{slot}.3105",
            "package_id": package_uuid,
            "sha256": digest,
            "size": len(plaintext),
            "format": 1,
        }

    payload = json.dumps({"app_id": APP_ID, "version": 1, "packages": manifest},
                         sort_keys=True, separators=(",", ":"), ensure_ascii=True).encode("utf-8")
    signature = signing_key.sign(payload)
    signed_manifest = {"signed_payload": base64.b64encode(payload).decode("ascii"),
                       "signature": base64.b64encode(signature).decode("ascii")}
    (output_dir / "manifest.json").write_text(
        json.dumps(signed_manifest, sort_keys=True, separators=(",", ":")), encoding="utf-8"
    )
    swift_path = root / "ThreeOneOSFive" / "DRTBundledPatchService.swift"
    swift_source = swift_path.read_text(encoding="utf-8")
    marker = 'static let manifestPublicKeyBase64 = "BUILD_GENERATED_ED25519_PUBLIC_KEY"'
    if marker not in swift_source:
        raise RuntimeError("Missing Ed25519 public-key marker in Swift.")
    swift_path.write_text(swift_source.replace(
        marker, f'static let manifestPublicKeyBase64 = "{public_key_b64}"'
    ), encoding="utf-8")
    signing_key.public_key().verify(signature, payload)

    # The source originals are removed from the disposable build checkout
    # before Xcode runs. They are not added to the Xcode target or IPA.
    shutil.rmtree(source_dir)
    remaining_plaintext = list(root.rglob("*.3105"))
    if remaining_plaintext:
        raise RuntimeError(
            "Plaintext .3105 package files remain in the disposable checkout: "
            + ", ".join(str(p.relative_to(root)) for p in remaining_plaintext[:10])
        )
    encrypted = list(output_dir.glob("*.3105.enc"))
    if len(encrypted) != 17:
        raise RuntimeError("Protected package resource count is not exactly 17.")
    print("3105 offline packages encrypted and authenticated: 17 AES-256-GCM resources.")
    print("Plaintext source directory removed before Xcode build.")
    return 17


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, default=Path("."))
    parser.add_argument("--ci-ephemeral", action="store_true")
    parser.add_argument("--key-env", default="ITUNES_STORE_3105_PACKAGE_AES_KEY_B64")
    parser.add_argument("--signing-seed-env", default="ITUNES_STORE_3105_MANIFEST_SIGNING_SEED_B64")
    args = parser.parse_args()
    value = os.environ.get(args.key_env, "")
    if not value:
        raise SystemExit(f"Missing required build secret: {args.key_env}")
    seed = os.environ.get(args.signing_seed_env, "")
    if not seed:
        raise SystemExit(f"Missing required build secret: {args.signing_seed_env}")
    prepare(args.root.resolve(), value, seed, disposable=args.ci_ephemeral)


if __name__ == "__main__":
    main()
