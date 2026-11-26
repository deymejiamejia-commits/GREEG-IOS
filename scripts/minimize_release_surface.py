#!/usr/bin/env python3
"""Minimize descriptive strings in a disposable iOS Release checkout.

This is metadata minimization, not encryption. iOS requires public app IDs and
network observers can discover destinations. Never mistake string hiding for
server-side access control. Does NOT run on the only copy of a source tree.
"""
from __future__ import annotations

import argparse
import base64
import plistlib
import re
from pathlib import Path
from urllib.parse import urlsplit

BASE = {"3105": "ThreeOneOSFive", "3106": "ThreeOneOSSix"}
PATCH_KEYS = {"3105": "GREEG_3105_PATCH_API_URL",
              "3106": "VM_STORE_PATCH_API_URL"}
BANNED = (
    "VM_STORE_LICENSE_URL", "GREEG_3105_PATCH_API_URL",
    "VM_STORE_PATCH_API_URL", "PatchProjectStore",
    "PatchWorkspaceService", "com.vmstore.private-patch-metadata.",
    "vm-store-keys.onrender.com/api/validate",
)
ASSET_RENAMES = {
    "GreggCharacterMesh": "VXAssetA",
    "GreggAtlasFace": "VXAssetB",
    "GreggAtlasFootwear": "VXAssetC",
    "GreggAtlasHair": "VXAssetD",
    "GreggAtlasJacket": "VXAssetE",
    "LucioHologramCuadro": "VXPreviewA",
    "LucioHologramNeblusa": "VXPreviewB",
    "LucioHologramTocino": "VXPreviewC",
    "LucioHologramMencho": "VXPreviewD",
    "LucioHologramPablo": "VXPreviewE"
}

BANNED += tuple(ASSET_RENAMES)

TYPES = {
    "PatchProjectStore": "VXComponentA",
    "PatchWorkspaceService": "VXComponentB",
    "DRTPrivatePatchMetadata": "VXComponentC",
}
# Xcode can embed source filenames in Release debug metadata. Rename only in
# the disposable CI checkout so the original project remains readable.
SOURCE_FILE_RENAMES = {
    "PatchProjectStore.swift": "VXComponentA.swift",
    "PatchWorkspaceService.swift": "VXComponentB.swift",
}


def _valid(url: str) -> bool:
    parsed = urlsplit(url)
    return (parsed.scheme.lower() == "https" and bool(parsed.hostname)
            and parsed.username is None and parsed.password is None
            and parsed.fragment == "" and parsed.query == "")


