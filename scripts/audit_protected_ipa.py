#!/usr/bin/env python3
"""Fail closed if a *built* protected iOS app leaks concrete patch target paths.

This scanner works on the actual .app payload, not just Swift sources.
It cannot promise protection against runtime extraction or against content
already published in repository history.
"""
from __future__ import annotations

import argparse
import plistlib
import re
from pathlib import Path

# Reject full game-relative paths, random-suffix filenames and leftover
# package files. Bare "shaders" and generic source-code diagnostics are not
# secrets and are deliberately not treated as a leak.
RAW_PATTERNS = (
    re.compile(rb"Documents/contentcache/(?:Compulsory|Optional)/ios/", re.IGNORECASE),
    re.compile(rb"(?:assetindexer|shaders|optionalmap_pony)\.[A-Za-z0-9~_+\-=]{12,}", re.IGNORECASE),
)
# Server credentials and private signing material must NEVER be compiled into
# the distributed iOS application. URLs remain public connection metadata.
# Internal implementation labels that expose private architecture must be absent from compiled Release.
# The Keychain service namespace com.vmstore.private-patch-metadata.<app-id> is intentionally
# retained: it is a non-secret local storage namespace required by the app, not a path or credential.
# Public iOS metadata and network destinations cannot be made secret.
DESCRIPTIVE_CLIENT_MARKERS = (
    b"VM_STORE_LICENSE_URL",
    b"VM_STORE_PATCH_API_URL",
    b"GREEG_3105_PATCH_API_URL",
    b"PatchProjectStore",
    b"PatchWorkspaceService",
    b"vm-store-keys.onrender.com/api/validate",
    b"greeg-3105-private-patches-v2.onrender.com",
    b"96bcec06264976f37460779acf28c5a7cfe8a3c0aae11a8ffcee05c0bddf08c6",
    b"69729b8e15a86efc177a57afb7171dfc64add28c2fca8cf1507e34453ccb1470",
    b"d947432abde7b7fa90fc2e6b59101b1280e0e1c7e4e40fa3c6887fff57a7f4cf",
    b"8d25cd97229dbf70356bda4eb3cc734031e24cf00fafcfd32dc76eb5841c7ea8",
    b"34d8a73ee208d9bcdb0d956520934b4e40e69482596e8b6f73c8426b010a6f48",
    b"349dfa4058c5e263123b398ae795573c4e1313c83fe68f93556cd5e8031b3c7d",
)
SERVER_SECRET_MARKERS = (
    b"SUPABASE_SERVICE_ROLE_KEY",
    b"VM_PRIVATE_STORAGE_SIGNING_SEED_B64",
    b"TELEGRAM_BOT_TOKEN",
    b"KEY_HASH_SECRET",
    b"VM_SECURITY_HASH_PEPPER",
    b"VM_SECURITY_ALERT_WEBHOOK_TOKEN",
    b"-----BEGIN PRIVATE KEY-----",
    b"-----BEGIN ENCRYPTED PRIVATE KEY-----",
    b"-----BEGIN RSA PRIVATE KEY-----",
    b"-----BEGIN EC PRIVATE KEY-----",
    b"-----BEGIN OPENSSH PRIVATE KEY-----",
)
SECRET_PATTERNS = tuple(re.compile(re.escape(marker), re.IGNORECASE) for marker in SERVER_SECRET_MARKERS)
# Keep this app's required Keychain namespace, but reject namespaces owned by
# other app targets (including 3106) if they leak into the 3105 binary.
CLIENT_MARKER_PATTERNS = (
    tuple(re.compile(re.escape(marker), re.IGNORECASE) for marker in DESCRIPTIVE_CLIENT_MARKERS)
    + (re.compile(rb"com\.vmstore\.private-patch-metadata\.(?!3105(?:\D|$))[A-Za-z0-9._-]+", re.IGNORECASE),)
)
_PATH_MARKERS = (
    b"Documents/contentcache/Compulsory/ios/",
    b"Documents/contentcache/Optional/ios/",
)
UTF16_PATTERNS = tuple(
    re.compile(encoded, re.IGNORECASE)
    for marker in _PATH_MARKERS
    for encoded in (
        b"".join(bytes((byte, 0)) for byte in marker),
        b"".join(bytes((0, byte)) for byte in marker),
    )
)
INSTRUMENTATION_MARKERS = (
    "fridagadget", "libcycript", "mobilesubstrate.dylib",
    "substitute-inserter", "revealserver.framework", "ellekit",
    "libhooker",
)


def scan(app: Path) -> list[str]:
    app = app.resolve()
    if not app.is_dir() or not (app / "Info.plist").is_file():
        raise ValueError("Expected a compiled .app with Info.plist.")
    violations: list[str] = []
    try:
        with (app / "Info.plist").open("rb") as info_file:
            info = plistlib.load(info_file)
        if info.get("UIFileSharingEnabled") is True:
            violations.append("User-visible app document file sharing is enabled")
    except (OSError, plistlib.InvalidFileException, ValueError):
        violations.append("Compiled Info.plist could not be validated")
    for path in app.rglob("*"):
        if path.is_symlink():
            violations.append("Unexpected symlink inside IPA payload")
            continue
        if not path.is_file():
            continue
        relative = path.relative_to(app)
        relative_lower = relative.as_posix().lower()
        if any(marker in relative_lower for marker in INSTRUMENTATION_MARKERS):
            violations.append(f"Unexpected instrumentation library: {relative}")
            continue
        if path.suffix.lower() == ".3105":
            violations.append(f"Unprotected .3105 file: {relative}")
            continue

        # Chunked binary search handles executables, frameworks and Assets.car
        # without loading a potentially large model/video into RAM.
        with path.open("rb") as handle:
            previous = b""
            while True:
                part = handle.read(1024 * 1024)
                if not part:
                    break
                buffer = previous + part
                if any(pattern.search(buffer) for pattern in CLIENT_MARKER_PATTERNS):
                    violations.append(f"Descriptive internal identifier found: {relative}")
                    break
                if any(pattern.search(buffer) for pattern in SECRET_PATTERNS):
                    violations.append(f"Server-only credential marker present: {relative}")
                    break
                if any(pattern.search(buffer) for pattern in RAW_PATTERNS + UTF16_PATTERNS):
                    violations.append(f"Embedded game target literal: {relative}")
                    break
                previous = buffer[-4096:]
    return violations


def audit(app: Path) -> None:
    violations = scan(app)
    if violations:
        for problem in violations:
            print(f"SECURITY AUDIT FAILED: {problem}")
        raise ValueError("Protected IPA contains target-path evidence; refusing to package.")
    print("Protected IPA audit passed: no full target paths or loose .3105 files found.")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", type=Path, required=True)
    args = parser.parse_args()
    audit(args.app)


if __name__ == "__main__":
    main()
