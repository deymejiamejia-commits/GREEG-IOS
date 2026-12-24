#!/usr/bin/env python3
"""Prepare a disposable CI checkout for the local patch payload.

The ITUNES 27.3 build ships the patch payload inside the application bundle:
every file travels with the route where it has to be written. This script
verifies that payload and strips from the disposable checkout the old patch
datasets and any .3105 package that would still be lying around.

No package gateway is needed: the app never downloads the payload.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import plistlib
import shutil
from pathlib import Path
from urllib.parse import urlsplit

PATCH_PREFIXES = (
    "DRTVault", "DRTUpdated", "DRTAntenna",
    "DRTGreggPersonalizado", "DRTLocal", "CieloMod",
)

PRIVATE_PACKAGE_SIGNATURE = b"G3105AESG1"
PRIVATE_PACKAGE_DIRECTORIES = {
    "protectedpackages",
    "drtencryptedshortcutpackages",
    "drtprivateshortcutpackages",
}


def contains_private_package_signature(path: Path) -> bool:
    with path.open("rb") as stream:
        tail = b""
        while chunk := stream.read(1024 * 1024):
            data = tail + chunk
            if PRIVATE_PACKAGE_SIGNATURE in data:
                return True
            tail = data[-(len(PRIVATE_PACKAGE_SIGNATURE) - 1):]
    return False


def is_private_dataset(name: str) -> bool:
    return name.endswith(".dataset") and name.startswith(PATCH_PREFIXES)


def verify_local_payload(root: Path) -> int:
    """The payload travels inside the app: verify it before the build ships.

    Every published option must name a file that exists and still hashes to
    the digest the manifest declares, so a truncated or replaced file can
    never reach a device.
    """
    folder = root / "ITUNES273Patches"
    manifest_path = folder / "catalog.json"
    if not manifest_path.is_file():
        raise ValueError("Local patch manifest is missing: " + str(manifest_path))
    try:
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        raise ValueError("Local patch manifest is unreadable.") from exc
    slots = manifest.get("slots")
    if not isinstance(slots, dict) or not slots:
        raise ValueError("Local patch manifest publishes no options.")
    for slot, entry in slots.items():
        if not isinstance(entry, dict):
            raise ValueError("Local patch option is malformed: " + str(slot))
        relative = entry.get("file")
        expected = entry.get("sha256")
        if not isinstance(relative, str) or not isinstance(expected, str):
            raise ValueError("Local patch option is incomplete: " + str(slot))
        payload = folder / relative
        if not payload.is_file():
            raise ValueError("Local patch payload is missing: " + str(slot))
        digest = hashlib.sha256(payload.read_bytes()).hexdigest()
        if digest != expected:
            raise ValueError("Local patch payload does not match the manifest: " + str(slot))
    return len(slots)


def prepare(root: Path, endpoint: str, *, disposable_build: bool) -> int:
    if not disposable_build:
        raise ValueError("Refusing to modify any checkout without --ci-ephemeral.")
    parts = urlsplit(endpoint)
    if endpoint and (parts.scheme.lower() != "https" or not parts.hostname or parts.username
            or parts.password or parts.query or parts.fragment):
        raise ValueError("GREEG_3105_PATCH_API_URL must be an HTTPS base URL.")
    base = root / "ThreeOneOSFive"
    assets = base / "Assets.xcassets"
    service_path = base / "DRTBundledPatchService.swift"
    info_path = base / "Info.plist"
    if not assets.is_dir() or not service_path.is_file() or not info_path.is_file():
        raise FileNotFoundError("Required 3105 Assets, Swift service or Info.plist missing.")
    outfit_catalog = root / "ThreeOneOSFive" / "AlokModel" / "catalogo_ropa.json"
    datasets = sorted(p for p in assets.iterdir() if p.is_dir() and is_private_dataset(p.name))
    package_dirs = sorted(
        p for p in base.rglob("*")
        if p.is_dir() and p.name.lower() in PRIVATE_PACKAGE_DIRECTORIES
    )
    if 0 < len(datasets) < 20:
        raise ValueError("Incomplete patch dataset removal; refusing protected build.")
    if any(p.is_symlink() or p.parent != assets for p in datasets):
        raise ValueError("Unsafe dataset path.")
    if any(p.is_symlink() for p in package_dirs):
        raise ValueError("Unsafe private package directory symlink.")

    # Strip package payloads regardless of their filename or extension. The
    # actual Release IPA is audited again after compilation and before ZIP.
    package_files = []
    for path in base.rglob("*"):
        if path.is_symlink():
            if path.suffix.lower() == ".3105" or ".3105." in path.name.lower():
                raise ValueError("Unsafe symlink masquerading as a private package.")
            continue
        if not path.is_file():
            continue
        name = path.name.lower()
        if path.suffix.lower() == ".3105" or ".3105." in name:
            package_files.append(path)
        elif contains_private_package_signature(path):
            package_files.append(path)
    source = service_path.read_text(encoding="utf-8")
    if "encryptedVaultData" in source or "NSDataAsset" in source:
        raise ValueError("Client still contains a local package loader.")
    if "Documents/contentcache/" in source:
        raise ValueError("Client service still contains a readable game target path.")
    if "DRTLocalPatchBundle.package(for: slot)" not in source:
        raise ValueError("Local payload loader is missing from the client service.")
    if "DRTLocalPatchBundle.refreshCatalog()" not in source:
        raise ValueError("Local catalog refresh is missing from the client service.")
    with info_path.open("rb") as f:
        info = plistlib.load(f)
    if endpoint:
        info["GREEG_3105_PATCH_API_URL"] = endpoint.rstrip("/")

    # Keep visual textures, but remove local outfit/path metadata from the CI copy.
    if outfit_catalog.is_symlink():
        raise ValueError("Unsafe local outfit catalog symlink.")

    # Apply only after all validation succeeds.
    if outfit_catalog.exists():
        outfit_catalog.unlink()
    for folder in package_dirs:
        if folder.exists():
            shutil.rmtree(folder)
    for package_file in package_files:
        if package_file.exists():
            package_file.unlink()
    for folder in datasets:
        if folder.exists():
            shutil.rmtree(folder)
    with info_path.open("wb") as f:
        plistlib.dump(info, f, sort_keys=False)
    remains = [p.name for p in assets.iterdir() if p.is_dir() and is_private_dataset(p.name)]
    if remains:
        raise RuntimeError(f"Sensitive datasets remain: {remains}")
    if outfit_catalog.exists():
        raise RuntimeError("Local outfit/path catalog remains in the disposable build checkout.")
    leftovers = [
        path for path in base.rglob("*")
        if path.is_file() and (
            path.suffix.lower() == ".3105"
            or ".3105." in path.name.lower()
            or contains_private_package_signature(path)
        )
    ]
    remaining_package_dirs = [
        path for path in base.rglob("*")
        if path.is_dir() and path.name.lower() in PRIVATE_PACKAGE_DIRECTORIES
    ]
    if leftovers or remaining_package_dirs:
        raise RuntimeError(
            "Private package payload remains in the disposable checkout: "
            + ", ".join(str(path.relative_to(base)) for path in leftovers + remaining_package_dirs)
        )
    slots = verify_local_payload(root)
    print(
        f"ITUNES 273 local-payload IPA: verified {slots} bundled options, "
        f"excluded {len(datasets)} local patch datasets, "
        f"{len(package_dirs)} package folders and {len(package_files)} loose/encrypted package files."
    )
    print("Every option travels inside the app, with the route it writes to.")
    return len(datasets)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, default=Path("."))
    parser.add_argument("--api-url", default="")
    parser.add_argument("--ci-ephemeral", action="store_true")
    args = parser.parse_args()
    prepare(args.root.resolve(), args.api_url.strip(), disposable_build=args.ci_ephemeral)


if __name__ == "__main__":
    main()
