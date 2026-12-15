"""Regression checks for the current 3105 selection workflow.

Option taps only change UI selection. Activation/deactivation are explicit
operations and operate only on the slots tracked for that combination.
"""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "ThreeOneOSFive" / "DRTBundledPatchService.swift").read_text(encoding="utf-8")


class LatestSavedSelectionTests(unittest.TestCase):
    def test_option_taps_only_change_selection(self):
        workflow = SOURCE.split("struct DRTSelectionWorkflow: View", 1)[1]
        selection = workflow.split("private func activateSelection()", 1)[0]
        self.assertIn("hologram = hologram == slot ? nil : slot", selection)
        self.assertIn("aim = aim == slot ? nil : slot", selection)
        self.assertIn("texture = texture == slot ? nil : slot", selection)
        self.assertNotIn("DRTCombinedPatchCoordinator.apply(", selection)
        self.assertNotIn("DRTBundledPatchService.toggle(", selection)

    def test_activate_applies_only_the_nonempty_selected_subset(self):
        workflow = SOURCE.split("struct DRTSelectionWorkflow: View", 1)[1]
        activate = workflow.split("private func activateSelection() {", 1)[1].split(
            "private func deactivateSelection()", 1
        )[0]
        self.assertIn(
            "let selected = [hologram, chosenAim, chosenTexture].compactMap { $0 }",
            activate,
        )
        self.assertIn("guard ready, !busy else { return }", activate)
        self.assertIn("Set(selected.map { String(describing: $0.group) }).count", activate)
        self.assertIn("DRTCombinedPatchCoordinator.apply(selected)", activate)
        self.assertIn("Self.activatedSlotsKey", activate)
        self.assertIn("UserDefaults.standard.set(trackedSlots.map(\\.rawValue)", activate)

    def test_deactivate_restores_only_the_tracked_combination(self):
        workflow = SOURCE.split("struct DRTSelectionWorkflow: View", 1)[1]
        deactivate = workflow.split("private func deactivateSelection() {", 1)[1].split(
            "\n    }", 1
        )[0]
        self.assertIn("Self.activatedSlotsKey", deactivate)
        self.assertIn("let selected = ids.compactMap { DRTBundledPatchSlot(rawValue: $0) }", deactivate)
        self.assertIn("DRTCombinedPatchCoordinator.deactivate(selected)", deactivate)
        self.assertIn("UserDefaults.standard.removeObject(forKey: Self.activatedSlotsKey)", deactivate)
        self.assertNotIn("DRTBundledPatchService.deactivateAll()", deactivate)

    def test_combination_preflights_before_writing_any_patch(self):
        coordinator = SOURCE.split("enum DRTCombinedPatchCoordinator", 1)[1]
        apply = coordinator.split("static func apply(", 1)[1].split(
            "static func deactivate(", 1
        )[0]
        self.assertIn("preflightTarget(for: slot", apply)
        self.assertIn("if !issues.isEmpty", apply)
        self.assertIn("DevicePatchService.restoreConflictingTransactions", apply)
        self.assertIn("DRTBundledPatchService.toggle(", apply)
        self.assertIn("failedRestorations", apply)

    def test_deactivate_rejects_slots_outside_the_tracked_selection(self):
        coordinator = SOURCE.split("enum DRTCombinedPatchCoordinator", 1)[1]
        deactivate = coordinator.split("static func deactivate(", 1)[1]
        self.assertIn("guard !slots.isEmpty", deactivate)
        self.assertIn("guard current == slot else", deactivate)
        self.assertIn("DRTBundledPatchService.toggle(slot)", deactivate)
        self.assertIn("activeSlot(in: slot.group) != slot", deactivate)


if __name__ == "__main__":
    unittest.main()
