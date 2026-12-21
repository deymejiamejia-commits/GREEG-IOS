"""Regression: home NORMAL and ANTENA must keep separate package identities."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
UI = (ROOT / "ThreeOneOSFive/DRTExternalUI.swift").read_text(encoding="utf-8")
SERVICE = (ROOT / "ThreeOneOSFive/DRTBundledPatchService.swift").read_text(encoding="utf-8")


class AntennaVariantIdentityTests(unittest.TestCase):
    def test_expanding_marker_does_not_select_normal(self):
        home = UI.split("private struct NexusNativeHome: View {", 1)[1].split(
            "private struct DRTExternalPanel: View {", 1)[0]
        opening = home.split("if expanded {\n                            // Cerrar las variantes", 1)[1].split(
            "} label: {", 1)[0]
        self.assertNotIn("selectTarget(", opening)

    def test_both_variants_have_explicit_selection_buttons(self):
        self.assertIn("selectTarget(marker.slot.rawValue)", UI)
        self.assertIn("selectTarget(marker.antennaSlot.rawValue)", UI)
        self.assertIn('Label("\\(marker.label) NORMAL"', UI)
        self.assertIn('Label("\\(marker.label) ANTENA"', UI)

    def test_antenna_keys_are_not_normal_keys(self):
        pairs = {
            "headAntenna": "head",
            "neckAntenna": "neck",
            "chestAntenna": "chest",
            "dragAntenna": "drag",
        }
        for antenna, normal in pairs.items():
            self.assertIn(f"case .{antenna}: return .{normal}", SERVICE)
        self.assertIn('case .headAntenna: return "head_antena"', SERVICE) if 'case .headAntenna: return "head_antena"' in SERVICE else self.assertIn('case headAntenna = "HEAD_ANTENA"', SERVICE)
        self.assertIn('case .chestAntenna: return "body_antena"', SERVICE)

    def test_antenna_payload_cannot_be_identical_for_same_target(self):
        preflight = SERVICE.split("fileprivate static func preflightTarget(", 1)[1].split(
            "private static func bundledPackage(", 1
        )[0]
        self.assertIn("if let normal = slot.normalCounterpart", preflight)
        self.assertIn("bundledPackage(", preflight)
        self.assertIn("normal, refreshCatalog: false, cacheOnly: false", preflight)
        self.assertIn("rule.bundleID == normalRule.bundleID", preflight)
        self.assertIn("rule.relativePath == normalRule.relativePath", preflight)
        self.assertIn("rule.replacementData == normalRule.replacementData", preflight)
        self.assertIn("throw DRTBundledPatchError.ambiguousAntennaPackage", preflight)

    def test_active_antenna_receipt_precedes_legacy_normal_alias(self):
        active = SERVICE.split("static func activeSlot(in group:", 1)[1].split(
            "static func recoverInterruptedTransactions", 1
        )[0]
        self.assertLess(
            active.index("DevicePatchService.confirmedAppliedReceipt(projectID: $0.packageID)"),
            active.index("confirmedReceipt(for: $0)"),
        )
        confirmed = SERVICE.split("static func confirmedActiveSlot(in group:", 1)[1].split(
            "private static func latestReceipt", 1
        )[0] if "private static func latestReceipt" in SERVICE.split("static func confirmedActiveSlot(in group:", 1)[1].split(
            "static func toggle(", 1
        )[0] else SERVICE.split("static func confirmedActiveSlot(in group:", 1)[1].split(
            "static func toggle(", 1
        )[0]
        self.assertIn("DevicePatchService.confirmedAppliedReceipt(projectID: slot.packageID)", confirmed)
        self.assertIn("if let exact { return exact }", confirmed)

    def test_explicit_render_package_path_for_all_home_selections(self):
        mapping = {
            "head": "head",
            "headAntenna": "head_antena",
            "neck": "neck",
            "neckAntenna": "neck_antena",
            "chest": "chest",
            "chestAntenna": "body_antena",
            "drag": "drag",
            "dragAntenna": "drag_antena",
        }
        slot_map = SERVICE.split("var privateCatalogKey: String {", 1)[1].split(
            "var legacyPackageID:", 1
        )[0]
        for option, render_slot in mapping.items():
            self.assertIn(f'case .{option}: return "{render_slot}"', slot_map)

    def test_saved_antenna_selection_is_not_converted_to_normal(self):
        self.assertIn("aim = saved.aimSlot", SERVICE)
        for antenna in ("neckAntenna", "chestAntenna", "dragAntenna"):
            self.assertNotIn(f"case .{antenna}: aim =", SERVICE)
        for slot in ("headAntenna", "neckAntenna", "chestAntenna", "dragAntenna"):
            self.assertIn(f".{slot}", SERVICE.split("private var aims:", 1)[1].split(
                "private var textures:", 1
            )[0])

    def test_app_refuses_same_remote_package_for_antenna_and_normal(self):
        self.assertIn("slot.normalCounterpart", SERVICE)
        self.assertIn("antenna.packageID == base.packageID", SERVICE)
        self.assertIn("antenna.sha256 == base.sha256", SERVICE)
        self.assertIn("DRTBundledPatchError.ambiguousAntennaPackage", SERVICE)


if __name__ == "__main__":
    unittest.main()
