from __future__ import annotations

import plistlib
import tempfile
import unittest
from pathlib import Path

from scripts.prepare_greeg_3105_protected_build import prepare


class Protected3105BuildTests(unittest.TestCase):
    def setUp(self) -> None:
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        self.root = Path(self.folder.name)
        base = self.root / "ThreeOneOSFive"
        assets = base / "Assets.xcassets"
        assets.mkdir(parents=True)
        for i in range(23):
            (assets / f"DRTVaultExample{i}.dataset").mkdir()
        keep = assets / "VMStoreVIPLogin.imageset"
        keep.mkdir()
        (keep / "login.jpg").write_bytes(b"keep me")
        package_dir = base / "ProtectedPackages"
        package_dir.mkdir()
        (package_dir / "aim_drag.3105").write_bytes(b"old package")
        (package_dir / "renamed.cache").write_bytes(b"G3105AESG1 encrypted payload")
        (base / "DRTBundledPatchService.swift").write_text(
            "guard GREEGProtectedPatchDelivery.isEnabled else { throw error }\\n"
            "try ensureRemoteCatalog()\\n"
            "let data = try GREEGProtectedPatchDelivery.download(slot, cacheOnly: cacheOnly)\\n",
            encoding="utf-8",
        )
        with (base / "Info.plist").open("wb") as out:
            plistlib.dump({"CFBundleDisplayName": "X TERMINIO"}, out)

    def test_refuses_non_ephemeral(self) -> None:
        with self.assertRaises(ValueError):
            prepare(self.root, "https://example.com", disposable_build=False)
        self.assertTrue((self.root / "ThreeOneOSFive/Assets.xcassets/DRTVaultExample0.dataset").exists())

    def test_rejects_http_without_deleting(self) -> None:
        with self.assertRaises(ValueError):
            prepare(self.root, "http://example.com", disposable_build=True)
        self.assertTrue((self.root / "ThreeOneOSFive/Assets.xcassets/DRTVaultExample0.dataset").exists())

    def test_rejects_readable_target_path_without_deleting(self) -> None:
        service = self.root / "ThreeOneOSFive" / "DRTBundledPatchService.swift"
        service.write_text(service.read_text() + 'let path = "Documents/contentcache/Optional/ios/example"\\n')
        with self.assertRaisesRegex(ValueError, "readable game target path"):
            prepare(self.root, "https://example.com", disposable_build=True)
        self.assertTrue((self.root / "ThreeOneOSFive/Assets.xcassets/DRTVaultExample0.dataset").exists())

    def test_private_build_removes_only_patch_data(self) -> None:
        count = prepare(self.root, "https://private.example.com", disposable_build=True)
        self.assertEqual(count, 23)
        base = self.root / "ThreeOneOSFive"
        self.assertTrue((base / "Assets.xcassets/VMStoreVIPLogin.imageset/login.jpg").exists())
        self.assertFalse((base / "Assets.xcassets/DRTVaultExample0.dataset").exists())
        self.assertFalse((base / "ProtectedPackages").exists())
        self.assertFalse(list(base.rglob("*.3105")))
        self.assertFalse(any(b"G3105AESG1" in p.read_bytes() for p in base.rglob("*") if p.is_file()))
        swift = (base / "DRTBundledPatchService.swift").read_text()
        self.assertNotIn("vaultKey", swift)
        self.assertNotIn("encryptedVaultData", swift)
        self.assertNotIn("NSDataAsset", swift)
        self.assertNotIn("Documents/contentcache/", swift)
        with (base / "Info.plist").open("rb") as src:
            self.assertEqual(
                plistlib.load(src)["GREEG_3105_PATCH_API_URL"],
                "https://private.example.com"
            )


if __name__ == "__main__":
    unittest.main()
