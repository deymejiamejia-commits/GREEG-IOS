from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
UI = (ROOT / "ThreeOneOSFive" / "DRTExternalUI.swift").read_text(encoding="utf-8")
RENDERER = (ROOT / "ThreeOneOSFive" / "VMOutfit3DSystem.swift").read_text(encoding="utf-8")


class GeneratedGLBRegression(unittest.TestCase):
    def test_profile_enqueues_and_polls_model_for_current_uid(self):
        self.assertIn("pollGeneratedFreeFireModel3105", UI)
        self.assertIn("/api/v1/freefire/model/status", UI)
        self.assertIn('root["modelJob"]', UI)
        self.assertIn("appearance.setGeneratedModelURL(modelURL)", UI)

    def test_generated_glb_is_a_remote_model_asset(self):
        self.assertIn("generatedModelAsset", UI)
        self.assertIn('category: "model3d"', UI)
        self.assertIn('contentType: "model/gltf-binary"', UI)
        self.assertIn('url.pathExtension.lowercased() == "glb"', UI)

    def test_obsolete_packaged_character_is_not_used_as_fallback(self):
        self.assertIn("guard let remoteModelURL", RENDERER)
        self.assertIn("remoteCharacter(from: remoteModelURL, remoteAssets: remoteAssets)", RENDERER)
        self.assertNotIn("return packagedCharacter()", RENDERER)


if __name__ == "__main__":
    unittest.main()
