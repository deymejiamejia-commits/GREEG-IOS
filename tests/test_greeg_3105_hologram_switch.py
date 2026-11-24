"""Verify every published hologram has its own color in the UI.

Avoids a non-exhaustive Swift switch when new options are added.
This lightweight check is run before xcodebuild in Codemagic.
"""
from pathlib import Path
import re
import unittest

UI = Path(__file__).resolve().parents[1] / "ThreeOneOSFive" / "DRTExternalUI.swift"


class HologramSwitchCompleteness(unittest.TestCase):
    def test_replaced_hologram_labels_and_slots(self):
        source = UI.read_text(encoding="utf-8")
        enum = source.split("private enum DRTHologramChoice:", 1)[1].split("var previewAssetName:", 1)[0]
        self.assertIn('case morty = "HOLOGRAMA MORTY"', enum)
        self.assertIn('case bichoVerde = "HOLOGRAMA BICHO VERDE"', enum)
        self.assertNotIn("PEPE VERDE", enum)
        self.assertNotIn("case mencho", enum)
        self.assertNotIn("case tocino", enum)

    def test_all_hologram_choices_have_color(self):
        source = UI.read_text(encoding="utf-8")
        enum = source.split("private enum DRTHologramChoice:", 1)[1].split("var previewAssetName:", 1)[0]
        names = set(re.findall(r"\bcase\s+(\w+)\s*=", enum))
        color_function = source.split("private func lucioHologramTint(", 1)[1].split("private var hologramsSection", 1)[0]
        handled = set(re.findall(r"\bcase\s+\.(\w+)\s*:", color_function))
        self.assertTrue(names, "No hologram options discovered")
        self.assertEqual(names, handled, f"Missing color cases: {names - handled}")


if __name__ == "__main__":
    unittest.main()
