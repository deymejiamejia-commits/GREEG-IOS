#!/usr/bin/env python3
"""Compute the canonical build digest of a built .app.

The app computes the same value at runtime (AppBuildIntegrity.swift) and
sends it with every attested request. The server compares both with the
digest published for the released build, so a patched app is refused even
when the license key is valid.

Usage:
    python3 scripts/app_build_digest.py path/to/3105.app
"""
from __future__ import annotations

import hashlib
import pathlib
import sys


def text_segment_digest(path: pathlib.Path) -> str | None:
    try:
        import lief
    except ImportError:
        return None
    binary = lief.parse(str(path))
    if binary is None:
        return None
    segment = binary.get_segment("__TEXT")
    if segment is None:
        return None
    return hashlib.sha256(bytes(segment.content)).hexdigest()


def sha256_file(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def canonical_digest(app: pathlib.Path) -> str | None:
    app = app.resolve()
    if not app.is_dir():
        raise SystemExit("not an app bundle: %s" % app)

    entries: list[str] = []

    executable = app / app.stem
    if executable.exists():
        digest = text_segment_digest(executable)
        entries.append("%s\n%s\n" % (executable.name, digest or "none"))

    for directory in ("Frameworks", "PlugIns"):
        base = app / "Contents" / directory
        if not base.is_dir():
            continue
        for item in sorted(base.iterdir(), key=lambda entry: entry.name):
            if item.is_dir():
                binary = item / item.name
                if binary.exists():
                    digest = text_segment_digest(binary)
                    # Same relative form as the app computes at runtime.
                    entries.append("%s\n%s\n"
                                   % (binary.relative_to(app), digest or "none"))
            elif item.suffix == ".dylib":
                digest = text_segment_digest(item)
                entries.append("%s\n%s\n"
                               % (item.relative_to(app), digest or "none"))

    info = app / "Info.plist"
    if info.exists():
        entries.append("Info.plist\n%s\n" % sha256_file(info))

    canonical = "".join(sorted(entries))
    return hashlib.sha256(canonical.encode("utf-8")).hexdigest()


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    digest = canonical_digest(pathlib.Path(sys.argv[1]))
    if digest is None:
        print("could not compute the build digest")
        return 1
    print(digest)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
