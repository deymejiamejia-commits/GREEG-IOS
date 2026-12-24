#!/usr/bin/env python3
"""Validate the CI pipelines.

A broken YAML stops every build before it starts, and a broken shell block
fails halfway through packaging. Both are checked here so they are caught
before the commit reaches the runner.

The pipelines run on macOS, where the system Python has no PyYAML and the
setup-python interpreter of GitHub Actions does not ship it either. The
checker therefore loads the YAML with the strict reader in
tools/ci_yaml_reader.py instead of a third-party package, so the same
result is obtained on every machine, without installing anything.
"""
from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from ci_yaml_reader import YamlSubsetError, load_yaml  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
FILES = ["codemagic.yaml", ".github/workflows/build-3105-ipa.yml",
         ".github/workflows/retry-3105-ipa.yml"]
# The pattern that selects the test file of a unittest run.
TEST_PATTERN = re.compile(r"-p '([^']+\.py)'")
LOCAL_BUILD = ROOT / "scripts" / "build_ipa_local.sh"
PIPELINE = ROOT / ".github" / "workflows" / "build-3105-ipa.yml"
DOWNLOADER = ROOT / "scripts" / "get_ipa.ps1"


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


def requested_tests(blocks):
    """Every test file that the pipeline asks the runner to execute."""
    names = []
    for block in blocks:
        names.extend(TEST_PATTERN.findall(block))
    return names


def missing_tests(blocks):
    """The test files that the pipeline asks for and that do not exist."""
    missing = []
    for name in requested_tests(blocks):
        if not (ROOT / "tests" / name).is_file():
            missing.append(name)
    return missing


def local_build_drift():
    """The local build must compile the same app the pipeline compiles.

    A developer who builds the IPA on their own Mac has to get the same
    project, scheme, configuration and delivery host as the runner, or the
    IPA is not the one the release was tested with.
    """
    if not LOCAL_BUILD.is_file():
        return ["the local build script is missing"]
    body = LOCAL_BUILD.read_text(encoding="utf-8")
    pipeline = PIPELINE.read_text(encoding="utf-8")
    problems = []
    values = {}
    for line in pipeline.splitlines():
        stripped = line.strip()
        for key in ("XCODE_PROJECT", "XCODE_SCHEME", "GREEG_3105_PATCH_API_URL"):
            if stripped.startswith(key + ":"):
                values[key] = stripped.split(":", 1)[1].strip().strip(chr(34))
    for key, value in values.items():
        if value not in body:
            problems.append("it does not use %s=%s" % (key, value))
    for needle in ("-configuration Release", "-sdk iphoneos", "CODE_SIGNING_ALLOWED=NO"):
        if needle not in body:
            problems.append("it does not use " + needle)
    return problems


def downloader_drift():
    """The Windows downloader has to ask for the artifact the pipeline publishes."""
    if not DOWNLOADER.is_file():
        return ["the Windows downloader is missing"]
    body = DOWNLOADER.read_text(encoding="utf-8")
    pipeline = PIPELINE.read_text(encoding="utf-8")
    problems = []
    for line in pipeline.splitlines():
        stripped = line.strip()
        if stripped.startswith("name: Nexus-Hub"):
            name = stripped.split(":", 1)[1].strip()
            if name not in body:
                problems.append("it does not ask for the artifact " + name)
    if "actions/artifacts" not in body:
        problems.append("it does not download the artifact")
    return problems


def main() -> int:
    failures = []
    # The pipeline files are checked by default; other paths can be passed to
    # validate a copy of a pipeline without touching the repository.
    if len(sys.argv) > 1:
        targets = [(arg, Path(arg)) for arg in sys.argv[1:]]
    else:
        targets = [(rel, ROOT / rel) for rel in FILES]
    for rel, path in targets:
        if not path.exists():
            failures.append("%s: missing" % rel)
            continue
        try:
            data = load_yaml(path.read_text(encoding="utf-8"))
        except YamlSubsetError as exc:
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

        # A pipeline that asks for a test that does not exist fails on the
        # runner with an empty test run. The tests of the repository are
        # checked here instead.
        if rel in FILES:
            for name in missing_tests(blocks):
                failures.append(
                    "%s: the pipeline asks for a test that does not exist: %s"
                    % (rel, name))
        if rel == FILES[1]:
            for problem in local_build_drift():
                failures.append("scripts/build_ipa_local.sh: " + problem)
            for problem in downloader_drift():
                failures.append("scripts/get_ipa.ps1: " + problem)

    for failure in failures:
        print("  FAIL " + failure)
    if failures:
        return 1
    print("both CI pipelines are valid")
    return 0


if __name__ == "__main__":
    sys.exit(main())
