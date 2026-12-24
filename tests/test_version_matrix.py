#!/usr/bin/env python3
"""Three-way boundary tests for the iOS version policy.

version-matrix.json is the source of truth. tools/generate_version_matrix.py
turns it into a Swift policy and two C gates. This test proves the three agree
on the boundaries:

  1. the matrix itself,
  2. the generated Swift rules, parsed back out of the generated file,
  3. the generated C gates, compiled and executed here.

Run: python3 tests/test_version_matrix.py
"""

from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MATRIX_PATH = ROOT / "version-matrix.json"
SWIFT_PATH = ROOT / "ThreeOneOSFive" / "helpers" / "SupportPolicy.swift"
C_HEADERS = {
    "worseQuery": ROOT / "FFWorseQueryPolicy.h",
    "hotd0g": ROOT / "FFHotd0gPolicy.h",
}

# major, minor, patch, build, worse_query, hotd0g, hotd0g_experimental, backend
CASES = [
    (15, 0, 0, "19A346", False, True, False, "hotd0g"),
    (16, 0, 0, "20A362", False, True, False, "hotd0g"),
    (16, 7, 5, "20G75", False, True, False, "hotd0g"),
    (17, 0, 0, "21A329", False, True, False, "kernel"),
    (17, 7, 9, "21H219", False, True, False, "kernel"),
    (18, 0, 0, "22A3354", False, True, False, "kernel"),
    (18, 6, 9, "22G91", False, True, False, "kernel"),
    (18, 7, 1, "22H373", False, True, False, "kernel"),
    (18, 7, 2, "22H374", False, True, False, "hotd0g"),
    (18, 8, 0, "22H400", False, True, False, "hotd0g"),
    (26, 0, 0, "23A341", True, False, False, "badQuery"),
    (26, 5, 9, "23F77", True, False, False, "badQuery"),
    (26, 6, 1, "23G83", True, False, False, "badQuery"),
    (26, 6, 2, "23G90", True, False, False, "worseQuery"),
    (26, 7, 2, "23H123", True, False, False, "worseQuery"),
    (26, 7, 3, "23H200", False, False, False, None),
    (26, 8, 0, "23J100", False, False, False, None),
    (27, 0, 0, "24A437", True, False, False, "worseQuery"),
    (27, 1, 0, "24A94425", True, False, False, "worseQuery"),
    (27, 2, 1, "24B156", True, False, False, "worseQuery"),
    (27, 2, 2, "24B200", False, False, True, None),
    (27, 3, 0, "24C5037i", True, True, False, "worseQuery"),
    (27, 3, 0, "24C5049d", False, True, False, "hotd0g"),
    (27, 3, 0, "24C5058a", False, True, False, "hotd0g"),
    (27, 3, 0, "24C69", False, True, False, "hotd0g"),
    (27, 3, 0, "24C100", False, False, False, None),
    (27, 3, 1, "24C5037i", False, False, False, None),
    (27, 4, 0, "24D5036h", False, False, True, None),
    (25, 0, 0, "23A100", False, False, False, None),
    (28, 0, 0, "25A100", False, False, False, None),
]

RULE_RE = re.compile(
    r'Rule\(id: "(?P<id>[^"]+)", tier: \.(?P<tier>\w+), '
    r'backend: (?:\.(?P<backend>\w+)|nil), alsoRuns: \[(?P<also>[^\]]*)\], '
    r'major: (?P<major>\d+),\s*windows: \[(?P<windows>[^\]]*)\], '
    r'buildAllowlist: \[(?P<builds>[^\]]*)\], '
    r'buildStrict: (?P<strict>true|false),\s*'
    r'requiresCarrier: (?P<carrier>true|false)\)'
)

WINDOW_RE = re.compile(
    r'Window\(minorMin: (-?\d+), minorMax: (-?\d+), '
    r'patchMin: (?P<pmin>nil|-?\d+), patchMax: (?P<pmax>nil|-?\d+)\)'
)

FAILURES = []


def fail(message):
    FAILURES.append(message)
    print("  FAIL %s" % message)


def ok(message):
    print("  ok   %s" % message)


def load_matrix():
    with MATRIX_PATH.open(encoding="utf-8") as fh:
        return json.load(fh)


