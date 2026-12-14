from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
UI = (ROOT / "ThreeOneOSFive" / "DRTExternalUI.swift").read_text(encoding="utf-8")
RENDERER = (ROOT / "ThreeOneOSFive" / "VMOutfit3DSystem.swift").read_text(encoding="utf-8")


class GeneratedGLBRegression(unittest.TestCase):
    def test_profile_keeps_local_base_character_without_equipped_model_polling(self):
        # The profile must show the bundled base character immediately.
        # Free Fire clothing/equipped-model polling was intentionally removed.
        self.assertNotIn("pollGeneratedFreeFireModel3105", UI)
        self.assertNotIn("/api/v1/freefire/model/status", UI)
        self.assertIn("VMCharacterModelView()", UI)
        self.assertIn("let baseModel = autoreleasepool { packagedCharacter() }", RENDERER)
        self.assertIn("guard let remoteModelURL else", RENDERER)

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
