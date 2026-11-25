"""Regression checks for saved profile replacement and background Shortcuts.

Code-level assertions; only a physical iOS run can verify AppIntents execution.
"""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "ThreeOneOSFive" / "DRTBundledPatchService.swift").read_text(encoding="utf-8")

class LatestSavedSelectionTests(unittest.TestCase):
    def test_save_is_atomic_and_3105_namespaced(self):
        profile = SOURCE.split("struct DRTSavedPatchProfile: Codable", 1)[1].split("private enum DRTSavedPatchShortcutError", 1)[0]
        self.assertIn('"greeg.3105.saved-combination.v2"', profile)
        self.assertIn('"greeg-3105-current-combination.json"', profile)
        self.assertIn('data.write(to: url, options: .atomic)', profile)
        self.assertIn('if let url = profileURL(), FileManager.default.fileExists(atPath: url.path)', profile)
        self.assertIn('return item', profile)
        self.assertIn('legacyStorageKey', profile)
        self.assertIn('UserDefaults.standard.set(data, forKey: storageKey)', profile)
        self.assertIn('reloaded.savedAt == item.savedAt', profile)

    def test_activate_reads_saved_selection_when_run_not_when_created(self):
        actor = SOURCE.split("private actor DRTSavedPatchShortcutCoordinator", 1)[1].split("struct DRTActivateSavedCombinationIntent", 1)[0]
        activate = actor.split("func activate() throws {", 1)[1].split("func deactivate() throws -> Int", 1)[0]
        self.assertIn('guard let selection = DRTSavedPatchProfile.load()', activate)
        self.assertIn('var slots: [DRTBundledPatchSlot] = []', activate)
        self.assertIn('if let hologram = selection.hologramSlot { slots.append(hologram) }', activate)
        self.assertIn('if let aim = selection.aimSlot { slots.append(aim) }', activate)
        self.assertIn('if selection.fps144Enabled { slots.append(.fps144) }', activate)
        self.assertIn('guard !slots.isEmpty else', activate)
        self.assertIn('DRTCombinedPatchCoordinator.apply(slots)', activate)

    def test_apagar_delegates_to_verified_restore_of_all_active_groups(self):
        actor = SOURCE.split("private actor DRTSavedPatchShortcutCoordinator", 1)[1].split("struct DRTActivateSavedCombinationIntent", 1)[0]
        deactivate = actor.split("func deactivate() throws -> Int {", 1)[1].split("\n    }\n}", 1)[0]
        self.assertIn("return try DRTBundledPatchService.deactivateAll()", deactivate)
        self.assertNotIn("DRTSavedPatchProfile.load()", deactivate)

        restore = SOURCE.split("static func deactivateAll() throws -> Int {", 1)[1].split("\n    }", 1)[0]
        self.assertIn("(.hologram, \"Holograma\")", restore)
        self.assertIn("(.avatar, \"Aim\")", restore)
        self.assertIn("(.fps, \"144 FPS\")", restore)
        self.assertIn("for entry in groups", restore)
        self.assertIn("activeSlot(in: entry.group)", restore)
        self.assertIn("DevicePatchService.inspectRestore(receipt: receipt)", restore)
        self.assertIn("DevicePatchService.restore(receipt: receipt)", restore)
        self.assertIn("DevicePatchService.acknowledgeAlreadyRestored(receipt: receipt)", restore)
        self.assertIn("guard activeSlot(in: entry.group) == nil", restore)

    def test_active_slot_ignores_prepared_and_restored_journals(self):
        active = SOURCE.split("static func activeSlot(in", 1)[1].split(
            "static func confirmedActiveSlot(in", 1
        )[0]
        self.assertIn("confirmedReceipt(for: slot)", active)
        self.assertIn("DevicePatchService.inspectRestore(receipt: receipt)", active)
        self.assertIn("inspection.changedTargets.isEmpty", active)
        self.assertNotIn("latestReceipt(for: slot) != nil", active)

    def test_activation_is_idempotent_and_never_replaces_an_active_group(self):
        toggle = SOURCE.split("static func toggle(", 1)[1].split(
            "static func restoreActive(", 1
        )[0]
        self.assertIn("if inspection.changedTargets.isEmpty", toggle)
        self.assertIn("return false", toggle)
        self.assertIn("groupAlreadyActive(previouslyActive.rawValue)", toggle)
        self.assertNotIn("DevicePatchService.restore(receipt: receipt)", toggle)

        combined = SOURCE.split("static func apply(_ slots: [DRTBundledPatchSlot])", 1)[1].split(
            "struct DRTSelectionWorkflow", 1
        )[0]
        self.assertIn("active != slot", combined)
        self.assertIn("confirmedActiveSlot(in: slot.group) == slot", combined)
        self.assertIn("restoreActive(current)", combined)

    def test_transaction_rollback_uses_verified_restore_not_toggle(self):
        combined = SOURCE.split("static func apply(_ slots: [DRTBundledPatchSlot])", 1)[1].split(
            "struct DRTSelectionWorkflow", 1
        )[0]
        self.assertIn("restoreActive(current)", combined)
        self.assertNotIn("toggle(previous)", combined)
        self.assertNotIn("toggle(current)", combined)

    def test_ui_save_uses_newly_selected_values(self):
        ui = (ROOT / "ThreeOneOSFive" / "DRTBundledPatchService.swift").read_text(encoding="utf-8")
        save = ui.split("private func saveSelection() {", 1)[1].split("\n    }", 1)[0]
        self.assertIn("chosenAim", save)
        self.assertIn("fps144: prefers144FPS", save)

if __name__ == "__main__":
    unittest.main()