def entry_matches(entry, major, minor, patch, build):
    if entry["major"] != major:
        return False
    for window in entry["windows"]:
        minor_min = int(window.get("minor_min", 0))
        minor_max = int(window.get("minor_max", 0))
        if not minor_min <= minor <= minor_max:
            continue
        patch_min = window.get("patch_min")
        patch_max = window.get("patch_max")
        if patch_min is not None and patch < patch_min:
            continue
        if patch_max is not None and patch > patch_max:
            continue
        if entry.get("builds_strict") and build not in entry.get("builds", []):
            continue
        return True
    return False


def evaluate(matrix, major, minor, patch, build):
    """(worse_query, hotd0g, hotd0g_experimental, effective backend)."""
    verified = [e for e in matrix["entries"] if e["tier"] == "verified"]
    experimental = [e for e in matrix["entries"] if e["tier"] == "experimental"]

    def covered(primitive):
        return any(
            entry_matches(entry, major, minor, patch, build)
            and (entry.get("backend") == primitive
                 or primitive in entry.get("also_runs", []))
            for entry in verified
        )

    worse_query = covered("worseQuery")
    hotd0g = covered("hotd0g")
    hotd0g_experimental = any(
        entry_matches(entry, major, minor, patch, build)
        and (entry.get("backend") == "hotd0g"
             or "hotd0g" in entry.get("also_runs", []))
        for entry in experimental
    )

    backend = None
    if any(entry_matches(e, major, minor, patch, build)
           and e.get("backend") == "kernel" for e in verified):
        backend = "kernel"
    elif any(entry_matches(e, major, minor, patch, build)
              and e.get("backend") == "badQuery" for e in verified):
        backend = "badQuery"
    elif worse_query:
        backend = "worseQuery"
    elif hotd0g:
        backend = "hotd0g"
    return worse_query, hotd0g, hotd0g_experimental, backend


def parse_swift_rules():
    source = SWIFT_PATH.read_text(encoding="utf-8")
    rules = []
    for match in RULE_RE.finditer(source):
        windows = []
        for window in WINDOW_RE.finditer(match.group("windows")):
            windows.append((
                int(window.group(1)),
                int(window.group(2)),
                None if window.group("pmin") == "nil" else int(window.group("pmin")),
                None if window.group("pmax") == "nil" else int(window.group("pmax")),
            ))
        also = [name.strip().lstrip(".") for name in match.group("also").split(",")
                if name.strip()]
        builds = re.findall(r'"([^"]+)"', match.group("builds"))
        rules.append({
            "id": match.group("id"),
            "tier": match.group("tier"),
            "backend": None if match.group("backend") is None else match.group("backend"),
            "also": also,
            "major": int(match.group("major")),
            "windows": windows,
            "builds": builds,
            "strict": match.group("strict") == "true",
            "carrier": match.group("carrier") == "true",
        })
    return rules


def evaluate_swift(rules, major, minor, patch, build):
    def matches(rule):
        if rule["major"] != major:
            return False
        for minor_min, minor_max, patch_min, patch_max in rule["windows"]:
            if not minor_min <= minor <= minor_max:
                continue
            if patch_min is not None and patch < patch_min:
                continue
            if patch_max is not None and patch > patch_max:
                continue
            if rule["strict"] and build not in rule["builds"]:
                continue
            return True
        return False

    verified = [r for r in rules if r["tier"] == "verified"]
    experimental = [r for r in rules if r["tier"] == "experimental"]

    def covered(primitive):
        return any(
            matches(rule) and (rule["backend"] == primitive
                               or primitive in rule["also"])
            for rule in verified
        )

    worse_query = covered("worseQuery")
    hotd0g = covered("hotd0g")
    hotd0g_experimental = any(
        matches(rule) and (rule["backend"] == "hotd0g"
                           or "hotd0g" in rule["also"])
        for rule in experimental
    )

    backend = None
    if any(matches(r) and r["backend"] == "kernel" for r in verified):
        backend = "kernel"
    elif any(matches(r) and r["backend"] == "badQuery" for r in verified):
        backend = "badQuery"
    elif worse_query:
        backend = "worseQuery"
    elif hotd0g:
        backend = "hotd0g"
    return worse_query, hotd0g, hotd0g_experimental, backend


