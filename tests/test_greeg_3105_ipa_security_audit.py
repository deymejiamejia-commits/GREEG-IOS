from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

from scripts.audit_protected_ipa import scan


class CompiledIPASecurityAuditTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.app = Path(self.temporary.name) / "Release.app"
        self.app.mkdir()
        (self.app / "Info.plist").write_bytes(b"test plist")

    def test_allows_normal_ui_media_and_server_url(self):
        (self.app / "appbin").write_bytes(b"generic user interface text")
        (self.app / "background.mp4").write_bytes(b"synthetic video data")
        (self.app / "endpoint.txt").write_bytes(b"https://api.example.com")
        self.assertEqual(scan(self.app), [])

    def test_rejects_generic_embedded_target_directory_prefix(self):
        (self.app / "appbin").write_bytes(b"Documents/contentcache/")
        self.assertTrue(scan(self.app))

    def test_rejects_generic_utf16_target_directory_prefix(self):
        (self.app / "appbin").write_bytes("Documents/contentcache/".encode("utf-16le"))
        self.assertTrue(scan(self.app))

    def test_rejects_concrete_randomized_filename_in_target_path(self):
        (self.app / "appbin").write_bytes(
            b"prefix Documents/contentcache/Optional/ios/something/assetindexer.U6Zffc4AbCdEfGhIjKlMnOp suffix"
        )
        self.assertTrue(scan(self.app))

    def test_rejects_utf16_concrete_filename_little_endian(self):
        (self.app / "appbin").write_bytes(
            "Documents/contentcache/Compulsory/ios/assetindexer.ABCDEFGHIJKLMN".encode("utf-16le")
        )
        self.assertTrue(scan(self.app))

    def test_rejects_utf16_concrete_filename_big_endian(self):
        (self.app / "appbin").write_bytes(
            "Documents/contentcache/Optional/ios/shaders.ABCDEFGHIJKLMN".encode("utf-16be")
        )
        self.assertTrue(scan(self.app))

    def test_rejects_case_variant_concrete_filename(self):
        (self.app / "appbin").write_bytes(
            b"documents/CONTENTCACHE/optional/IOS/OPTIONALMAP_PONY.ABCDEFGHIJKLMN"
        )
        self.assertTrue(scan(self.app))

    def test_rejects_local_outfit_catalog_bundle(self):
        catalog = self.app / "AlokModel" / "catalogo_ropa.json"
        catalog.parent.mkdir(parents=True)
        catalog.write_text('{"items":{}}', encoding="utf-8")
        self.assertTrue(scan(self.app))

    def test_rejects_randomized_filename_without_folder(self):
        (self.app / "appbin").write_bytes(b"assetindexer.ABCDEFGHIJKLMNOPQRSTUV")
        self.assertTrue(scan(self.app))

    def test_rejects_embedded_instrumentation_library(self):
        library = self.app / "Frameworks" / "FridaGadget.dylib"
        library.parent.mkdir()
        library.write_bytes(b"pretend dylib")
        self.assertTrue(scan(self.app))

    def test_rejects_instrumentation_directory_case_insensitively(self):
        library = self.app / "Frameworks" / "ELLEKIT.framework" / "stub"
        library.parent.mkdir(parents=True)
        library.write_bytes(b"pretend framework")
        self.assertTrue(scan(self.app))

    def test_rejects_server_only_signing_material(self):
        (self.app / "appbin").write_bytes(
            b"client code: VM_PRIVATE_STORAGE_SIGNING_SEED_B64"
        )
        self.assertTrue(scan(self.app))

    def test_rejects_private_key_material(self):
        (self.app / "appbin").write_bytes(
            b"-----BEGIN PRIVATE KEY-----\\n"
        )
        self.assertTrue(scan(self.app))

    def test_rejects_descriptive_internal_identifiers(self):
        for value in (
            b"PatchProjectStore",
            b"PatchWorkspaceService",
            b"VM_STORE_PATCH_API_URL",
            b"com.vmstore.private-patch-metadata.3106",
            b"vm-store-keys.onrender.com/api/validate",
            b"greeg-3105-private-patches-v2.onrender.com",
            b"catalgo-de-itunes.onrender.com",
            b"client-private-key.p256",
            b"catalogo_ropa.json",
        ):
            with self.subTest(marker=value):
                (self.app / "payload").write_bytes(value)
                self.assertTrue(scan(self.app))

    def test_allows_generic_target_path_symbol(self):
        (self.app / "appbin").write_bytes(b"targetPath")
        self.assertEqual(scan(self.app), [])

    def test_allows_public_tls_certificate_fingerprints(self):
        fingerprints = (
            b"96bcec06264976f37460779acf28c5a7cfe8a3c0aae11a8ffcee05c0bddf08c6",
            b"69729b8e15a86efc177a57afb7171dfc64add28c2fca8cf1507e34453ccb1470",
            b"d947432abde7b7fa90fc2e6b59101b1280e0e1c7e4e40fa3c6887fff57a7f4cf",
            b"8d25cd97229dbf70356bda4eb3cc734031e24cf00fafcfd32dc76eb5841c7ea8",
            b"34d8a73ee208d9bcdb0d956520934b4e40e69482596e8b6f73c8426b010a6f48",
            b"349dfa4058c5e263123b398ae795573c4e1313c83fe68f93556cd5e8031b3c7d",
        )
        (self.app / "tls-pins").write_bytes(b"\\n".join(fingerprints))
        self.assertEqual(scan(self.app), [])


    def test_tls_pinning_is_wired_to_private_patch_delivery(self):
        root = Path(__file__).resolve().parents[1]
        pinning = (root / "ThreeOneOSFive" / "DRTServerTrustPinning.swift").read_text(encoding="utf-8")
        delivery = (root / "ThreeOneOSFive" / "DRTBundledPatchService.swift").read_text(encoding="utf-8")
        project = (root / "ThreeOneOSFive.xcodeproj" / "project.pbxproj").read_text(encoding="utf-8")
        self.assertIn("static let patchAPIURL", pinning)
        self.assertIn("static let licenseValidationURL", pinning)
        self.assertIn("@inline(never)", pinning)
        self.assertIn("SecTrustEvaluateWithError", pinning)
        self.assertIn("SecPolicyCreateSSL(true, expectedHost", pinning)
        self.assertIn("SecTrustCopyCertificateChain", pinning)
        self.assertIn("delegate: pinningDelegate", delivery)
        self.assertNotIn("ConfidentialKit", project)
        self.assertNotIn("swift-confidential", project)
        self.assertIn("DRTServerTrustPinning.swift", project)
        self.assertIn("DRTServerTrustPinning.swift", project)

    def test_project_does_not_copy_local_outfit_catalog_into_app(self):
        root = Path(__file__).resolve().parents[1]
        project = (root / "ThreeOneOSFive.xcodeproj" / "project.pbxproj").read_text(encoding="utf-8")
        self.assertNotIn("AlokModel in Resources", project)
        self.assertIn("path = AlokModel;", project)

    def test_rejects_unprotected_package(self):
        (self.app / "raw.3105").write_bytes(b"example data")
        self.assertTrue(scan(self.app))

    def test_rejects_encrypted_3105_package_magic_even_if_renamed(self):
        disguised = self.app / "Resources" / "cache.dat"
        disguised.parent.mkdir()
        disguised.write_bytes(b"prefix G3105AESG1 encrypted payload")
        self.assertTrue(scan(self.app))

    def test_rejects_protected_package_container_directory(self):
        package = self.app / "ProtectedPackages" / "aim_drag.bin"
        package.parent.mkdir()
        package.write_bytes(b"renamed encrypted payload")
        self.assertTrue(scan(self.app))

    def test_rejects_empty_protected_package_container_directory(self):
        (self.app / "ProtectedPackages").mkdir()
        self.assertTrue(scan(self.app))

    def test_rejects_runtime_encrypted_package_cache_inside_ipa(self):
        package = self.app / "Application Support" / "DRTEncryptedShortcutPackages" / "drag.cache"
        package.parent.mkdir(parents=True)
        package.write_bytes(b"encrypted cache")
        self.assertTrue(scan(self.app))


if __name__ == "__main__":
    unittest.main()
