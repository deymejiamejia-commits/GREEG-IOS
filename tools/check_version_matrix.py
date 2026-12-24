#!/usr/bin/env python3
"""Detect drift in the iOS version policy.

The policy lives in version-matrix.json and is generated into a Swift file, two
copies of a C gate, three localizations and two READMEs. This script checks
that nothing was hand-edited afterwards and that the surrounding project files
still agree with the matrix.

Run: python3 tools/check_version_matrix.py
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

NL_JOIN = chr(10)

sys.path.insert(0, str(Path(__file__).resolve().parent))
import generate_version_matrix as gen  # noqa: E402

ROOT = gen.ROOT
FAILURES = []
CHECKS = 0


def check(label, condition, detail=""):
    global CHECKS
    CHECKS += 1
    if condition:
        print("  ok   %s" % label)
    else:
        print("  FAIL %s%s" % (label, (" - " + detail) if detail else ""))
        FAILURES.append(label)


def read(path):
    return path.read_text(encoding="utf-8")


def main():
    matrix = gen.load_matrix()

    print("generated output")
    outputs = gen.collect(matrix)
    for path, content in outputs.items():
        name = str(path.relative_to(ROOT))
        if not path.exists():
            check(name, False, "missing")
            continue
        check(name, read(path) == content, "run: python3 tools/generate_version_matrix.py")

    print("generated sources are well formed")
    def strip_noise(source):
        source = re.sub(r"//[^\n]*", "", source)
        return re.sub(r'"(?:\\.|[^"\\])*"', '""', source)

    generated_paths = [gen.SWIFT_PATH]
    for config in gen.C_POLICIES.values():
        generated_paths.extend(config["paths"])
    for path in generated_paths:
        body = strip_noise(read(path))
        balanced = True
        detail = ""
        for opener, closer in (("{", "}"), ("(", ")"), ("[", "]")):
            if body.count(opener) != body.count(closer):
                balanced = False
                detail = "%s%s: %d vs %d" % (opener, closer,
                                             body.count(opener), body.count(closer))
                break
        check("%s has balanced delimiters" % path.name, balanced, detail)
        check("%s has no doubled separators" % path.name, ",," not in body)

    swift_source = read(gen.SWIFT_PATH)
    check("SupportPolicy.swift declares the matrix rules",
          "private static let rules: [Rule] = [" in swift_source)

    print("policy copies")
    for primitive, config in gen.C_POLICIES.items():
        bodies = [read(path) for path in config["paths"] if path.exists()]
        check("the %s C gate copies are identical" % primitive,
              len(bodies) == 2 and bodies[0] == bodies[1])

    canonical = gen.ROOT / "ThreeOneOSFive" / "helpers" / "SupportPolicy.swift"
    shadows = sorted(
        str(path.relative_to(ROOT))
        for path in ROOT.rglob("SupportPolicy.swift")
        if path != canonical
    )
    check("no shadow policy copies", not shadows, ", ".join(shadows))

    # The 3105_ios17_18_support trees carry a historical patch bundle. Only the
    # patch itself and its README may live there: anything else is a stale copy
    # of a file that also exists in the project, where edits would be ignored.
    leftovers = []
    for tree in ["3105_ios17_18_support", "ThreeOneOSFive/3105_ios17_18_support"]:
        base = ROOT / tree
        if not base.exists():
            continue
        for path in sorted(base.rglob("*")):
            if not path.is_file():
                continue
            if path.suffix == ".patch" or path.name == "README.md":
                continue
            leftovers.append(str(path.relative_to(ROOT)))
    check("no stale copies in the legacy patch bundle", not leftovers,
          ", ".join(leftovers))

    print("deployment target")
    minimum_os = matrix["app"]["minimum_os"]
    pbxproj = read(gen.ROOT / "ThreeOneOSFive.xcodeproj" / "project.pbxproj")
    targets = set(re.findall(r"IPHONEOS_DEPLOYMENT_TARGET = ([0-9.]+);", pbxproj))
    check("pbxproj deployment target is %s" % minimum_os, targets == {minimum_os},
          "found %s" % sorted(targets))
    def plist_minimum(path):
        match = re.search(r"<key>MinimumOSVersion</key>\s*<string>([^<]+)</string>",
                          read(path))
        return match.group(1) if match else None

    app_value = plist_minimum(gen.ROOT / "ThreeOneOSFive" / "Info.plist")
    check("app Info.plist MinimumOSVersion is %s" % minimum_os,
          app_value == minimum_os, "found %s" % app_value)

    # The client bundle ships its own floor, taken from its compile target.
    # It is independent from the app floor and may be lower.
    client_script = read(gen.ROOT / "build_access_backend.ps1")
    target = re.search(r"arm64-apple-ios([0-9.]+)", client_script)
    client_floor = target.group(1) if target else None
    client_value = plist_minimum(gen.ROOT / "Info.plist")
    check("client Info.plist MinimumOSVersion is %s" % client_floor,
          client_value == client_floor, "found %s" % client_value)

    print("opt-in switch")
    opt_in = matrix["opt_in"]
    for plist in [gen.ROOT / "Info.plist", gen.ROOT / "ThreeOneOSFive" / "Info.plist"]:
        check("%s declares %s" % (plist.name, opt_in["info_plist_key"]),
              opt_in["info_plist_key"] in read(plist))
    for source in [gen.ROOT / "FFWorseQuery.m", gen.ROOT / "ThreeOneOSFive" / "exploit" / "FFWorseQuery.m"]:
        body = read(source)
        check("%s exposes the opt-in helper" % source.name,
              "FFWorseQueryAllowUnverifiedVersions" in body)
        check("%s uses the matrix key names" % source.name,
              opt_in["info_plist_key"] in body and opt_in["user_defaults_key"] in body)
        check("%s calls the policy-aware gate" % source.name,
              "FFWorseQueryVersionSupportedWithPolicy" in body)

    # The facade lives in two places: the standalone access backend and the
    # Xcode target. A third copy is a stale duplicate whose edits are ignored,
    # and it is where a stale implementation of the container lookup hides.
    canonical_facades = {
        gen.ROOT / "FFWorseQuery.m",
        gen.ROOT / "ThreeOneOSFive" / "exploit" / "FFWorseQuery.m",
    }
    duplicates = sorted(
        str(path.relative_to(ROOT))
        for path in ROOT.rglob("FFWorseQuery.m")
        if path not in canonical_facades
    )
    check("no stale copies of the access facade", not duplicates, ", ".join(duplicates))

    print("container lookup")
    for source in [gen.ROOT / "FFWorseQuery.m", gen.ROOT / "ThreeOneOSFive" / "exploit" / "FFWorseQuery.m"]:
        body = read(source)
        signature = "NSString *FFAppContainerCandidate(NSString *identifier)"
        check("%s exposes the backend-independent candidate" % source.name,
              signature in body)
        if signature not in body:
            continue
        candidate = body.split(signature, 1)[1]
        candidate = candidate.split("NSString *FFWorseQueryDataContainerCandidate", 1)[0]
        check("%s does not gate the candidate behind worse_query" % source.name,
              "FFWorseQueryPrepare()" not in candidate)
    store = read(gen.ROOT / "ThreeOneOSFive" / "helpers" / "ContainerStore.swift")
    check("the resolver uses the backend-independent candidate",
          "FFAppContainerCandidate(bundleID)" in store)
    check("the resolver no longer depends on the worse_query candidate",
          "FFWorseQueryDataContainerCandidate" not in store)
    check("the metadata scan holds a sandbox grant while it reads",
          "withContainerTraversalGrant(path: appDataRoot)" in store)

    print("version catalogue")
    catalogue = read(gen.SWIFT_PATH)
    catalogue_ids = re.findall(r'CatalogueEntry\(id: "([^"]+)"', catalogue)
    check("the catalogue lists every matrix entry, in order",
          catalogue_ids == [entry["id"] for entry in matrix["entries"]],
          "found %d" % len(catalogue_ids))
    floor = int(str(matrix["app"]["minimum_os"]).split(".")[0])
    expected_majors = sorted({entry["major"] for entry in matrix["entries"]
                              if entry["major"] >= floor})
    group_majors = [int(value) for value in
                     re.findall(r"CatalogueGroup\(major: ([0-9]+)", catalogue)]
    check("the catalogue is grouped by major release, oldest first",
          group_majors == expected_majors,
          "found %s, expected %s" % (group_majors, expected_majors))
    check("the catalogue can resolve the running build",
          "matchingCatalogueEntry" in catalogue)

    print("user-facing ranges")
    for lang in ("en", "vi", "zh-Hans"):
        path = gen.STRINGS_PATHS[lang]
        body = read(path)
        values = matrix["i18n"][lang]
        expected = {
            "dashboard.unsupported_footer": values["footer"].format(ranges=values["ranges"]),
            "dashboard.unsupported_message": values["message"].format(list=values["list"]),
            "settings.supported_range_summary": values["summary"].format(ranges=values["ranges"]),
        }
        for key, value in expected.items():
            escaped = value.replace(chr(10), chr(92) + "n")
            check("%s %s" % (lang, key), escaped in body)
            # The entry has to keep the old style property list shape:
            # "key" = "value"; - a missing semicolon makes Xcode fail to parse
            # the whole file.
            entry = '"%s" = "%s";' % (key, escaped)
            check("%s %s keeps the property list shape" % (lang, key), entry in body)

    print("hotd0g integration")
    facade_h = gen.ROOT / "ThreeOneOSFive" / "exploit" / "FFHotd0g.h"
    facade_m = gen.ROOT / "ThreeOneOSFive" / "exploit" / "FFHotd0g.m"
    check("FFHotd0g.h exists", facade_h.exists())
    check("FFHotd0g.m exists", facade_m.exists())
    if facade_m.exists():
        body = read(facade_m)
        for symbol in ("FFHotd0gGrantPath", "FFHotd0gRelease", "FFHotd0gNeedsCarrier",
                       "FFHotd0gCarrierReady", "FFHotd0gVersionSupportedWithPolicy"):
            check("FFHotd0g.m uses %s" % symbol, symbol in body)

    bridge = gen.ROOT / "ThreeOneOSFive" / "ThreeOneOSFive-Bridging-Header.h"
    check("the bridging header imports the hotd0g facade",
          "FFHotd0g.h" in read(bridge))
    check("the bridging header imports the shim",
          "Hotd0gShim.h" in read(bridge))

    pbxproj_text = read(gen.ROOT / "ThreeOneOSFive.xcodeproj" / "project.pbxproj")
    for name in ("Hotd0gShim.m in Sources", "FFHotd0g.m in Sources"):
        check("the Xcode target compiles %s" % name, name in pbxproj_text)

    sandbox = read(gen.ROOT / "ThreeOneOSFive" / "helpers" / "SandboxAccess.swift")
    for symbol in ("case hotd0g", "supportsHotd0g", "FFHotd0gGrantPath", "FFHotd0gRelease"):
        check("SandboxAccess wires %s" % symbol, symbol in sandbox)

    facades = {"kernel": "kexploit_opa334", "badQuery": "bad_query",
               "worseQuery": "FFWorseQuery", "hotd0g": "FFHotd0g"}
    for backend in {entry.get("backend") for entry in matrix["entries"] if entry.get("backend")}:
        check("backend %s has a facade" % backend, backend in facades)

    print("swift type check")
    import shutil
    import subprocess
    swiftc = shutil.which("swiftc")
    if not swiftc:
        check("SupportPolicy.swift type checks (swiftc not installed)", True,
              "skipped: install a Swift toolchain to enable this check")
    else:
        stubs = gen.ROOT / "tools" / "SupportPolicyTypecheckStubs.swift"
        result = subprocess.run(
            [swiftc, "-typecheck", str(stubs), str(gen.SWIFT_PATH)],
            capture_output=True, text=True)
        errors = [line for line in result.stderr.splitlines() if "error:" in line]
        check("SupportPolicy.swift type checks with no errors", not errors,
              "; ".join(errors[:3]))

    print("hotd0g client build")
    app_facade = gen.ROOT / "ThreeOneOSFive" / "exploit" / "FFHotd0g.m"
    client_facade = gen.ROOT / "FFHotd0g.m"
    check("client facade exists", client_facade.exists())
    check("client shim is vendored", (gen.ROOT / "vendor" / "hotd0g" / "Hotd0gShim.m").exists())
    if app_facade.exists() and client_facade.exists():
        def normalise(text):
            lines = []
            for line in text.splitlines():
                if line.startswith("#import"):
                    continue
                lines.append(line)
            return NL_JOIN.join(lines)
        check("both facades have the same body",
              normalise(read(app_facade)) == normalise(read(client_facade)))
    for source in [gen.ROOT / "FFKernelExploit.m", gen.ROOT / "main.m"]:
        check("%s routes to hotd0g" % source.name, "FFHotd0g" in read(source))
    script = read(gen.ROOT / "build_access_backend.ps1")
    check("the client build compiles the facade", "FFHotd0g.m" in script)
    check("the client build compiles the shim", "hotd0g" in script)

    print("swift switches")
    import subprocess
    switch_check = gen.ROOT / "tools" / "check_swift_switches.py"
    result = subprocess.run([sys.executable, str(switch_check)], capture_output=True, text=True)
    failures = [line for line in result.stdout.splitlines() if "FAIL" in line]
    check("every switch over a known enum is exhaustive", result.returncode == 0,
          "; ".join(failures[:3]))

    print("ci pipelines")
    import subprocess
    yaml_check = gen.ROOT / "tools" / "check_ci_yaml.py"
    result = subprocess.run([sys.executable, str(yaml_check)], capture_output=True, text=True)
    failures = [line for line in result.stdout.splitlines() if "FAIL" in line]
    check("the CI pipelines parse and their shell blocks are valid",
          result.returncode == 0, "; ".join(failures[:3]))

    print("client release metadata")
    import subprocess
    metadata_check = gen.ROOT / "tools" / "check_client_release_metadata.py"
    result = subprocess.run([sys.executable, str(metadata_check)], capture_output=True, text=True)
    failures = [line for line in result.stdout.splitlines() if "FAIL" in line]
    check("every client build path matches its verifier", result.returncode == 0,
          "; ".join(failures[:3]))

    print("backend switches")
    import subprocess
    switch_check = gen.ROOT / "tools" / "check_backend_switches.py"
    result = subprocess.run([sys.executable, str(switch_check)], capture_output=True, text=True)
    failures = [line for line in result.stdout.splitlines() if "FAIL" in line]
    check("every switch over SandboxBackend is exhaustive", result.returncode == 0,
          "; ".join(failures[:3]))

    print("swift constants used by the interface")
    swift = read(gen.SWIFT_PATH)
    for entry_id, constant in gen.RANGE_CONSTANTS.items():
        check("SupportPolicy exposes %s" % constant, constant in swift)
    check("SupportPolicy exposes ios27PublicTestVersions",
          "ios27PublicTestVersions" in swift)
    check("SupportPolicy exposes supportsApplication", "supportsApplication" in swift)
    check("SupportPolicy exposes appIOS27Notice", "appIOS27Notice" in swift)
    check("SupportPolicy exposes isIOS27PublicTestVersion",
          "isIOS27PublicTestVersion" in swift)

    print("readme")
    for lang in ("en", "vi"):
        body = read(gen.README_PATHS[lang])
        badge = matrix["readme"][lang]["badge"].replace(" ", "%20").replace("|", "%7C")
        check("%s badge" % lang, badge in body)
        for row in matrix["readme"][lang]["rows"]:
            check("%s table row: %s" % (lang, row[:38]), row in body)

    print("")
    if FAILURES:
        print("%d of %d checks failed" % (len(FAILURES), CHECKS))
        return 1
    print("all %d checks passed" % CHECKS)
    return 0


if __name__ == "__main__":
    sys.exit(main())
