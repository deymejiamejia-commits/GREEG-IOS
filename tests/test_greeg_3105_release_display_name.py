"""Regression: la auditoria de release espera el nombre visible que la app envia.

El manifiesto de integridad compara CFBundleDisplayName de la IPA contra un
nombre esperado. Cuando el workflow, el script y el proyecto Xcode no coinciden,
CI falla tarde, cuando ya se ha compilado la app entera.
"""
from __future__ import annotations

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = ROOT / ".github/workflows/build-3105-ipa.yml"
PROJECT = ROOT / "ThreeOneOSFive.xcodeproj/project.pbxproj"
CODEMAGIC = ROOT / "codemagic.yaml"
SCRIPT = ROOT / "scripts/release_integrity_manifest.py"


def project_display_name() -> str:
    names = set(re.findall(
        r'INFOPLIST_KEY_CFBundleDisplayName = "([^"]+)";',
        PROJECT.read_text(encoding="utf-8"),
    ))
    if len(names) != 1:
        raise AssertionError(f"se esperaba un unico nombre visible, hay: {names}")
    return names.pop()


class ReleaseDisplayNameTests(unittest.TestCase):
    def test_project_declares_a_single_display_name(self):
        self.assertTrue(project_display_name())

    def test_workflow_audits_against_the_project_display_name(self):
        match = re.search(
            r'release_integrity_manifest\.py[^\n]*--display-name "([^"]+)"',
            WORKFLOW.read_text(encoding="utf-8"),
        )
        self.assertIsNotNone(
            match, "el workflow debe pasar --display-name al manifiesto de integridad")
        self.assertEqual(match.group(1), project_display_name())

    def test_manifest_default_matches_the_project_display_name(self):
        match = re.search(
            r'--display-name",\s*default="([^"]+)"',
            SCRIPT.read_text(encoding="utf-8"),
        )
        self.assertIsNotNone(match, "el manifiesto debe declarar un nombre por defecto")
        self.assertEqual(match.group(1), project_display_name())

    def test_codemagic_rewrites_the_same_display_name(self):
        match = re.search(
            r'info\["CFBundleDisplayName"\] = "([^"]+)"',
            CODEMAGIC.read_text(encoding="utf-8"),
        )
        self.assertIsNotNone(match, "codemagic debe reescribir el nombre visible")
        self.assertEqual(match.group(1), project_display_name())

    def test_codemagic_keeps_the_internal_bundle_name_ascii(self):
        match = re.search(
            r'info\["CFBundleName"\] = "([^"]+)"',
            CODEMAGIC.read_text(encoding="utf-8"),
        )
        self.assertIsNotNone(match)
        self.assertTrue(match.group(1).isascii(),
                        "el nombre interno debe ir en ASCII para los firmadores externos")


if __name__ == "__main__":
    unittest.main()
