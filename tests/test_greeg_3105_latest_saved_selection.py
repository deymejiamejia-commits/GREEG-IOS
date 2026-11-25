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

    def test_apagar_restores_actual_active_hologram_and_aim(self):
        actor = SOURCE.split("private actor DRTSavedPatchShortcutCoordinator", 1)[1].split("struct DRTActivateSavedCombinationIntent", 1)[0]
        deactivate = actor.split("func deactivate() throws -> Int {", 1)[1].split("\n    }\n}", 1)[0]
        self.assertIn("for group in [DRTBundledPatchGroup.hologram, .avatar, .fps]", deactivate)
        self.assertIn("let active = DRTBundledPatchService.activeSlot(in: group)", deactivate)
        self.assertIn("DRTBundledPatchService.toggle(active)", deactivate)
        self.assertNotIn("DRTSavedPatchProfile.load()", deactivate)
        self.assertNotIn("DRTBundledPatchGroup.sky", deactivate)

    def test_ui_save_uses_newly_selected_values(self):
        ui = (ROOT / "ThreeOneOSFive" / "DRTBundledPatchService.swift").read_text(encoding="utf-8")
        save = ui.split("private func saveSelection() {", 1)[1].split("\n    }", 1)[0]
        self.assertIn("chosenAim", save)
        self.assertIn("fps144: prefers144FPS", save)

if __name__ == "__main__":
    unittest.main()
