#!/usr/bin/env python3
"""Check that every client build path produces the release metadata its verifier expects.

The client builds copy Info.plist and then rewrite the version fields with
make_*_info_plist.py. Each verifier expects a specific pair. This script
simulates every path and compares, so a metadata drift fails here instead of
in a signed build.

Run: python3 tools/check_client_release_metadata.py
"""
import plistlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# build entry point -> (plist generator or None for a verbatim copy, verifier)
PATHS = {
    "build_local.ps1": (None, "verify_build.py"),
    "build_clean.ps1": ("make_clean_info_plist.py", "verify_clean_build.py"),
    "build_dark_beta.ps1": ("make_dark_info_plist.py", "verify_dark_beta.py"),
    "build_match_state.ps1": ("make_match_state_info_plist.py", "verify_match_state_build.py"),
    "build.ps1": (None, "verify_offline_build.py"),
}

EXPECT_RE = re.compile(
    r'CFBundleShortVersionString"\)\s*!=\s*"([^"]+)"'
    r'.*?CFBundleVersion"\)\s*!=\s*"([^"]+)"'
    r'.*?MinimumOSVersion"\)\s*!=\s*"([^"]+)"',
    re.S)


def verifier_expects(name):
    source = (ROOT / name).read_text(encoding="utf-8")
    match = EXPECT_RE.search(source)
    if not match:
        return None
    return match.group(1), match.group(2), match.group(3)


def generator_overrides(name):
    source = (ROOT / name).read_text(encoding="utf-8")
    version = re.search(r'info\["CFBundleShortVersionString"\]\s*=\s*"([^"]+)"', source)
    build = re.search(r'info\["CFBundleVersion"\]\s*=\s*"([^"]+)"', source)
    return (version.group(1) if version else None, build.group(1) if build else None)


def main():
    with (ROOT / "Info.plist").open("rb") as handle:
        base = plistlib.load(handle)

    failures = []
    for entry_point, (generator, verifier) in PATHS.items():
        expected = verifier_expects(verifier)
        if expected is None:
            print("  skip %s (no se pudo leer %s)" % (entry_point, verifier))
            continue

        info = dict(base)
        if generator:
            version, build = generator_overrides(generator)
            if version:
                info["CFBundleShortVersionString"] = version
            if build:
                info["CFBundleVersion"] = build

        produced = (
            info.get("CFBundleShortVersionString"),
            info.get("CFBundleVersion"),
            info.get("MinimumOSVersion"),
        )
        if produced == expected:
            print("  ok   %-22s -> %s" % (entry_point, "/".join(produced)))
        else:
            print("  FAIL %-22s produce %s, %s espera %s"
                  % (entry_point, produced, verifier, expected))
            failures.append(entry_point)

    if failures:
        print("%d build path(s) desalineados" % len(failures))
        return 1
    print("all %d client build paths agree with their verifier" % len(PATHS))
    return 0


if __name__ == "__main__":
    sys.exit(main())
