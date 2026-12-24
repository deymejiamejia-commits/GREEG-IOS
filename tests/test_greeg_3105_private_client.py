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
LOCAL = (ROOT / "ThreeOneOSFive/DRTLocalPatchBundle.swift").read_text(encoding="utf-8")


class ProtectedClientCatalogTests(unittest.TestCase):
    def test_release_build_ships_the_local_payload_without_a_patch_gateway(self):
        workflow = (ROOT / "codemagic.yaml").read_text(encoding="utf-8")
        prepare = (ROOT / "scripts/prepare_greeg_3105_protected_build.py").read_text(encoding="utf-8")
        # The payload travels inside the app: the build needs no patch gateway.
        self.assertNotIn('GREEG_3105_PATCH_API_URL: "https://catalgo-de-itunes.onrender.com"', workflow)
        self.assertNotIn("GREEG_3105_PATCH_API_URL:?", workflow)
        self.assertIn("prepare_greeg_3105_protected_build.py", workflow)
        self.assertNotIn("prepare_greeg_3105_offline_build.py", workflow)
        self.assertNotIn("ITUNES_STORE_3105_PACKAGE_AES_KEY_B64", workflow)
        self.assertNotIn("ITUNES_STORE_3105_MANIFEST_SIGNING_SEED_B64", workflow)
        self.assertIn('rm -rf "$CM_BUILD_DIR/_DerivedData/Build/Products/Release-iphoneos"', workflow)
        self.assertIn('python3 scripts/audit_protected_ipa.py --app "$EXTRACTED_APP"', workflow)
        self.assertIn("verify_local_payload", prepare)

    def test_server_uses_render_for_licenses_and_attestation(self):
        server = (ROOT / "services/greeg_3105_private/main.py").read_text(encoding="utf-8")
        services = (ROOT / "services/greeg_3105_private/render_services.py").read_text(encoding="utf-8")
        attestation = (ROOT / "services/greeg_3105_private/attestation_store.py").read_text(encoding="utf-8")
        security = (ROOT / "services/greeg_3105_private/security_monitor.py").read_text(encoding="utf-8")
        self.assertIn("render_services import client_attestation_request, license_validate", server)
        self.assertIn("https://itunes-store-keys-bot.onrender.com", services)
        self.assertIn("/v1/keys/validate", services)
        self.assertIn("sqlite3.connect", attestation)
        self.assertIn("attestation_challenges", attestation)
        self.assertNotIn("signed_request", security)
        self.assertNotIn("supabase", server.lower())
        self.assertNotIn("bridge.py", server.lower())

    def test_itunes_license_fingerprint_reuses_issuer_hash_without_second_secret(self):
        server = (ROOT / "services/greeg_3105_private/main.py").read_text(encoding="utf-8")
        fingerprint = server.split("def _license_fingerprint", 1)[1].split(
            "@app.middleware", 1
        )[0]
        self.assertIn('claims.get("license_hash")', fingerprint)
        self.assertIn('return fingerprint', fingerprint)
        self.assertIn('ITUNES_STORE_LICENSE_HASH_SECRET', fingerprint)

    def test_xcode_target_has_no_private_package_resource(self):
        project = (ROOT / "ThreeOneOSFive.xcodeproj/project.pbxproj").read_text(encoding="utf-8")
        self.assertNotIn("ProtectedPackages", project)

    def test_client_reads_the_payload_from_the_bundle_and_never_downloads_it(self):
        # The activation path never reaches the network: the payload travels
        # inside the application bundle, each file with its route.
        loader = SOURCE.split("private static func bundledPackage(", 1)[1].split(
            "\n    }", 1
        )[0]
        self.assertNotIn("download(", loader)
        self.assertNotIn("post(", loader)
        self.assertIn("DRTLocalPatchBundle.package(for: slot)", loader)
        self.assertIn("DRTLocalPatchBundle.refreshCatalog()", SOURCE)
        # The remote delivery stays unreachable without an explicit endpoint.
        self.assertIn("configuredBaseURL", SOURCE)
        self.assertIn("return DRTObfuscatedEndpoints.patchAPIURL", SOURCE)
        self.assertNotIn('appendingPathComponent("ProtectedPackages"', SOURCE)
        self.assertNotIn("G3105AESG1", SOURCE)

    def test_remote_catalog_matches_active_three_hologram_profile(self):
        server = (ROOT / "services/greeg_3105_private/main.py").read_text(encoding="utf-8")
        # The server intentionally separates mandatory catalog slots from the
        # larger set of optional slots accepted by its upload/delivery API.
        # Compare the client's mandatory slots to CORE_REQUIRED_SLOTS,
        # not SUPPORTED_SLOTS (which also contains optional compatibility keys).
        base_match = re.search(r"BASE_REQUIRED_SLOTS = frozenset\(\{(.*?)\}\)", server, re.DOTALL)
        holo_match = re.search(r"REQUIRED_HOLOGRAM_SLOTS = frozenset\(\{(.*?)\}\)", server, re.DOTALL)
        client_match = re.search(r"let requiredSlots: Set<String> = \[(.*?)\]", SOURCE, re.DOTALL)
        self.assertIsNotNone(base_match)
        self.assertIsNotNone(holo_match)
        self.assertIsNotNone(client_match)
        base_slots = set(re.findall(r'"([a-z][a-z0-9_]*)"', base_match.group(1)))
        hologram_slots = set(re.findall(r'"([a-z][a-z0-9_]*)"', holo_match.group(1)))
        server_slots = base_slots | hologram_slots
        client_slots = set(re.findall(r'"([a-z][a-z0-9_]*)"', client_match.group(1)))
        # The mandatory slots of both sides are the same thirteen: the
        # hologram that arrived later is published as an optional option, so
        # a catalog that does not carry it yet stays valid for the app.
        self.assertEqual(len(server_slots), 13)
        self.assertEqual(len(client_slots), 13)
        self.assertEqual(server_slots, client_slots)
        self.assertNotIn("holo_electrico", server_slots)

    def test_the_new_hologram_is_published_as_an_optional_option(self):
        server = (ROOT / "services/greeg_3105_private/main.py").read_text(encoding="utf-8")
        # The catalog stored on disk may come from the previous release: the
        # server has to accept it and rebuild it in the background.
        self.assertIn('"holo_electrico",', server)
        self.assertIn("EXTRA_PUBLISHED_SLOTS", server)
        self.assertIn("_catalog_needs_rebuild", server)
        self.assertIn("_schedule_catalog_rebuild", server)
        self.assertIn("CATALOG_REBUILD_COOLDOWN_SECONDS", server)

    def test_three_hologram_profile_slots_are_allowed_for_activation(self):
        allowed = SOURCE.split(
            "let allowedHolograms: Set<DRTBundledPatchSlot> = [", 1
        )[1].split("]", 1)[0]
        self.assertIn(".holoMarihuana", allowed)
        self.assertIn(".holoFantasmas", allowed)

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
        self.assertIn("DRTLocalPatchBundle.package(for: slot)", SOURCE)
        self.assertIn("digest == entry.sha256", LOCAL)
        self.assertIn("DevicePatchService.apply(project: package.project)", SOURCE)
        self.assertIn("PatchPathValidator.canonicalRelativePath", SOURCE)


if __name__ == "__main__":
    unittest.main()
