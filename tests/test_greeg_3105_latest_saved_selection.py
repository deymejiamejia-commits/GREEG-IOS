"""Regression checks for the current partial-selection Shortcut contract.

Textures can be applied by ACTIVAR but must never be restored by APAGAR.
AIM, holograms and Sky MOD remain reversible.
"""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "ThreeOneOSFive" / "DRTBundledPatchService.swift").read_text(encoding="utf-8")


class LatestSavedSelectionTests(unittest.TestCase):
    def test_save_is_atomic_and_3105_namespaced(self):
        profile = SOURCE.split("struct DRTSavedPatchProfile: Codable", 1)[1].split(
            "private enum DRTSavedPatchShortcutError", 1
        )[0]
        self.assertIn('"greeg.3105.saved-combination.v2"', profile)
        self.assertIn('"greeg-3105-current-combination.json"', profile)
        self.assertIn("data.write(to: url, options: .atomic)", profile)
        self.assertIn("legacyStorageKey", profile)
        self.assertIn("UserDefaults.standard.set(data, forKey: storageKey)", profile)

    def test_activate_applies_only_the_nonempty_saved_subset(self):
        actor = SOURCE.split("private actor DRTSavedPatchShortcutCoordinator", 1)[1].split(
            "// Los App Intents", 1
        )[0]
        activate = actor.split("func activate() throws {", 1)[1].split(
            "func deactivate() throws -> Int", 1
        )[0]
        self.assertIn("DRTShortcutLicenseGuard.canActivate()", activate)
        self.assertIn("DRTSavedPatchProfile.load()", activate)
        self.assertIn(
            "[selection.hologramSlot, selection.aimSlot, selection.skySlot, selection.textureSlot].compactMap { $0 }",
            activate,
        )
        self.assertIn("guard !slots.isEmpty", activate)
        self.assertIn("DRTCombinedPatchCoordinator.apply(slots)", activate)
        self.assertIn("slots.map(\\.rawValue)", activate)
        self.assertIn("Self.activatedGroupsKey", activate)

    def test_apagar_restores_only_aim_hologram_and_sky_never_textures(self):
        actor = SOURCE.split("private actor DRTSavedPatchShortcutCoordinator", 1)[1].split(
            "// Los App Intents", 1
        )[0]
        deactivate = actor.split("func deactivate() throws -> Int {", 1)[1]
        self.assertIn("savedSlots.filter { $0.group != .textures }", deactivate)
        self.assertIn("let restorableSlots = savedSlots.filter", deactivate)
        self.assertIn("for slot in restorableSlots", deactivate)
        self.assertIn("recoverInterruptedTransactions(in: groupsToRestore)", deactivate)
        self.assertIn("for slot in slotsToRestore", deactivate)
        self.assertIn("DRTBundledPatchService.toggle(active)", deactivate)
        self.assertIn("groupsToRestore = [.hologram, .avatar, .sky]", deactivate)
        self.assertNotIn(".textures]", deactivate)
        self.assertNotIn("DRTSavedPatchProfile.load()", deactivate)

    def test_texture_only_activation_leaves_nothing_to_restore(self):
        actor = SOURCE.split("private actor DRTSavedPatchShortcutCoordinator", 1)[1].split(
            "// Los App Intents", 1
        )[0]
        deactivate = actor.split("func deactivate() throws -> Int {", 1)[1]
        self.assertIn("let restorableSlots = savedSlots.filter { $0.group != .textures }", deactivate)
        self.assertIn("if groupsToRestore.isEmpty && savedSlots.isEmpty", deactivate)
        self.assertIn("let slotsToRestore = savedSlots.isEmpty", deactivate)
        self.assertIn(": restorableSlots", deactivate)
        self.assertIn("UserDefaults.standard.removeObject(forKey: Self.activatedGroupsKey)", deactivate)

    def test_ui_saves_any_selected_subset_without_requiring_all_categories(self):
        save = SOURCE.split("private func saveSelection() {", 1)[1].split("\n    }", 1)[0]
        self.assertIn("guard ready else { return }", save)
        self.assertIn(
            "DRTSavedPatchProfile.save(\n            hologram: hologram, aim: chosenAim, sky: chosenSky, texture: chosenTexture",
            save,
        )
        self.assertIn("chosenAim.map", save)
        self.assertIn("chosenSky.map", save)
        self.assertIn("chosenTexture.map", save)
        self.assertNotIn("guard hologram != nil && chosenAim != nil", save)


if __name__ == "__main__":
    unittest.main()
