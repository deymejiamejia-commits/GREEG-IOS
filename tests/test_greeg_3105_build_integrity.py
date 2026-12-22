#!/usr/bin/env python3
"""Checks for the released build digest chain.

The app hashes its own code at runtime and sends the digest with every
attested request. The server compares it with the digest published for the
released build, so a patched app is refused even when the license key is
valid.
"""
from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]

SWIFT = (ROOT / "ThreeOneOSFive" / "helpers" / "AppBuildIntegrity.swift").read_text(encoding="utf-8")
CLIENT = (ROOT / "ThreeOneOSFive" / "DRTClientAttestation.swift").read_text(encoding="utf-8")
SERVER = (ROOT / "services" / "greeg_3105_private" / "main.py").read_text(encoding="utf-8")
SCRIPT = (ROOT / "scripts" / "app_build_digest.py").read_text(encoding="utf-8")
CM = (ROOT / "codemagic.yaml").read_text(encoding="utf-8")
WORKFLOW = (ROOT / ".github" / "workflows" / "build-3105-ipa.yml").read_text(encoding="utf-8")
PROJECT = (ROOT / "ThreeOneOSFive.xcodeproj" / "project.pbxproj").read_text(encoding="utf-8")


def sources_phase_ids(project: str) -> set[str]:
    phase = re.search(r"isa = PBXSourcesBuildPhase;.*?files = \((.*?)\);", project, re.S)
    if not phase:
        return set()
    return set(re.findall(r"([0-9A-Za-z]+)", phase.group(1)))


class BuildIntegrityTests(unittest.TestCase):
    def test_app_hashes_its_own_code(self):
        self.assertIn("enum AppBuildIntegrity", SWIFT)
        self.assertIn("textSegmentDigest", SWIFT)
        self.assertIn("canonicalDigest", SWIFT)
        self.assertIn("__TEXT", SWIFT)

    def test_client_reports_the_digest_with_every_attested_request(self):
        self.assertIn("AppBuildIntegrity.canonicalDigest()", CLIENT)
        self.assertIn('base["app_digest"] = digest', CLIENT)

    def test_server_compares_it_with_the_released_build(self):
        self.assertIn("RELEASED_APP_DIGESTS", SERVER)
        self.assertIn("App build does not match the released build.", SERVER)
        self.assertIn('canonical["app_digest"] = request.app_digest', SERVER)
        self.assertIn("hmac.compare_digest", SERVER)

    def test_both_sides_use_the_same_canonical_form(self):
        for source in (SWIFT, SCRIPT):
            self.assertIn("Info.plist", source)
            self.assertIn("__TEXT", source)
        self.assertIn("dropFirst(bundleURL.path.count + 1)", SWIFT)
        self.assertIn("relative_to", SCRIPT)
        # The Mach-O reader is the same on both sides: 64 bit header,
        # LC_SEGMENT_64 and the 64 bit offsets of the segment.
        for source in (SWIFT, SCRIPT):
            self.assertIn("0x19", source)
        self.assertIn("u64(cursor + 40)", SWIFT)
        self.assertIn("struct.unpack_from(\"<QQ\"", SCRIPT)

    def test_both_sides_cover_the_same_bundled_binaries(self):
        for source in (SWIFT, SCRIPT):
            self.assertIn("Frameworks", source)
            self.assertIn("PlugIns", source)
            self.assertIn("Contents", source)

    def test_the_digest_script_needs_no_third_party_package(self):
        # lief is not installed on the build machine: the published digest
        # would not be the one the app computes.
        self.assertNotIn("import lief", SCRIPT)
        self.assertIn("MH_MAGIC_64", SCRIPT)

    def test_ci_publishes_the_digest(self):
        self.assertIn("scripts/app_build_digest.py", CM)
        self.assertIn("APP_BUILD_DIGEST", CM)
        self.assertIn("app_build_digest.txt", CM)
        self.assertIn("scripts/app_build_digest.py", WORKFLOW)
        self.assertIn("APP_BUILD_DIGEST", WORKFLOW)

    def test_ci_computes_the_digest_after_the_info_plist_is_final(self):
        # The digest covers Info.plist, so it has to be computed once that
        # file is the definitive one, otherwise the released app is refused.
        digest_at = CM.index("scripts/app_build_digest.py")
        plist_at = CM.index("/usr/bin/plutil -convert xml1")
        self.assertGreater(digest_at, plist_at)

    def test_the_target_compiles_the_module(self):
        self.assertIn("AppBuildIntegrity.swift in Sources", PROJECT)
        self.assertIn("path = AppBuildIntegrity.swift", PROJECT)
        self.assertIn("HD100001", sources_phase_ids(PROJECT),
                      "AppBuildIntegrity.swift is not compiled by the target")


if __name__ == "__main__":
    unittest.main()
