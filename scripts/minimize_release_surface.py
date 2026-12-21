#!/usr/bin/env python3
"""Minimize Release metadata and obfuscate endpoint literals in disposable CI only.

The XOR transformation is reverse-engineerable and is NOT encryption or a secret.
It avoids a Swift macro/SPM dependency so Xcode can resolve the project offline.
"""
from __future__ import annotations

import argparse
import plistlib
import re
import secrets
from pathlib import Path
from urllib.parse import urlsplit

BASE = {"3105": "ThreeOneOSFive", "3106": "ThreeOneOSSix"}
PATCH_KEYS = {"3105": "GREEG_3105_PATCH_API_URL",
              "3106": "VM_STORE_PATCH_API_URL"}
BANNED = (
    "VM_STORE_LICENSE_URL", "GREEG_3105_PATCH_API_URL",
    "VM_STORE_PATCH_API_URL", "PatchProjectStore",
    "PatchWorkspaceService", "com.vmstore.private-patch-metadata.",
)
TYPES = {
    "PatchProjectStore": "VXComponentA",
    "PatchWorkspaceService": "VXComponentB",
    "DRTPrivatePatchMetadata": "VXComponentC",
}
SOURCE_FILE_RENAMES = {
    "PatchProjectStore.swift": "VXComponentA.swift",
    "PatchWorkspaceService.swift": "VXComponentB.swift",
}

def _valid(url: str) -> bool:
    parsed = urlsplit(url)
    return (parsed.scheme.lower() == "https" and bool(parsed.hostname)
            and parsed.username is None and parsed.password is None
            and parsed.fragment == "" and parsed.query == "")

def _byte_array(values: bytes) -> str:
    return "[" + ", ".join(f"0x{value:02x}" for value in values) + "]"

def _encode_literal(value: str) -> tuple[str, str]:
    raw = value.encode("utf-8")
    key = secrets.token_bytes(16)
    encoded = bytes(byte ^ key[index % len(key)] for index, byte in enumerate(raw))
    return _byte_array(encoded), _byte_array(key)

def _endpoint_enum(license_url: str, patch_url: str) -> str:
    license_data, license_key = _encode_literal(license_url)
    patch_data, patch_key = _encode_literal(patch_url)
    return f'''enum DRTObfuscatedEndpoints {{
    @inline(never)
    private static func decode(_ bytes: [UInt8], key: [UInt8]) -> String {{
        let decoded = bytes.enumerated().map {{ pair in
            pair.element ^ key[pair.offset % key.count]
        }}
        return String(decoding: decoded, as: UTF8.self)
    }}

    static let licenseValidationURL = decode({license_data}, key: {license_key})
    static let patchAPIURL = decode({patch_data}, key: {patch_key})
}}'''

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
    if not isinstance(license_url, str):
        raise ValueError("The license validation endpoint must be configured.")
    if app == "3106" and not isinstance(patch_url, str):
        raise ValueError("3106 still requires its configured private patch endpoint.")
    patch_url = patch_url if isinstance(patch_url, str) else ""
    if not _valid(license_url) or (patch_url and not _valid(patch_url)):
        raise ValueError("Configured endpoint is invalid; refusing protected build.")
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
        revised = revised.replace("DRTObfuscatedEndpoints.$patchAPIURL",
                                  "DRTObfuscatedEndpoints.patchAPIURL")
        revised = revised.replace("DRTObfuscatedEndpoints.$licenseValidationURL",
                                  "DRTObfuscatedEndpoints.licenseValidationURL")
        if file.name == "DRTServerTrustPinning.swift":
            marker = "enum DRTObfuscatedEndpoints {\n    // Values are injected by minimize_release_surface.py in the disposable Release checkout.\n    static let licenseValidationURL = \"\"\n    static let patchAPIURL = \"\"\n}"
            if marker not in revised:
                raise ValueError("Endpoint enum injection marker is missing")
            revised = revised.replace(marker, _endpoint_enum(license_url, patch_url))
        if revised != source:
            changed[file] = revised

    if not any("VXComponentA" in code for code in changed.values()):
        raise ValueError("Project store symbol not replaced")
    if not any("VXComponentB" in code for code in changed.values()):
        raise ValueError("Workspace symbol not replaced")
    if not any("VXComponentC" in code for code in changed.values()):
        raise ValueError("Remote metadata symbol not replaced")
    source_after_rewrite = {
        file: changed.get(file, file.read_text(encoding="utf-8"))
        for file in files
    }
    pinning_source = next(
        (content for file, content in source_after_rewrite.items()
         if file.name == "DRTServerTrustPinning.swift"), ""
    )
    if "static let patchAPIURL = decode(" not in pinning_source:
        raise ValueError("Patch endpoint was not transformed into runtime-obfuscated bytes")
    if "static let licenseValidationURL = decode(" not in pinning_source:
        raise ValueError("License endpoint was not transformed into runtime-obfuscated bytes")
    for file, content in source_after_rewrite.items():
        if any(token in content for token in BANNED):
            raise ValueError("Release source still contains descriptive metadata: " + file.name)
        if "https://" in content and file.name != "DRTServerTrustPinning.swift":
            # Other public service endpoints may exist; reject only the configured values.
            if license_url in content or (patch_url and patch_url in content):
                raise ValueError("Configured endpoint appears outside endpoint decoder: " + file.name)
        if file.name == "DRTServerTrustPinning.swift" and (license_url in content or (patch_url and patch_url in content)):
            raise ValueError("A plaintext endpoint remains in the pinning source")
    encoded_plist = plistlib.dumps(info, sort_keys=False)
    if any(marker.encode() in encoded_plist for marker in BANNED):
        raise ValueError("Release Info.plist still contains descriptive metadata")
    if license_url.encode() in encoded_plist or (patch_url and patch_url.encode() in encoded_plist):
        raise ValueError("Release Info.plist still contains a readable network endpoint")

    project_file = root / (BASE[app] + ".xcodeproj") / "project.pbxproj"
    project_text = None
    rename_targets = []
    if app == "3105" and project_file.exists():
        project_text = project_file.read_text(encoding="utf-8")
        for old_name, new_name in SOURCE_FILE_RENAMES.items():
            matches = list(directory.rglob(old_name))
            if len(matches) != 1 or old_name not in project_text:
                raise ValueError("Expected exactly one Xcode source reference: " + old_name)
            project_text = project_text.replace(old_name, new_name)
            rename_targets.append((matches[0], matches[0].with_name(new_name)))

    for file, revised in changed.items():
        file.write_text(revised, encoding="utf-8")
    for old_path, new_path in rename_targets:
        old_path.rename(new_path)
    if project_text is not None:
        project_file.write_text(project_text, encoding="utf-8")
    info_path.write_bytes(encoded_plist)
    print(f"Release surface minimized for {app}: {len(changed)} Swift sources; "
          f"{len(rename_targets)} filenames anonymized; endpoints XOR-obfuscated.")
    return len(changed)

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--app", choices=tuple(BASE), required=True)
    parser.add_argument("--ci-ephemeral", action="store_true")
    args = parser.parse_args()
    convert(args.root, args.app, disposable_build=args.ci_ephemeral)
