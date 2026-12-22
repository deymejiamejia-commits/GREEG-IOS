#!/usr/bin/env python3
"""Checks for the premium career report.

The statistics panel shows the Free Fire career numbers. The premium look
comes from a hero row with the headline figures and a comparison of the same
metric across the available modes.
"""
from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
UI = (ROOT / "ThreeOneOSFive" / "DRTExternalUI.swift").read_text(encoding="utf-8")


class PremiumCareerReportTests(unittest.TestCase):
    def test_hero_row_exists(self):
        self.assertIn("private struct NexusCareerHero3105: View", UI)
        for key in ("ELIMINACIONES", "K/D", "VICTORIAS %", "DAÑO POR PARTIDA"):
            self.assertIn(key, UI)

    def test_hero_numbers_are_premium(self):
        self.assertIn(".monospacedDigit()", UI)
        self.assertIn("design: .rounded", UI)
        self.assertIn("strokeBorder(", UI)

    def test_mode_comparison_exists_and_is_wired(self):
        self.assertIn("private struct NexusCareerModeCompare3105: View", UI)
        self.assertIn("NexusCareerModeCompare3105(entries: comparison, tint: tint)", UI)
        self.assertIn("NexusCareerHero3105(metrics: metrics, tint: tint)", UI)

    def test_comparison_uses_the_same_metric_for_every_mode(self):
        self.assertIn('let modePrefix = "BR · \\(mode) · "', UI)
        self.assertIn("NexusCareerModeCompare3105.Entry(id: mode, mode: mode", UI)

    def test_metric_keys_match_case_insensitively(self):
        # The provider sends "Partidas", the panel looks for "PARTIDAS".
        self.assertIn("let lookupKey: String", UI)
        self.assertIn("item.0.uppercased()", UI)
        self.assertIn("switch key.uppercased() {", UI)
        self.assertIn("$0.lookupKey == key", UI)

    def test_no_c_style_unicode_escapes(self):
        # Swift spells unicode escapes as \u{XXXX}; \u00b7 does not compile.
        offenders = re.findall(r"\\u[0-9A-Fa-f]{4}", UI)
        self.assertEqual([], offenders, "C style unicode escapes: %s" % offenders[:5])


if __name__ == "__main__":
    unittest.main()
