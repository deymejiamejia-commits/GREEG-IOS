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

    def test_rejects_full_relative_target_path(self):
        (self.app / "appbin").write_bytes(
            b"prefix Documents/contentcache/Optional/ios/something/test.bundle suffix"
        )
        self.assertTrue(scan(self.app))

    def test_rejects_utf16_target_path(self):
        (self.app / "appbin").write_bytes(
            "Documents/contentcache/Compulsory/ios/a.bundle".encode("utf-16le")
        )
        self.assertTrue(scan(self.app))

    def test_rejects_randomized_filename_without_folder(self):
        (self.app / "appbin").write_bytes(b"assetindexer.ABCDEFGHIJKLMNOPQRSTUV")
        self.assertTrue(scan(self.app))

    def test_rejects_embedded_instrumentation_library(self):
        library = self.app / "Frameworks" / "FridaGadget.dylib"
        library.parent.mkdir()
        library.write_bytes(b"pretend dylib")
        self.assertTrue(scan(self.app))

    def test_rejects_server_only_signing_material(self):
        (self.app / "appbin").write_bytes(
            b"client code: VM_PRIVATE_STORAGE_SIGNING_SEED_B64"
        )
        self.assertTrue(scan(self.app))

    def test_rejects_server_to_server_credentials(self):
        for value in (
            b"GREEG_3105_LICENSE_VALIDATOR_TOKEN",
            b"VALIDATOR_API_TOKEN",
            b"BOT_ADMIN_SECRET",
            b"DATABASE_URL",
            b"SUPABASE_SECRET_KEYS",
        ):
            with self.subTest(marker=value):
                (self.app / "payload").write_bytes(value)
                self.assertTrue(scan(self.app))

    def test_rejects_private_key_material(self):
        (self.app / "appbin").write_bytes(
            b"-----BEGIN PRIVATE KEY-----\\n"
        )
        self.assertTrue(scan(self.app))

    def test_rejects_descriptive_internal_identifiers(self):
        for value in (
            b"VM_STORE_PATCH_API_URL",
            b"com.vmstore.private-patch-metadata.3106",
            b"vm-store-keys.onrender.com/api/validate",
            b"drt-3105-license-validator.onrender.com",
        ):
            with self.subTest(marker=value):
                (self.app / "payload").write_bytes(value)
                self.assertTrue(scan(self.app))

    def test_allows_compiler_retained_swift_type_names(self):
        # Release sources and Xcode references are minimized before compile;
        # Swift/Mach-O metadata may still retain these harmless type labels.
        for value in (b"PatchProjectStore", b"PatchWorkspaceService"):
            with self.subTest(marker=value):
                (self.app / "appbin").write_bytes(value)
                self.assertEqual(scan(self.app), [])

    def test_reports_exact_descriptive_marker(self):
        marker = b"VM_STORE_PATCH_API_URL"
        (self.app / "appbin").write_bytes(b"prefix " + marker + b" suffix")
        violations = scan(self.app)
        self.assertEqual(len(violations), 1)
        self.assertIn("VM_STORE_PATCH_API_URL", violations[0])

    def test_rejects_unprotected_package(self):
        (self.app / "raw.3105").write_bytes(b"example data")
        self.assertTrue(scan(self.app))


if __name__ == "__main__":
    unittest.main()
