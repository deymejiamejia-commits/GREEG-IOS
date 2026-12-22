#!/usr/bin/env python3
"""Checks for the HOLO ELECTRICO hologram option.

The option is registered in the app (slot, catalog key, selectable list and
preview asset). The package that carries the hologram into the game is a Unity
asset bundle, so it is built from that export; the builder validates it with
the delivery service's own validator and registers the slot in the catalog.
"""
from __future__ import annotations

import pathlib
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

CLIENT = (ROOT / "ThreeOneOSFive" / "DRTBundledPatchService.swift").read_text(encoding="utf-8")
BUILDER = (ROOT / "scripts" / "build_hologram_package.py").read_text(encoding="utf-8")
SERVER = (ROOT / "services" / "greeg_3105_private" / "main.py").read_text(encoding="utf-8")
ASSET = ROOT / "ThreeOneOSFive" / "Assets.xcassets" / "ITunesHoloElectrico.imageset"


class HoloElectricoTests(unittest.TestCase):
    def test_slot_is_registered_in_the_app(self):
        self.assertIn('case holoElectrico = "HOLO_ELECTRICO"', CLIENT)
        self.assertIn('case .holoElectrico: return "holo_electrico"', CLIENT)

    def test_option_is_selectable(self):
        self.assertIn(".holoElectrico,", CLIENT)

    def test_preview_asset_is_present(self):
        self.assertTrue((ASSET / "Contents.json").is_file())
        self.assertTrue((ASSET / "artwork.jpg").is_file())

    def test_builder_registers_the_slot_in_the_catalog(self):
        self.assertIn('"holo_relieve": "HOLO RELIEVE.3105"', BUILDER)
        self.assertIn("THREE_HOLOGRAM_SLOTS", BUILDER)
        self.assertIn("validate_package_envelope", BUILDER)

    def test_builder_produces_a_package_the_server_accepts(self):
        with tempfile.TemporaryDirectory() as tmp:
            bundle = pathlib.Path(tmp) / "hologram.unity3d"
            bundle.write_bytes(b"UnityFS\x00" + b"\x00" * 4096)
            server = pathlib.Path(tmp) / "main.py"
            server.write_text(SERVER, encoding="utf-8")
            out = subprocess.run(
                [sys.executable, str(ROOT / "scripts" / "build_hologram_package.py"),
                 "--bundle", str(bundle), "--slot", "holo_electrico",
                 "--package-name", "HOLO ELECTRICO.3105",
                 "--output-dir", tmp, "--server", str(server)],
                capture_output=True, text=True, cwd=str(ROOT))
            self.assertEqual(out.returncode, 0, out.stderr[-400:])
            package = pathlib.Path(tmp) / "HOLO ELECTRICO.3105"
            self.assertTrue(package.is_file())
            self.assertIn("HOLOGRAM_PACKAGE_BUILT", out.stdout)
            # the catalog of the delivery service stays valid python
            import ast
            ast.parse(server.read_text(encoding="utf-8"))
            self.assertIn('"holo_electrico": "HOLO ELECTRICO.3105"', server.read_text(encoding="utf-8"))
            self.assertIn('frozenset({"holo_electrico"', server.read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
