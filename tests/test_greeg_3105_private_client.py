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
    def test_release_uses_bolsa_license_bot_and_private_catalog_gateway(self):
        root = pathlib.Path(__file__).resolve().parents[1]
        info = (root / "ThreeOneOSFive/Info.plist").read_text(encoding="utf-8")
        codemagic = (root / "codemagic.yaml").read_text(encoding="utf-8")
        gateway = "https://itunes-store-private-api.onrender.com"
        license_bot = "https://x-terminio-gregg-bot-new.onrender.com/v1/keys/activate"
        self.assertIn(gateway, info)
        self.assertIn("GREEG_3105_PATCH_API_URL", info)
        self.assertIn(license_bot, info)
        self.assertNotIn("https://itunes-store-keys-bot.onrender.com", info + codemagic)
        self.assertIn(gateway, codemagic)
        self.assertNotIn("nexus-catalogo-privado.onrender.com", info + codemagic)
        self.assertNotIn("nexus-seguridad-3105.onrender.com", info + codemagic)
    def test_no_hardcoded_package_uuid_or_hash(self):
        self.assertIsNone(re.search(
            r'UUID\(uuidString:\s*"[0-9a-fA-F-]{36}"\)', SOURCE
        ))
        # targetPath is allowed only as server-delivered catalog metadata; it is not a hardcoded package path.\n        self.assertIn("let targetPath: String?", SOURCE)\n        self.assertIn("entry(for: slot.privateCatalogKey)?.targetPath", SOURCE)
        self.assertNotIn("expectedProtectedTargetFilenamePrefix", SOURCE)
        self.assertNotIn("expectedProtectedRelativePathSHA256", SOURCE)
        self.assertIn("PatchPathValidator.canonicalRelativePath", SOURCE)
        self.assertIn("digest == slot.bundledSHA256", SOURCE)

    def test_release_catalog_uses_obfuscated_endpoint_after_plist_minimization(self):
        self.assertRegex(SOURCE, r"(?m)^    static var configuredBaseURL: String")
        self.assertIn("return DRTObfuscatedEndpoints.patchAPIURL", SOURCE)
        self.assertIn("#if DEBUG", SOURCE)
        self.assertIn("configuredBaseURL.trimmingCharacters", SOURCE)

    def test_remote_catalog_uses_canonical_slot_mappings(self):
        self.assertIn("var packageID: UUID {", SOURCE)
        self.assertIn("DRTPrivatePatchMetadata.entry(for: privateCatalogKey)?.packageID", SOURCE)
        self.assertNotIn("?? UUID()", SOURCE)
        self.assertIn("UUID(uuid: (0, 0, 0, 0", SOURCE)
        self.assertIn("DRTPrivatePatchMetadata.entry(for: privateCatalogKey)?.sha256", SOURCE)
        self.assertIn("DRTPrivatePatchMetadata.entry(for: privateCatalogKey)?.legacyID", SOURCE)
        for mapping in (
            'case .tocino: return "holo_tocino"',
            'case .neblusa: return "holo_neblusa"',
            'case .holoMorty: return "holo_morty"',
            'case .mencho: return "holo_verde"',
            'case .holoBichoRaro: return "holo_bicho_raro"',
            'case .nexusLogo: return "holo_fuego"',
            'case .bubbles: return "holo_calavera"',
            'case .pablo: return "holo_sangre"',
            'case .holoPersonaje: return "holo_hallowen"',
            'case .holoBorde: return "holo_borde"',
        ):
            self.assertIn(mapping, SOURCE)

    def test_retired_legacy_holograms_are_not_selectable(self):
        ui = (pathlib.Path(__file__).resolve().parents[1] / "ThreeOneOSFive/DRTExternalUI.swift").read_text(encoding="utf-8")
        choice_enum = ui.split("private enum DRTHologramChoice", 1)[1].split("private struct DRTHologramWeaponsSheet", 1)[0]
        self.assertNotIn('case holoMorty =', choice_enum)
        self.assertNotIn('case holoBichoVerde =', choice_enum)
        self.assertIn('ForEach(DRTHologramChoice.allCases', ui)

    def test_device_bound_encryption_is_registered_and_used(self):
        root = pathlib.Path(__file__).resolve().parents[1]
        runtime = (root / "DRTRuntimeIntegrity.swift").read_text(encoding="utf-8")
        attestation = (root / "ThreeOneOSFive/DRTClientAttestation.swift").read_text(encoding="utf-8")
        delivery = (root / "ThreeOneOSFive/DRTBundledPatchService.swift").read_text(encoding="utf-8")
        self.assertIn("encryptionPublicKeyData()", runtime)
        self.assertIn("deriveRawSharedSecret", runtime)
        self.assertIn("encryption_public_key_b64", attestation)
        self.assertIn("AES.GCM.open", attestation)
        self.assertIn('"crypto_version": 2', attestation)
        self.assertIn("HKDF<SHA256>.deriveKey", attestation)
        self.assertIn("envelope.v == 2", attestation)
        self.assertIn("decryptResponse(", delivery)

    def test_private_gateway_source_compiles_and_matches_the_18_active_client_slots(self):
        root = pathlib.Path(__file__).resolve().parents[1]
        gateway_path = root / "services/greeg_3105_private/main.py"
        gateway = gateway_path.read_text(encoding="utf-8")
        # Catch accidental line-joining/syntax damage before release packaging.
        compile(gateway, str(gateway_path), "exec")
        server_match = re.search(
            r"SUPPORTED_SLOTS = frozenset\(\{(.*?)\}\)",
            gateway,
            re.DOTALL,
        )
        client_match = re.search(
            r"let requiredSlots: Set<String> = \[(.*?)\]",
            SOURCE,
            re.DOTALL,
        )
        self.assertIsNotNone(server_match, "Gateway slot contract not found")
        self.assertIsNotNone(client_match, "iOS slot contract not found")
        server_slots = set(re.findall(r'"([a-z][a-z0-9_]*)"', server_match.group(1)))
        client_slots = set(re.findall(r'"([a-z][a-z0-9_]*)"', client_match.group(1)))
        self.assertEqual(len(server_slots), 18)
        self.assertEqual(len(client_slots), 18)
        self.assertEqual(server_slots, client_slots)

    def test_keychain_catalog_is_private_to_this_device(self):
        self.assertIn("SecItemUpdate(query as CFDictionary", SOURCE)
        self.assertIn("kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly", SOURCE)
        # 18 paquetes activos: 8 controles y 10 hologramas.
        for slot in (
            "head",
            "neck",
            "chest",
            "drag",
            "head_antena",
            "body_antena",
            "neck_antena",
            "drag_antena",
            "holo_calavera",
            "holo_fuego",
            "holo_hallowen",
            "holo_sangre",
            "holo_verde",
            "holo_relieve",
            "holo_plasmatic",
            "holo_neblusa",
            "holo_tocino",
            "holo_borde",
        ):
            self.assertIn('"' + slot + '"', SOURCE)
        self.assertIn("requiredSlots.isSubset(of: receivedSlots)", SOURCE)
        self.assertIn("validDynamicKeys", SOURCE)

    def test_activation_preflights_catalog_before_receipt_operations(self):
        self.assertIn("try ensureRemoteCatalog()", SOURCE)
        preflight = SOURCE.split("fileprivate static func preflightTarget", 1)[1].split("fileprivate static func requireExistingGameTarget", 1)[0]
        self.assertIn("bundledPackage(slot, refreshCatalog: true)", preflight)
        self.assertNotIn("refreshCatalogIfNeeded", preflight)
        self.assertIn("static func refreshRemoteCatalogIfNeeded() throws", SOURCE)
        self.assertIn("static func refreshCatalog(force: Bool = false) throws", SOURCE)
        self.assertIn('appendingPathComponent("catalog")', SOURCE)
        self.assertIn("DRTPrivatePatchMetadata.update(raw)", SOURCE)

    def test_validating_selected_slots_checks_catalog_without_downloading_patch_bytes(self):
        validator = SOURCE.split("static func validateSelectedSlots", 1)[1].split(
            "static func refreshRemoteCatalogNow", 1
        )[0]
        self.assertIn("refreshCatalog(force: false)", validator)
        self.assertNotIn("bundledPackage(", validator)
        self.assertNotIn("download(", validator)
        self.assertIn("DRTPrivatePatchMetadata.isEnabled(slot)", validator)

    def test_private_3105_package_target_directory_is_not_mistaken_for_a_filename(self):
        # Storage metadata describes the approved game directory. The actual
        # destination FILE is contained inside the signed .3105 package.
        self.assertIn("PatchPathValidator.canonicalRelativePath(serverTarget)", SOURCE)
        self.assertIn('rule.relativePath.hasPrefix(serverTarget + "/")', SOURCE)
        self.assertIn("GREEGProtectedPatchDelivery.download(slot)", SOURCE)
        self.assertIn("digest == slot.bundledSHA256", SOURCE)
        self.assertIn("PatchPackageCodec.decode(data, password: nil)", SOURCE)
        self.assertIn("DevicePatchService.apply(project: package.project)", SOURCE)
        self.assertNotIn("serverTarget != rule.relativePath", SOURCE)

    def test_attestation_private_key_is_non_exportable_secure_enclave_key(self):
        root = pathlib.Path(__file__).resolve().parents[1]
        attestation = (root / "ThreeOneOSFive/DRTClientAttestation.swift").read_text(encoding="utf-8")
        runtime = (root / "DRTRuntimeIntegrity.swift").read_text(encoding="utf-8")
        self.assertIn("import Security", runtime)
        self.assertIn("SecItemCopyMatching", runtime)
        self.assertIn("SecKeyCreateRandomKey", runtime)
        self.assertIn("kSecAttrTokenIDSecureEnclave", runtime)
        self.assertIn("kSecAttrAccessibleWhenUnlockedThisDeviceOnly", runtime)
        self.assertIn(".privateKeyUsage", runtime)
        self.assertIn("DRTSecureEnclaveDeviceKey", attestation)
        self.assertNotIn("P256.Signing.PrivateKey()", runtime)
        self.assertNotIn("keyFileName = \"a.bin\"", runtime)
        self.assertIn('storageURL(fileName: "a.bin")', runtime)
        self.assertIn("removeItem(at: legacyKeyURL)", runtime)


    def test_selection_requires_explicit_activate_and_deactivate_buttons(self):
        workflow = SOURCE.split("struct DRTSelectionWorkflow: View", 1)[1]
        selection_ui = workflow.split("private func activateSelection()", 1)[0]
        activation = workflow.split("private func activateSelection()", 1)[1].split(
            "private func deactivateSelection()", 1
        )[0]
        deactivation = workflow.split("private func deactivateSelection()", 1)[1]

        # Selecting a card only changes pending UI state; it never applies a patch.
        self.assertIn("hologram = hologram == slot ? nil : slot", selection_ui)
        self.assertIn("aim = aim == slot ? nil : slot", selection_ui)
        self.assertNotIn("texture = texture == slot ? nil : slot", selection_ui)
        self.assertNotIn("DRTCombinedPatchCoordinator.apply", selection_ui)
        self.assertNotIn("DRTCombinedPatchCoordinator.deactivate", selection_ui)

        # Applying and restoring are explicit, separate user actions.
        self.assertIn(':"ACTIVAR"', selection_ui.replace(" ", ""))
        self.assertIn(':"DESACTIVAR"', selection_ui.replace(" ", ""))
        self.assertIn("Button(action: activateSelection)", selection_ui)
        self.assertIn("Button(action: deactivateSelection)", selection_ui)
        self.assertIn("DRTCombinedPatchCoordinator.apply(selected)", activation)
        self.assertIn("DRTCombinedPatchCoordinator.deactivate(selected)", deactivation)
        self.assertIn("activatedSlotsKey", activation)
        self.assertIn("activatedSlotsKey", deactivation)


    def test_ipa_packaging_keeps_info_plist_at_gbox_root_path(self):
        root = pathlib.Path(__file__).resolve().parents[1]
        workflow = (root / "codemagic.yaml").read_text(encoding="utf-8")
        self.assertIn("ditto", workflow)
        self.assertIn("Payload/3105.app/Info.plist", workflow)
        self.assertIn("test ! -L \"$PLIST_PATH\"", workflow)
        self.assertIn("plistlib.load(stream)", workflow)
        self.assertIn("IPA auditada: Info.plist legible y ubicado en Payload/3105.app/.", workflow)


if __name__ == "__main__":
    unittest.main()
