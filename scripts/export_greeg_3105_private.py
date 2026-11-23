#!/usr/bin/env python3
"""Reconstruct ONLY GREEG-IOS 3105 packages from this repository's own assets.

For Render, output is an ignored, disposable build directory not committed
to Git. After export the API requires a key and validates every response.
"""
from __future__ import annotations

import argparse
import subprocess
import sys
import base64
import hashlib
import json
import os
import re
from pathlib import Path

from cryptography.hazmat.primitives.ciphers.aead import AESGCM

# 3105-specific SHA-256 values taken from the COMPILED ThreeOneOSFive/
# DRTBundledPatchService.swift, not from the separate VM-STORE-KERNAL repo.
PACKAGES: dict[str, tuple[str, str, str]] = {
    "head": ("DRTUpdatedHead", "raw", "a2ea9abe9af190fcd89dba4ea987bdb3f34c89abcc82d101dfa8db9c9319ffe8"),
    "neck": ("DRTUpdatedNeck", "raw", "0ed999d2ad7e19ec65d6426eda293f9bf5120d2eb4447f094c9f4aa8342c80c4"),
    "chest": ("DRTUpdatedBody", "raw", "703bbd92891a92cefb225aa88c92189496d76729adecda413444fe41847e4071"),
    "drag": ("DRTUpdatedDrag", "raw", "53d0a6fa084690fece74cf810ec819642c2396a4f15397ec1dd49b5c6d9db621"),
    "magic": ("DRTVaultMagic", "sealed", "2d2fdde8465ceb483bba14ac1bfcfcbbaaf173eb87611d68546c2a1e24b78cc0"),
    "neck_antena": ("DRTAntennaNeck", "raw", "30b9b9db158da86639f931c22482a42ef00a8cc964dc31ce775ca15397e107eb"),
    "body_antena": ("DRTAntennaBody", "raw", "c9c51e882694587c9aafca543bdd9563693194275ae6ca06a72615adf9e459ff"),
    "drag_antena": ("DRTAntennaDrag", "raw", "81d0e139abbe8df427741d5b1c7d603f558b21663fa8ea8ee0d77538c93b67e3"),
    "pablo": ("DRTVaultPablo", "raw", "978fcbb7a40727d2d592527867c8b17c86d5b6657584135fcdc318559b7abc21"),
    "mencho": ("DRTVaultMencho", "raw", "3492452fa16ed4b21a4c4e6cb450560c68e1667cbf735b77a4037a56515d5278"),
    "neblusa": ("DRTVaultNeblusa", "parts", "57c13e4b9335782089aa702c5925292e6ab5750e8d07f713935bb147469a0416"),
    "cuadros": ("DRTVaultCuadros", "parts", "b3df8a3c740835fb2b71efa8eea426299d6a6549a38a460221d36fe34a323a6c"),
    "tocino": ("DRTVaultTocino", "parts", "7ebdf3116399f27905193b4ac5f8975b6a7cb9249986d8a54c43767f00f1cad9"),
    "gregg_personalizado": ("DRTGreggPersonalizado", "raw", "e7d8321f487e0d4fa1f1d718eed4e8395bbecac4b446b89b59a365c902aa0ce6"),
}


def read_asset(root: Path, name: str) -> bytes:
    folder = root / "ThreeOneOSFive" / "Assets.xcassets" / (name + ".dataset")
    catalog = json.loads((folder / "Contents.json").read_text(encoding="utf-8"))
    entries = catalog["data"]
    if len(entries) != 1 or "filename" not in entries[0]:
        raise ValueError(f"{name}: invalid Xcode dataset")
    return (folder / entries[0]["filename"]).read_bytes()


def export(root: Path, output: Path, *, disposable_build: bool = False) -> dict:
    root, output = root.resolve(), output.resolve()
    expected_ephemeral = root / "services" / "greeg_3105_private" / "_private_payloads"
    if output == root or (output.is_relative_to(root) and not (
        disposable_build and output == expected_ephemeral
    )):
        raise ValueError("Private output must be outside Git or inside the ignored Render build directory.")

    service_source = (root / "ThreeOneOSFive" / "DRTBundledPatchService.swift").read_text()
    match = re.search(r'vaultKey\s*=\s*Data\(base64Encoded:\s*"([^"]+)"\)', service_source)
    if match is None:
        raise ValueError("Original 3105 vault key missing from server build source.")
    key = base64.b64decode(match.group(1), validate=True)
    if len(key) != 32:
        raise ValueError("Bad 3105 legacy key.")

    verified: dict[str, bytes] = {}
    for slot, (asset, mode, expected_sha) in PACKAGES.items():
        try:
            encrypted = (b"".join(read_asset(root, asset + "Part" + str(i)) for i in range(1, 8))
                         if mode == "parts" else read_asset(root, asset))
        except FileNotFoundError:
            continue
        if mode in ("sealed", "parts"):
            if len(encrypted) < 29:
                raise ValueError(f"Truncated package: {slot}")
            raw = AESGCM(key).decrypt(
                encrypted[:12], encrypted[12:],
                ("DRTAssetVault/" + slot.upper()).encode("utf-8"),
            )
        else:
            raw = encrypted
        if not raw.startswith(b"3105PATCH\x00"):
            raise ValueError(f"Bad magic: {slot}")
        if hashlib.sha256(raw).hexdigest() != expected_sha:
            raise ValueError(f"SHA-256 mismatch: {slot}. Stop export.")
        verified[slot] = raw
    if len(verified) < 10:
        raise ValueError(f"Only {len(verified)} verified 3105 packages; refusing an incomplete export.")

    old_umask = os.umask(0o077)
    try:
        output.mkdir(parents=True, exist_ok=True)
        manifest: dict[str, dict[str, str]] = {}
        for slot, raw in verified.items():
            filename = slot + ".3105"
            dest = output / filename
            dest.write_bytes(raw)
            dest.chmod(0o600)
            manifest[slot] = {"file": filename, "sha256": hashlib.sha256(raw).hexdigest()}
        mapping = output / "manifest.json"
        mapping.write_text(json.dumps({"slots": manifest}, indent=2) + "\n")
        mapping.chmod(0o600)
    finally:
        os.umask(old_umask)
    print(f"GREEG 3105: exported {len(verified)} verified packages into private deployment storage.")
    return manifest


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, default=Path("."))
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--ci-ephemeral", action="store_true")
    args = parser.parse_args()
    export(args.root, args.output, disposable_build=args.ci_ephemeral)
    # The existing Render build step still generates the exact original bytes.
    # Import and verify them in private Supabase Storage before removing Git
    # sources. Migration failures stop this build without deleting originals.
    if os.environ.get("VM_PRIVATE_STORAGE_BRIDGE_URL"):
        subprocess.run([
            sys.executable, "-m", "scripts.migrate_to_private_storage",
            "--app-id", "3105",
            "--manifest", str(args.output / "manifest.json")
        ], check=True)


if __name__ == "__main__":
    main()
