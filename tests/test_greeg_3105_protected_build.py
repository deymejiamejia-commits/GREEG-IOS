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
            "guard GREEGProtectedPatchDelivery.isEnabled else { throw error }\\n"
            "try ensureRemoteCatalog()\\n"
            "static func download(_ slot: DRTBundledPatchSlot) throws -> Data {\\n"
            "    return try post(to: url(for: slot), maximumBytes: 32 * 1024 * 1024)\\n"
            "}\\n",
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

    def test_deduplicated_prefetch_download_is_allowed(self) -> None:
        service = self.root / "ThreeOneOSFive" / "DRTBundledPatchService.swift"
        service.write_text(
            "try ensureRemoteCatalog()\\n"
            "static func download(_ slot: DRTBundledPatchSlot) throws -> Data {\\n"
            "    return try packageMemoryCache.serializedDownload(for: key) {\\n"
            "        if let cached = packageMemoryCache.data(for: key, sha256: sha) {\\n"
            "            return cached\\n"
            "        }\\n"
            "        let data = try post(to: url(for: slot), maximumBytes: 32 * 1024 * 1024)\\n"
            "        packageMemoryCache.store(data, for: key, sha256: sha)\\n"
            "        return data\\n"
            "    }\\n"
            "}\\n"
            "private static func post(to url: URL, maximumBytes: Int) throws -> Data {\\n"
            "    fatalError()\\n"
            "}\\n",
            encoding="utf-8",
        )
        self.assertEqual(
            prepare(self.root, "https://private.example.com", disposable_build=True),
            23,
        )

    def test_deduplicated_download_still_requires_authenticated_remote_fetch(self) -> None:
        service = self.root / "ThreeOneOSFive" / "DRTBundledPatchService.swift"
        service.write_text(
            "try ensureRemoteCatalog()\\n"
            "static func download(_ slot: DRTBundledPatchSlot) throws -> Data {\\n"
            "    return try packageMemoryCache.serializedDownload(for: key) {\\n"
            "        return cached\\n"
            "    }\\n"
            "}\\n",
            encoding="utf-8",
        )
        with self.assertRaisesRegex(ValueError, "Direct remote package download"):
            prepare(self.root, "https://private.example.com", disposable_build=True)
        self.assertTrue(
            (self.root / "ThreeOneOSFive/Assets.xcassets/DRTVaultExample0.dataset").exists()
        )

    def test_private_build_removes_only_patch_data(self) -> None:
        count = prepare(self.root, "https://private.example.com", disposable_build=True)
        self.assertEqual(count, 23)
        base = self.root / "ThreeOneOSFive"
        self.assertTrue((base / "Assets.xcassets/VMStoreVIPLogin.imageset/login.jpg").exists())
        self.assertFalse((base / "Assets.xcassets/DRTVaultExample0.dataset").exists())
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
