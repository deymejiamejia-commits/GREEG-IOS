#!/usr/bin/env python3
"""Checks for the Apple App Attest chain.

App Attest is the one check the app cannot influence on its own: the server
asks Apple whether the assertion comes from the genuine app. A patched or
re-signed app fails there, so the license key never matters on its own.
"""
from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]

BRIDGE = (ROOT / "ThreeOneOSFive" / "helpers" / "AppAttestBridge.swift").read_text(encoding="utf-8")
CLIENT = (ROOT / "ThreeOneOSFive" / "DRTClientAttestation.swift").read_text(encoding="utf-8")
SERVER = (ROOT / "services" / "greeg_3105_private" / "main.py").read_text(encoding="utf-8")
MODULE = (ROOT / "services" / "greeg_3105_private" / "app_attest.py").read_text(encoding="utf-8")
STORAGE = (ROOT / "services" / "greeg_3105_private" / "local_storage.py").read_text(encoding="utf-8")
PROJECT = (ROOT / "ThreeOneOSFive.xcodeproj" / "project.pbxproj").read_text(encoding="utf-8")


def sources_phase_ids(project: str) -> set[str]:
    phase = re.search(r"isa = PBXSourcesBuildPhase;.*?files = \((.*?)\);", project, re.S)
    if not phase:
        return set()
    return set(re.findall(r"([0-9A-Za-z]+)", phase.group(1)))


class AppAttestTests(unittest.TestCase):
    def test_client_uses_the_devicecheck_framework(self):
        self.assertIn("import DeviceCheck", BRIDGE)
        self.assertIn("DCAppAttestService.shared", BRIDGE)
        self.assertIn("attestKey", BRIDGE)
        self.assertIn("generateAssertion", BRIDGE)

    def test_client_keeps_the_key_in_the_keychain(self):
        self.assertIn("kSecClassGenericPassword", BRIDGE)
        self.assertIn("kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly", BRIDGE)

    def test_client_creates_the_key_with_the_asynchronous_api(self):
        # generateKey reports the key id through a completion handler.
        self.assertIn("service.generateKey {", BRIDGE)
        self.assertNotIn("service.generateKey()", BRIDGE)

    def test_client_signs_the_raw_digest_bytes(self):
        # Apple expects the bytes of the digest, never its hexadecimal form.
        self.assertIn("clientDataHash: Data", BRIDGE)
        self.assertNotIn("Data(base64Encoded: clientDataHash)", BRIDGE)
        self.assertIn("sha256Data(canonicalBody)", CLIENT)
        self.assertIn("AppAttestBridge.assertion(clientDataHash: bodyHashData)", CLIENT)
        self.assertIn("AppAttestBridge.attestation(clientDataHash: bodyHashData)", CLIENT)

    def test_client_sends_the_assertion_with_the_request(self):
        self.assertIn('proof["appattest_assertion"] = assertion', CLIENT)
        self.assertIn('proof["appattest_key_id"] = keyIdentifier', CLIENT)

    def test_client_enrols_once(self):
        self.assertIn("needsEnrolment", BRIDGE)
        self.assertIn('proof["appattest_attestation"] = attestation', CLIENT)

    def test_server_validates_with_apple(self):
        self.assertIn("https://api.apple.com/appattest/validate_assertion", MODULE)
        self.assertIn("https://api.apple.com/appattest/validate_attestation", MODULE)
        self.assertIn("app_attest.validate_assertion(", SERVER)
        self.assertIn("app_attest.validate_attestation(", SERVER)

    def test_server_sends_the_digest_to_apple_in_base64(self):
        # The wire format is hexadecimal; Apple expects base64.
        self.assertIn("_apple_client_data_hash", MODULE)
        self.assertIn("base64.b64encode", MODULE)
        self.assertIn('"clientDataHash": _apple_client_data_hash(client_data_hash)', MODULE)

    def test_server_signs_the_request_with_the_private_key(self):
        self.assertIn("ES256", MODULE)
        self.assertIn("decode_dss_signature", MODULE)
        self.assertIn("X-Apple-Request-UUID", MODULE)

    def test_server_fails_open_until_it_is_required(self):
        self.assertIn('APP_ATTEST_REQUIRED', MODULE)
        self.assertIn("App attestation required.", SERVER)

    def test_the_certificate_is_kept_per_device(self):
        self.assertIn("save_app_attest_certificate", STORAGE)
        self.assertIn("load_app_attest_certificate", STORAGE)

    def test_the_target_compiles_the_bridge(self):
        self.assertIn("AppAttestBridge.swift in Sources", PROJECT)
        self.assertIn("HD200001", sources_phase_ids(PROJECT),
                      "AppAttestBridge.swift is not compiled by the target")


if __name__ == "__main__":
    unittest.main()
