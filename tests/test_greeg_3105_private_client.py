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
    def test_release_uses_shared_gateway_for_license_and_private_catalog(self):
        root = pathlib.Path(__file__).resolve().parents[1]
        info = (root / "ThreeOneOSFive/Info.plist").read_text(encoding="utf-8")
        codemagic = (root / "codemagic.yaml").read_text(encoding="utf-8")
        gateway = "https://nexus-catalogo-privado.onrender.com"
        self.assertIn(gateway + "/api/validate", info)
        self.assertIn(gateway, info)
        self.assertIn(gateway, codemagic)
        self.assertNotIn("nexus-seguridad-3105.onrender.com", info + codemagic)
    def test_no_hardcoded_package_uuid_or_hash(self):
        self.assertIsNone(re.search(
            r'UUID\(uuidString:\s*"[0-9a-fA-F-]{36}"\)', SOURCE
        ))
        pinned_path_hash = "38cb0d63890d12a99a45be66dff18f76771dc9b42860fbfe0c7f70d9013c020d"
        self.assertIn(pinned_path_hash, SOURCE)
        self.assertIsNone(re.search(
            r'(?<![0-9a-f])[a-f0-9]{64}(?![0-9a-f])',
            SOURCE.replace(pinned_path_hash, "")
        ))
        self.assertIn("var expectedProtectedTargetFilenamePrefix: String?", SOURCE)
        self.assertIn("case .avatar: return nil", SOURCE)
        self.assertIn("case .hologram: return \"shaders.\"", SOURCE)
        self.assertIn("PatchPathValidator.canonicalRelativePath", SOURCE)
        self.assertIn("hasPrefix(expectedPrefix)", SOURCE)
        self.assertIn("var expectedProtectedRelativePathSHA256: String?", SOURCE)
        self.assertIn("if let requiredPathHash = slot.expectedProtectedRelativePathSHA256", SOURCE)

    def test_release_catalog_uses_obfuscated_endpoint_after_plist_minimization(self):
        self.assertRegex(SOURCE, r"(?m)^    static var configuredBaseURL: String")
        self.assertIn("return DRTObfuscatedEndpoints.patchAPIURL", SOURCE)
        self.assertIn("#if DEBUG", SOURCE)
        self.assertIn("configuredBaseURL.trimmingCharacters", SOURCE)

    def test_remote_catalog_replaces_old_static_mappings(self):
        self.assertIn("var packageID: UUID {", SOURCE)
        self.assertIn("DRTPrivatePatchMetadata.entry(for: privateCatalogKey)?.packageID", SOURCE)
        self.assertNotIn("?? UUID()", SOURCE)
        self.assertIn("UUID(uuid: (0, 0, 0, 0", SOURCE)
        self.assertIn("DRTPrivatePatchMetadata.entry(for: privateCatalogKey)?.sha256", SOURCE)
        self.assertIn("DRTPrivatePatchMetadata.entry(for: privateCatalogKey)?.legacyID", SOURCE)
        self.assertIn('case .tocino, .holoMorty: return "holo_morty"', SOURCE)
        self.assertIn('case .holoBichoRaro: return "holo_bicho_verde"', SOURCE)
        self.assertIn('case .greggPersonalizado, .holoGreggLogo: return "holo_gregg"', SOURCE)
        self.assertIn("DRTPrivatePatchMetadata.entry(for: privateCatalogKey)?.packageID", SOURCE)
        self.assertIn("DRTPrivatePatchMetadata.entry(for: privateCatalogKey)?.sha256", SOURCE)
        self.assertIn("DRTPrivatePatchMetadata.entry(for: privateCatalogKey)?.legacyID", SOURCE)

    def test_legacy_holograms_resolve_to_shared_catalog_slots(self):
        ui = (pathlib.Path(__file__).resolve().parents[1] / "ThreeOneOSFive/DRTExternalUI.swift").read_text(encoding="utf-8")
        self.assertIn('"HOLO MORTY"', ui)
        self.assertIn('slot = .holoMorty', ui)
        self.assertIn('"HOLO BICHO RARO"', ui)
        self.assertIn('slot = .holoBichoRaro', ui)
        self.assertIn('"HOLO GREGG LOGO"', ui)
        self.assertIn('slot = .holoGreggLogo', ui)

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

    def test_private_gateway_source_compiles_and_matches_the_28_client_slots(self):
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
        self.assertEqual(len(server_slots), 28)
        self.assertEqual(server_slots, client_slots)

    def test_keychain_catalog_is_private_to_this_device(self):
        self.assertIn("SecItemUpdate(query as CFDictionary", SOURCE)
        self.assertIn("kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly", SOURCE)
        # Catálogo vigente: 8 controles, 8 hologramas, 3 cielos y 9 texturas.
        # Se comprueban las claves reales de catalog_assets, no los alias visuales.
        for slot in (
            "head", "neck", "chest", "drag",
            "head_antena", "body_antena", "neck_antena", "drag_antena",
            "bubbles", "nexus_logo", "holo_personaje", "pablo",
            "mencho", "holo_morty", "holo_bicho_verde", "holo_gregg",
            "sky_mia", "sky_scarface", "sky_nexus",
            "texture_goku", "texture_gordo", "texture_javier_miller",
            "texture_maduro_nike", "texture_maduro_normal", "texture_maduro_preso_2",
            "texture_presidente_el_salvador", "texture_zelika_gordo", "texture_zelika_normal",
        ):
            self.assertIn('"' + slot + '"', SOURCE)
        for alias in (
            'case .mencho: return "mencho"',
            'case .nexusLogo: return "nexus_logo"',
            'case .bubbles: return "bubbles"',
            'case .pablo: return "pablo"',
            'case .holoPersonaje: return "holo_personaje"',
            'case .skyNexus, .cartas: return "sky_nexus"',
            'case .textureMaduroPreso2: return "texture_maduro_preso_2"',
            'case .texturePresidenteElSalvador: return "texture_presidente_el_salvador"',
        ):
            self.assertIn(alias, SOURCE)
        # The mobile API uses server-defined slot aliases, not raw Supabase asset_key names.
        self.assertIn('"holo_personaje"', SOURCE)
        self.assertIn('"sky_nexus"', SOURCE)
        self.assertIn('"texture_maduro_preso_2"', SOURCE)
        self.assertIn('case .mencho: return "mencho"', SOURCE)
        self.assertIn('case .nexusLogo: return "nexus_logo"', SOURCE)
        self.assertIn('case .skyNexus, .cartas: return "sky_nexus"', SOURCE)
        self.assertIn("let allowedSlots = requiredSlots", SOURCE)
        self.assertIn("requiredSlots.isSubset(of: Set(manifest.slots.keys))", SOURCE)
        self.assertIn("Set(manifest.slots.keys).isSubset(of: allowedSlots)", SOURCE)

    def test_shortcut_preflights_catalog_before_receipt_operations(self):
        self.assertIn("try ensureRemoteCatalog()", SOURCE)
        self.assertIn("try DRTBundledPatchService.refreshRemoteCatalogIfNeeded()", SOURCE)
        self.assertIn("static func refreshRemoteCatalogIfNeeded() throws", SOURCE)
        self.assertIn("static func refreshCatalog(force: Bool = false) throws", SOURCE)
        self.assertIn('appendingPathComponent("catalog")', SOURCE)
        self.assertIn("DRTPrivatePatchMetadata.update(raw)", SOURCE)
        self.assertIn("static var openAppWhenRun: Bool = false", SOURCE)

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

if __name__ == "__main__":
    unittest.main()
