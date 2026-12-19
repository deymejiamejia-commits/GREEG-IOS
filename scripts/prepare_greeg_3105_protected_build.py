#!/usr/bin/env python3
"""Prepare a disposable CI checkout for remote-only private patch delivery.

Private patch datasets and every identified raw/encrypted package payload are
stripped from the disposable build checkout. Packages are delivered remotely.
"""
from __future__ import annotations

import argparse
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


def prepare(root: Path, endpoint: str, *, disposable_build: bool) -> int:
    if not disposable_build:
        raise ValueError("Refusing to modify any checkout without --ci-ephemeral.")
    parts = urlsplit(endpoint)
    if (parts.scheme.lower() != "https" or not parts.hostname or parts.username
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
    if "GREEGProtectedPatchDelivery.download(slot, cacheOnly: cacheOnly)" not in source:
        raise ValueError("Remote package download path is missing or does not support the encrypted shortcut cache.")
    if "ensureRemoteCatalog()" not in source:
        raise ValueError("Remote catalog preflight is missing.")
    with info_path.open("rb") as f:
        info = plistlib.load(f)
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
    print(
        f"GREEG 3105 remote-only IPA: excluded {len(datasets)} local patch datasets, "
        f"{len(package_dirs)} package folders and {len(package_files)} loose/encrypted package files."
    )
    print("Package bytes and game target paths are resolved only from the private server.")
    return len(datasets)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, default=Path("."))
    parser.add_argument("--api-url", required=True)
    parser.add_argument("--ci-ephemeral", action="store_true")
    args = parser.parse_args()
    prepare(args.root.resolve(), args.api_url.strip(), disposable_build=args.ci_ephemeral)


if __name__ == "__main__":
    main()
