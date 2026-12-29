"""Verify that 3105 Home holograms are driven by the private Render catalog."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
UI = ROOT / "ThreeOneOSFive" / "DRTExternalUI.swift"
PATCH_SERVICE = ROOT / "ThreeOneOSFive" / "DRTBundledPatchService.swift"


class HologramCatalogIntegration(unittest.TestCase):
    def test_home_uses_render_catalog_and_displays_catalog_artwork(self):
        source = UI.read_text(encoding="utf-8")
        home = source.split("private struct NexusNativeHome:", 1)[1].split(
            "private struct DRTExternalPanel:", 1
        )[0]

        self.assertIn("let remoteChoices = appearance.hologramOptions", home)
        self.assertIn("let choices = remoteChoices.isEmpty ? localHologramPreviews : remoteChoices", home)
        self.assertIn("ForEach(choices) { option in", home)
        self.assertIn("selectHologram(option.id, option.title)", home)
        self.assertIn("selectedHologramTitle: String?", home)
        self.assertIn("appearance.artwork(option.id)", home)
        self.assertIn("ITunesBundledArtwork.hologram(option.id)", home)
        self.assertNotIn("DRTHologramChoice", source)

    def test_holo_borde_resolves_to_the_private_catalog_slot(self):
        service = PATCH_SERVICE.read_text(encoding="utf-8")
        self.assertIn('case .holoBorde: return "holo_borde"', service)

    def test_legacy_fake_names_are_not_used_by_the_home_ui(self):
        source = UI.read_text(encoding="utf-8")
        for old_name in ("HOLO MORTY", "HOLO BICHO RARO", "HOLO GREGG LOGO"):
            self.assertNotIn(old_name, source)


if __name__ == "__main__":
    unittest.main()
