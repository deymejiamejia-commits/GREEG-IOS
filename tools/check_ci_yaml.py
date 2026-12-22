#!/usr/bin/env python3
"""Validate the CI pipelines.

A broken YAML stops every build before it starts, and a broken shell block
fails halfway through packaging. Both are checked here so they are caught
before the commit reaches the runner.
"""
from __future__ import annotations

import subprocess
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
FILES = ["codemagic.yaml", ".github/workflows/build-3105-ipa.yml"]


def script_blocks(data, key_names=("script", "run")):
    """Every shell block of the pipeline, in document order."""
    found = []

    def walk(node):
        if isinstance(node, dict):
            for key, value in node.items():
                if key in key_names and isinstance(value, str):
                    found.append(value)
                else:
                    walk(value)
        elif isinstance(node, list):
            for item in node:
                walk(item)

    walk(data)
    return found


def main() -> int:
    failures = []
    for rel in FILES:
        path = ROOT / rel
        if not path.exists():
            failures.append("%s: missing" % rel)
            continue
        try:
            data = yaml.safe_load(path.read_text(encoding="utf-8"))
        except Exception as exc:
            failures.append("%s: invalid YAML: %s" % (rel, str(exc)[:160]))
            continue
        print("  ok   %s: YAML parses" % rel)

        blocks = script_blocks(data)
        for index, block in enumerate(blocks, start=1):
            result = subprocess.run(
                ["bash", "-n"], input=block, capture_output=True, text=True
            )
            if result.returncode != 0:
                failures.append(
                    "%s: script block %d is not valid shell: %s"
                    % (rel, index, result.stderr.strip()[:160])
                )
        print("  ok   %s: %d shell blocks parse" % (rel, len(blocks)))

    for failure in failures:
        print("  FAIL " + failure)
    if failures:
        return 1
    print("both CI pipelines are valid")
    return 0


if __name__ == "__main__":
    sys.exit(main())
