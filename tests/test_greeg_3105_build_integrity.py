#!/usr/bin/env python3
"""Checks for the released build digest chain.

The app hashes its own code at runtime and sends the digest with every
attested request. The server compares it with the digest published for the
released build, so a patched app is refused even when the license key is
valid.
"""
from __future__ import annotations

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]

SWIFT = (ROOT / "ThreeOneOSFive" / "helpers" / "AppBuildIntegrity.swift").read_text(encoding="utf-8")
CLIENT = (ROOT / "ThreeOneOSFive" / "DRTClientAttestation.swift").read_text(encoding="utf-8")
SERVER = (ROOT / "services" / "greeg_3105_private" / "main.py").read_text(encoding="utf-8")
SCRIPT = (ROOT / "scripts" / "app_build_digest.py").read_text(encoding="utf-8")
CM = (ROOT / "codemagic.yaml").read_text(encoding="utf-8")
WORKFLOW = (ROOT / ".github" / "workflows" / "build-3105-ipa.yml").read_text(encoding="utf-8")
PROJECT = (ROOT / "ThreeOneOSFive.xcodeproj" / "project.pbxproj").read_text(encoding="utf-8")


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

    def test_ci_publishes_the_digest(self):
        self.assertIn("scripts/app_build_digest.py", CM)
        self.assertIn("APP_BUILD_DIGEST", CM)
        self.assertIn("app_build_digest.txt", CM)
        self.assertIn("scripts/app_build_digest.py", WORKFLOW)
        self.assertIn("APP_BUILD_DIGEST", WORKFLOW)

    def test_the_target_compiles_the_module(self):
        self.assertIn("AppBuildIntegrity.swift in Sources", PROJECT)
        self.assertIn("path = AppBuildIntegrity.swift", PROJECT)


if __name__ == "__main__":
    unittest.main()
