#!/usr/bin/env python3
"""The Info screen shows the version catalogue of the application.

The catalogue is generated from version-matrix.json, the single source of
truth, so the screen cannot claim a range the app does not support. These
tests keep the generator, the generated Swift and the screen in agreement.
"""
from __future__ import annotations

import json
import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]

MATRIX = json.loads((ROOT / "version-matrix.json").read_text(encoding="utf-8"))
POLICY = (ROOT / "ThreeOneOSFive" / "helpers" / "SupportPolicy.swift").read_text(encoding="utf-8")
UI = (ROOT / "ThreeOneOSFive" / "DRTExternalUI.swift").read_text(encoding="utf-8")
GENERATOR = (ROOT / "tools" / "generate_version_matrix.py").read_text(encoding="utf-8")

ENTRY = re.compile(r'CatalogueEntry\(id: "([^"]+)", range: "([^"]+)", tier: "([^"]+)", backend: "([^"]*)"')
GROUP = re.compile(r"CatalogueGroup\(major: ([0-9]+), entryIDs: \[([^]]*)\]")


class CatalogueGenerationTests(unittest.TestCase):
    def test_every_matrix_entry_is_in_the_catalogue(self):
        ids = [match.group(1) for match in ENTRY.finditer(POLICY)]
        expected = [entry["id"] for entry in MATRIX["entries"]]
        self.assertEqual(expected, ids)

    def test_the_catalogue_carries_the_range_the_tier_and_the_builds(self):
        for entry in MATRIX["entries"]:
            match = ENTRY.search(POLICY[POLICY.find('CatalogueEntry(id: "%s"' % entry["id"]):])
            self.assertIsNotNone(match, entry["id"])
            self.assertEqual(entry["range"], match.group(2))
            self.assertEqual(entry["tier"], match.group(3))
            self.assertEqual(entry.get("backend") or "", match.group(4))
            for build in entry.get("builds", []):
                self.assertIn(build, POLICY)

    def test_the_catalogue_is_grouped_by_major_release_oldest_first(self):
        floor = int(str(MATRIX["app"]["minimum_os"]).split(".")[0])
        expected = sorted({entry["major"] for entry in MATRIX["entries"]
                           if entry["major"] >= floor})
        majors = [int(match.group(1)) for match in GROUP.finditer(POLICY)]
        self.assertEqual(expected, majors)
        self.assertEqual([16, 17, 18, 26, 27], majors)

    def test_the_generator_owns_the_catalogue(self):
        self.assertIn("catalogue_entries", GENERATOR)
        self.assertIn("catalogue_groups", GENERATOR)
        self.assertIn("CatalogueEntry(id:", GENERATOR)
        self.assertIn("CatalogueGroup(major:", GENERATOR)

    def test_the_generated_swift_can_resolve_the_running_build(self):
        self.assertIn("static func matchingCatalogueEntry(", POLICY)
        self.assertIn("rule.matches(major: major, minor: minor, patch: patch, build: build)", POLICY)


class InfoScreenTests(unittest.TestCase):
    def test_the_info_page_exists_and_reads_the_generated_catalogue(self):
        self.assertIn("private var nativeInfoPage: some View", UI)
        self.assertIn("ExploitSupportPolicy.catalogueGroups", UI)
        self.assertIn("ExploitSupportPolicy.catalogue", UI)
        self.assertIn("ExploitSupportPolicy.matchingCatalogueEntry(", UI)

    def test_the_info_page_shows_the_device_and_its_release(self):
        self.assertIn("AppInfo.osBuild", UI)
        self.assertIn("AppInfo.versionTuple", UI)
        self.assertIn("AppInfo.displayMachineName", UI)
        self.assertIn("ESTE DISPOSITIVO", UI)

    def test_the_info_page_lists_every_range_of_a_release(self):
        self.assertIn("infoCatalogueGroup", UI)
        self.assertIn("infoCatalogueRow", UI)
        self.assertIn("entry.builds", UI)
        self.assertIn("entry.requiresCarrier", UI)
        self.assertIn("entry.tier", UI)

    def test_the_page_shows_the_state_of_the_container_access(self):
        self.assertIn("ESTADO DEL ACCESO", UI)
        self.assertIn("FFHotd0gStatusTextCached()", UI)
        self.assertIn("FFHotd0gCarrierCached()", UI)
        self.assertIn("FFHotd0gFailureReason()", UI)
        self.assertIn("hd_identity()", UI)
        self.assertIn("signatureMismatch", UI)
        self.assertIn("infoAccessCard", UI)

    def test_the_carrier_probe_never_runs_on_the_main_thread(self):
        """Building the carrier waits for the provider daemon for seconds."""
        self.assertIn("Task.detached", UI)
        self.assertNotIn("let carrier = FFHotd0gCarrierReady()", UI)
        self.assertNotIn("let status = FFHotd0gStatusText()", UI)
        app = (ROOT / "ThreeOneOSFive" / "App.swift").read_text(encoding="utf-8")
        self.assertIn("Task.detached", app)

    def test_the_carrier_can_be_chosen_from_a_folder(self):
        utils = (ROOT / "ThreeOneOSFive" / "helpers" / "Utils.swift").read_text(encoding="utf-8")
        self.assertIn("enum Hotd0gCarrier", utils)
        self.assertIn("hd_set_carrier", utils)
        self.assertIn("hd_carrier_status()", utils)
        self.assertIn("CarrierFolderPicker", UI)
        self.assertIn("showCarrierPicker", UI)
        self.assertIn("Hotd0gCarrier.save(url)", UI)
        self.assertIn("Hotd0gCarrier.restore()", UI)
        # The folder picker does nothing on an app installed over USB, so
        # a file can be picked as well.
        self.assertIn("var picksFile = false", UI)
        self.assertIn("picksFile ? [.item] : [.folder]", UI)
        self.assertIn("carrierPicksFile = true", UI)

    def test_the_page_is_reachable_from_the_dock_and_the_tab_strip(self):
        self.assertIn('homeTabLabel("INFO", icon: "info.circle.fill", selected: false)', UI)
        self.assertIn("openPage(.info)", UI)
        self.assertIn("openNativePage(.info)", UI)
        self.assertIn("case .info: return \"INFO\"", UI)
        self.assertIn("private enum NexusHomePage: String { case holograms, status, info }", UI)


if __name__ == "__main__":
    unittest.main()
