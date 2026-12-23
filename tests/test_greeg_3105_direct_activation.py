"""Regression checks for direct in-app selection activation in 3105."""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "ThreeOneOSFive" / "DRTBundledPatchService.swift").read_text(encoding="utf-8")
UI = (ROOT / "ThreeOneOSFive" / "DRTExternalUI.swift").read_text(encoding="utf-8")
PROJECT = (ROOT / "ThreeOneOSFive.xcodeproj" / "project.pbxproj").read_text(encoding="utf-8")
WORKFLOW = (ROOT / "codemagic.yaml").read_text(encoding="utf-8")


class DirectActivationTests(unittest.TestCase):
    def test_release_bundle_uses_blazed_identity(self):
        self.assertIn('INFOPLIST_KEY_CFBundleDisplayName = "BLAZED X";', PROJECT)
        self.assertIn('PRODUCT_BUNDLE_IDENTIFIER = "com.apple.mobile.MobileHouseArrest";', PROJECT)
    def test_home_keeps_character_and_explicit_activation_controls(self):
        home = UI.split("private struct NexusNativeHome: View {", 1)[1].split(
            "\nprivate struct DRTExternalPanel: View {", 1
        )[0]
        self.assertLess(home.index("characterStage"), home.index("holoTile"))
        self.assertIn('Label(isWorking ? "ESPERA" : "ACTIVAR"', home)
        self.assertIn('Button(action: deactivateSelection)', home)
        self.assertIn('Text("DESACTIVAR")', home)
        self.assertIn('.disabled(isWorking || !active)', home)
        self.assertIn(".disabled(!canActivate || isWorking)", home)
    def test_selection_controls_do_not_apply_patches(self):
        aim = UI.split("private func selectShortcutAim(_ name: String)", 1)[1].split(
            "private func selectShortcutHologram", 1
        )[0]
        hologram = UI.split("private func selectShortcutHologram(_ name: String)", 1)[1].split(
            "private static let uiActivatedSlotsKey", 1
        )[0]
        self.assertNotIn("DRTCombinedPatchCoordinator.apply", aim)
        self.assertNotIn("DRTCombinedPatchCoordinator.apply", hologram)
        self.assertNotIn("DRTBundledPatchService.toggle", aim)
        self.assertNotIn("DRTBundledPatchService.toggle", hologram)

    def test_activate_uses_currently_selected_categories(self):
        activate = UI.split("private func activateSelectedCombination()", 1)[1].split(
            "private func deactivateAppliedCombination()", 1
        )[0]
        self.assertIn(
            "[shortcutAimSelection, shortcutHologramSelection].compactMap { $0 }",
            activate,
        )
        self.assertNotIn("shortcutTextureSelection", activate)
        self.assertNotIn("shortcutTextureSelection", UI)
        self.assertIn("DRTCombinedPatchCoordinator.apply(trackedSlots)", activate)
        self.assertIn("uiActivatedSlotsKey", activate)
        self.assertIn("retainedSlots + slots", activate)
        self.assertIn("trackedSlots.map(\\.rawValue)", activate)
        self.assertIn("guard !slots.isEmpty", activate)

    def test_hologram_cards_show_full_artwork_without_activating(self):
        tile = UI.split("private func hologramCardArtwork(", 1)[1].split(
            "private func nativeHologramCard(", 1
        )[0]
        self.assertIn(".frame(height: 150)", tile)
        self.assertIn(".clipShape(card)", tile)
        self.assertIn("Color.black", tile)
        self.assertIn(".interpolation(.high)", tile)
        # Artwork fills the card edge-to-edge; a second fit layer or
        # lighten blend reintroduces letterboxing and the washed-out look.
        self.assertIn(".scaledToFill()", tile)
        self.assertNotIn(".scaledToFit()", tile)
        self.assertNotIn(".blendMode(.lighten)", tile)
        self.assertIn(".clipped()", tile)
        self.assertIn(".allowsHitTesting(false)", tile)
        self.assertIn("selectionColor = BlazedRed.light", tile)
        self.assertNotIn("DRTCombinedPatchCoordinator.apply", tile)
    def test_activation_persists_only_after_real_apply_or_confirmed_receipt(self):
        activate = UI.split("private func activateSelectedCombination()", 1)[1].split(
            "private func deactivateAppliedCombination()", 1
        )[0]
        self.assertLess(
            activate.index("DRTCombinedPatchCoordinator.apply(trackedSlots)"),
            activate.index("UserDefaults.standard.set(trackedIDs"),
        )
        self.assertIn("confirmedActiveSlot(in: .avatar)", activate)
        self.assertIn("confirmedActiveSlot(in: .hologram)", activate)
        self.assertIn("UserDefaults.standard.set(confirmedIDs", activate)

    def test_selected_hologram_and_home_aim_use_red_without_auto_activation(self):
        tile = UI.split("private func hologramCardArtwork(", 1)[1].split(
            "private func nativeHologramCard(", 1
        )[0]
        home = UI.split("private struct NexusNativeHome: View {", 1)[1].split(
            "\nprivate struct DRTExternalPanel: View {", 1
        )[0]
        self.assertIn("BlazedRed.light", tile)
        self.assertIn("BlazedRed.action", home)
        selection = UI.split("private func hologramTile(", 1)[1].split(
            "private func hologramCardArtwork(", 1
        )[0]
        self.assertNotIn("DRTCombinedPatchCoordinator.apply", selection)
        self.assertNotIn("DRTBundledPatchService.toggle", selection)
    def test_native_home_uses_explicit_activation_and_accessible_controls(self):
        home = UI.split("private struct NexusNativeHome: View {", 1)[1].split(
            "\nprivate struct DRTExternalPanel: View {", 1
        )[0]
        self.assertIn("navigationReduceMotion", UI)
        self.assertNotIn(".symbolEffect(", UI)
        self.assertIn("DRTCombinedPatchCoordinator.apply(trackedSlots)", UI)
        self.assertIn(".disabled(!canActivate || isWorking)", home)
    def test_character_studio_uses_native_character_and_markers(self):
        home = UI.split("private struct NexusNativeHome: View {", 1)[1].split(
            "\nprivate struct DRTExternalPanel: View {", 1
        )[0]
        self.assertIn("VMCharacterModelView(rotation:", home)
        self.assertIn(r"ForEach(markers, id: \.title)", home)
        # The current matte character stage uses a neutral charcoal radial
        # gradient rather than the retired BlazedRed raised/base gradient.
        self.assertIn("RadialGradient(colors: [Color(red: 0.055, green: 0.055, blue: 0.062)", home)
        self.assertIn("Canvas { ctx, size in", home)
        self.assertIn("characterStage.aspectRatio", home)
    def test_hologram_studio_uses_catalog_artwork(self):
        self.assertIn("CatalogHologramImage", UI)
        self.assertIn("appearance.blazedOptions", UI)
        self.assertIn("appearance.catalogTitle", UI)
        self.assertIn("NexusEditorialBackground(slot: \"holograms\"", UI)
    def test_private_catalog_prefetch_and_red_home_theme(self):
        home = UI.split("private struct NexusNativeHome: View {", 1)[1].split(
            "\nprivate struct DRTExternalPanel: View {", 1
        )[0]
        stage = home.split("private var characterStage: some View {", 1)[1].split(
            "private var profileCard:", 1
        )[0]
        self.assertIn("BlazedRed", stage)
        self.assertNotIn(".blendMode(.color)", stage)
        self.assertIn("GREEGProtectedPatchDelivery.prefetchSelected(chosen)", UI)
        self.assertNotIn("DRTCombinedPatchCoordinator.apply", UI.split(
            "private func hologramTile(", 1
        )[1].split("private func hologramCardArtwork(", 1)[0])
    def test_catalog_refresh_does_not_download_every_private_package(self):
        self.assertNotIn("DRTBundledPatchService.prewarmAvailablePackages()", UI)
        self.assertIn("GREEGProtectedPatchDelivery.prefetchSelected(chosen)", UI)
        for asset in (
            "holo_calavera", "holo_fuego", "holo_hallowen",
            "holo_sangre", "holo_relieve", "holo_plasmatic",
            "holo_verde", "holo_neblusa", "holo_tocino"
        ):
            self.assertIn('"' + asset + '"', UI)
        self.assertIn("NexusArtwork-v2", UI)

    def test_repeat_activation_skips_identical_verified_package_only(self):
        self.assertIn(
            "DRTBundledPatchService.confirmedActiveSlot(in: slot.group) == slot", SOURCE
        )
        self.assertIn(
            "UserDefaults.standard.string(forKey: activeHashKey(for: slot)) == slot.bundledSHA256",
            SOURCE,
        )
        self.assertIn("if slots.allSatisfy({ slot in", SOURCE)
        self.assertIn("if previous == slot,", SOURCE)
        self.assertIn("DevicePatchService.apply(project: package.project)", SOURCE)

    def test_hologram_cards_use_current_remote_catalog(self):
        self.assertIn("appearance.blazedOptions", UI)
        self.assertIn("CatalogHologramImage(slot: slot, key: featured.key)", UI)
        self.assertIn("appearance.catalogTitle(item.key, fallback: item.title)", UI)
        native_home = UI.split("private struct NexusNativeHome: View {", 1)[1].split(
            "\nprivate struct DRTExternalPanel: View {", 1
        )[0]
        self.assertNotIn('Text("09 EFECTOS")', native_home)
    def test_deactivate_restores_exact_combination_applied_by_the_app(self):
        deactivate = UI.split("private func deactivateAppliedCombination()", 1)[1].split(
            "private func refreshPatchSelections()", 1
        )[0]
        self.assertIn("stringArray(forKey: Self.uiActivatedSlotsKey)", deactivate)
        self.assertIn("DRTCombinedPatchCoordinator.deactivate(slots)", deactivate)
        self.assertIn("removeObject(forKey: Self.uiActivatedSlotsKey)", deactivate)

    def test_combined_coordinator_is_shared_with_the_native_screen(self):
        self.assertIn("enum DRTCombinedPatchCoordinator {", SOURCE)
        self.assertIn("static func apply(_ slots: [DRTBundledPatchSlot]) throws", SOURCE)
        self.assertIn("static func deactivate(_ slots: [DRTBundledPatchSlot]) throws -> Int", SOURCE)
        self.assertIn("refreshCatalog(force: true)", SOURCE)
        self.assertIn("trackedSlots.map(\\.rawValue)", SOURCE)

    def test_shortcuts_are_no_longer_published_or_shown_in_the_ui(self):
        self.assertNotIn("DRTPatchAppShortcuts", SOURCE)
        self.assertNotIn("struct DRTPatchAppShortcuts: AppShortcutsProvider", SOURCE)
        self.assertNotIn("ShortcutsLink", UI)
        self.assertNotIn("OBTENER ATAJOS", UI)
        self.assertNotIn("GUARDAR PARA ATAJOS", UI)
        self.assertNotIn("AppShortcuts.strings", PROJECT)
        self.assertNotIn("Atajos", SOURCE)
        self.assertNotIn("ATAJO", SOURCE)

    def test_codemagic_still_runs_the_direct_activation_regression_suite(self):
        self.assertIn("test_greeg_3105_direct_activation.py", WORKFLOW)
        self.assertIn("DRTExternalUI.swift", PROJECT)


    def test_career_cards_are_projected_around_the_local_character(self):
        stage = UI.split("private struct NexusCareerHologram3105: View {", 1)[1].split(
            "private enum NexusHomePage:", 1
        )[0]
        self.assertIn("VMCharacterModelView(rotation: rotation + dragOffset)", stage)
        self.assertIn("column(Array(primary.prefix(4)), side: -1)", stage)
        self.assertIn("column(Array(primary.dropFirst(4)), side: 1)", stage)
        # The current implementation projects the cards and floor with Canvas;
        # it does not use SwiftUI's per-card rotation3DEffect modifier.
        self.assertIn("private var projectionTable: some View", stage)
        self.assertIn("Canvas { context, size in", stage)
        self.assertIn("context.fill(floor", stage)
        self.assertIn("context.stroke(grid", stage)
        self.assertIn(".frame(height: 456)", stage)

    def test_native_navigation_uses_short_fades_and_respects_reduced_motion(self):
        self.assertIn("navigationReduceMotion ? nil : .easeOut(duration: 0.20)", UI)
        self.assertIn("case .home: closeNativePage()", UI)
        self.assertNotIn(".transition(.opacity.combined(with: .move(edge: .trailing)))", UI)

    def test_home_shows_selected_hologram_and_catalog_menu(self):
        home = UI.split("private struct NexusNativeHome: View {", 1)[1].split(
            "\nprivate struct DRTExternalPanel: View {", 1
        )[0]
        catalog = home.split("private var holoTile: some View {", 1)[1].split(
            "private var dashboard: some View {", 1
        )[0]
        self.assertIn('let featured = slides.first { $0.slot == selectedHolo } ?? slides[0]', catalog)
        self.assertNotIn('Button("Ver catálogo")', catalog)
        self.assertIn("CatalogHologramImage", catalog)
        self.assertIn("chooseHolo(item.slot)", catalog)
        self.assertIn('Label("ATAJOS"', catalog)

    def test_character_scene_disables_bloom_glow(self):
        model = UI.split("private struct VMCharacterModelView:", 1)[1].split(
            "private struct NexusCareerModeButton3105", 1
        )[0]
        self.assertIn("bloomIntensity = 0", model)
        self.assertIn("bloomBlurRadius = 0", model)


    def test_navigation_shows_only_home_stats_and_info(self):
        tabs = UI.split("private func interfaceTabs(", 1)[1].split(
            "private func hologramTab(", 1
        )[0]
        self.assertIn('let visibleTabs: [NexusInterfaceTab] = [.home, .status, .info]', tabs)
        self.assertIn('case .status: "Stats"', tabs)
        self.assertIn('case .info: "Info"', tabs)
        self.assertNotIn('hologramTab("Ajustes"', tabs)
        home = UI.split("private struct NexusNativeHome: View {", 1)[1].split(
            "\nprivate struct DRTExternalPanel: View {", 1
        )[0]
        self.assertIn('Button(action: deactivateSelection)', home)

    def test_info_uses_saved_expiration_and_device_details(self):
        info = UI.split('private var infoPage: some View {', 1)[1].split(
            'private func infoRow(', 1
        )[0]
        self.assertIn('AccessKeyStore.expirationDate()', info)
        self.assertIn('Bundle.main.infoDictionary?["CFBundleShortVersionString"]', info)
        self.assertIn('UIDevice.current.systemVersion', info)
        self.assertIn('deviceDescription', info)
        self.assertIn('iOS 16 o superior', info)
        self.assertIn('String($0.suffix(4))', info)

    def test_stats_uses_video_sections_without_career_mode_picker(self):
        stats = UI.split('private func freeFireStatusDashboard(', 1)[1].split(
            'private static let freeFireRankNames', 1
        )[0]
        self.assertIn('Text("CLASIFICATORIA")', stats)
        self.assertIn('Text("PERFIL TÁCTICO · 6 EJES")', stats)
        self.assertIn('tacticalProfile(profile)', stats)
        self.assertIn('Text("RENDIMIENTO")', stats)
        self.assertNotIn('NexusCareerModeButton3105(', stats)
        self.assertNotIn('freeFireCareerMode', stats)

    def test_hologram_preview_selection_is_separate_from_server_authorization(self):
        choose = UI.split("private func chooseHomeHologram(", 1)[1].split(
            "private func hologramTile(", 1
        )[0]
        self.assertNotIn("DRTPrivatePatchMetadata.isEnabled", choose)
        self.assertIn("DRTCombinedPatchCoordinator.apply(trackedSlots)", UI)
        self.assertIn("DRTPrivatePatchMetadata.isEnabled($0)", SOURCE)



if __name__ == "__main__":
    unittest.main()
