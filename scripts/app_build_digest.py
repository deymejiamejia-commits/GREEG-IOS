#!/usr/bin/env python3
"""Compute the canonical build digest of a built .app.

The app computes the same value at runtime (AppBuildIntegrity.swift) and
sends it with every attested request. The server compares both with the
digest published for the released build, so a patched app is refused even
when the license key is valid.

The Mach-O reader is implemented here instead of relying on lief: the build
machine has no third-party package available, and the published digest has
to be exactly the value the app computes on the device.

Usage:
    python3 scripts/app_build_digest.py path/to/3105.app
"""
from __future__ import annotations

import hashlib
import pathlib
import struct
import sys

MH_MAGIC_64 = 0xFEEDFACF
LC_SEGMENT_64 = 0x19
MACH_HEADER_SIZE = 32


def text_segment_digest(path: pathlib.Path) -> str | None:
    """SHA-256 of the __TEXT segment of a 64 bit Mach-O file."""
    try:
        data = path.read_bytes()
    except OSError:
        return None
    if len(data) <= MACH_HEADER_SIZE:
        return None
    magic, = struct.unpack_from("<I", data, 0)
    if magic != MH_MAGIC_64:
        return None
    command_count, = struct.unpack_from("<I", data, 16)
    if command_count <= 0 or command_count >= 4096:
        return None
    cursor = MACH_HEADER_SIZE
    for _ in range(command_count):
        if cursor + 8 > len(data):
            return None
        command, size = struct.unpack_from("<II", data, cursor)
        if size < 8:
            return None
        if command == LC_SEGMENT_64:
            if cursor + 56 > len(data):
                return None
            name = data[cursor + 8:cursor + 24].split(b"\x00", 1)[0]
            file_offset, file_size = struct.unpack_from("<QQ", data, cursor + 40)
            if name == b"__TEXT" and file_size > 0:
                start = file_offset
                end = start + file_size
                if 0 <= start < end <= len(data):
                    return hashlib.sha256(data[start:end]).hexdigest()
        cursor += size
    return None


def sha256_file(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _entries(app: pathlib.Path) -> list[str]:
    """The canonical entries of the bundle: path and digest, one per line."""
    entries: list[str] = []

    def entry(binary: pathlib.Path) -> str:
        digest = text_segment_digest(binary)
        return "%s\n%s\n" % (binary.relative_to(app), digest or "none")

    executable = app / app.stem
    if executable.exists():
        entries.append(entry(executable))

    # iOS bundles are flat; macOS keeps the same folders under Contents.
    for root in (app, app / "Contents"):
        for directory in ("Frameworks", "PlugIns"):
            base = root / directory
            if not base.is_dir():
                continue
            for item in sorted(base.iterdir(), key=lambda entry: entry.name):
                if item.is_dir():
                    binary = item / item.name
                    if binary.exists():
                        entries.append(entry(binary))
                    else:
                        for child in sorted(item.iterdir(), key=lambda child: child.name):
                            entries.append(entry(child))
                else:
                    entries.append(entry(item))

    info = app / "Info.plist"
    if info.exists():
        entries.append("Info.plist\n%s\n" % sha256_file(info))
    return entries


def canonical_digest(app: pathlib.Path) -> str | None:
    app = app.resolve()
    if not app.is_dir():
        raise SystemExit("not an app bundle: %s" % app)
    canonical = "".join(sorted(_entries(app)))
    return hashlib.sha256(canonical.encode("utf-8")).hexdigest()


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    digest = canonical_digest(pathlib.Path(sys.argv[1]))
    if not digest:
        print("ERROR: could not compute the digest", file=sys.stderr)
        return 1
    print(digest)
    return 0


if __name__ == "__main__":
    sys.exit(main())
