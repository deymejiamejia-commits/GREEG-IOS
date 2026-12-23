"""Regression checks ensuring the retired Sky Mod feature stays absent."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
SERVICE = (ROOT / "ThreeOneOSFive/DRTBundledPatchService.swift").read_text(encoding="utf-8")
UI = (ROOT / "ThreeOneOSFive/DRTExternalUI.swift").read_text(encoding="utf-8")
SERVER_UI = (ROOT / "services/greeg_3105_private/nexus_ui.py").read_text(encoding="utf-8")
ASSETS = ROOT / "ThreeOneOSFive/Assets.xcassets"


class RemovedSkyTargetResolutionTests(unittest.TestCase):
    def test_sky_target_resolution_was_removed_from_the_private_patch_service(self):
        for obsolete in (
            "packageWithResolvedSkyTarget",
            "resolveSkyTarget",
            "skySlot",
            "sky_nexus",
            "SKY_MIA",
            "SKY_SCARFACE",
            "SKY_NEXUS",
        ):
            self.assertNotIn(obsolete, SERVICE)

    def test_sky_page_and_routes_are_absent_from_native_ui(self):
        for obsolete in (
            "CIELO MOD",
            "case skies",
            ".skies",
            '"sky"',
            "VISTA PREVIA · CIELO MOD",
        ):
            self.assertNotIn(obsolete, UI)
        self.assertIn("private enum NexusHomePage: String { case holograms, status, catalog, info }", UI)
        self.assertNotIn("showingTextureOptions", UI)
        self.assertNotIn("shortcutTextureSelection", UI)

    def test_server_ui_has_no_retired_sky_page_or_actions(self):
        for obsolete in ("CIELOS MOD", 'id="skies"', "SKY_MIA", "SKY_SCARFACE", "SKY_NEXUS", 'a==="sky"', "#skies"):
            self.assertNotIn(obsolete, SERVER_UI)
        self.assertNotIn('const pages=["home","holograms","textures","stats"]', SERVER_UI)
        self.assertNotIn('id="textures"', SERVER_UI)
        self.assertNotIn('data-page="textures"', SERVER_UI)
        self.assertIn('const pages=["home","holograms","stats"]', SERVER_UI)

    def test_retired_sky_only_assets_and_generator_are_absent(self):
        for name in (
            "LucioSkyCartas.imageset",
            "LucioSkyMia.imageset",
            "LucioSkyScarface.imageset",
            "XterminioSkyTwoMen.imageset",
        ):
            self.assertFalse((ASSETS / name).exists(), name)
        self.assertFalse((ROOT / "scripts/prepare_gregg_sky_assets.swift").exists())


if __name__ == "__main__":
    unittest.main()
