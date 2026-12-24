"""Static regression tests for protected patch delivery and in-app activation.
These checks do not replace compilation or actual iPhone sandbox tests.
"""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
PATCH = (ROOT / "ThreeOneOSFive/DRTBundledPatchService.swift").read_text(encoding="utf-8")
LOCAL = (ROOT / "ThreeOneOSFive/DRTLocalPatchBundle.swift").read_text(encoding="utf-8")
DEVICE = (ROOT / "ThreeOneOSFive/helpers/DevicePatchService.swift").read_text(encoding="utf-8")
METER = (ROOT / "ThreeOneOSFive/helpers/ContainerSizeMeter.swift").read_text(encoding="utf-8")
CLEANER = (ROOT / "ThreeOneOSFive/helpers/LimitedCleanerService.swift").read_text(encoding="utf-8")


class ProtectedPatchWorkflowTests(unittest.TestCase):
    def test_local_preflight_uses_manifest_path_and_reuses_the_prepared_project(self):
        self.assertIn("preloadedPackage: DecodedPatchPackage? = nil", PATCH)
        self.assertIn("prepared[slot] = verified", PATCH)
        self.assertIn("preloadedPackage: prepared[slot]", PATCH)
        self.assertIn("canonicalRelativePath(rule.relativePath)", PATCH)
        self.assertIn("PatchPathValidator.canonicalRelativePath(", PATCH)
        self.assertIn("canonicalBundleIdentifier(rule.bundleID)", PATCH)
        # The target bundle id is data, never code.
        self.assertNotIn("com.dts.freefireth", PATCH)
        self.assertIn("digest == entry.sha256", LOCAL)

    def test_removed_sky_resolver_stays_removed(self):
        # CIELO MOD was intentionally removed; do not require its old resolver.
        for obsolete in (
            "packageWithResolvedSkyTarget",
            "resolveSkyTarget",
            "skySlot",
            "sky_nexus",
            "SKY_MIA",
            "SKY_SCARFACE",
            "SKY_NEXUS",
            "optionalmap_pony",
            "optionalmapponyres",
        ):
            self.assertNotIn(obsolete, PATCH)

    def test_restore_uses_receipt_and_avoids_download(self):
        self.assertIn("let alreadyActive = activeSlot(in: slot.group) == slot", PATCH)
        self.assertIn("!alreadyActive", PATCH)
        self.assertIn("DevicePatchService.restore(receipt: receipt)", PATCH)
        self.assertIn("if previouslyActive == slot && !forceReapply { return false }", PATCH)

    def test_grant_is_retained_while_accessing_target(self):
        self.assertIn("accessGrants.append(grant)", DEVICE)
        self.assertIn("for grant in accessGrants { SandboxAccess.release(grant) }", DEVICE)
        # The grant is taken by the device service and released when the
        # transaction ends; the per-container services release theirs on return.
        self.assertIn("let grant = ContainerStore.grantContainerAccess(path)", DEVICE)
        self.assertIn("defer { SandboxAccess.release(grant) }", METER)
        self.assertIn("defer { SandboxAccess.release(grant) }", CLEANER)

    def test_in_app_activate_and_deactivate_controls_are_present(self):
        self.assertIn("Button(action: activateSelection)", PATCH)
        self.assertIn("Button(action: deactivateSelection)", PATCH)
        self.assertIn('"drt.activate.selection"', PATCH)
        self.assertIn('"drt.deactivate.selection"', PATCH)
        self.assertIn("DRTCombinedPatchCoordinator.apply(selected)", PATCH)
        self.assertIn("DRTCombinedPatchCoordinator.deactivate(selected)", PATCH)

    def test_selecting_options_does_not_apply_patches(self):
        self.assertIn("hologram = hologram == slot ? nil : slot", PATCH)
        self.assertIn("aim = aim == slot ? nil : slot", PATCH)
        self.assertNotIn("texture = texture == slot ? nil : slot", PATCH)
        self.assertIn("let allowedTextures: Set<DRTBundledPatchSlot> = [", PATCH)
        self.assertNotIn("DRTCombinedPatchCoordinator.apply", PATCH.split("private func activateSelection()")[0])

    def test_ios_shortcuts_provider_is_not_required(self):
        # Activation is controlled by the two native app buttons, not App Shortcuts.
        self.assertNotIn("struct DRTPatchAppShortcuts: AppShortcutsProvider", PATCH)
        self.assertNotIn("AppShortcut(", PATCH)


if __name__ == "__main__":
    unittest.main()
