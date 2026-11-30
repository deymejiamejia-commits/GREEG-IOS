"""Validate that only an intact, correctly named Mach-O IPA gets a release digest."""
import pathlib
import plistlib
import tempfile
import unittest
import zipfile

from scripts.release_integrity_manifest import inspect


class ReleaseIntegrityTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = pathlib.Path(self.tmp.name)
        self.ipa = self.root / "Release.ipa"

    def make_ipa(self, name="X TERMINIO", binary=b"\xcf\xfa\xed\xfeTEST"):
        info = {
            "CFBundleDisplayName": name,
            "CFBundleExecutable": "3105",
            "CFBundleIdentifier": "test.unsigned.app",
        }
        with zipfile.ZipFile(self.ipa, "w") as archive:
            archive.writestr("Payload/Test.app/Info.plist", plistlib.dumps(info))
            archive.writestr("Payload/Test.app/3105", binary)

    def test_macho_digest_is_stable_for_intact_archive(self):
        self.make_ipa()
        report = inspect(self.ipa, "X TERMINIO")
        self.assertEqual(len(report["ipa_sha256"]), 64)
        self.assertEqual(len(report["executable_sha256"]), 64)
        self.assertFalse(report["apple_signature_verified"])

    def test_wrong_brand_or_non_macho_rejected(self):
        self.make_ipa(name="Wrong")
        with self.assertRaises(ValueError):
            inspect(self.ipa, "X TERMINIO")
        self.make_ipa(binary=b"NOT A MACH-O")
        with self.assertRaises(ValueError):
            inspect(self.ipa, "X TERMINIO")

    def test_changes_produce_different_digest(self):
        self.make_ipa()
        before = inspect(self.ipa, "X TERMINIO")["ipa_sha256"]
        with zipfile.ZipFile(self.ipa, "a") as archive:
            archive.writestr("Payload/Test.app/new.txt", "tampered")
        after = inspect(self.ipa, "X TERMINIO")["ipa_sha256"]
        self.assertNotEqual(before, after)


if __name__ == "__main__":
    unittest.main()
