"""Static regression tests for absence of embedded patch UUID and SHA tables.

These tests protect the IPA source and do not replace an Xcode compilation.
"""
import pathlib
import re
import unittest

SOURCE = (pathlib.Path(__file__).resolve().parents[1] / "ThreeOneOSFive/DRTBundledPatchService.swift").read_text(
    encoding="utf-8"
)

class ProtectedClientCatalogTests(unittest.TestCase):
    def test_no_hardcoded_package_uuid_or_hash(self):
        self.assertIsNone(re.search(
            r'UUID\(uuidString:\s*"[0-9a-fA-F-]{36}"\)', SOURCE
        ))
        self.assertIsNone(re.search(r'(?<![0-9a-f])[a-f0-9]{64}(?![0-9a-f])', SOURCE))

    def test_remote_catalog_replaces_old_static_mappings(self):
        self.assertIn("var packageID: UUID {", SOURCE)
        self.assertIn("DRTPrivatePatchMetadata.entry(for: rawValue)?.packageID", SOURCE)
        self.assertNotIn("?? UUID()", SOURCE)
        self.assertIn("UUID(uuid: (0, 0, 0, 0", SOURCE)
        self.assertIn("DRTPrivatePatchMetadata.entry(for: rawValue)?.sha256", SOURCE)
        self.assertIn("DRTPrivatePatchMetadata.entry(for: rawValue)?.legacyID", SOURCE)

    def test_keychain_catalog_is_private_to_this_device(self):
        self.assertIn("SecItemUpdate(query as CFDictionary", SOURCE)
        self.assertIn("kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly", SOURCE)
        self.assertIn("let requiredSlots: Set<String>", SOURCE)
        self.assertIn('"bicho_verde"', SOURCE)
        self.assertIn('"morty"', SOURCE)
        self.assertIn('"mencho"', SOURCE)
        self.assertIn('"tocino"', SOURCE)
        for slot in ("fps144", "aim_custom", "goku", "gordo", "zelika_gordo", "javier_miller", "maduro_preso_2"):
            self.assertIn(f'"{slot}"', SOURCE)
        self.assertIn("let allowedSlots = requiredSlots.union(", SOURCE)
        self.assertIn("Set(manifest.slots.keys).isSubset(of: allowedSlots)", SOURCE)
        self.assertNotIn('"holo_personaje"', SOURCE)
        self.assertIn("requiredSlots.isSubset(of: Set(manifest.slots.keys))", SOURCE)
        self.assertIn("Set(manifest.slots.keys).isSubset(of: allowedSlots)", SOURCE)

    def test_shortcut_preflights_catalog_before_receipt_operations(self):
        self.assertIn("try ensureRemoteCatalog()", SOURCE)
        self.assertIn("try DRTBundledPatchService.ensureRemoteCatalog()", SOURCE)
        self.assertIn("static func refreshCatalog(force: Bool = false) throws", SOURCE)
        self.assertIn('appendingPathComponent("catalog")', SOURCE)
        self.assertIn("DRTPrivatePatchMetadata.update(raw)", SOURCE)
        self.assertIn("static var openAppWhenRun: Bool = false", SOURCE)

    def test_attestation_no_longer_uses_keychain_or_secure_enclave(self):
        root = pathlib.Path(__file__).resolve().parents[1]
        attestation = (root / "ThreeOneOSFive/DRTClientAttestation.swift").read_text(encoding="utf-8")
        runtime = (root / "DRTRuntimeIntegrity.swift").read_text(encoding="utf-8")
        for source in (attestation, runtime):
            self.assertNotIn("import Security", source)
            self.assertNotIn("SecItem", source)
            self.assertNotIn("kSec", source)
            self.assertNotIn("Secure Enclave", source)
            self.assertNotIn("DRTBiometricDeviceKey", source)
        self.assertIn("P256.Signing.PrivateKey", runtime)
        self.assertIn("Application Support", runtime)
        self.assertIn("FileProtectionType.completeUntilFirstUserAuthentication", runtime)
        self.assertIn("client-attestation-state.json", attestation)

if __name__ == "__main__":
    unittest.main()
