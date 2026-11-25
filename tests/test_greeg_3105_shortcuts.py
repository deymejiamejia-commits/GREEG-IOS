"""Prevent the non-mutating Shortcuts probe from masquerading as activation."""
from pathlib import Path
import unittest

SOURCE = (Path(__file__).resolve().parents[1] / "ThreeOneOSFive/DRTBundledPatchService.swift").read_text(encoding="utf-8")

class ShortcutActionTests(unittest.TestCase):
    def test_probe_remains_available_and_non_mutating(self):
        self.assertIn('static var title: LocalizedStringResource = "PROBAR SIN ABRIR APP"', SOURCE)
        self.assertIn("Prueba completada. No se modificó ningún archivo.", SOURCE)

    def test_probe_and_mutating_actions_remain_independent(self):
        provider = SOURCE.split("struct DRTPatchAppShortcuts: AppShortcutsProvider", 1)[1].split("private enum DRTShortcutLicenseGuard", 1)[0]
        self.assertIn("intent: DRTBackgroundProbeIntent()", provider)
        self.assertLess(provider.index("intent: DRTActivateSavedCombinationIntent()"),
                        provider.index("intent: DRTDeactivateSavedCombinationIntent()"))
        self.assertIn('shortTitle: "ACTIVAR"', provider)
        self.assertIn('shortTitle: "APAGAR"', provider)

    def test_activate_still_checks_saved_selection_and_license(self):
        coordinator = SOURCE.split("private actor DRTSavedPatchShortcutCoordinator", 1)[1].split("// Los App Intents", 1)[0]
        self.assertIn("DRTShortcutLicenseGuard.canActivate()", coordinator)
        self.assertIn("DRTSavedPatchProfile.load()", coordinator)
        self.assertIn("DRTCombinedPatchCoordinator.apply(slots)", coordinator)
        self.assertIn("selection.fps144Enabled", coordinator)
        self.assertIn("slots.append(.fps144)", coordinator)
        self.assertIn("try await Task.detached(priority: .userInitiated)", SOURCE)

    def test_shortcut_intents_show_actionable_errors(self):
        activate = SOURCE.split("struct DRTActivateSavedCombinationIntent", 1)[1].split(
            "struct DRTDeactivateSavedCombinationIntent", 1
        )[0]
        deactivate = SOURCE.split("struct DRTDeactivateSavedCombinationIntent", 1)[1].split(
            "struct DRTBackgroundProbeIntent", 1
        )[0]
        self.assertIn("catch {", activate)
        self.assertIn("DRTShortcutFailureDialog.message(", activate)
        self.assertIn("catch {", deactivate)
        self.assertIn("DRTShortcutFailureDialog.message(", deactivate)
        self.assertIn("errorDescription", SOURCE)

    def test_activation_and_deactivation_run_in_background_without_opening_app(self):
        activate = SOURCE.split("struct DRTActivateSavedCombinationIntent", 1)[1].split(
            "struct DRTDeactivateSavedCombinationIntent", 1
        )[0]
        deactivate = SOURCE.split("struct DRTDeactivateSavedCombinationIntent", 1)[1].split(
            "struct DRTBackgroundProbeIntent", 1
        )[0]
        for intent in (activate, deactivate):
            self.assertIn("static var openAppWhenRun: Bool = false", intent)
            self.assertIn("static var supportedModes: IntentModes { .background }", intent)

    def test_dynamic_shortcut_dialogs_use_intent_dialog(self):
        self.assertEqual(
            SOURCE.count("IntentDialog(stringLiteral:"),
            2,
            "Both dynamic shortcut error messages must be wrapped as IntentDialog."
        )
        self.assertIn("DRTShortcutFailureDialog.message(", SOURCE)

    def test_3105_uses_actual_license_expiry(self):
        guard = SOURCE.split("private enum DRTShortcutLicenseGuard", 1)[1].split("// MARK: - Selección guiada", 1)[0]
        self.assertIn("AccessKeyStore.hasExpired()", guard)
        self.assertIn('forKey: "gregg.hack.external.key-expires-at"', guard)
        self.assertIn("return expiration > now", guard)

if __name__ == "__main__":
    unittest.main()
