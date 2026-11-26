#!/usr/bin/env python3
"""Remove private patch assets and hard-coded paths in an EPHEMERAL iOS CI checkout.

The GitHub source remains untouched. This step MUST fail if any sensitive
dataset cannot be identified or the source layout differs unexpectedly.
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
TARGET_PATH_NAMES = ("avatarPath", "hologramPath", "skyPath")


def is_private_dataset(name: str) -> bool:
    return name.endswith(".dataset") and name.startswith(PATCH_PREFIXES)


def prepare(root: Path, endpoint: str, *, disposable_build: bool) -> int:
    if not disposable_build:
        raise ValueError("Refusing to modify any checkout without --ci-ephemeral.")
    parts = urlsplit(endpoint)
    if (parts.scheme != "https" or not parts.hostname or parts.username
            or parts.password or parts.query or parts.fragment):
        raise ValueError("GREEG_3105_PATCH_API_URL must be an HTTPS base URL.")
    assets = root / "ThreeOneOSFive" / "Assets.xcassets"
    service_path = root / "ThreeOneOSFive" / "DRTBundledPatchService.swift"
    info_path = root / "ThreeOneOSFive" / "Info.plist"
    if not assets.is_dir() or not service_path.is_file() or not info_path.is_file():
        raise FileNotFoundError("Required 3105 Assets, Swift service or Info.plist missing.")
    datasets = sorted(p for p in assets.iterdir() if p.is_dir() and is_private_dataset(p.name))
    if 0 < len(datasets) < 20:
        raise ValueError("Incomplete patch dataset removal; refusing protected build.")
    if any(p.is_symlink() or p.parent != assets for p in datasets):
        raise ValueError("Unsafe dataset path.")
    # Remove catalogs that must not be shipped to the client. Before
    # deletion, scan Swift sources and fail closed if the app still references
    # them; a protected build must not silently lose a live feature.
    swift_sources = list((root / "ThreeOneOSFive").rglob("*.swift"))
    source_texts = [p.read_text(encoding="utf-8") for p in swift_sources]
    unused_texture_variants = (
        assets / "GreggAtlasSkinDetail.dataset",
        assets / "GreggAtlasSkinStylized.dataset",
    )
    for unused_asset in unused_texture_variants:
        if unused_asset.exists():
            if unused_asset.name.removesuffix(".dataset") in " ".join(source_texts):
                raise ValueError("Unused texture variant is referenced by Swift: " + unused_asset.name)
            if unused_asset.is_symlink() or unused_asset.parent != assets:
                raise ValueError("Unsafe unused texture asset path.")
    outfit_catalog = assets / "VMOutfitCatalog.dataset"
    if outfit_catalog.exists():
        if any("VMOutfitCatalog" in text for text in source_texts):
            raise ValueError("VMOutfitCatalog is still referenced by Swift; migrate it before removal.")
        if outfit_catalog.is_symlink() or outfit_catalog.parent != assets:
            raise ValueError("Unsafe outfit catalog path.")
    clothing_catalog = root / "ThreeOneOSFive" / "AlokModel" / "catalogo_ropa.json"
    if clothing_catalog.exists():
        if any("catalogo_ropa" in text for text in source_texts):
            raise ValueError("catalogo_ropa is still referenced by Swift; move it behind authenticated server delivery first.")
        if clothing_catalog.is_symlink() or clothing_catalog.parent != (root / "ThreeOneOSFive" / "AlokModel"):
            raise ValueError("Unsafe clothing catalog path.")

    source = service_path.read_text(encoding="utf-8")
    source, count = re.subn(
        r'private static let vaultKey = Data\(base64Encoded: "[A-Za-z0-9+/=]+"\)!',
        'private static let vaultKey = Data(repeating: 0, count: 32)',
        source,
    )
    if count == 0 and "Data(repeating: 0, count: 32)" not in source:
        raise ValueError("Missing safely disabled legacy vault declaration.")
    if count > 1:
        raise ValueError("Unexpected repeated vault declaration.")
    for path_name in TARGET_PATH_NAMES:
        regex = r'(private static let ' + path_name + r'\s*=\s*)' + r'"Documents/contentcache/[^"]+"'
        source, count = re.subn(regex, lambda m: m.group(1) + '""', source)
        if count == 0 and not re.search(
            r'private static let ' + path_name + r'\s*=\s*""', source
        ):
            raise ValueError(f"Missing disabled target declaration: {path_name}.")
        if count > 1:
            raise ValueError(f"Repeated legacy target declaration: {path_name}.")
    with info_path.open("rb") as f:
        info = plistlib.load(f)
    info["GREEG_3105_PATCH_API_URL"] = endpoint.rstrip("/")

    # Apply only after all validation succeeds.
    for folder in datasets:
        shutil.rmtree(folder)
    if outfit_catalog.exists():
        shutil.rmtree(outfit_catalog)
    for unused_asset in unused_texture_variants:
        if unused_asset.exists():
            shutil.rmtree(unused_asset)
    if clothing_catalog.exists():
        clothing_catalog.unlink()
    service_path.write_text(source, encoding="utf-8")
    with info_path.open("wb") as f:
        plistlib.dump(info, f, sort_keys=False)
    remains = [p.name for p in assets.iterdir() if p.is_dir() and is_private_dataset(p.name)]
    if remains:
        raise RuntimeError(f"Sensitive datasets remain: {remains}")
    if any(secret in service_path.read_text() for secret in (
        "assetindexer.U6Zffc4", "shaders.P0K3UG2", "optionalmap_pony.aDRiwWZ",
    )):
        raise RuntimeError("Client service still contains a concrete game path.")
    print(f"GREEG 3105 protected IPA: removed {len(datasets)} patch datasets and legacy key/paths.")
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
