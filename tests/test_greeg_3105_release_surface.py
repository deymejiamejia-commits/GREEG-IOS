"""Regression: released IPA does not advertise descriptive internal markers.

This tests CI rewriting in isolation; actual Mach-O builds are separately
audited. Opaque names and base64 are NOT cryptographic security controls.
"""
from __future__ import annotations

import base64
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
let endpoint = "VM_STORE_PATCH_API_URL"
let configured = "VM_STORE_LICENSE_URL"
guard let url = URL(string: configured ?? "https://vm-store-keys.onrender.com/api/validate")
let base = URL(string: endpoint),
""".replace("APP", app).replace("VM_STORE_PATCH_API_URL", PATCH_KEYS[app]),
                encoding="utf-8"
            )
        if app == "3105":
            (directory / "helpers").mkdir()
            (directory / "helpers" / "PatchProjectStore.swift").write_text(
                "final class PatchProjectStore {}\\n", encoding="utf-8"
            )
            (directory / "helpers" / "PatchWorkspaceService.swift").write_text(
                "enum PatchWorkspaceService {}\\n", encoding="utf-8"
            )
            project = self.root / "ThreeOneOSFive.xcodeproj"
            project.mkdir()
            (project / "project.pbxproj").write_text(
                "path = PatchProjectStore.swift;\\npath = PatchWorkspaceService.swift;\\n",
                encoding="utf-8",
            )
        with (directory / "Info.plist").open("wb") as file:
            plistlib.dump({
                "VM_STORE_LICENSE_URL":
                    "https://vm-store-keys.onrender.com/api/validate",
                PATCH_KEYS[app]:
                    "https://private.example.invalid"
            }, file)
        return directory

    def test_rewrites_sources_and_config_without_plain_urls(self) -> None:
        for app in BASE:
            with self.subTest(app=app):
                directory = self.build_fixture(app)
                changed = convert(self.root, app, disposable_build=True)
                self.assertEqual(changed, 18 if app == "3105" else 16)
                if app == "3105":
                    self.assertFalse((directory / "helpers" / "PatchProjectStore.swift").exists())
                    self.assertFalse((directory / "helpers" / "PatchWorkspaceService.swift").exists())
                    self.assertTrue((directory / "helpers" / "VXStoreA.swift").is_file())
                    self.assertTrue((directory / "helpers" / "VXStoreB.swift").is_file())
                    project_text = (self.root / "ThreeOneOSFive.xcodeproj" / "project.pbxproj").read_text()
                    self.assertNotIn("PatchProjectStore.swift", project_text)
                    self.assertNotIn("PatchWorkspaceService.swift", project_text)
                text = (directory / "f0.swift").read_text(encoding="utf-8")
                self.assertNotIn("PatchProjectStore", text)
                self.assertNotIn("PatchWorkspaceService", text)
                self.assertNotIn("com.vmstore.private-patch-metadata", text)
                self.assertNotIn("VM_STORE_LICENSE_URL", text)
                self.assertNotIn("VM_STORE_PATCH_API_URL", text)
                self.assertNotIn("vm-store-keys.onrender.com", text)
                self.assertIn("VXComponentA", text)
                self.assertIn("Data(base64Encoded: endpoint)", text)
                with (directory / "Info.plist").open("rb") as file:
                    info = plistlib.load(file)
                self.assertNotIn("VM_STORE_LICENSE_URL", info)
                self.assertIs(info["UIFileSharingEnabled"], False)
                self.assertEqual(
                    base64.b64decode(info["E0"]).decode(),
                    "https://vm-store-keys.onrender.com/api/validate"
                )
                self.assertEqual(
                    base64.b64decode(info["E1"]).decode(),
                    "https://private.example.invalid"
                )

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