def compile_and_run_c_gates():
    """Compile both generated C gates and ask them for every case."""
    workdir = ROOT / ".version_matrix_test_tmp"
    workdir.mkdir(exist_ok=True)
    probe = workdir / "probe.c"
    lines = [
        '#include "%s"' % C_HEADERS["worseQuery"],
        '#include "%s"' % C_HEADERS["hotd0g"],
        "#include <stdio.h>",
        "int main(void) {",
        "    struct { long major, minor, patch; const char *build; } cases[] = {",
    ]
    for major, minor, patch, build, _, _, _, _ in CASES:
        lines.append('        {%d, %d, %d, "%s"},' % (major, minor, patch, build))
    lines.extend([
        "    };",
        "    for (unsigned i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {",
        "        printf(\"%d %d %d %d\\n\",",
        "               FFWorseQueryVersionSupported(cases[i].major, cases[i].minor, cases[i].patch, cases[i].build),",
        "               FFHotd0gVersionSupported(cases[i].major, cases[i].minor, cases[i].patch, cases[i].build),",
        "               FFHotd0gVersionSupportedExperimental(cases[i].major, cases[i].minor, cases[i].patch, cases[i].build),",
        "               FFWorseQueryVersionSupportedExperimental(cases[i].major, cases[i].minor, cases[i].patch, cases[i].build));",
        "    }",
        "    return 0;",
        "}",
    ])
    probe.write_text("\n".join(lines), encoding="utf-8")

    binary = workdir / "probe"
    compile_result = subprocess.run(
        ["cc", "-std=c99", "-Wall", "-Wextra", "-o", str(binary), str(probe)],
        capture_output=True, text=True)
    if compile_result.returncode != 0:
        fail("the generated C gates do not compile")
        print(compile_result.stderr)
        return None

    run_result = subprocess.run([str(binary)], capture_output=True, text=True)
    if run_result.returncode != 0:
        fail("the generated C gate probe failed")
        return None
    for path in (probe, binary):
        try:
            path.unlink()
        except OSError:
            pass

    answers = []
    for line in run_result.stdout.strip().splitlines():
        worse, hot, hot_exp, worse_exp = (int(value) for value in line.split())
        answers.append((worse == 1, hot == 1, hot_exp == 1, worse_exp == 1))
    return answers


def main():
    matrix = load_matrix()
    rules = parse_swift_rules()

    print("matrix -> swift")
    if not rules:
        fail("no rules parsed from %s" % SWIFT_PATH)
    else:
        ok("%d rules parsed from the generated Swift policy" % len(rules))
        matrix_ids = {entry["id"] for entry in matrix["entries"]}
        swift_ids = {rule["id"] for rule in rules}
        if matrix_ids == swift_ids:
            ok("matrix and Swift rules cover the same entries")
        else:
            fail("entry mismatch: %s" % (matrix_ids ^ swift_ids))
        carriers = {rule["id"] for rule in rules if rule["carrier"]}
        matrix_carriers = {entry["id"] for entry in matrix["entries"]
                           if "fileprovider_carrier" in entry.get("requires", [])}
        if carriers == matrix_carriers:
            ok("carrier requirement matches the matrix")
        else:
            fail("carrier mismatch: %s" % (carriers ^ matrix_carriers))

    print("matrix -> swift -> C")
    c_answers = compile_and_run_c_gates()
    if c_answers is None:
        return 1
    if len(c_answers) != len(CASES):
        fail("the C probe returned %d answers for %d cases" % (len(c_answers), len(CASES)))
        return 1

    for index, case in enumerate(CASES):
        major, minor, patch, build = case[:4]
        want = case[4:]
        label = "%d.%d.%d (%s)" % (major, minor, patch, build)

        matrix_result = evaluate(matrix, major, minor, patch, build)
        swift_result = evaluate_swift(rules, major, minor, patch, build)
        c_result = c_answers[index]

        if matrix_result != swift_result:
            fail("%s: matrix %s != swift %s" % (label, matrix_result, swift_result))
            continue
        if (c_result[0], c_result[1], c_result[2]) != matrix_result[:3]:
            fail("%s: C gates %s != matrix %s" % (label, c_result, matrix_result[:3]))
            continue
        if matrix_result != want:
            fail("%s: expected %s, got %s" % (label, want, matrix_result))
            continue
        ok("%s -> %s" % (label, matrix_result[3] or "unsupported"))

    print("")
    if FAILURES:
        print("%d case(s) failed" % len(FAILURES))
        return 1
    print("all %d boundary cases agree across matrix, Swift and C" % len(CASES))
    return 0


if __name__ == "__main__":
    sys.exit(main())
