#!/usr/bin/env python3
"""The hologram catalog of the client, the server and the validator agree.

The private profile publishes six holograms. The client lists them, the
server publishes them and the build validator checks their names. A change
in one of them has to reach the other two, so the drift is caught here
instead of in a failed build.
"""
from __future__ import annotations

import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]

SERVER = (ROOT / "services" / "greeg_3105_private" / "main.py").read_text(encoding="utf-8")
CLIENT = (ROOT / "ThreeOneOSFive" / "DRTBundledPatchService.swift").read_text(encoding="utf-8")
UI = (ROOT / "ThreeOneOSFive" / "DRTExternalUI.swift").read_text(encoding="utf-8")
VALIDATOR = (ROOT / "scripts" / "validate_outfit_catalog.py").read_text(encoding="utf-8")

CATALOG_TITLE = re.compile(r'catalogTitle[(]"([a-z_]+)", fallback: "([A-Z ]+)"[)]')
PRIVATE_KEY = re.compile(r'case[ ][.]([A-Za-z]+): return "([a-z_]+)"')


def frozenset_block(text: str, name: str) -> set[str]:
    """The members of a frozenset literal of the server."""
    start = text.find(name + " = frozenset({")
    if start < 0:
        raise AssertionError("the server does not declare " + name)
    end = text.find("})", start)
    return set(re.findall(r'"([^"]+)"', text[start:end]))


def client_slots() -> dict[str, str]:
    """The case of the client enum that publishes every catalog key."""
    start = CLIENT.find("var privateCatalogKey: String {")
    end = CLIENT.find("\n    }", start)
    return {key: case for case, key in PRIVATE_KEY.findall(CLIENT[start:end])}


def ui_titles() -> dict[str, str]:
    """The title that the interface shows when the catalog has no name."""
    return {key: title for key, title in CATALOG_TITLE.findall(UI)}


def validator_titles() -> set[str]:
    """The hologram names that the build validator requires."""
    start = VALIDATOR.find("approved_catalog_names = (")
    end = VALIDATOR.find(")", start)
    return set(re.findall(r'"([^"]+)"', VALIDATOR[start:end]))


class HologramCatalogDriftTests(unittest.TestCase):
    def setUp(self):
        self.server = (frozenset_block(SERVER, "REQUIRED_HOLOGRAM_SLOTS")
                       | frozenset_block(SERVER, "EXTRA_PUBLISHED_SLOTS"))
        self.client = client_slots()
        self.ui = ui_titles()

    def test_the_server_publishes_the_six_holograms(self):
        self.assertEqual(self.server, {
            "holo_relieve", "holo_neblusa", "holo_tocino",
            "holo_marihuana", "holo_fantasmas", "holo_electrico",
        })

    def test_the_client_knows_every_published_hologram(self):
        for slot in sorted(self.server):
            with self.subTest(slot=slot):
                self.assertIn(slot, self.client)

    def test_the_interface_names_every_published_hologram(self):
        for slot in sorted(self.server):
            with self.subTest(slot=slot):
                self.assertIn(slot, self.ui)

    def test_the_validator_checks_the_names_of_the_interface(self):
        expected = {self.ui[slot] for slot in self.server}
        self.assertEqual(validator_titles(), expected)

    def test_the_client_allows_every_published_hologram(self):
        start = CLIENT.find("allowedHolograms: Set<DRTBundledPatchSlot> = [")
        end = CLIENT.find("\n        ]", start)
        block = CLIENT[start:end]
        for slot in sorted(self.server):
            with self.subTest(slot=slot):
                self.assertIn("." + self.client[slot], block)


if __name__ == "__main__":
    unittest.main()
