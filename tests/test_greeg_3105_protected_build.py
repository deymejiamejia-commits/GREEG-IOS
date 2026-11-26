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
        (base / "DRTBundledPatchService.swift").write_text(
            'private static let vaultKey = Data(base64Encoded: "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=")!\n'
            'private static let avatarPath = "Documents/contentcache/Compulsory/ios/gameassetbundles/avatar/assetindexer.U6Zffc4"\n'
            'private static let hologramPath = "Documents/contentcache/Optional/ios/gameassetbundles/shaders.P0K3UG2"\n'
            'private static let skyPath = "Documents/contentcache/Optional/ios/gameassetbundles/optionalmap_pony.aDRiwWZ"\n'
        )
        (base / "AlokModel").mkdir()
        (base / "AlokModel" / "catalogo_ropa.json").write_text('{"items":{"private-id":{}}}')
        for name in ("GreggAtlasSkinDetail", "GreggAtlasSkinStylized"):
            folder = assets / f"{name}.dataset"
            folder.mkdir()
            (folder / "contents.bin").write_bytes(b"unused texture")
        (assets / "VMOutfitCatalog.dataset").mkdir()
        (assets / "VMOutfitCatalog.dataset" / "wardrobe.json").write_text('{"items":{}}')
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

    def test_private_build_removes_unused_catalogs(self) -> None:
        prepare(self.root, "https://private.example.com", disposable_build=True)
        base = self.root / "ThreeOneOSFive"
        self.assertFalse((base / "AlokModel" / "catalogo_ropa.json").exists())
        self.assertFalse((base / "Assets.xcassets" / "VMOutfitCatalog.dataset").exists())
        self.assertFalse((base / "Assets.xcassets" / "GreggAtlasSkinDetail.dataset").exists())
        self.assertFalse((base / "Assets.xcassets" / "GreggAtlasSkinStylized.dataset").exists())

    def test_private_build_removes_only_patch_data(self) -> None:
        count = prepare(self.root, "https://private.example.com", disposable_build=True)
        self.assertEqual(count, 23)
        base = self.root / "ThreeOneOSFive"
        self.assertTrue((base / "Assets.xcassets/VMStoreVIPLogin.imageset/login.jpg").exists())
        self.assertFalse((base / "Assets.xcassets/DRTVaultExample0.dataset").exists())
        swift = (base / "DRTBundledPatchService.swift").read_text()
        self.assertIn("Data(repeating: 0, count: 32)", swift)
        self.assertNotIn("assetindexer.U6Zffc4", swift)
        with (base / "Info.plist").open("rb") as src:
            self.assertEqual(
                plistlib.load(src)["GREEG_3105_PATCH_API_URL"],
                "https://private.example.com"
            )


if __name__ == "__main__":
    unittest.main()
