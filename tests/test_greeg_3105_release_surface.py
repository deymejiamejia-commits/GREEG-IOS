"""Regression: released IPA does not advertise descriptive internal markers.

This tests CI rewriting in isolation; actual Mach-O builds are separately
audited. Opaque names and base64 are NOT cryptographic security controls.
"""
from __future__ import annotations

import plistlib
import tempfile
import unittest
from pathlib import Path

from scripts.minimize_release_surface import convert, BASE, PATCH_KEYS


class ProtectedReleaseSurfaceTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def build_fixture(self, app: str) -> Path:
        directory = self.root / BASE[app]
        directory.mkdir()
        for i in range(16):
            (directory / f"f{i}.swift").write_text(
                """
final class PatchProjectStore {}
enum PatchWorkspaceService {}
enum DRTPrivatePatchMetadata {}
let service = "com.vmstore.private-patch-metadata.APP"
let endpoint = DRTObfuscatedEndpoints.$patchAPIURL
let configured = DRTObfuscatedEndpoints.$licenseValidationURL
guard let url = URL(string: configured)
let base = URL(string: endpoint),
#if DEBUG
let debugLicenseKey = "VM_STORE_LICENSE_URL"
let debugPatchKey = "VM_STORE_PATCH_API_URL"
#endif
""".replace("APP", app).replace("VM_STORE_PATCH_API_URL", PATCH_KEYS[app]),
                encoding="utf-8"
            )
        with (directory / "Info.plist").open("wb") as file:
            plistlib.dump({
                "VM_STORE_LICENSE_URL":
                    "https://vm-store-keys.onrender.com/api/validate",
                PATCH_KEYS[app]:
                    "https://private.example.invalid"
            }, file)
        (directory / "DRTServerTrustPinning.swift").write_text(
            """
enum DRTObfuscatedEndpoints {
    // Values are injected by minimize_release_surface.py in the disposable Release checkout.
    static let licenseValidationURL = ""
    static let patchAPIURL = ""
}
""",
            encoding="utf-8"
        )
        return directory

    def test_rewrites_sources_and_config_without_plain_urls(self) -> None:
        for app in BASE:
            with self.subTest(app=app):
                directory = self.build_fixture(app)
                changed = convert(self.root, app, disposable_build=True)
                self.assertEqual(changed, 17)
                text = (directory / "f0.swift").read_text(encoding="utf-8")
                self.assertNotIn("PatchProjectStore", text)
                self.assertNotIn("PatchWorkspaceService", text)
                self.assertNotIn("com.vmstore.private-patch-metadata", text)
                self.assertNotIn("VM_STORE_LICENSE_URL", text)
                self.assertNotIn("VM_STORE_PATCH_API_URL", text)
                self.assertNotIn("vm-store-keys.onrender.com", text)
                self.assertIn("VXComponentA", text)
                self.assertIn("DRTObfuscatedEndpoints.patchAPIURL", text)
                self.assertNotIn("DRTObfuscatedEndpoints.$patchAPIURL", text)
                self.assertIn("DRTObfuscatedEndpoints.licenseValidationURL", text)
                self.assertNotIn("DRTObfuscatedEndpoints.$licenseValidationURL", text)
                pinning = (directory / "DRTServerTrustPinning.swift").read_text(encoding="utf-8")
                self.assertNotIn("https://vm-store-keys.onrender.com/api/validate", pinning)
                self.assertNotIn("https://private.example.invalid", pinning)
                self.assertIn("static let licenseValidationURL = decode(", pinning)
                self.assertIn("static let patchAPIURL = decode(", pinning)
                self.assertIn("@inline(never)", pinning)
                with (directory / "Info.plist").open("rb") as file:
                    info = plistlib.load(file)
                self.assertNotIn("VM_STORE_LICENSE_URL", info)
                self.assertIs(info["UIFileSharingEnabled"], False)
                self.assertNotIn("E0", info)
                self.assertNotIn("E1", info)
                self.assertNotIn("https://vm-store-keys.onrender.com/api/validate", str(info))
                self.assertNotIn("https://private.example.invalid", str(info))

    def test_refuses_to_touch_persistent_checkout(self) -> None:
        self.build_fixture("3105")
        with self.assertRaises(ValueError):
            convert(self.root, "3105", disposable_build=False)

    def test_invalid_http_endpoint_fails_closed(self) -> None:
        d = self.build_fixture("3106")
        with (d / "Info.plist").open("rb") as file:
            info = plistlib.load(file)
        info[PATCH_KEYS["3106"]] = "http://example.invalid"
        with (d / "Info.plist").open("wb") as file:
            plistlib.dump(info, file)
        with self.assertRaises(ValueError):
            convert(self.root, "3106", disposable_build=True)


if __name__ == "__main__":
    unittest.main()
