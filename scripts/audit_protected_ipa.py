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

# Reject any game-container prefix or concrete randomized game filename.
RAW_PATTERNS = (
    re.compile(rb"Documents/contentcache/", re.IGNORECASE),
    re.compile(rb"(?:assetindexer|shaders|optionalmap_pony)\.[A-Za-z0-9~_+\-=]{12,}", re.IGNORECASE),
)
# Server credentials and private signing material must NEVER be compiled into
# the distributed iOS application. URLs remain public connection metadata.
# These internal implementation labels must be absent from compiled Release.
# Public iOS metadata and network destinations cannot be made secret.
DESCRIPTIVE_CLIENT_MARKERS = (
    b"VM_STORE_LICENSE_URL",
    b"VM_STORE_PATCH_API_URL",
    b"GREEG_3105_PATCH_API_URL",
    b"PatchProjectStore",
    b"PatchWorkspaceService",
    b"com.vmstore.private-patch-metadata.",
    b"vm-store-keys.onrender.com/api/validate",
    b"greeg-3105-private-patches-v2.onrender.com",
    b"catalgo-de-itunes.onrender.com",
    b"client-private-key.p256",
    b"catalogo_ropa.json",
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
CLIENT_MARKER_PATTERNS = tuple(re.compile(re.escape(marker), re.IGNORECASE) for marker in DESCRIPTIVE_CLIENT_MARKERS)

# Stable file signature for this encrypted package format. Reject it even
# when a package has been renamed to a generic extension.
PRIVATE_PACKAGE_SIGNATURES = (b"G3105AESG1",)
FORBIDDEN_PACKAGE_DIRECTORIES = {
    "protectedpackages",
    "drtencryptedshortcutpackages",
    "drtprivateshortcutpackages",
}
def _utf16_filename_pattern(prefix: bytes, little_endian: bool) -> re.Pattern[bytes]:
    encoded_prefix = b"".join(
        bytes((byte, 0)) if little_endian else bytes((0, byte))
        for byte in prefix
    )
    encoded_suffix = rb"(?:[A-Za-z0-9~_+\-=]\x00){12,}" if little_endian else rb"(?:\x00[A-Za-z0-9~_+\-=]){12,}"
    return re.compile(encoded_prefix + encoded_suffix, re.IGNORECASE)


# Reject UTF-16 encoded game-container prefixes as well as filename patterns.
UTF16_PATTERNS = (
    re.compile("Documents/contentcache/".encode("utf-16le"), re.IGNORECASE),
    re.compile("Documents/contentcache/".encode("utf-16be"), re.IGNORECASE),
    *(
        _utf16_filename_pattern(prefix, little_endian)
        for prefix in (b"assetindexer.", b"shaders.", b"optionalmap_pony.")
        for little_endian in (True, False)
    ),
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
    for path in app.rglob("*"):
        if path.is_symlink():
            violations.append("Unexpected symlink inside IPA payload")
            continue
        relative = path.relative_to(app)
        if path.is_dir() and path.name.lower() in FORBIDDEN_PACKAGE_DIRECTORIES:
            violations.append(f"Private package container found in IPA: {relative}")
            continue
        if not path.is_file():
            continue
        relative_lower = relative.as_posix().lower()
        if any(part.lower() in FORBIDDEN_PACKAGE_DIRECTORIES for part in relative.parts):
            violations.append(f"Private package container found in IPA: {relative}")
            continue
        if any(part.lower() == "alokmodel" for part in relative.parts) or "catalogo_ropa.json" in relative_lower:
            violations.append(f"Local outfit catalog/resource bundle found in IPA: {relative}")
            continue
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
                package_signature = next(
                    (marker for marker in PRIVATE_PACKAGE_SIGNATURES if marker in buffer),
                    None,
                )
                if package_signature is not None:
                    violations.append(
                        f"Encrypted private 3105 package signature found in {relative}: "
                        f"{package_signature.decode('ascii')}"
                    )
                    break
                client_match = next(
                    (marker for marker in DESCRIPTIVE_CLIENT_MARKERS
                     if marker.lower() in buffer.lower()),
                    None,
                )
                if client_match is not None:
                    violations.append(
                        f"Descriptive internal identifier found in {relative}: "
                        f"{client_match.decode('utf-8', errors='replace')}"
                    )
                    break
                secret_match = next(
                    (marker for marker in SERVER_SECRET_MARKERS
                     if marker.lower() in buffer.lower()),
                    None,
                )
                if secret_match is not None:
                    violations.append(
                        f"Server-only credential marker present in {relative}: "
                        f"{secret_match.decode('utf-8', errors='replace')}"
                    )
                    break
                raw_match = next(
                    (match for pattern in RAW_PATTERNS + UTF16_PATTERNS
                     if (match := pattern.search(buffer)) is not None),
                    None,
                )
                if raw_match is not None:
                    marker = raw_match.group(0).decode("utf-8", errors="replace")
                    violations.append(
                        f"Protected game-path marker found in {relative}: {marker!r}"
                    )
                    break
                previous = buffer[-4096:]
    return violations


def audit(app: Path) -> None:
    violations = scan(app)
    if violations:
        for problem in violations:
            print(f"SECURITY AUDIT FAILED: {problem}")
        raise ValueError("Protected IPA contains forbidden local metadata; refusing to package.")
    print("Protected IPA audit passed: no private package folders, encrypted 3105 signatures, game paths, outfit catalog or loose .3105 files found.")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", type=Path, required=True)
    args = parser.parse_args()
    audit(args.app)


if __name__ == "__main__":
    main()
