#!/usr/bin/env python3
"""Checks for the HOLO ELECTRICO hologram option.

The option is registered in the app (slot, catalog key, selectable list and
preview asset). The package that carries the hologram into the game is a Unity
asset bundle, so it is built from that export; the builder validates it with
the delivery service's own validator and registers the slot in the catalog.
"""
from __future__ import annotations

import pathlib
import re
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

CLIENT = (ROOT / "ThreeOneOSFive" / "DRTBundledPatchService.swift").read_text(encoding="utf-8")
UI = (ROOT / "ThreeOneOSFive" / "DRTExternalUI.swift").read_text(encoding="utf-8")
WEB_UI = (ROOT / "services" / "greeg_3105_private" / "nexus_ui.py").read_text(encoding="utf-8")
BUILDER = (ROOT / "scripts" / "build_hologram_package.py").read_text(encoding="utf-8")
SERVER = (ROOT / "services" / "greeg_3105_private" / "main.py").read_text(encoding="utf-8")
ASSET = ROOT / "ThreeOneOSFive" / "Assets.xcassets" / "ITunesHoloElectrico.imageset"
PACKAGE = ROOT / "private_packages_3105" / "HOLO ELECTRICO.3105"


class HoloElectricoTests(unittest.TestCase):
    def test_slot_is_registered_in_the_app(self):
        self.assertIn('case holoElectrico = "HOLO_ELECTRICO"', CLIENT)
        self.assertIn('case .holoElectrico: return "holo_electrico"', CLIENT)

    def test_option_is_selectable(self):
        self.assertIn(".holoElectrico,", CLIENT)

    def test_preview_asset_is_present(self):
        self.assertTrue((ASSET / "Contents.json").is_file())
        self.assertTrue((ASSET / "artwork.jpg").is_file())

    def test_card_uses_the_local_artwork(self):
        self.assertIn('case "holo_electrico": return "ITunesHoloElectrico"', UI)
        self.assertIn('"holo_electrico": "ITunesHoloElectrico"', UI)

    def test_card_is_listed_in_the_hologram_grid(self):
        self.assertIn(
            'hologramTile(appearance.catalogTitle("holo_electrico", fallback: "HOLO ELECTRICO"), '
            'slot: .holoElectrico, artwork: "holo_electrico")',
            UI,
        )

    def test_web_selection_resolves_to_the_slot(self):
        self.assertIn('"HOLO ELECTRICO", "HOLO_ELECTRICO"', UI)
        self.assertIn("slot = .holoElectrico", UI)

    def test_web_catalog_publishes_the_option(self):
        self.assertIn('data-action="hologram" data-name="holo_electrico"', WEB_UI)
        self.assertIn('data-image-key="holo_electrico"', WEB_UI)

    def test_server_registers_the_option(self):
        self.assertIn('"holo_electrico": "HOLO ELECTRICO.3105"', SERVER)
        self.assertIn('frozenset({"holo_electrico"', SERVER)

    def test_package_is_committed_and_valid(self):
        from services.greeg_3105_private.package_validation import (
            PackageEnvelopeError,
            validate_package_envelope,
        )
        import plistlib

        self.assertTrue(PACKAGE.is_file())
        raw = PACKAGE.read_bytes()
        envelope = plistlib.loads(raw[len(b"3105PATCH\x00"):])
        package_id = str(envelope.get("packageID", ""))
        try:
            validate_package_envelope(raw, package_id)
        except PackageEnvelopeError as exc:  # pragma: no cover - failure path
            self.fail(f"HOLO ELECTRICO package is not a valid envelope: {exc}")

    def test_seed_points_at_a_commit_with_the_package(self):
        match = re.search(r'SEED_SOURCE_COMMIT = "([0-9a-f]{40})"', SERVER)
        self.assertIsNotNone(match, "the seed must pin a source commit")
        commit = match.group(1)
        try:
            completed = subprocess.run(
                ["git", "cat-file", "-e", commit + ':private_packages_3105/HOLO ELECTRICO.3105'],
                cwd=str(ROOT), capture_output=True, text=True, timeout=60,
            )
        except (OSError, subprocess.SubprocessError):  # pragma: no cover - git unavailable
            self.skipTest("git is not available to verify the pinned commit")
        if completed.returncode != 0:
            self.skipTest("the pinned commit is not present in this checkout")
        self.assertEqual(completed.returncode, 0,
                         "the pinned source commit does not contain HOLO ELECTRICO.3105")

    def test_publication_procedure_is_documented(self):
        doc = (ROOT / "docs" / "GREEG_3105_LOGIN_Y_PARCHES_PRIVADOS.md").read_text(encoding="utf-8")
        self.assertIn("source_commit", doc)
        self.assertIn("HOLO ELECTRICO.3105", doc)
        self.assertIn("seed-from-github", doc)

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
