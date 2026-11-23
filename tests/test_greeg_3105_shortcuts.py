"""Prevent the non-mutating Shortcuts probe from masquerading as activation."""
from pathlib import Path
import unittest

SOURCE = (Path(__file__).resolve().parents[1] / "ThreeOneOSFive/DRTBundledPatchService.swift").read_text(encoding="utf-8")

class ShortcutActionTests(unittest.TestCase):
    def test_probe_is_explicitly_diagnostic(self):
        self.assertIn('static var title: LocalizedStringResource = "DIAGNÓSTICO (NO ACTIVA)"', SOURCE)
        self.assertIn("Solo diagnóstico: no se activó ninguna opción.", SOURCE)

    def test_activation_is_promoted_and_probe_not_suggested(self):
        provider = SOURCE.split("struct DRTPatchAppShortcuts: AppShortcutsProvider", 1)[1].split("private enum DRTShortcutLicenseGuard", 1)[0]
        self.assertNotIn("intent: DRTBackgroundProbeIntent()", provider)
        self.assertLess(provider.index("intent: DRTActivateSavedCombinationIntent()"),
                        provider.index("intent: DRTDeactivateSavedCombinationIntent()"))
        self.assertIn('shortTitle: "ACTIVAR HOLO + AIM"', provider)
        self.assertIn('shortTitle: "DESACTIVAR"', provider)

    def test_activate_still_checks_saved_selection_and_license(self):
        coordinator = SOURCE.split("private actor DRTSavedPatchShortcutCoordinator", 1)[1].split("// Los App Intents", 1)[0]
        self.assertIn("DRTShortcutLicenseGuard.canActivate()", coordinator)
        self.assertIn("DRTSavedPatchProfile.load()", coordinator)
        self.assertIn("DRTCombinedPatchCoordinator.apply([hologram, aim])", coordinator)

    def test_3105_uses_actual_license_expiry(self):
        guard = SOURCE.split("private enum DRTShortcutLicenseGuard", 1)[1].split("// MARK: - Selección guiada", 1)[0]
        self.assertIn("AccessKeyStore.hasExpired()", guard)
        self.assertIn('forKey: "gregg.hack.external.key-expires-at"', guard)
        self.assertIn("return expiration > now", guard)

if __name__ == "__main__":
    unittest.main()
