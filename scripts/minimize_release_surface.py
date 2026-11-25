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
# Xcode embeds source filenames in Mach-O debug metadata. Renaming only the
# Swift declarations is insufficient: the old filename can still trip the
# protected IPA audit even when the type itself was minimized.
OPAQUE_SOURCE_FILENAMES = {
    "PatchProjectStore.swift": "VXStoreA.swift",
    "PatchWorkspaceService.swift": "VXStoreB.swift",
}
PROJECT_FILES = {"3105": "ThreeOneOSFive.xcodeproj/project.pbxproj"}
PATCH_KEYS = {"3105": "GREEG_3105_PATCH_API_URL",
              "3106": "VM_STORE_PATCH_API_URL"}
BANNED = (
    "VM_STORE_LICENSE_URL", "GREEG_3105_PATCH_API_URL",
    "VM_STORE_PATCH_API_URL", "PatchProjectStore",
    "PatchWorkspaceService", "com.vmstore.private-patch-metadata.",
    "vm-store-keys.onrender.com/api/validate",
)
TYPES = {
    "PatchProjectStore": "VXComponentA",
    "PatchWorkspaceService": "VXComponentB",
    "DRTPrivatePatchMetadata": "VXComponentC",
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
    # Prevent direct Documents-directory sharing in protected releases.
    # UIDocumentPicker import/export remains available to the app.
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

        # Fail closed when no endpoint exists. The old fallback embedded a
        # directly readable validation URL in the Mach-O executable.
        for local_name in ("configured", "configuredURL"):
            old = ('URL(string: ' + local_name +
                   ' ?? "https://vm-store-keys.onrender.com/api/validate")')
            new = ('URL(string: String(data: Data(base64Encoded: '
                   + local_name +
                   ' ?? "") ?? Data(), encoding: .utf8) ?? "")')
            revised = revised.replace(old, new)
        # The private patch service reads the same encoded config field.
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

    # Resolve and validate source-file renames before touching the ephemeral
    # checkout. Xcode stores source basenames in debug information, so replacing
    # Swift identifiers alone does not remove descriptive filename strings.
    rename_pairs: list[tuple[Path, Path]] = []
    project_path = root / PROJECT_FILES[app] if app in PROJECT_FILES else None
    project_text = None
    if app == "3105":
        if project_path is None or not project_path.is_file():
            raise FileNotFoundError("3105 Xcode project file missing; cannot safely rename release sources.")
        project_text = project_path.read_text(encoding="utf-8")
        for old_name, new_name in OPAQUE_SOURCE_FILENAMES.items():
            matches = list(directory.rglob(old_name))
            if len(matches) != 1:
                raise ValueError(f"Expected exactly one {old_name} in the 3105 source tree; found {len(matches)}.")
            old_path = matches[0]
            new_path = old_path.with_name(new_name)
            if new_path.exists():
                raise FileExistsError(f"Opaque release source filename already exists: {new_path}")
            if old_name not in project_text:
                raise ValueError(f"Xcode project does not reference expected source filename: {old_name}")
            project_text = project_text.replace(old_name, new_name)
            rename_pairs.append((old_path, new_path))
        for old_name in OPAQUE_SOURCE_FILENAMES:
            if old_name in project_text:
                raise ValueError(f"Descriptive source filename remains in Xcode project: {old_name}")

    # All checks succeed before replacing the files. This only modifies the
    # disposable CI checkout after the original source-based unit tests pass.
    for file, content in changed.items():
        file.write_text(content, encoding="utf-8")
    if project_text is not None and project_path is not None:
        project_path.write_text(project_text, encoding="utf-8")
    for old_path, new_path in rename_pairs:
        old_path.rename(new_path)
    info_path.write_bytes(encoded_plist)
    print(f"Release surface minimized for {app}: {len(changed)} Swift sources; {len(rename_pairs)} descriptive source filenames renamed.")
    return len(changed)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--app", choices=tuple(BASE), required=True)
    parser.add_argument("--ci-ephemeral", action="store_true")
    args = parser.parse_args()
    convert(args.root, args.app, disposable_build=args.ci_ephemeral)
