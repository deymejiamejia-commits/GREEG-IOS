"""Static regression tests for protected patch delivery and in-app activation.
These checks do not replace compilation or actual iPhone sandbox tests.
"""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
PATCH = (ROOT / "ThreeOneOSFive/DRTBundledPatchService.swift").read_text(encoding="utf-8")
DEVICE = (ROOT / "ThreeOneOSFive/helpers/DevicePatchService.swift").read_text(encoding="utf-8")


class ProtectedPatchWorkflowTests(unittest.TestCase):
    def test_remote_preflight_uses_package_path_and_reuses_download(self):
        self.assertIn("preloadedPackage: DecodedPatchPackage? = nil", PATCH)
        self.assertIn("prepared[slot] = verified", PATCH)
        self.assertIn("preloadedPackage: prepared[slot]", PATCH)
        # La entrega remota valida que la ruta y el bundle del paquete sean
        # canonicos: el paquete no puede sobreescribir la ruta del juego.
        self.assertIn("(try? PatchPathValidator.canonicalRelativePath(rule.relativePath)) == rule.relativePath", PATCH)
        self.assertIn("PatchPathValidator.canonicalRelativePath(", PATCH)
        self.assertIn("(try? PatchPathValidator.canonicalBundleIdentifier(rule.bundleID)) == rule.bundleID", PATCH)
        self.assertNotIn("com.dts.freefireth", PATCH)
        self.assertIn("digest == slot.bundledSHA256", PATCH)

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
        # El servicio de parches no toca el contenedor del juego: el acceso se
        # resuelve solo en el helper, que conserva y libera cada permiso.
        self.assertIn("accessGrants.append(grant)", DEVICE)
        self.assertIn("for grant in accessGrants { SandboxAccess.release(grant) }", DEVICE)
        self.assertNotIn("ContainerStore.grantContainerAccess", PATCH)
        self.assertNotIn("SandboxAccess.release", PATCH)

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
        # Brújula si ofrece texturas: se comprueba la lista real de permitidas.
        self.assertIn("let allowedTextures: Set<DRTBundledPatchSlot> = [", PATCH)
        self.assertIn("let allowedAims: Set<DRTBundledPatchSlot> = [", PATCH)
        for texture in (".textureGoku", ".textureGordo", ".textureMaduroNike",
                        ".texturePresidenteElSalvador"):
            self.assertIn(texture, PATCH)
        self.assertNotIn("DRTCombinedPatchCoordinator.apply", PATCH.split("private func activateSelection()")[0])

    def test_ios_shortcuts_provider_is_not_required(self):
        # Activation is controlled by the two native app buttons, not App Shortcuts.
        self.assertNotIn("struct DRTPatchAppShortcuts: AppShortcutsProvider", PATCH)
        self.assertNotIn("AppShortcut(", PATCH)


if __name__ == "__main__":
    unittest.main()
