"""Regression checks for saved-selection activation and exact combination restoration."""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "ThreeOneOSFive" / "DRTBundledPatchService.swift").read_text(encoding="utf-8")
UI = (ROOT / "ThreeOneOSFive" / "DRTExternalUI.swift").read_text(encoding="utf-8")
PROJECT = (ROOT / "ThreeOneOSFive.xcodeproj" / "project.pbxproj").read_text(encoding="utf-8")
APP_SHORTCUTS = (ROOT / "ThreeOneOSFive" / "en.lproj" / "AppShortcuts.strings").read_text(encoding="utf-8")


class LatestSavedSelectionTests(unittest.TestCase):
    def test_release_bundle_uses_x_terminio_for_both_app_names(self):
        workflow = (ROOT / "codemagic.yaml").read_text(encoding="utf-8")
        self.assertIn('info["CFBundleDisplayName"] = "X TERMINIO"', workflow)
        self.assertIn('info["CFBundleName"] = "X TERMINIO"', workflow)
        self.assertIn('checked.get("CFBundleName") == "X TERMINIO"', workflow)
        self.assertNotIn('info["CFBundleName"] = "3105"', workflow)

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
        self.assertIn("guard !slots.isEmpty", activate)
        self.assertIn("DRTCombinedPatchCoordinator.apply(slots)", activate)
        self.assertIn("slots.map(\\.rawValue)", activate)
        self.assertIn("Self.activatedGroupsKey", activate)

    def test_apagar_restores_all_remaining_active_groups(self):
        actor = SOURCE.split("private actor DRTSavedPatchShortcutCoordinator", 1)[1].split(
            "// Los App Intents", 1
        )[0]
        deactivate = actor.split("func deactivate() throws -> Int {", 1)[1].split(
            "func deactivateTexture()", 1
        )[0]
        self.assertIn("UserDefaults.standard.stringArray(forKey: Self.activatedGroupsKey)", deactivate)
        self.assertIn("DRTCombinedPatchCoordinator.deactivate(slots)", deactivate)
        self.assertIn("UserDefaults.standard.removeObject(forKey: Self.activatedGroupsKey)", deactivate)
        self.assertNotIn("DRTSavedPatchProfile.load()", deactivate)
        service = SOURCE.split("static func deactivate(_ slots:", 1)[1].split(
            "private static func activeHashKey", 1
        )[0]
        self.assertIn("DRTBundledPatchService.toggle(slot)", service)
        self.assertIn("activeHashKey(for: slot)", service)
        self.assertIn("exactamente los pads", service)
        self.assertNotIn("ensureRemoteCatalog()", service)

    def test_texture_only_activation_is_preserved_by_apagar_and_texture_action_is_separate(self):
        actor = SOURCE.split("private actor DRTSavedPatchShortcutCoordinator", 1)[1].split(
            "// Los App Intents", 1
        )[0]
        self.assertIn("DRTCombinedPatchCoordinator.deactivate(slots)", actor)
        self.assertIn("activeSlot(in: .textures)", actor)
        self.assertIn("func deactivateTexture() throws -> Bool", actor)
        texture_action = actor.split("func deactivateTexture()", 1)[1]
        self.assertIn("activeSlot(in: .textures)", texture_action)
        self.assertIn("DRTBundledPatchService.toggle(active)", texture_action)
        self.assertIn("$0.group != .textures", texture_action)

    def test_activation_refreshes_private_catalog_once_for_all_saved_pads(self):
        coordinator = SOURCE.split("enum DRTCombinedPatchCoordinator", 1)[1].split(
            "/// Componente compartido entre 3105 y 3106", 1
        )[0]
        apply = coordinator.split("static func apply(_ slots:", 1)[1].split(
            "static func deactivate(_ slots:", 1
        )[0]
        self.assertEqual(apply.count("refreshCatalog(force: true)"), 1)
        self.assertIn("preflightTarget(for: slot, refreshCatalog: false)", apply)
        service = SOURCE.split("fileprivate static func preflightTarget(", 1)[1].split(
            "fileprivate static func requireExistingGameTarget(", 1
        )[0]
        self.assertIn("bundledPackage(slot, refreshCatalog: refreshCatalog)", service)

    def test_ui_saves_any_selected_subset_without_requiring_all_categories(self):
        save = UI.split("private func saveShortcutSelection(_ payload: String?) {", 1)[1].split(
            "\n    }", 1
        )[0]
        self.assertIn("guard !patchBusy else { return }", save)
        self.assertIn("DRTSavedPatchProfile.save(", save)
        self.assertIn("hologram: selectedHologram,", save)
        self.assertIn("aim: selectedAim,", save)
        self.assertNotIn("sky:", save)
        self.assertIn("texture: selectedTexture", save)
        self.assertIn("guard !selections.isEmpty else", save)
        # Saving validates selected metadata only; it must never download packages.
        self.assertIn("try DRTBundledPatchService.validateShortcutSelections(slots)", save)
        self.assertNotIn("prepareShortcutPackages(", save)
        self.assertLess(save.index("validateShortcutSelections("), save.index("DRTSavedPatchProfile.save("))


    def test_app_shortcuts_use_the_official_result_builder(self):
        provider = SOURCE.split("struct DRTPatchAppShortcuts: AppShortcutsProvider", 1)[1].split(
            "private enum DRTShortcutLicenseGuard", 1
        )[0]
        self.assertIn("@AppShortcutsBuilder", provider)
        self.assertIn("static var appShortcuts: [AppShortcut] {", provider)
        self.assertEqual(provider.count("        AppShortcut("), 3)
        self.assertNotIn("[\n            AppShortcut(", provider)
        self.assertIn('systemImageName: "bolt.shield.fill"\n        )\n        AppShortcut(', provider)
        self.assertIn('systemImageName: "power"\n        )\n        AppShortcut(', provider)
        self.assertIn('systemImageName: "eraser"\n        )\n    }', provider)

    def test_app_shortcut_phrases_are_localized_with_application_name(self):
        expected = (
            "Activar mi selección con ${applicationName}",
            "Apagar mi selección con ${applicationName}",
            "Desactivar textura con ${applicationName}",
        )
        for phrase in expected:
            self.assertIn(f'"{phrase}" = "{phrase}";', APP_SHORTCUTS)
            self.assertEqual(phrase.count("${applicationName}"), 1)
        self.assertIn("AppShortcuts.strings", PROJECT)
        self.assertIn("AppShortcuts.strings in Resources", PROJECT)
        self.assertIn("en.lproj/AppShortcuts.strings", PROJECT)

    def test_codemagic_checks_intent_metadata_inside_final_ipa(self):
        workflow = (ROOT / "codemagic.yaml").read_text(encoding="utf-8")
        self.assertIn("intent_entries", workflow)
        self.assertIn("DRTActivateSavedCombinationIntent", workflow)
        self.assertIn("DRTDeactivateSavedCombinationIntent", workflow)
        self.assertIn("DRTDeactivateTextureIntent", workflow)
        self.assertIn("DESACTIVAR TEXTURA", workflow)

    def test_app_shortcuts_expose_activate_deactivate_and_deactivate_texture(self):
        provider = SOURCE.split("struct DRTPatchAppShortcuts: AppShortcutsProvider", 1)[1].split(
            "private enum DRTShortcutLicenseGuard", 1
        )[0]
        self.assertIn("intent: DRTActivateSavedCombinationIntent()", provider)
        self.assertIn('shortTitle: "ACTIVAR"', provider)
        self.assertIn("intent: DRTDeactivateSavedCombinationIntent()", provider)
        self.assertIn('shortTitle: "DESACTIVAR"', provider)
        self.assertIn("intent: DRTDeactivateTextureIntent()", provider)
        self.assertIn('shortTitle: "DESACTIVAR TEXTURA"', provider)
        self.assertIn(r'phrases: ["Activar mi selección con \\(.applicationName)"]', provider)
        self.assertIn(r'phrases: ["Apagar mi selección con \\(.applicationName)"]', provider)
        self.assertIn(r'phrases: ["Desactivar textura con \\(.applicationName)"]', provider)
        self.assertIn("X TERMINIO para usar ACTIVAR", SOURCE)
        self.assertNotIn("Nexus Hub para usar ACTIVAR", SOURCE)


if __name__ == "__main__":
    unittest.main()
