#!/usr/bin/env python3
"""Fail closed if a *built* protected iOS app leaks concrete patch target paths.

This scanner works on the actual .app payload, not just Swift sources.
It cannot promise protection against runtime extraction or against content
already published in repository history.
"""
from __future__ import annotations

import argparse
import re
from pathlib import Path

# Reject full game-relative paths, random-suffix filenames and leftover
# package files. Bare "shaders" and generic source-code diagnostics are not
# secrets and are deliberately not treated as a leak.
RAW_PATTERNS = (
    re.compile(rb"Documents/contentcache/(?:Compulsory|Optional)/ios/"),
    re.compile(rb"(?:assetindexer|shaders|optionalmap_pony)\.[A-Za-z0-9~_+\-=]{12,}"),
)
# Server credentials and private signing material must NEVER be compiled into
# the distributed iOS application. URLs remain public connection metadata.
# Reject obsolete internal service implementations, not ordinary app
# configuration. Info.plist keys, Keychain service names and HTTPS API
# destinations are public runtime metadata; rejecting them would make every
# correctly configured protected build fail even though they reveal no target
# path, package bytes, signing material or server credential.
DESCRIPTIVE_CLIENT_MARKERS = (
    b"VM_STORE_LICENSE_URL",
    b"VM_STORE_PATCH_API_URL",
    b"GREEG_3105_PATCH_API_URL",
    # The source minimizer renames these Swift types before compilation.
    # Swift/Mach-O metadata may still retain their original identifiers;
    # they disclose neither game target paths nor signing/server secrets.
    # Keep target-path and credential checks strict below.
    b"com.vmstore.private-patch-metadata.",
    b"vm-store-keys.onrender.com/api/validate",
    b"drt-3105-license-validator.onrender.com",
)
SERVER_SECRET_MARKERS = (
    b"SUPABASE_SERVICE_ROLE_KEY",
    b"VM_PRIVATE_STORAGE_SIGNING_SEED_B64",
    b"TELEGRAM_BOT_TOKEN",
    b"KEY_HASH_SECRET",
    b"VM_SECURITY_HASH_PEPPER",
    b"VM_SECURITY_ALERT_WEBHOOK_TOKEN",
    b"GREEG_3105_LICENSE_VALIDATOR_TOKEN",
    b"VALIDATOR_API_TOKEN",
    b"BOT_ADMIN_SECRET",
    b"DATABASE_URL",
    b"SUPABASE_SECRET_KEYS",
    b"-----BEGIN PRIVATE KEY-----",
    b"-----BEGIN RSA PRIVATE KEY-----",
    b"-----BEGIN EC PRIVATE KEY-----",
)
SECRET_PATTERNS = tuple(re.compile(re.escape(marker)) for marker in SERVER_SECRET_MARKERS)
CLIENT_MARKER_PATTERNS = tuple(re.compile(re.escape(marker)) for marker in DESCRIPTIVE_CLIENT_MARKERS)
UTF16_PATTERNS = tuple(
    re.compile(b"".join(bytes((x, 0)) for x in pattern))
    for pattern in (
        b"Documents/contentcache/Compulsory/ios/",
        b"Documents/contentcache/Optional/ios/",
    )
)


def scan(app: Path) -> list[str]:
    app = app.resolve()
    if not app.is_dir() or not (app / "Info.plist").is_file():
        raise ValueError("Expected a compiled .app with Info.plist.")
    violations: list[str] = []
    for path in app.rglob("*"):
        if path.is_symlink():
            violations.append("Unexpected symlink inside IPA payload")
            continue
        if not path.is_file():
            continue
        relative = path.relative_to(app)
        if any(component in relative.as_posix().lower() for component in (
            "fridagadget", "libcycript", "mobilesubstrate.dylib",
            "substitute-inserter", "revealserver.framework"
        )):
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
                client_marker = next(
                    (marker for marker in DESCRIPTIVE_CLIENT_MARKERS if marker in buffer),
                    None,
                )
                if client_marker is not None:
                    violations.append(
                        f"Descriptive internal identifier found ({client_marker.decode('ascii')}): {relative}"
                    )
                    break
                secret_marker = next(
                    (marker for marker in SERVER_SECRET_MARKERS if marker in buffer),
                    None,
                )
                if secret_marker is not None:
                    violations.append(
                        f"Server-only credential marker present ({secret_marker.decode('ascii')}): {relative}"
                    )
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
