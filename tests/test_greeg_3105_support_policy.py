from __future__ import annotations

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "ThreeOneOSFive" / "helpers" / "SupportPolicy.swift"


def function_body(source: str, signature: str) -> str:
    start = source.index(signature)
    opening = source.index("{", start)
    depth = 0
    for index in range(opening, len(source)):
        if source[index] == "{":
            depth += 1
        elif source[index] == "}":
            depth -= 1
            if depth == 0:
                return source[opening + 1:index]
    raise AssertionError(f"Unclosed function: {signature}")


class IOSSupportPolicyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = SOURCE.read_text(encoding="utf-8")

    def test_kernel_exploit_policy_fails_closed_after_verified_offsets(self):
        body = function_body(
            self.source,
            "static func supportsKernelExploit(major: Int, minor: Int, patch: Int) -> Bool",
        )
        self.assertIn("if major == 17 { return minor <= 7 }", body)
        self.assertIn("if major == 18 { return minor < 7 || (minor == 7 && patch <= 1) }", body)
        self.assertIn("if major == 26 { return minor == 0 }", body)
        self.assertNotRegex(body, r"major\s*>=\s*27")

    def test_26_range_label_matches_verified_offsets(self):
        self.assertIn('static let verifiedIOS26Range = "26.0.x"', self.source)

    def test_is_supported_does_not_claim_future_ios_versions(self):
        body = function_body(
            self.source,
            "static func isSupported(major: Int, minor: Int, patch: Int, build: String) -> Bool",
        )
        self.assertIn("supportsKernelExploit(major: major, minor: minor, patch: patch)", body)
        self.assertNotRegex(body, r"major\s*>=\s*27")
        self.assertNotIn("minor < 6", body)

    def test_application_install_compatibility_remains_separate(self):
        body = function_body(self.source, "static func supportsApplication(major: Int) -> Bool")
        self.assertIn("major >= 16", body)


if __name__ == "__main__":
    unittest.main()
