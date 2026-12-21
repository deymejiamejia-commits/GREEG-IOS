#!/usr/bin/env python3
"""Audit that every switch over SandboxBackend covers all backends.

A new backend case that is not handled in one of these switches is a compile
error in Swift, so this is worth catching before an Xcode build.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
NEEDED = ["kernel", "badQuery", "worseQuery", "hotd0g", "unsupported"]
SWITCH_RE = re.compile(r"switch\s+(SandboxAccess\.)?backend\b")
CASE_LINE_RE = re.compile(r"^\s*case\s+(.*):")
LABEL_RE = re.compile(r"\.(\w+)")


def switches(path):
    lines = path.read_text(errors="ignore").splitlines()
    for index, line in enumerate(lines):
        if not SWITCH_RE.search(line):
            continue
        labels = set()
        depth = 0
        for offset in range(index, min(index + 60, len(lines))):
            current = lines[offset]
            depth += current.count("{") - current.count("}")
            match = CASE_LINE_RE.match(current)
            if match:
                labels.update(LABEL_RE.findall(match.group(1)))
            if offset > index and depth <= 0:
                break
        yield index + 1, labels


def main():
    problems = []
    checked = 0
    for path in sorted(ROOT.rglob("*.swift")):
        if "3105_ios17_18_support" in str(path):
            continue
        for line, labels in switches(path):
            checked += 1
            missing = [name for name in NEEDED if name not in labels]
            relative = path.relative_to(ROOT)
            if missing:
                problems.append("%s:%d misses %s" % (relative, line, ", ".join(missing)))
            else:
                print("  ok   %s:%d" % (relative, line))
    if problems:
        for problem in problems:
            print("  FAIL " + problem)
        print("%d switch(es) are not exhaustive" % len(problems))
        return 1
    print("all %d switch statements over SandboxBackend are exhaustive" % checked)
    return 0


if __name__ == "__main__":
    sys.exit(main())
