"""Regression checks for saved-selection activation and Shortcut restoration.

DESACTIVAR restores INICIO and HOLOGRAMAS. Textures have a dedicated action.
The removed sky feature must not reappear in saved-selection behavior.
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
            "[selection.hologramSlot, selection.aimSlot, selection.textureSlot].compactMap { $0 }",
            activate,
        )
        self.assertNotIn("skySlot", activate)
        self.assertIn("guard !slots.isEmpty", activate)
        self.assertIn("DRTCombinedPatchCoordinator.apply(slots)", activate)
        self.assertIn("slots.map(\\.rawValue)", activate)
        self.assertIn("Self.activatedGroupsKey", activate)

    def test_deactivate_restores_home_and_holograms_but_not_textures(self):
        actor = SOURCE.split("private actor DRTSavedPatchShortcutCoordinator", 1)[1].split(
            "// Los App Intents", 1
        )[0]
        deactivate = actor.split("func deactivate() throws -> Int {", 1)[1].split(
            "func deactivateTexture()", 1
        )[0]
        self.assertIn("DRTBundledPatchService.deactivateAll()", deactivate)
        self.assertIn("UserDefaults.standard.removeObject(forKey: Self.activatedGroupsKey)", deactivate)
        self.assertNotIn("DRTSavedPatchProfile.load()", deactivate)
        service = SOURCE.split("static func deactivateAll()", 1)[1].split(
            "fileprivate static func preflightTarget", 1
        )[0]
        for group in ('(.hologram, "HOLOGRAMAS")', '(.avatar, "INICIO")'):
            self.assertIn(group, service)
        self.assertNotIn("Cielo MOD", service)
        self.assertNotIn("(.sky,", service)
        self.assertNotIn("(.textures,", service)
        self.assertNotIn("ensureRemoteCatalog()", service)

    def test_texture_only_activation_is_preserved_and_texture_action_is_separate(self):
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
            "DRTSavedPatchProfile.save(\n            hologram: hologram,\n            aim: chosenAim,\n            texture: chosenTexture",
            save,
        )
        self.assertIn("aim: chosenAim,", save)
        self.assertIn("texture: chosenTexture", save)
        self.assertIn("[hologram, chosenAim, chosenTexture].compactMap { $0 }", save)
        self.assertNotIn("sky:", save)
        self.assertNotIn("chosenSky", save)
        self.assertNotIn("chosenAim.map", save)
        self.assertNotIn("chosenTexture.map", save)
        self.assertIn("DRTBundledPatchService.validateShortcutSelections(selected)", save)
        self.assertNotIn("prepareShortcutPackages(", save)
        self.assertIn("guard !selected.isEmpty else", save)
        self.assertNotIn("guard hologram != nil && chosenAim != nil", save)


if __name__ == "__main__":
    unittest.main()
