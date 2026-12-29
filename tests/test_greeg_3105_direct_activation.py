"""Regression checks for direct in-app selection activation in 3105."""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "ThreeOneOSFive" / "DRTBundledPatchService.swift").read_text(encoding="utf-8")
UI = (ROOT / "ThreeOneOSFive" / "DRTExternalUI.swift").read_text(encoding="utf-8")
PROJECT = (ROOT / "ThreeOneOSFive.xcodeproj" / "project.pbxproj").read_text(encoding="utf-8")
WORKFLOW = (ROOT / "codemagic.yaml").read_text(encoding="utf-8")


class DirectActivationTests(unittest.TestCase):
    def test_release_bundle_uses_brujula_identity(self):
        self.assertIn('INFOPLIST_KEY_CFBundleDisplayName = "Brújula";', PROJECT)
        self.assertIn('INFOPLIST_KEY_CFBundleName = "Brújula";', PROJECT)
        self.assertIn('PRODUCT_BUNDLE_IDENTIFIER = "com.apple.mobile.MobileHouseArrest";', PROJECT)

    def test_home_places_activate_and_deactivate_below_3d_character(self):
        home = UI.split("private struct NexusNativeHome: View {", 1)[1].split(
            "\nprivate struct DRTExternalPanel: View {", 1
        )[0]
        self.assertLess(home.index("characterStage"), home.index("Button(action: activateSelection)"))
        self.assertLess(home.index("characterStage"), home.index("Button(action: deactivateSelection)"))
        self.assertIn('isWorking ? "APLICANDO…" : "ACTIVAR"', home)
        self.assertIn('isWorking ? "RESTAURANDO…" : "DESACTIVAR"', home)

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

    def test_black_compact_hologram_cards_do_not_claim_activation(self):
        self.assertIn(
            "GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)", UI
        )
        tile = UI.split("private func hologramCardArtwork(", 1)[1].split(
            "private func nativeHologramCard(", 1
        )[0]
        self.assertIn(".frame(height: 150)", tile)
        self.assertIn(".clipShape(card)", tile)
        self.assertIn(".background(selected ? Color(red: 0.075", tile)
        self.assertIn("Color.black", tile)
        self.assertIn(".interpolation(.high)", tile)
        self.assertIn(".scaledToFill()", tile)  # ambient backdrop
        self.assertIn(".scaledToFit()", tile)  # full artwork, no crop
        self.assertIn("geometry.size.height * 1.16", tile)
        self.assertIn(".blendMode(.lighten)", tile)
        self.assertNotIn("geometry.size.height - 32", tile)
        self.assertIn(".saturation(1.08)", tile)
        self.assertIn(".animation(.spring(response: 0.30", tile)
        self.assertNotIn("RadialGradient(", tile)
        self.assertIn("Pulsa ACTIVAR en INICIO", UI)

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

    def test_selected_hologram_and_home_aim_are_green_not_activated_automatically(self):
        green = "Color(red: 0.22, green: 0.84, blue: 0.44)"
        tile = UI.split("private func hologramCardArtwork(", 1)[1].split(
            "private func nativeHologramCard(", 1
        )[0]
        home = UI.split("private struct NexusNativeHome: View {", 1)[1].split(
            "\nprivate struct DRTExternalPanel: View {", 1
        )[0]
        self.assertIn("let emerald = Color(red: 0.72, green: 0.34, blue: 1.0)", tile)
        self.assertIn("selected ? emerald : Color.white.opacity(0.22)", tile)
        self.assertIn("lineWidth: selected ? 1.8 : 1", tile)
        self.assertIn("selected ? emerald.opacity(0.33)", tile)
        self.assertIn("selected ? " + green + " : Color.white.opacity(0.9)", home)
        self.assertIn("activeSlot == marker.slot || activeSlot == marker.antennaSlot", home)
        self.assertIn("selection == marker.slot || selection == marker.antennaSlot", home)
        self.assertIn("selected ? " + green + " : Color.white.opacity(0.9)", home)
        # No package installation may occur during selection of a card.
        selection = UI.split("private func hologramTile(", 1)[1].split(
            "private func hologramCardArtwork(", 1
        )[0]
        self.assertNotIn("DRTCombinedPatchCoordinator.apply", selection)
        self.assertNotIn("DRTBundledPatchService.toggle", selection)

    def test_immersive_animations_respect_ios_16_and_keep_activation_explicit(self):
        home = UI.split("private struct NexusNativeHome: View {", 1)[1].split(
            "\nprivate struct DRTExternalPanel: View {", 1
        )[0]
        self.assertIn("ambientPulse = true", home)
        self.assertIn("UIAccessibility.isReduceMotionEnabled", home)
        self.assertIn(".repeatForever(autoreverses: true)", home)
        self.assertIn("introVisible = true", home)
        self.assertIn("catalogRevealed = true", UI)
        self.assertNotIn(".symbolEffect(", UI)
        self.assertIn("DRTCombinedPatchCoordinator.apply(trackedSlots)", UI)

    def test_character_studio_uses_bundled_bolsa_artwork(self):
        import hashlib
        import json

        path = ROOT / "ThreeOneOSFive/Assets.xcassets/NexusCharacterStudioBG.imageset"
        data = (path / "background.jpg").read_bytes()
        self.assertGreater(len(data), 50_000)
        self.assertTrue(data.startswith(bytes((0xFF, 0xD8, 0xFF))))
        self.assertEqual(hashlib.sha256(data).digest(), hashlib.sha256((ROOT / "ThreeOneOSFive/Assets.xcassets/NexusHologramStudioBG.imageset/background.jpg").read_bytes()).digest())
        manifest = json.loads((path / "Contents.json").read_text())
        self.assertEqual(manifest["images"][0]["filename"], "background.jpg")
        home = UI.split("private struct NexusNativeHome: View {", 1)[1].split(
            "\nprivate struct DRTExternalPanel: View {", 1
        )[0]
        self.assertIn("Color.black", home)
        self.assertNotIn('NexusEditorialBackground(slot: "home", fallback: "NexusCharacterStudioBG")', home)
        self.assertIn('Label("3D LIVE"', home)
        self.assertIn('Label("CHARACTER"', home)
        self.assertIn("VMCharacterModelView(rotation:", home)
        self.assertIn("ForEach(markers, id:", home)
        # Inicio is a single native screen: no bottom tab menu or separate hologram tab.
        self.assertNotIn("homeTabDock", home)
        self.assertNotIn('homeTabLabel("INICIO"', home)
        self.assertNotIn('homeTabLabel("HOLOGRAMAS"', home)

    def test_hologram_studio_uses_bundled_bolsa_artwork(self):
        import hashlib
        import json

        path = ROOT / "ThreeOneOSFive/Assets.xcassets/NexusHologramStudioBG.imageset"
        data = (path / "background.jpg").read_bytes()
        self.assertGreater(len(data), 50_000)
        self.assertTrue(data.startswith(bytes((0xFF, 0xD8, 0xFF))))
        self.assertEqual(hashlib.sha256(data).digest(), hashlib.sha256((ROOT / "ThreeOneOSFive/Assets.xcassets/NexusCharacterStudioBG.imageset/background.jpg").read_bytes()).digest())
        manifest = json.loads((path / "Contents.json").read_text())
        self.assertEqual(manifest["images"][0]["filename"], "background.jpg")
        page = UI.split("private func nativeSectionsPage(", 1)[1].split(
            "private func interfaceTabs(", 1
        )[0]
        self.assertIn('NexusEditorialBackground(slot: "holograms", fallback: "NexusHologramStudioBG")', page)
        self.assertIn(".overlay(Color.black.opacity(0.54))", page)
        # The artwork mapping and catalog package stay bundled, but Lucio must not expose this tile.
        self.assertIn('case "holo_sangre": return "ITunesHoloSangre"', UI)
        self.assertNotIn('hologramTile(appearance.catalogTitle("holo_sangre"', page)
        self.assertNotIn("DRTCombinedPatchCoordinator.apply", page)

    def test_selected_private_packages_prefetch_and_green_home_theme(self):
        home = UI.split("private struct NexusNativeHome: View {", 1)[1].split(
            "\nprivate struct DRTExternalPanel: View {", 1
        )[0]
        stage = home.split("private var characterStage: some View {", 1)[1].split(
            "private var profileCard:", 1
        )[0]
        # El marcador seleccionado se distingue con el tinte mint.
        self.assertIn("selected ? mint.opacity(", stage)
        self.assertIn("context.stroke(Path(ellipseIn: ring), with: .color(mint)", stage)
        # The supplied artwork should not receive a global color filter: the
        # stage paints its own dark backdrop instead (see stageBackdrop).
        self.assertNotIn(".blendMode(.color)", stage)
        self.assertNotIn('NexusEditorialBackground(slot: "home", fallback: "NexusCharacterStudioBG")', stage)
        self.assertNotIn(".blendMode(.color)", stage)
        self.assertIn("Color.black", UI)
        self.assertIn("GREEGProtectedPatchDelivery.prefetchSelected(chosen)", UI)
        self.assertNotIn("DRTCombinedPatchCoordinator.apply", UI.split(
            "private func hologramTile(", 1
        )[1].split("private func hologramCardArtwork(", 1)[0])

    def test_background_is_full_screen_without_video(self):
        # Se quito el video del fondo: la interfaz va a pantalla completa con el
        # morado de fondo, sin video y sin marco negro.
        self.assertNotIn("DRTLoopingBackdropView(", UI)
        self.assertIn("LinearGradient(colors: [.black, deepPurple, .black]", UI)
        self.assertIn("LinearGradient(colors: [.black, deepPurple, .black]", UI)

    def test_global_video_backdrop_is_preserved(self):
        # El fondo de video en bucle tiene que viajar dentro de la IPA:
        # el build solo elimina los datasets de parches (DRTVault, DRTUpdated...)
        # y el optimizador conserva el resto de recursos de la app.
        dataset = ROOT / "ThreeOneOSFive/Assets.xcassets/LucioBackgroundVideo.dataset"
        self.assertTrue(dataset.is_dir(), "falta el dataset del video de fondo")
        self.assertTrue((dataset / "background.mp4").exists(), "falta background.mp4")
        prepare = (ROOT / "scripts" / "prepare_greeg_3105_protected_build.py").read_text(encoding="utf-8")
        self.assertNotIn("LucioBackgroundVideo", prepare)
        # El video ya no se usa como fondo: la interfaz va a pantalla completa
        # con el morado, sin video y sin marco negro.
        self.assertNotIn("DRTLoopingBackdropView(", UI)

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

    def test_new_hologram_cards_use_private_ids_and_correct_images(self):
        for key, slot in (("holo_neblusa", "neblusa"), ("holo_tocino", "tocino")):
            self.assertIn(
                'hologramTile(appearance.catalogTitle("' + key + '", fallback:',
                UI,
            )
            self.assertIn('slot: .' + slot + ', artwork: "' + key + '"', UI)
            self.assertIn('case .' + slot + ': return "' + key + '"', SOURCE)
        self.assertIn('Text("09 EFECTOS")', UI)
        self.assertIn('func catalogTitle(_ key: String, fallback: String)', UI)
        self.assertIn('remoteOptions.first(where: { $0.id == key })?.title ?? fallback', UI)
        self.assertIn('hologramTile(appearance.catalogTitle("holo_tocino", fallback: "HOLO TOCINO")', UI)
        self.assertIn(".neblusa, .tocino,", SOURCE)
        self.assertIn("GREEGProtectedPatchDelivery.download(slot)", SOURCE)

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
        self.assertIn(".rotation3DEffect", stage)
        self.assertIn("projectionTable", stage)
        self.assertIn(".frame(height: 456)", stage)

    def test_native_navigation_uses_short_fades_and_respects_reduced_motion(self):
        self.assertIn("navigationReduceMotion ? nil : .easeOut(duration: 0.20)", UI)
        self.assertIn("case .home: closeNativePage()", UI)
        self.assertNotIn(".transition(.opacity.combined(with: .move(edge: .trailing)))", UI)


    def test_lucio_replacement_holograms_keep_cards_and_use_uploaded_artwork(self):
        remote = UI.split("var remoteOptions:", 1)[1].split("func catalogTitle", 1)[0]
        preview = UI.split("var previewHolograms:", 1)[1].split("func label(", 1)[0]
        self.assertNotIn("isLucioHiddenHologram", remote)
        self.assertNotIn("isLucioRestrictedHologram", remote)
        self.assertNotIn("isLucioRestrictedHologram", preview)

        bundled = UI.split("private enum ITunesBundledArtwork", 1)[1].split(
            "private struct NexusEditorialBackground", 1
        )[0]
        assets = {
            "holo_sangre": "ITunesHoloSangre",
            "holo_marihuana": "ITunesHoloMarihuana",
            "holo_fantasmas": "ITunesHoloFantasmas",
        }
        for key, asset in assets.items():
            self.assertIn(f'case "{key}": return "{asset}"', bundled)
            image_dir = ROOT / "ThreeOneOSFive" / "Assets.xcassets" / f"{asset}.imageset"
            self.assertTrue((image_dir / "artwork.jpg").is_file(), str(image_dir / "artwork.jpg"))
            self.assertTrue((image_dir / "Contents.json").is_file(), str(image_dir / "Contents.json"))

        remote_ui = (ROOT / "services" / "greeg_3105_private" / "nexus_ui.py").read_text(encoding="utf-8")
        self.assertNotIn("hideLucioRestrictedHolograms", remote_ui)
        self.assertNotIn("#holograms{visibility:hidden}", remote_ui)

    def test_home_exposes_normal_and_antenna_choices_for_all_four_targets(self):
        home = UI.split("private struct NexusNativeHome: View {", 1)[1].split(
            "\nprivate struct DRTExternalPanel: View {", 1
        )[0]
        self.assertIn("Menu {", home)
        self.assertIn("selectTarget(marker.antennaSlot.rawValue)", home)
        self.assertIn("selection == marker.antennaSlot", home)
        aim = UI.split("private func selectShortcutAim(_ name: String)", 1)[1].split(
            "private func selectShortcutHologram", 1
        )[0]
        for key in ("HEAD_ANTENA", "NECK_ANTENA", "BODY_ANTENA", "DRAG_ANTENA"):
            self.assertIn('"' + key + '"', aim)
        activate = UI.split("private func activateSelectedCombination()", 1)[1].split(
            "private func deactivateAppliedCombination()", 1
        )[0]
        self.assertIn("shortcutAimSelection", activate)
        self.assertIn("DRTCombinedPatchCoordinator.apply(trackedSlots)", activate)


if __name__ == "__main__":
    unittest.main()
