#!/usr/bin/env python3
"""Verify the Xcode project references resolve to real files."""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PBX = ROOT / "ThreeOneOSFive.xcodeproj" / "project.pbxproj"
text = PBX.read_text(encoding="utf-8")
errors = []

build_files = {m[0]: (m[1], m[2]) for m in re.findall(
    r"([0-9A-Za-z]+) /\* ([^*]+?) in Sources \*/ = \{isa = PBXBuildFile; fileRef = ([0-9A-Za-z]+); \};",
    text)}
refs = {m[0]: (m[1], m[2]) for m in re.findall(
    r"([0-9A-Za-z]+) /\* ([^*]+?) \*/ = \{isa = PBXFileReference;[^}]*?path = ([^;]+);",
    text)}

for build_id, (name, ref_id) in build_files.items():
    if ref_id not in refs:
        errors.append("build file %s (%s) -> missing file ref %s" % (build_id, name, ref_id))

phase = re.search(r"isa = PBXSourcesBuildPhase;.*?files = \((.*?)\);", text, re.S)
if not phase:
    errors.append("no sources build phase")
else:
    ids = re.findall(r"([0-9A-Za-z]+)", phase.group(1))
    for build_id in ids:
        if build_id not in build_files:
            errors.append("sources phase -> unknown build file %s" % build_id)
    # A build file that is declared but never listed in the phase is never
    # compiled, so the symbols of that file are missing when the app links.
    for build_id, (name, ref_id) in build_files.items():
        if build_id not in ids:
            errors.append(
                "%s (%s) is declared but not compiled in the sources phase"
                % (build_id, name))
    for required in ("HD000001", "HD000002", "HD100001", "HD200001"):
        if required not in ids:
            errors.append("%s is not compiled" % required)
    print("sources phase entries: %d" % len(ids))
    for required in ("HD000001", "HD000002", "HD100001", "HD200001"):
        print("  %s -> %s" % (required, build_files.get(required, ("?",))[0]))

# Groups must reference the new file refs.
for group_marker in ("HD000003 /* Hotd0gShim.m */", "HD000005 /* Hotd0gShim.h */",
                     "HD000004 /* FFHotd0g.m */", "HD000006 /* FFHotd0g.h */"):
    if text.count(group_marker) < 2:
        errors.append("%s is not in a group children list" % group_marker)

expected = {
    "Hotd0gShim.m": ROOT / "ThreeOneOSFive" / "Hotd0gShim.m",
    "Hotd0gShim.h": ROOT / "ThreeOneOSFive" / "Hotd0gShim.h",
    "FFHotd0g.m": ROOT / "ThreeOneOSFive" / "exploit" / "FFHotd0g.m",
    "FFHotd0g.h": ROOT / "ThreeOneOSFive" / "exploit" / "FFHotd0g.h",
}
for name, path in expected.items():
    if not path.exists():
        errors.append("missing on disk: %s" % path)
    else:
        print("  ok %s" % path.relative_to(ROOT))

if errors:
    for error in errors:
        print("ERROR " + error)
    sys.exit(1)
print("pbxproj integrity ok")
