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
        self.assertIn("manifest.slots.count == 21", SOURCE)

    def test_protected_target_path_is_not_embedded_in_client(self):
        self.assertNotIn("expectedProtectedRelativePath", SOURCE)
        self.assertNotIn("shaders.P0K3UG2", SOURCE)
        self.assertIn("PatchPathValidator.canonicalRelativePath(rule.relativePath)", SOURCE)
        self.assertIn("!rule.relativePath.contains(\"..\")", SOURCE)
        self.assertIn("!rule.relativePath.hasPrefix(\"/\")", SOURCE)

    def test_license_login_uses_private_delivery_proxy(self):
        import plistlib
        root = pathlib.Path(__file__).resolve().parents[1]
        with (root / "ThreeOneOSFive/Info.plist").open("rb") as stream:
            info = plistlib.load(stream)
        self.assertEqual(
            info["VM_STORE_LICENSE_URL"],
            "https://drt-3105-private-delivery.onrender.com/api/v1/validate",
        )
        external_ui = (root / "ThreeOneOSFive/DRTExternalUI.swift").read_text(encoding="utf-8")
        self.assertIn('object(forInfoDictionaryKey: "VM_STORE_LICENSE_URL")', external_ui)
        self.assertNotIn("drt-3105-license-validator.onrender.com", external_ui)

    def test_transaction_journal_is_encrypted_and_legacy_is_migrated(self):
        transaction = (pathlib.Path(__file__).resolve().parents[1] / "ThreeOneOSFive/helpers/PatchTransaction.swift").read_text(encoding="utf-8")
        self.assertIn("PatchJournalCipher.seal(plaintext)", transaction)
        self.assertIn("PatchJournalCipher.open(stored)", transaction)
        self.assertIn("AES.GCM.seal", transaction)
        self.assertIn("AES.GCM.open", transaction)
        self.assertIn("kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly", transaction)
        self.assertIn("FileProtectionType.completeUntilFirstUserAuthentication", transaction)
        self.assertIn("try writeJournal(legacy, to: url)", transaction)
        self.assertNotIn("try encoder.encode(journal).write(to: url, options: .atomic)", transaction)

    def test_ios_timeout_covers_validator_retry_budget(self):
        root = pathlib.Path(__file__).resolve().parents[1]
        backend = (root / "services/greeg_3105_private/main.py").read_text(encoding="utf-8")
        self.assertIn("request.timeoutInterval = 112", SOURCE)
        self.assertIn("semaphore.wait(timeout: .now() + 120)", SOURCE)
        self.assertIn("retry_delays = (12.0, 15.0, 18.0, 20.0)", backend)
        self.assertIn("httpx.Timeout(8.0, connect=5.0)", backend)
        worst_case = 5 * 8 + sum((12, 15, 18, 20))
        self.assertEqual(worst_case, 105)
        self.assertLess(worst_case, 112)
        self.assertLess(112, 120)

    def test_shortcut_preflights_catalog_before_receipt_operations(self):
        self.assertIn("static func refreshCatalog() throws", SOURCE)
        self.assertIn('appendingPathComponent("catalog")', SOURCE)
        self.assertIn("DRTPrivatePatchMetadata.update(raw)", SOURCE)
        coordinator = SOURCE.split("private enum DRTCombinedPatchCoordinator", 1)[1]
        self.assertIn("try DRTBundledPatchService.ensureRemoteCatalog()", coordinator)

        toggle = SOURCE.split("static func toggle(", 1)[1].split(
            "static func deactivateAll()", 1
        )[0]
        self.assertIn("let alreadyActive = activeSlot(in: slot.group) == slot", toggle)
        self.assertIn("if !alreadyActive {\n            try ensureRemoteCatalog()", toggle)

        deactivate_all = SOURCE.split("static func deactivateAll() throws -> Int {", 1)[1].split(
            "\n    fileprivate static func", 1
        )[0]
        self.assertNotIn("ensureRemoteCatalog()", deactivate_all)
        shortcut_deactivate = SOURCE.split("func deactivate() throws -> Int {", 1)[1].split(
            "\n    }\n}", 1
        )[0]
        self.assertNotIn("ensureRemoteCatalog()", shortcut_deactivate)
        self.assertIn("static var openAppWhenRun: Bool = false", SOURCE)

if __name__ == "__main__":
    unittest.main()