def convert(root: Path, app: str, *, disposable_build: bool) -> int:
    if not disposable_build:
        raise ValueError("Refusing to modify source outside disposable CI.")
    if app not in BASE:
        raise ValueError("Unknown iOS application")
    directory = (root / BASE[app]).resolve(strict=True)
    info_path = directory / "Info.plist"
    with info_path.open("rb") as file:
        info = plistlib.load(file)
    license_url = info.pop("VM_STORE_LICENSE_URL", None)
    patch_url = info.pop(PATCH_KEYS[app], None)
    if not isinstance(license_url, str) or not isinstance(patch_url, str):
        raise ValueError("Both original network endpoints must be set by protected build.")
    if not _valid(license_url) or not _valid(patch_url):
        raise ValueError("Configured endpoint is invalid; refusing protected build.")
    info["E0"] = base64.b64encode(license_url.encode()).decode("ascii")
    info["E1"] = base64.b64encode(patch_url.encode()).decode("ascii")
    info["UIFileSharingEnabled"] = False

    files = sorted(directory.rglob("*.swift"))
    if len(files) < 15:
        raise ValueError("Unexpected iOS source layout")
    changed: dict[Path, str] = {}
    for file in files:
        source = file.read_text(encoding="utf-8")
        revised = source
        for old, new in TYPES.items():
            revised = re.sub(r"\b" + re.escape(old) + r"\b", new, revised)
        revised = revised.replace(
            "com.vmstore.private-patch-metadata." + app,
            "net.vx.s." + app
        ).replace("VM_STORE_LICENSE_URL", "E0")
        revised = revised.replace(PATCH_KEYS[app], "E1")
        for old_asset, new_asset in ASSET_RENAMES.items():
            revised = revised.replace(old_asset, new_asset)

        for local_name in ("configured", "configuredURL"):
            old = ('URL(string: ' + local_name +
                   ' ?? "https://vm-store-keys.onrender.com/api/validate")')
            new = ('URL(string: String(data: Data(base64Encoded: '
                   + local_name +
                   ' ?? "") ?? Data(), encoding: .utf8) ?? "")')
            revised = revised.replace(old, new)
        for local_name in ("endpoint", "configured"):
            old = "let base = URL(string: " + local_name + "),"
            new = ('let base = URL(string: String(data: Data(base64Encoded: '
                   + local_name + ') ?? Data(), encoding: .utf8) ?? ""),')
            revised = revised.replace(old, new)
        if revised != source:
            changed[file] = revised

    if not any("VXComponentA" in code for code in changed.values()):
        raise ValueError("Project store symbol not replaced")
    if not any("VXComponentB" in code for code in changed.values()):
        raise ValueError("Workspace symbol not replaced")
    if not any("VXComponentC" in code for code in changed.values()):
        raise ValueError("Remote metadata symbol not replaced")
    if not any('Data(base64Encoded: endpoint)' in code
               or 'Data(base64Encoded: configured)' in code
               for code in changed.values()):
        raise ValueError("Patch service has not been configured to decode the endpoint")
    if not any('Data(base64Encoded: configured ?? "")' in code
               or 'Data(base64Encoded: configuredURL ?? "")' in code
               for code in changed.values()):
        raise ValueError("License validation still contains a readable fallback URL")
    for file, content in changed.items():
        if any(token in content for token in BANNED):
            raise ValueError("Release source still contains descriptive metadata: " +
                             file.name)
    encoded_plist = plistlib.dumps(info, sort_keys=False)
    if any(marker.encode() in encoded_plist for marker in BANNED):
        raise ValueError("Release Info.plist still contains descriptive metadata")

    # Validate and update Xcode file references before touching source files.
    project_file = root / (BASE[app] + ".xcodeproj") / "project.pbxproj"
    rename_targets = []
    project_text = None
    # Unit-test fixtures and non-Xcode source audits may not include an .xcodeproj.
    # In a real Xcode checkout, require and update every expected reference.
    if project_file.exists():
        project_text = project_file.read_text(encoding="utf-8")
        for old_name, new_name in SOURCE_FILE_RENAMES.items():
            matches = list(directory.rglob(old_name))
            if len(matches) != 1:
                raise ValueError("Expected exactly one source file to rename: " + old_name)
            if old_name not in project_text:
                raise ValueError("Xcode project reference missing: " + old_name)
            project_text = project_text.replace(old_name, new_name)
            rename_targets.append((matches[0], matches[0].with_name(new_name)))

    # Rename embedded asset-catalog identifiers in the disposable build.
    # The resource bytes remain available to the UI; this only removes descriptive
    # names from the compiled asset catalog and corresponding Swift references.
    asset_renames: list[tuple[Path, Path]] = []
    assets_directory = directory / "Assets.xcassets"
    if assets_directory.is_dir():
        for old_asset, new_asset in ASSET_RENAMES.items():
            for extension in ("dataset", "imageset"):
                old_path = assets_directory / (old_asset + "." + extension)
                new_path = assets_directory / (new_asset + "." + extension)
                if old_path.exists():
                    if old_path.is_symlink() or old_path.parent != assets_directory:
                        raise ValueError("Unsafe asset catalog path: " + old_asset)
                    if new_path.exists():
                        raise ValueError("Asset rename target already exists: " + new_asset)
                    asset_renames.append((old_path, new_path))

    # All checks succeed before replacing files. This only mutates disposable CI.
    for file, revised in changed.items():
        file.write_text(revised, encoding="utf-8")
    for old_path, new_path in rename_targets:
        old_path.rename(new_path)
    if project_text is not None:
        project_file.write_text(project_text, encoding="utf-8")
    for old_path, new_path in asset_renames:
        old_path.rename(new_path)
    info_path.write_bytes(encoded_plist)
    print(f"Release surface minimized for {app}: {len(changed)} Swift sources; "
          f"{len(rename_targets)} source filenames anonymized.")
    return len(changed)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--app", choices=tuple(BASE), required=True)
    parser.add_argument("--ci-ephemeral", action="store_true")
    args = parser.parse_args()
    convert(args.root, args.app, disposable_build=args.ci_ephemeral)
