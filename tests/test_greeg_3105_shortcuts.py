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
        self.assertIn("DRTCombinedPatchCoordinator.apply([hologram, aim])", coordinator)
        self.assertIn("try await Task.detached(priority: .userInitiated)", SOURCE)


    def test_activation_recovers_interrupted_journals_before_applying(self):
        service = SOURCE.split("enum DRTBundledPatchService", 1)[1].split("private enum DRTSavedPatchShortcutError", 1)[0]
        self.assertIn("slot.group == group && confirmedReceipt(for: slot) != nil", service)
        self.assertIn("static func recoverInterruptedTransactions", service)
        self.assertIn("try recoverInterruptedTransactions(in: [slot.group])", service)

    def test_shortcut_deactivation_recovers_only_its_saved_groups(self):
        coordinator = SOURCE.split("private actor DRTSavedPatchShortcutCoordinator", 1)[1].split("// Los App Intents", 1)[0]
        self.assertIn("recoverInterruptedTransactions(in: [.hologram, .avatar])", coordinator)
        self.assertIn("for group in [DRTBundledPatchGroup.hologram, .avatar]", coordinator)

    def test_3105_uses_actual_license_expiry(self):
        guard = SOURCE.split("private enum DRTShortcutLicenseGuard", 1)[1].split("// MARK: - Selección guiada", 1)[0]
        self.assertIn("AccessKeyStore.hasExpired()", guard)
        self.assertIn('forKey: "gregg.hack.external.key-expires-at"', guard)
        self.assertIn("return expiration > now", guard)

if __name__ == "__main__":
    unittest.main()
