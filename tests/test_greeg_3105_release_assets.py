"""Regression tests for the slim protected 3105 asset pipeline."""
from __future__ import annotations

import struct
import tempfile
import unittest
import zlib
from pathlib import Path

from scripts.optimize_3105_release_assets import MAGIC, MODEL_PARTS, _compress_model_parts


class ProtectedReleaseAssetsTests(unittest.TestCase):
    def test_all_rouk_obj_chunks_round_trip_after_zlib_packaging(self):
        with tempfile.TemporaryDirectory() as temporary:
            assets = Path(temporary)
            originals = {}
            for index, name in enumerate(MODEL_PARTS, start=1):
                folder = assets / name
                folder.mkdir()
                raw = (f"# ROUK model part {index}\nv 0.123456 0.654321 0.111111\n" * 3000).encode()
                originals[name] = raw
                (folder / "contents.bin").write_bytes(raw)

            before, after = _compress_model_parts(assets)
            self.assertEqual(before, sum(map(len, originals.values())))
            self.assertLess(after, before)

            for name, expected in originals.items():
                packed = (assets / name / "contents.bin").read_bytes()
                self.assertTrue(packed.startswith(MAGIC))
                expected_size = struct.unpack(">I", packed[6:10])[0]
                decoded = zlib.decompress(packed[10:])
                self.assertEqual(expected_size, len(expected))
                self.assertEqual(decoded, expected)

    def test_release_allowlist_keeps_model_login_video_and_icon(self):
        from scripts.optimize_3105_release_assets import KEEP
        self.assertIn("AppIcon.appiconset", KEEP)
        self.assertIn("KeyLogin.imageset", KEEP)
        self.assertIn("DRTBackdropEstrellas.dataset", KEEP)
        self.assertIn("XTerminioCharacterMaterial.dataset", KEEP)
        self.assertEqual(sum(name.startswith("XTerminioCharacterModelPart") for name in KEEP), 18)
        self.assertEqual(sum(name.startswith("XTerminioCharacterTexture") for name in KEEP), 5)


if __name__ == "__main__":
    unittest.main()
