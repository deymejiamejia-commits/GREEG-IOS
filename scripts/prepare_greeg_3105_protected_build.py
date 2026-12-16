#!/usr/bin/env python3
"""Prepare a disposable CI checkout for remote-only private patch delivery.

Only private patch datasets are stripped. Package bytes and game target paths
must be delivered by the authenticated remote catalog, never embedded in IPA.
"""
from __future__ import annotations

import argparse
import plistlib
import re
import shutil
from pathlib import Path
from urllib.parse import urlsplit

PATCH_PREFIXES = (
    "DRTVault", "DRTUpdated", "DRTAntenna",
    "DRTGreggPersonalizado", "DRTLocal", "CieloMod",
)


def is_private_dataset(name: str) -> bool:
    return name.endswith(".dataset") and name.startswith(PATCH_PREFIXES)


def prepare(root: Path, endpoint: str, *, disposable_build: bool) -> int:
    if not disposable_build:
        raise ValueError("Refusing to modify any checkout without --ci-ephemeral.")
    parts = urlsplit(endpoint)
    if (parts.scheme.lower() != "https" or not parts.hostname or parts.username
            or parts.password or parts.query or parts.fragment):
        raise ValueError("GREEG_3105_PATCH_API_URL must be an HTTPS base URL.")
    assets = root / "ThreeOneOSFive" / "Assets.xcassets"
    service_path = root / "ThreeOneOSFive" / "DRTBundledPatchService.swift"
    info_path = root / "ThreeOneOSFive" / "Info.plist"
    if not assets.is_dir() or not service_path.is_file() or not info_path.is_file():
        raise FileNotFoundError("Required 3105 Assets, Swift service or Info.plist missing.")
    outfit_catalog = root / "ThreeOneOSFive" / "AlokModel" / "catalogo_ropa.json"
    datasets = sorted(p for p in assets.iterdir() if p.is_dir() and is_private_dataset(p.name))
    if 0 < len(datasets) < 20:
        raise ValueError("Incomplete patch dataset removal; refusing protected build.")
    if any(p.is_symlink() or p.parent != assets for p in datasets):
        raise ValueError("Unsafe dataset path.")
    source = service_path.read_text(encoding="utf-8")
    if "encryptedVaultData" in source or "NSDataAsset" in source:
        raise ValueError("Client still contains a local package loader.")
    if "Documents/contentcache/" in source:
        raise ValueError("Client service still contains a readable game target path.")
    # CI fixture represents line breaks as literal \\n sequences; production Swift
    # uses real newlines. Normalize only for this static download-path audit.
    download_source = source.replace(r"\n", "\n")
    # The protected client may use a nested serializedDownload closure to
    # deduplicate a concurrent prefetch and ACTIVAR. Do not mistake that nested
    # closure's closing brace for the end of the Swift download function.
    download_match = re.search(
        r"static func download\(_ slot: DRTBundledPatchSlot\) throws -> Data\s*\{",
        download_source,
    )
    download_body = (
        download_source[download_match.end():].split(
            "private static func post(", 1
        )[0] if download_match else ""
    )
    # Both direct returns and the current in-memory prefetch path must obtain
    # package bytes from the authenticated private endpoint, not a local asset.
    remote_fetch = re.search(
        r"(?:return|let\s+(\w+)\s*=)\s+try\s+post\(to:\s*url\(for:\s*slot\),"
        r"\s*maximumBytes:\s*32\s*\*\s*1024\s*\*\s*1024\s*\)",
        download_body,
    )
    fetched_variable = remote_fetch.group(1) if remote_fetch else None
    if (not remote_fetch or (fetched_variable is not None and
            not re.search(r"\breturn\s+" + re.escape(fetched_variable) + r"\b", download_body))):
        raise ValueError("Direct remote package download path is missing; local encrypted shortcut caching is not supported.")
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
    for folder in datasets:
        shutil.rmtree(folder)
    with info_path.open("wb") as f:
        plistlib.dump(info, f, sort_keys=False)
    remains = [p.name for p in assets.iterdir() if p.is_dir() and is_private_dataset(p.name)]
    if remains:
        raise RuntimeError(f"Sensitive datasets remain: {remains}")
    if outfit_catalog.exists():
        raise RuntimeError("Local outfit/path catalog remains in the disposable build checkout.")
    print(f"GREEG 3105 remote-only IPA: excluded {len(datasets)} local patch datasets.")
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
