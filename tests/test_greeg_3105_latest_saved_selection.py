"""Regression checks for the current partial-selection Shortcut contract.

APAGAR restores every active group, including textures. The dedicated texture action remains independent.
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

    def test_apagar_leaves_textures_active_for_dedicated_texture_action(self):
        actor = SOURCE.split("private actor DRTSavedPatchShortcutCoordinator", 1)[1].split(
            "// Los App Intents", 1
        )[0]
        deactivate = actor.split("func deactivate() throws -> Int {", 1)[1]
        self.assertIn("DRTBundledPatchService.deactivateAll()", deactivate)
        service = SOURCE.split("static func deactivateAll()", 1)[1].split(
            "fileprivate static func preflightTarget", 1
        )[0]
        self.assertNotIn('(.textures, "Texturas")', service)
        self.assertIn("activeSlot(in: .textures)", deactivate)
        self.assertIn("UserDefaults.standard.set([activeTexture.rawValue]", deactivate)
        self.assertNotIn("ensureRemoteCatalog()", service)
        self.assertNotIn("DRTSavedPatchProfile.load()", deactivate)

    def test_texture_only_activation_is_preserved_by_apagar_and_texture_action_is_separate(self):
        actor = SOURCE.split("private actor DRTSavedPatchShortcutCoordinator", 1)[1].split(
            "// Los App Intents", 1
        )[0]
        self.assertIn("DRTBundledPatchService.deactivateAll()", actor)
        self.assertIn("activeSlot(in: .textures)", actor)
        self.assertIn("func deactivateTexture() throws -> Bool", actor)
        texture_action = actor.split("func deactivateTexture()", 1)[1]
        self.assertIn("activeSlot(in: .textures)", texture_action)
        self.assertIn("DRTBundledPatchService.toggle(active)", texture_action)
        self.assertIn("$0.group != .textures", texture_action)

    def test_ui_saves_any_selected_subset_without_requiring_all_categories(self):
        save = SOURCE.split("private func saveSelection() {", 1)[1].split("\n    }", 1)[0]
        self.assertIn("guard ready else { return }", save)
        self.assertIn(
            "DRTSavedPatchProfile.save(\n            hologram: hologram, aim: chosenAim, sky: chosenSky, texture: chosenTexture",
            save,
        )
        self.assertIn("aim: chosenAim, sky: chosenSky, texture: chosenTexture", save)
        self.assertIn("[hologram, chosenAim, chosenSky, chosenTexture].compactMap { $0 }", save)
        self.assertNotIn("chosenAim.map", save)
        self.assertNotIn("chosenSky.map", save)
        self.assertNotIn("chosenTexture.map", save)
        self.assertIn("selected.map { $0.rawValue }", save)
        self.assertNotIn("guard hologram != nil && chosenAim != nil", save)


if __name__ == "__main__":
    unittest.main()
