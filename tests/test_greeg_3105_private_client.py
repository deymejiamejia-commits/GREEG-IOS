"""Static regression tests for absence of embedded patch UUID and SHA tables.

These tests protect the IPA source and do not replace an Xcode compilation.
"""
import pathlib
import re
import unittest

SOURCE = (pathlib.Path(__file__).resolve().parents[1] / "ThreeOneOSFive/DRTBundledPatchService.swift").read_text(
    encoding="utf-8"
)
UI_SOURCE = (pathlib.Path(__file__).resolve().parents[1] / "ThreeOneOSFive/DRTExternalUI.swift").read_text(
    encoding="utf-8"
)
REMOTE_UI_SOURCE = (pathlib.Path(__file__).resolve().parents[1] / "services/greeg_3105_private/nexus_ui.py").read_text(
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

    def test_release_catalog_uses_obfuscated_endpoint_not_removed_plist_key(self):
        self.assertIn("private static var configuredBaseURL: String", SOURCE)
        self.assertIn("#if DEBUG", SOURCE)
        self.assertIn("return DRTObfuscatedEndpoints.patchAPIURL", SOURCE)

    def test_keychain_catalog_is_private_to_this_device(self):
        self.assertIn("SecItemUpdate(query as CFDictionary", SOURCE)
        self.assertIn("kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly", SOURCE)
        for slot in ("head", "neck", "chest", "drag", "head_antena", "body_antena", "neck_antena", "drag_antena", "bubbles", "nexus_logo", "holo_personaje", "pablo", "mencho", "holo_morty", "holo_bicho_verde", "holo_gregg", "sky_mia", "sky_scarface", "sky_nexus", "texture_goku", "texture_gordo", "texture_javier_miller", "texture_maduro_nike", "texture_maduro_normal", "texture_maduro_preso_2", "texture_presidente_el_salvador", "texture_zelika_gordo", "texture_zelika_normal",):
            self.assertIn(f'"{slot}"', SOURCE)
        self.assertIn("let allowedSlots = requiredSlots", SOURCE)
        self.assertIn('"nexus_logo"', SOURCE)
        self.assertIn('"holo_personaje"', SOURCE)
        self.assertIn('"bubbles"', SOURCE)
        self.assertIn("requiredSlots.isSubset(of: Set(manifest.slots.keys))", SOURCE)
        self.assertIn("Set(manifest.slots.keys).isSubset(of: allowedSlots)", SOURCE)

    def test_remote_ui_exposes_only_the_six_enabled_textures(self):
        self.assertEqual(REMOTE_UI_SOURCE.count('data-action="texture"'), 6)
        self.assertIn('data-slot="TEXTURE_PRESIDENTE_EL_SALVADOR"', REMOTE_UI_SOURCE)
        self.assertNotIn('data-name="MADURO NIKE"', REMOTE_UI_SOURCE)
        self.assertNotIn('data-name="ZELIKA NORMAL"', REMOTE_UI_SOURCE)
        self.assertIn('send("save",JSON.stringify(selection))', REMOTE_UI_SOURCE)
        self.assertIn('h:document.querySelector(".holo.selected")', REMOTE_UI_SOURCE)
        self.assertIn('t:document.querySelector("#textures .item.selected")', REMOTE_UI_SOURCE)

    def test_presidente_texture_is_saved_for_shortcuts_not_applied_on_tap(self):
        self.assertIn("slot = .texturePresidenteElSalvador", UI_SOURCE)
        self.assertIn("La textura queda seleccionada para el perfil de Atajos.", UI_SOURCE)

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
