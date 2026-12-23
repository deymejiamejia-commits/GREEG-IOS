"""Regression tests for remote-only 3105 package delivery.

The IPA must not contain package bytes, ciphertext, manifests, or local package
keys. The authorized server returns device-bound encrypted responses at runtime.
"""
from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "ThreeOneOSFive/DRTBundledPatchService.swift").read_text(encoding="utf-8")


class ProtectedClientCatalogTests(unittest.TestCase):
    def test_release_build_uses_remote_private_gateway(self):
        workflow = (ROOT / "codemagic.yaml").read_text(encoding="utf-8")
        prepare = (ROOT / "scripts/prepare_greeg_3105_protected_build.py").read_text(encoding="utf-8")
        self.assertIn('GREEG_3105_PATCH_API_URL: "https://itunes-store-private-api.onrender.com"', workflow)
        self.assertIn("prepare_greeg_3105_protected_build.py", workflow)
        self.assertNotIn("prepare_greeg_3105_offline_build.py", workflow)
        self.assertNotIn("ITUNES_STORE_3105_PACKAGE_AES_KEY_B64", workflow)
        self.assertNotIn("ITUNES_STORE_3105_MANIFEST_SIGNING_SEED_B64", workflow)
        self.assertIn('rm -rf "$CM_BUILD_DIR/_DerivedData/Build/Products/Release-iphoneos"', workflow)
        self.assertIn('python3 scripts/audit_protected_ipa.py --app "$EXTRACTED_APP"', workflow)
        self.assertIn('info["GREEG_3105_PATCH_API_URL"] = endpoint.rstrip("/")', prepare)

    def test_server_uses_render_for_licenses_and_attestation(self):
        server = (ROOT / "services/greeg_3105_private/main.py").read_text(encoding="utf-8")
        services = (ROOT / "services/greeg_3105_private/render_services.py").read_text(encoding="utf-8")
        attestation = (ROOT / "services/greeg_3105_private/attestation_store.py").read_text(encoding="utf-8")
        security = (ROOT / "services/greeg_3105_private/security_monitor.py").read_text(encoding="utf-8")
        self.assertIn("render_services import client_attestation_request, license_validate", server)
        self.assertIn('DEFAULT_LICENSE_API = "https://blazedx-license-api.onrender.com"', services)
        self.assertIn('BLAZED_X_LICENSE_API_URL', services)
        self.assertIn('"/v1/licenses/activate"', services)
        self.assertIn("BLAZED-INYECTOR-PREMIUN-", services)
        self.assertNotIn("itunes-store-keys-bot.onrender.com", services)
        login = (ROOT / "ThreeOneOSFive/DRTExternalUI.swift").read_text(encoding="utf-8")
        self.assertIn('url.host == "blazedx-license-api.onrender.com"', login)
        self.assertIn('^BLAZED-INYECTOR-PREMIUN-', login)
        self.assertNotIn("BOLSA EXTERNAL STORE GREGG", login)
        self.assertIn("guard AccessAPI.isCurrentKey(key) else", login)
        self.assertIn("result.message ?? result.error", login)
        self.assertIn("refreshRemoteCatalogIfNeeded()", login)
        self.assertIn("resetForReenrollment()", login)
        self.assertIn("attestationRetry: true", login)
        self.assertNotIn("/v1/keys/validate", services)
        self.assertIn("sqlite3.connect", attestation)
        self.assertIn("attestation_challenges", attestation)
        self.assertIn("now + 300", attestation)
        self.assertIn("> 300_000", attestation)
        self.assertNotIn("signed_request", security)
        self.assertNotIn("supabase", server.lower())
        self.assertNotIn("bridge.py", server.lower())

    def test_xcode_target_has_no_private_package_resource(self):
        project = (ROOT / "ThreeOneOSFive.xcodeproj/project.pbxproj").read_text(encoding="utf-8")
        self.assertNotIn("ProtectedPackages", project)

    def test_client_downloads_only_from_attested_remote_api(self):
        self.assertIn("configuredBaseURL", SOURCE)
        self.assertIn("return DRTObfuscatedEndpoints.patchAPIURL", SOURCE)
        self.assertIn('appendingPathComponent("api/v1/patches"', SOURCE)
        self.assertIn('appendingPathComponent("catalog")', SOURCE)
        self.assertIn("DRTClientAttestation.attestedPayload", SOURCE)
        self.assertIn("DRTClientAttestation.decryptResponse", SOURCE)
        self.assertIn("delegate: pinningDelegate", SOURCE)
        self.assertIn("GREEGProtectedPatchDelivery.download(slot, cacheOnly: cacheOnly)", SOURCE)
        self.assertNotIn('appendingPathComponent("ProtectedPackages"', SOURCE)
        self.assertNotIn("G3105AESG1", SOURCE)

    def test_remote_catalog_requires_exact_17_current_packages(self):
        server = (ROOT / "services/greeg_3105_private/main.py").read_text(encoding="utf-8")
        server_match = re.search(r"SUPPORTED_SLOTS = frozenset\(\{(.*?)\}\)", server, re.DOTALL)
        client_match = re.search(r"let requiredSlots: Set<String> = \[(.*?)\]", SOURCE, re.DOTALL)
        self.assertIsNotNone(server_match)
        self.assertIsNotNone(client_match)
        server_slots = set(re.findall(r'"([a-z][a-z0-9_]*)"', server_match.group(1)))
        client_slots = set(re.findall(r'"([a-z][a-z0-9_]*)"', client_match.group(1)))
        self.assertEqual(len(server_slots), 17)
        self.assertEqual(len(client_slots), 17)
        self.assertEqual(server_slots, client_slots)

    def test_private_catalog_is_stored_in_device_only_keychain(self):
        self.assertIn("kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly", SOURCE)
        self.assertIn("SecItemUpdate(query as CFDictionary", SOURCE)
        self.assertIn("requiredSlots.isSubset(of: receivedSlots)", SOURCE)

    def test_device_bound_transport_uses_secure_enclave_and_authenticated_decryption(self):
        runtime = (ROOT / "DRTRuntimeIntegrity.swift").read_text(encoding="utf-8")
        attestation = (ROOT / "ThreeOneOSFive/DRTClientAttestation.swift").read_text(encoding="utf-8")
        self.assertIn("kSecAttrTokenIDSecureEnclave", runtime)
        self.assertIn("encryptionPublicKeyData()", runtime)
        self.assertIn("deriveRawSharedSecret", runtime)
        self.assertIn("encryption_public_key_b64", attestation)
        self.assertIn("decryptResponse", attestation)
        self.assertIn("HKDF<SHA256>.deriveKey", attestation)
        self.assertIn("AES.GCM.open", attestation)

    def test_package_bytes_are_validated_before_application(self):
        self.assertIn("PatchPackageCodec.decode(data, password: nil)", SOURCE)
        self.assertIn("digest == slot.bundledSHA256", SOURCE)
        self.assertIn("DevicePatchService.apply(project: package.project)", SOURCE)
        self.assertIn("PatchPathValidator.canonicalRelativePath", SOURCE)


if __name__ == "__main__":
    unittest.main()
