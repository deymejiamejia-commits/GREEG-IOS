#!/usr/bin/env python3
"""Check that every switch over a Swift enum covers all of its cases."""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SWIFT = sorted(ROOT.rglob("*.swift"))

ENUM_RE = re.compile(r"^\s*(?:public |private |fileprivate |internal )?"
                     r"(?:indirect )?enum\s+([A-Za-z_][A-Za-z0-9_]*)")
ENUM_CASE_RE = re.compile(r"^\s*case\s+([A-Za-z_][A-Za-z0-9_]*)")
SWITCH_RE = re.compile(r"^\s*switch\s+([A-Za-z_][A-Za-z0-9_]*)\s*\{")
SWITCH_CASE_RE = re.compile(r"^\s*case\s+(\.[A-Za-z_][A-Za-z0-9_]*)")
CAST_RE = re.compile(r"as\??\s*([A-Za-z_][A-Za-z0-9_]*)")
ANNOT_RE = re.compile(r"\blet\s+([A-Za-z_][A-Za-z0-9_]*)\s*:\s*([A-Za-z_][A-Za-z0-9_]*)")


def source_files():
    return [path for path in SWIFT if "3105_ios17_18_support" not in str(path)]


def enum_cases():
    cases = {}
    for path in source_files():
        lines = path.read_text(errors="ignore").splitlines()
        index = 0
        while index < len(lines):
            match = ENUM_RE.match(lines[index])
            if not match:
                index += 1
                continue
            name = match.group(1)
            found = set()
            depth = 0
            cursor = index
            while cursor < len(lines):
                line = lines[cursor]
                depth += line.count("{") - line.count("}")
                case = ENUM_CASE_RE.match(line)
                if case:
                    found.add(case.group(1))
                if cursor > index and depth <= 0:
                    break
                cursor += 1
            if found:
                cases.setdefault(name, set()).update(found)
            index = cursor + 1
    return cases


def resolve_type(lines, index, name):
    """Find the enum a switched variable holds, from the lines above it."""
    for offset in range(index - 1, max(index - 12, -1), -1):
        line = lines[offset]
        if not re.search(r"\b%s\b" % re.escape(name), line):
            continue
        cast = CAST_RE.search(line)
        if cast:
            return cast.group(1)
        annotation = ANNOT_RE.search(line)
        if annotation and annotation.group(1) == name:
            return annotation.group(2)
    return None


def switches():
    for path in source_files():
        lines = path.read_text(errors="ignore").splitlines()
        for index, line in enumerate(lines):
            match = SWITCH_RE.match(line)
            if not match:
                continue
            name = match.group(1)
            labels = set()
            has_default = False
            depth = 0
            cursor = index
            while cursor < len(lines):
                current = lines[cursor]
                depth += current.count("{") - current.count("}")
                if SWITCH_CASE_RE.match(current):
                    # "case .a, .b, .c:" carries several labels on one line.
                    head = current.split(":", 1)[0]
                    labels.update(re.findall(r"\.([A-Za-z_][A-Za-z0-9_]*)", head))
                if current.strip().startswith("default:"):
                    has_default = True
                if cursor > index and depth <= 0:
                    break
                cursor += 1
            yield path, index + 1, name, labels, has_default, resolve_type(lines, index, name)


def main():
    cases = enum_cases()
    failures = []
    checked = 0
    for path, line, name, labels, has_default, enum_name in switches():
        if not enum_name or enum_name not in cases:
            continue
        if has_default:
            continue
        checked += 1
        missing = sorted(cases[enum_name] - labels)
        if missing:
            failures.append("%s:%d switch %s misses %s"
                            % (path.relative_to(ROOT), line, enum_name, ", ".join(missing)))
    for failure in failures:
        print("  FAIL " + failure)
    if failures:
        print("%d switch(es) not exhaustive" % len(failures))
        return 1
    print("all %d switches over known enums are exhaustive" % checked)
    return 0


if __name__ == "__main__":
    sys.exit(main())
