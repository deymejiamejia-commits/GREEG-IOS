#!/usr/bin/env python3
"""Generate or verify a release manifest for the exact IPA delivered by CI.

The JSON digest is evidence for a trusted build comparison, not a replacement
for Apple code signing or App Attest. No original private patch data is logged.
"""
from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import os
import pathlib
import plistlib
import sys
import zipfile


def sha256_file(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as inp:
        for chunk in iter(lambda: inp.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def inspect(ipa: pathlib.Path, display_name: str) -> dict:
    ipa = ipa.resolve(strict=True)
    if not zipfile.is_zipfile(ipa):
        raise ValueError("IPA is not a ZIP file")
    with zipfile.ZipFile(ipa) as archive:
        files = archive.namelist()
        plist_candidates = [
            path for path in files
            if path.startswith("Payload/") and path.count("/") == 2
            and path.endswith(".app/Info.plist")
        ]
        if len(plist_candidates) != 1:
            # Python's ZipFile stores the Info.plist under Payload/App.app/.
            plist_candidates = [p for p in files
                if p.startswith("Payload/") and p.endswith(".app/Info.plist")]
        if len(plist_candidates) != 1:
            raise ValueError("Expected one iOS application")
        plist_path = plist_candidates[0]
        info = plistlib.loads(archive.read(plist_path))
        if info.get("CFBundleDisplayName") != display_name:
            raise ValueError("App display name does not match release target")
        executable = info.get("CFBundleExecutable")
        if not executable or "/" in executable or "\\" in executable:
            raise ValueError("Invalid iOS executable name")
        binary_name = plist_path.rsplit("/", 1)[0] + "/" + executable
        if binary_name not in files:
            raise ValueError("Missing main executable")
        with archive.open(binary_name) as source:
            magic = source.read(4)
        if magic not in (
            b"\xcf\xfa\xed\xfe", b"\xfe\xed\xfa\xcf",
            b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca",
            b"\xca\xfe\xba\xbf", b"\xbf\xba\xfe\xca",
        ):
            raise ValueError("Main executable is not Mach-O")
        if any(part.endswith(".3105") for part in files):
            raise ValueError("Unprotected package embedded in IPA")
        debug_markers = (".dSYM/", ".bcsymbolmap", ".profraw", ".gcda", ".gcno", ".xccheckout", ".xcuserstate", ".dwarf")
        if any(any(marker in name for marker in debug_markers) or "/.git/" in name or "/DerivedData/" in name for name in files):
            raise ValueError("Development/debug artifact embedded in IPA")
        if any(info.filename.startswith("/") or "../" in info.filename
               or (info.external_attr >> 16) & 0o170000 == 0o120000
               for info in archive.infolist()):
            raise ValueError("Unsafe archive entry")
        binary_hash = hashlib.sha256(archive.read(binary_name)).hexdigest()
    return {
        "schema": 1,
        "display_name": display_name,
        "bundle_id": str(info.get("CFBundleIdentifier", "")),
        "executable_sha256": binary_hash,
        "ipa_sha256": sha256_file(ipa),
        "ipa_bytes": ipa.stat().st_size,
        "commit": os.environ.get("CM_COMMIT", "unavailable")[:64],
        "apple_signature_verified": False,
        "signature_note": "Unsigned IPA: authenticity must be established by a trusted signed distribution.",
        "built_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
    }


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--ipa", type=pathlib.Path, required=True)
    parser.add_argument("--display-name", default="X TERMINIO")
    parser.add_argument("--output", type=pathlib.Path)
    parser.add_argument("--verify", type=pathlib.Path)
    args = parser.parse_args()
    report = inspect(args.ipa, args.display_name)
    if args.verify:
        expected = json.loads(args.verify.read_text())
        if any(report[name] != expected[name] for name in
               ("ipa_sha256", "executable_sha256", "ipa_bytes", "bundle_id")):
            raise ValueError("Released IPA differs from trusted manifest")
        print("Release IPA digest matches trusted manifest")
        return
    if not args.output:
        parser.error("Provide --output or --verify")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    print("Release integrity manifest generated:", args.output)


if __name__ == "__main__":
    main()
