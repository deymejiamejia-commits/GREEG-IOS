#!/usr/bin/env python3
"""Minimize descriptive strings in a disposable iOS Release checkout.

This is metadata minimization, not encryption. iOS requires public app IDs and
network observers can discover destinations. Never mistake string hiding for
server-side access control. Does NOT run on the only copy of a source tree.
"""
from __future__ import annotations

import argparse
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
)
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
        if file.name == "DRTServerTrustPinning.swift":
            if "__LICENSE_VALIDATION_URL__" not in revised or "__PATCH_API_URL__" not in revised:
                raise ValueError("Obfuscated endpoint placeholders are missing")
            revised = revised.replace("__LICENSE_VALIDATION_URL__", license_url)
            revised = revised.replace("__PATCH_API_URL__", patch_url)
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
    if not any("DRTObfuscatedEndpoints.$patchAPIURL" in code
               for code in source_after_rewrite.values()):
        raise ValueError("Private patch service does not use the obfuscated endpoint")
    if app == "3105" and not any("DRTObfuscatedEndpoints.$licenseValidationURL" in code
                                  for code in source_after_rewrite.values()):
        raise ValueError("3105 license validation does not use the obfuscated endpoint")
    pinning_source = next(
        (content for file, content in source_after_rewrite.items()
         if file.name == "DRTServerTrustPinning.swift"),
        ""
    )
    if license_url not in pinning_source or patch_url not in pinning_source:
        raise ValueError("Configured endpoints were not inserted into the obfuscated literal namespace")
    for file, content in source_after_rewrite.items():
        if any(token in content for token in BANNED):
            raise ValueError("Release source still contains descriptive metadata: " +
                             file.name)
        if file.name != "DRTServerTrustPinning.swift" and (
            license_url in content or patch_url in content
        ):
            raise ValueError("A configured endpoint appears outside the obfuscated literal namespace: " +
                             file.name)
    encoded_plist = plistlib.dumps(info, sort_keys=False)
    if any(marker.encode() in encoded_plist for marker in BANNED):
        raise ValueError("Release Info.plist still contains descriptive metadata")
    if license_url.encode() in encoded_plist or patch_url.encode() in encoded_plist:
        raise ValueError("Release Info.plist still contains a readable network endpoint")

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

    # All checks succeed before replacing files. This only mutates disposable CI.
    for file, revised in changed.items():
        file.write_text(revised, encoding="utf-8")
    for old_path, new_path in rename_targets:
        old_path.rename(new_path)
    if project_text is not None:
        project_file.write_text(project_text, encoding="utf-8")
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
