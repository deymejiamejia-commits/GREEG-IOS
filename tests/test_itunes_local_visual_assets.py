"""Offline visual resources used by the ITUNES STORE SwiftUI interface."""
import json
import re
import struct
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "ThreeOneOSFive" / "Assets.xcassets"
UI = (ROOT / "ThreeOneOSFive" / "DRTExternalUI.swift").read_text(encoding="utf-8")
NAMES = ("Calavera", "Fuego", "Hallowen", "Sangre", "Neblusa", "Tocino",
         "Relieve", "Plasmatic", "Verde")


class LocalVisualAssetsTests(unittest.TestCase):
    def image_file(self, name, extension="imageset"):
        folder = ASSETS / f"{name}.{extension}"
        entries = json.loads((folder / "Contents.json").read_text())["images"]
        files = [folder / entry["filename"] for entry in entries if "filename" in entry]
        self.assertTrue(files, name)
        self.assertTrue(all(p.is_file() and p.stat().st_size > 0 for p in files), name)
        return files[0]

    def test_local_holograms(self):
        for name in NAMES:
            asset = "ITunesHolo" + name
            self.assertIn(f'"{asset}"', UI)
            self.assertTrue(self.image_file(asset).read_bytes().startswith(b"\xff\xd8\xff"))
        card = UI.split("private func hologramCardArtwork(", 1)[1].split(
            "private func nativeHologramCard(", 1)[0]
        self.assertIn("ITunesBundledArtwork.hologram(artwork)", card)
        self.assertNotIn("NexusRemoteArtwork", card)

    def test_local_backgrounds(self):
        for name in ("ITunesLoginBackdrop", "NexusCharacterStudioBG", "NexusHologramStudioBG"):
            self.assertIn(name, UI)
            self.assertTrue(self.image_file(name).read_bytes().startswith(b"\xff\xd8\xff"))
        editorial = UI.split("private struct NexusEditorialBackground:", 1)[1].split(
            "private struct DRTExternalLogin:", 1)[0]
        self.assertNotIn("URLSession", editorial)
        self.assertNotIn("https://", editorial)

    def test_login_is_native(self):
        login = UI.split("private struct VMExternalExactLoginView:", 1)[1].split(
            "private var officialLinks:", 1)[0]
        for string in ('ITUNES STORE EXTERNAL', 'INGRESA TU KEY', 'TextField(', 'onEnter()'):
            self.assertIn(string, login)

    def test_local_icon(self):
        icon = self.image_file("AppIcon", "appiconset").read_bytes()
        self.assertEqual(icon[:8], b"\x89PNG\r\n\x1a\n")
        self.assertEqual(struct.unpack(">II", icon[16:24]), (1024, 1024))
        self.assertEqual(self.image_file("ITunesStoreLogo").read_bytes(), icon)
        script = (ROOT / "scripts" / "prepare_itunes_store_assets.py").read_text()
        self.assertNotIn("urllib", script)
        self.assertNotIn("supabase", script.lower())


if __name__ == "__main__":
    unittest.main()
