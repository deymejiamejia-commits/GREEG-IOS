"""Prevent the non-mutating Shortcuts probe from masquerading as activation."""
from pathlib import Path
import unittest

SOURCE = (Path(__file__).resolve().parents[1] / "ThreeOneOSFive/DRTBundledPatchService.swift").read_text(encoding="utf-8")
UI = (Path(__file__).resolve().parents[1] / "ThreeOneOSFive/DRTExternalUI.swift").read_text(encoding="utf-8")

class ShortcutActionTests(unittest.TestCase):
    def test_nexus_local_bridge_delivers_save_and_texture_actions(self):
        self.assertIn('"texture", "stats", "textures", "save"', UI)
        self.assertNotIn('"stats", "sky", "textures"', UI)
        self.assertIn('case "save":\n                saveShortcutSelection(name)', UI)
        self.assertIn('case "texture":', UI)
        self.assertIn("shortcutTextureSelection = (shortcutTextureSelection == slot) ? nil : slot", UI)
        # Las nueve texturas vigentes se pueden seleccionar desde Atajos.
        # Las opciones antiguas se conservan solo para recibos históricos.
        texture_action = UI.split('case "texture":', 1)[1].split('case "stats":', 1)[0]
        for slot in ("textureGoku", "textureGordo", "textureJavierMiller",
                     "textureMaduroNike", "textureMaduroPreso2", "textureMaduroNormal",
                     "textureZelikaGordo", "textureZelikaNormal", "texturePresidenteElSalvador"):
            self.assertIn("slot = ." + slot, texture_action)

    def test_save_for_shortcuts_is_available_without_legacy_skies(self):
        sections = UI.split('Text(page == .holograms', 1)[1].split('HStack(spacing: 10)', 1)[0]
        self.assertIn('Button(patchBusy ? "GUARDANDO…" : "GUARDAR PARA ATAJOS", action: saveShortcutSelection)', sections)
        self.assertLess(sections.index('GUARDAR PARA ATAJOS'), sections.index('if page == .holograms'))
        self.assertNotIn('.skies', sections)
        self.assertIn('} else {', sections)

    def test_remote_save_applies_atomic_compact_selection_payload(self):
        save = UI.split("private func saveShortcutSelection(_ payload: String?)", 1)[1].split(
            "private func refreshPatchSelections()", 1)[0]
        for key in ('selection["a"]', 'selection["h"]', 'selection["t"]'):
            self.assertIn(key, save)
        self.assertIn("JSONSerialization.jsonObject", save)
        self.assertIn("saveShortcutSelection(name)", UI)
        self.assertIn("name.count <= 512", UI)

    def test_texture_is_saved_as_a_pending_choice_not_applied_on_selection(self):
        callback = UI.split('case "texture":', 1)[1].split('case "stats":', 1)[0]
        self.assertIn("shortcutTextureSelection = (shortcutTextureSelection == slot) ? nil : slot", callback)
        self.assertIn("if normalized.isEmpty { shortcutTextureSelection = nil", callback)
        self.assertNotIn("toggleLucioSlot", callback)

    def test_shortcut_save_persists_any_nonempty_subset_of_categories(self):
        save = UI.split("private func saveShortcutSelection()", 1)[1].split(
            "private func refreshPatchSelections()", 1)[0]
        self.assertIn("shortcutHologramSelection", save)
        self.assertIn("shortcutAimSelection", save)
        self.assertNotIn("shortcutSkySelection.map", save)
        self.assertIn("shortcutTextureSelection", save)
        self.assertIn("DRTSavedPatchProfile.save(", save)
        self.assertIn("guard !selections.isEmpty", save)

    def test_remote_catalog_options_are_bound_to_their_category(self):
        coordinator = SOURCE.split("private enum DRTCombinedPatchCoordinator", 1)[1].split(
            "private enum DRTSavedPatchShortcutError", 1)[0]
        self.assertIn("let remoteCategoriesAllowed = slots.allSatisfy", coordinator)
        self.assertIn('case .hologram: return entry.category == "hologram"', coordinator)
        self.assertIn('case .avatar: return entry.category == "control"', coordinator)
        self.assertIn('case .textures: return entry.category == "texture"', coordinator)
        self.assertIn("case .sky: return false", coordinator)
        self.assertIn("let targetPath = entry.targetPath, !targetPath.isEmpty", coordinator)

    def test_texture_catalog_shows_only_the_five_requested_options(self):
        for row in (
            'textureRow("Goku", slot: .textureGoku, name: "GOKU")',
            'textureRow("Gordo", slot: .textureGordo, name: "GORDO")',
            'textureRow("Zelika Gordo", slot: .textureZelikaGordo, name: "ZELIKA GORDO")',
            'textureRow("Javier Miller", slot: .textureJavierMiller, name: "JAVIER MILLER")',
            'textureRow("Maduro Preso", slot: .textureMaduroPreso2, name: "MADURO PRESO")',
        ):
            self.assertIn(row, UI)
        for hidden in ("Maduro Nike", "Maduro Normal", "Presidente del Salvador", "Zelika Normal"):
            self.assertNotIn(f'textureRow("{hidden}"', UI)

    def test_probe_remains_available_and_non_mutating(self):
        self.assertIn('static var title: LocalizedStringResource = "PROBAR SIN ABRIR APP"', SOURCE)
        self.assertIn("Prueba completada. No se modificó ningún archivo.", SOURCE)

    def test_dedicated_texture_shortcut_only_restores_texture_group(self):
        coordinator = SOURCE.split("private actor DRTSavedPatchShortcutCoordinator", 1)[1].split(
            "// Los App Intents", 1)[0]
        self.assertIn("func deactivateTexture() throws -> Bool", coordinator)
        texture_action = coordinator.split("func deactivateTexture()", 1)[1]
        self.assertIn("activeSlot(in: .textures)", texture_action)
        self.assertIn("DRTBundledPatchService.toggle(active)", texture_action)
        self.assertIn("$0.group != .textures", texture_action)
        self.assertNotIn("DRTSavedPatchProfile.load()", texture_action)
        self.assertIn('static var title: LocalizedStringResource = "DESACTIVAR TEXTURA"', SOURCE)
        self.assertIn("intent: DRTDeactivateTextureIntent()", SOURCE)
        self.assertIn('shortTitle: "DESACTIVAR TEXTURA"', SOURCE)

    def test_shortcut_selection_groups_can_be_deselected_without_sky_options(self):
        self.assertIn("shortcutAimSelection = shortcutAimSelection == slot ? nil : slot", UI)
        self.assertIn("shortcutHologramSelection = shortcutHologramSelection == slot ? nil : slot", UI)

    def test_cielo_mod_is_absent_from_native_ui_and_deactivation_preserves_textures(self):
        self.assertNotIn("CIELO MOD", UI)
        self.assertNotIn("CIELO MIA", UI)
        self.assertNotIn("shortcutSkySelection", UI)
        self.assertNotIn("selectShortcutSky", UI)
        deactivate = SOURCE.split("static func deactivateAll()", 1)[1].split(
            "fileprivate static func preflightTarget", 1)[0]
        self.assertNotIn("(.sky,", deactivate)
        self.assertNotIn("(.textures,", deactivate)
        self.assertIn("func deactivateTexture() throws -> Bool", SOURCE)

    def test_antenna_choice_persists_across_native_page_reappearance(self):
        self.assertIn('nexus.3105.shortcut.aim.selection.v1', UI)
        self.assertIn('shortcutAimSelection?.rawValue ?? "__NONE__"', UI)
        self.assertIn('if storedAim == "__NONE__"', UI)
        self.assertIn('else if let slot = DRTBundledPatchSlot(rawValue: storedAim)', UI)

    def test_transient_catalog_and_attestation_failures_are_retried(self):
        self.assertIn("for attempt in 0..<3", SOURCE)
        self.assertIn("postOnce(to: endpoint, maximumBytes: maximumBytes)", SOURCE)
        self.assertIn("[429, 500, 502, 503, 504].contains(status)", SOURCE)
        self.assertIn("case .timeout, .transport:", SOURCE)
        self.assertIn("case .forbidden:", SOURCE)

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
        self.assertIn("let slots = [selection.hologramSlot, selection.aimSlot, selection.textureSlot].compactMap", coordinator)
        self.assertIn("DRTCombinedPatchCoordinator.apply(slots)", coordinator)
        self.assertIn("try await Task.detached(priority: .userInitiated)", SOURCE)


    def test_activation_recovers_interrupted_journals_before_applying(self):
        service = SOURCE.split("enum DRTBundledPatchService", 1)[1].split("private enum DRTSavedPatchShortcutError", 1)[0]
        self.assertIn("slot.group == group && confirmedReceipt(for: slot) != nil", service)
        self.assertIn("static func recoverInterruptedTransactions", service)
        self.assertIn("try recoverInterruptedTransactions(in: [slot.group])", service)

    def test_shortcut_apagar_restores_hologram_and_home_but_preserves_texture(self):
        coordinator = SOURCE.split("private actor DRTSavedPatchShortcutCoordinator", 1)[1].split("// Los App Intents", 1)[0]
        self.assertIn("DRTBundledPatchService.deactivateAll()", coordinator)
        service = SOURCE.split("static func deactivateAll()", 1)[1].split("fileprivate static func preflightTarget", 1)[0]
        for group in ('(.hologram, "Hologramas")', '(.avatar, "INICIO")'):
            self.assertIn(group, service)
        self.assertNotIn('(.sky, "Cielo MOD")', service)
        self.assertNotIn('(.textures, "Texturas")', service)
        self.assertIn("filter { $0.group == .textures }", coordinator)
        self.assertIn("UserDefaults.standard.set(retainedTextureIDs.map(\\.rawValue)", coordinator)
        activate = coordinator.split("func activate()", 1)[1].split("func deactivate()", 1)[0]
        self.assertIn("DRTSavedPatchProfile.load()", activate)
        deactivate = coordinator.split("func deactivate()", 1)[1].split("func deactivateTexture()", 1)[0]
        self.assertNotIn("DRTSavedPatchProfile.load()", deactivate)
        self.assertNotIn("ensureRemoteCatalog()", service)

    def test_private_catalog_keys_match_the_25_enabled_package_records(self):
        metadata = SOURCE.split("private func isValid(_ manifest: Catalog)", 1)[1].split("func update(_ raw: Data)", 1)[0]
        # Claves públicas del gateway privado; no son los asset_key históricos de Storage.
        for key in (
            "head", "neck", "chest", "drag", "head_antena", "body_antena",
            "neck_antena", "drag_antena",
            "bubbles", "nexus_logo", "holo_personaje", "pablo",
            "mencho", "holo_morty", "holo_bicho_verde", "holo_gregg",
            "texture_goku", "texture_gordo", "texture_javier_miller",
            "texture_maduro_nike", "texture_maduro_normal", "texture_maduro_preso_2",
            "texture_presidente_el_salvador", "texture_zelika_gordo", "texture_zelika_normal"
        ):
            self.assertIn('"' + key + '"', metadata)
        self.assertIn('case .mencho: return "mencho"', SOURCE)
        self.assertIn('case .pablo: return "pablo"', SOURCE)
        self.assertIn('case .holoPersonaje: return "holo_personaje"', SOURCE)
        self.assertIn('case .holoBichoRaro: return "holo_bicho_verde"', SOURCE)
        self.assertIn('case .textureMaduroPreso2: return "texture_maduro_preso_2"', SOURCE)
        self.assertIn('case .texturePresidenteElSalvador: return "texture_presidente_el_salvador"', SOURCE)

    def test_toggle_uses_per_target_restore_for_mixed_original_and_replacement_files(self):
        service = SOURCE.split("static func toggle(", 1)[1].split(
            "static func deactivateAll()", 1)[0]
        self.assertIn("try DevicePatchService.restore(receipt: receipt)", service)
        self.assertNotIn("inspectRestore(receipt: receipt)", service)
        self.assertNotIn("acknowledgeAlreadyRestored(receipt: receipt)", service)

    def test_deactivate_all_uses_same_verified_transactional_restore(self):
        service = SOURCE.split("static func deactivateAll()", 1)[1].split(
            "fileprivate static func preflightTarget", 1)[0]
        self.assertIn("try DevicePatchService.restore(receipt: receipt)", service)
        self.assertNotIn("inspectRestore(receipt: receipt)", service)
        self.assertNotIn("acknowledgeAlreadyRestored(receipt: receipt)", service)

    def test_deactivate_all_preserves_texture_and_excludes_legacy_sky(self):
        service = SOURCE.split("static func deactivateAll()", 1)[1].split(
            "fileprivate static func preflightTarget", 1)[0]
        for group in ('(.hologram, "Hologramas")', '(.avatar, "INICIO")'):
            self.assertIn(group, service)
        self.assertNotIn('(.sky, "Cielo MOD")', service)
        self.assertNotIn('(.textures, "Texturas")', service)

    def test_sky_target_comes_from_signed_package_and_is_confined(self):
        resolver = SOURCE.split("private static func packageWithResolvedSkyTarget(", 1)[1].split(
            "private static func bundledPackage", 1
        )[0]
        self.assertIn("let relativePath = rule.relativePath", resolver)
        self.assertNotIn('relativePath.hasPrefix("Documents/contentcache/Optional/ios/")', resolver)
        self.assertIn("!relativePath.contains(\"..\")", resolver)
        self.assertIn("PatchPathValidator.canonicalRelativePath(relativePath)", resolver)
        self.assertIn("PatchPathValidator.resolveContainedTargetURL(", resolver)
        self.assertIn("values?.isRegularFile == true", resolver)
        self.assertIn("values?.isSymbolicLink == false", resolver)
        self.assertIn("verifiedRelativePath == relativePath", resolver)
        self.assertNotIn("optionalmap_pony", resolver)
        self.assertNotIn("optionalmapponyres", resolver)

    def test_protected_sky_path_is_signed_and_validated_before_use(self):
        resolver = SOURCE.split("private static func packageWithResolvedSkyTarget(", 1)[1].split(
            "private static func bundledPackage", 1
        )[0]
        self.assertIn("let relativePath = rule.relativePath", resolver)
        self.assertNotIn('relativePath.hasPrefix("Documents/contentcache/Optional/ios/")', resolver)
        self.assertIn("!relativePath.contains(\"..\")", resolver)
        self.assertIn("PatchPathValidator.canonicalRelativePath(relativePath)", resolver)
        self.assertIn("PatchPathValidator.resolveContainedTargetURL(", resolver)
        self.assertIn("values?.isRegularFile == true", resolver)
        self.assertIn("values?.isSymbolicLink == false", resolver)
        self.assertIn("verifiedRelativePath == relativePath", resolver)
        delivery = SOURCE.split("private static func bundledPackage(", 1)[1].split(
            "// MARK: - Modo Archivos", 1
        )[0]
        self.assertIn("GREEGProtectedPatchDelivery.download(slot)", delivery)

    def test_activation_restores_verified_older_projects_before_reusing_targets(self):
        transaction = (Path(__file__).resolve().parents[1] / "ThreeOneOSFive/helpers/PatchTransaction.swift").read_text(encoding="utf-8")
        device = (Path(__file__).resolve().parents[1] / "ThreeOneOSFive/helpers/DevicePatchService.swift").read_text(encoding="utf-8")
        self.assertIn("receiptsAffectingTargets", transaction)
        self.assertIn("restoreConflictingTransactions", device)
        self.assertIn("try restore(receipt: receipt)", device)
        coordinator = SOURCE.split("private enum DRTCombinedPatchCoordinator", 1)[1]
        self.assertIn("try DevicePatchService.restoreConflictingTransactions(", coordinator)

    def test_remote_combination_does_not_require_assets_embedded_in_ipa(self):
        coordinator = SOURCE.split("private enum DRTCombinedPatchCoordinator", 1)[1]
        self.assertIn("if !GREEGProtectedPatchDelivery.isEnabled && !slot.hasBundledAsset", coordinator)
        self.assertIn("DRTBundledPatchService.preflightTarget(for: slot)", coordinator)

    def test_shortcut_cache_keychain_lookup_uses_the_same_account_when_storing(self):
        keychain = SOURCE.split("private static func encryptionKey()", 1)[1].split(
            "private static func fileURL", 1
        )[0]
        self.assertIn('kSecAttrAccount as String: "aes-gcm-cache-key"', keychain)
        self.assertIn("insert[kSecValueData as String] = raw", keychain)
        self.assertNotIn("insert.removeValue(forKey: kSecAttrAccount as String)", keychain)
        self.assertIn("SecItemCopyMatching(query as CFDictionary", keychain)
        self.assertIn("SecItemAdd(insert as CFDictionary", keychain)

    def test_private_shortcut_packages_are_persisted_only_as_authenticated_ciphertext(self):
        self.assertIn("purgeLegacyPackageCache()", SOURCE)
        self.assertIn('appendingPathComponent("DRTPrivateShortcutPackages"', SOURCE)
        cache = SOURCE.split("private enum DRTShortcutPackageCache", 1)[1].split(
            "enum GREEGProtectedPatchDelivery", 1
        )[0]
        self.assertIn("AES.GCM.seal(data, using: key", cache)
        self.assertIn("AES.GCM.open(box, using: key", cache)
        self.assertIn("authenticating: authenticatedData(", cache)
        self.assertIn("kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly", cache)
        self.assertIn("try combined.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])", cache)
        self.assertNotIn("try data.write(to:", cache)
        cache_cleanup = SOURCE.split("static func purgeLegacyPackageCache()", 1)[1].split("private static func post", 1)[0]
        self.assertNotIn("Data(contentsOf:", cache_cleanup)
        self.assertNotIn("data.write(to:", cache_cleanup)

    def test_save_prepares_only_selected_packages_before_persisting_shortcut_profile(self):
        save = UI.split("private func saveShortcutSelection(_ payload: String?)", 1)[1].split(
            "private func refreshPatchSelections()", 1)[0]
        self.assertIn("prepareShortcutPackages(slots)", save)
        self.assertLess(save.index("prepareShortcutPackages("),
                        save.index("DRTSavedPatchProfile.save("))

    def test_saving_shortcut_packages_does_not_resolve_the_game_container(self):
        prepare = SOURCE.split("static func prepareShortcutPackages(", 1)[1].split(
            "static func refreshRemoteCatalogNow()", 1)[0]
        self.assertIn("bundledPackage(slot, resolveSkyTarget: false, refreshCatalog: false)", prepare)
        package = SOURCE.split("private static func bundledPackage(", 1)[1].split(
            "private static func offlineSHA256", 1)[0]
        self.assertIn("slot.group == .sky && resolveSkyTarget", package)
        preflight = SOURCE.split("fileprivate static func preflightTarget(", 1)[1].split(
            "fileprivate static func requireExistingGameTarget", 1)[0]
        self.assertIn("requireExistingGameTarget(", preflight)

    def test_combined_rollback_reports_texture_failures_as_textures(self):
        coordinator = SOURCE.split("private enum DRTCombinedPatchCoordinator", 1)[1].split(
            "/// Aplica la combinación guardada", 1)[0]
        self.assertIn('case .textures: groupName = "Texturas"', coordinator)
        self.assertIn("failedRestorations.append(groupName)", coordinator)

    def test_deactivation_uses_all_active_receipts_not_the_new_saved_selection(self):
        coordinator = SOURCE.split("private actor DRTSavedPatchShortcutCoordinator", 1)[1].split(
            "// Los App Intents", 1)[0]
        deactivate = coordinator.split("func deactivate()", 1)[1].split("func deactivateTexture()", 1)[0]
        self.assertIn("DRTBundledPatchService.deactivateAll()", deactivate)
        self.assertIn("UserDefaults.standard.removeObject(forKey: Self.activatedGroupsKey)", deactivate)
        self.assertNotIn("DRTSavedPatchProfile.load()", deactivate)
        service = SOURCE.split("static func deactivateAll()", 1)[1].split(
            "fileprivate static func preflightTarget", 1)[0]
        self.assertIn('(.textures, "Texturas")', service)

    def test_deactivation_does_not_require_remote_catalog(self):
        service = SOURCE.split("static func toggle(", 1)[1].split(
            "static func deactivateAll()", 1)[0]
        self.assertIn("if preloadedPackage == nil {\n                try ensureRemoteCatalog()\n            }", service)
        deactivate_all = SOURCE.split("static func deactivateAll()", 1)[1].split(
            "fileprivate static func preflightTarget", 1)[0]
        self.assertNotIn("ensureRemoteCatalog()", deactivate_all)
        coordinator = SOURCE.split("private actor DRTSavedPatchShortcutCoordinator", 1)[1].split(
            "// Los App Intents", 1)[0]
        deactivate = coordinator.split("func deactivate()", 1)[1]
        self.assertNotIn("ensureRemoteCatalog()", deactivate)
        toggle = SOURCE.split("static func toggle(", 1)[1].split(
            "static func deactivateAll()", 1)[0]
        active_restore = toggle.split("if let previouslyActive", 1)[1].split(
            "let package: DecodedPatchPackage", 1)[0]
        self.assertNotIn("ensureInstalled(in:", active_restore)

    def test_3105_uses_actual_license_expiry(self):
        guard = SOURCE.split("private enum DRTShortcutLicenseGuard", 1)[1].split("// MARK: - Selección guiada", 1)[0]
        self.assertIn("AccessKeyStore.hasExpired()", guard)
        self.assertIn('forKey: "gregg.hack.external.key-expires-at"', guard)
        self.assertIn("return expiration > now", guard)

    def test_restore_accepts_exact_original_without_overwriting_it(self):
        transaction = (Path(__file__).resolve().parents[1] /
                       "ThreeOneOSFive/helpers/PatchTransaction.swift").read_text(encoding="utf-8")
        restore = transaction.split("static func restore(", 1)[1].split(
            "static func resetToAppliedState(", 1)[0]
        self.assertIn("currentDigest == item.record.replacementDigest", restore)
        self.assertIn("currentDigest == originalDigest", restore)
        self.assertIn("Exact original is already in place. Leave it untouched.", restore)
        self.assertIn("if !unverifiedChanges.isEmpty, !allowChangedTargets", restore)
        self.assertIn("unverifiedChanges.map(\\.displayPath)", restore)

    def test_restore_rechecks_target_and_backup_digests_before_each_write(self):
        transaction = (Path(__file__).resolve().parents[1] /
                       "ThreeOneOSFive/helpers/PatchTransaction.swift").read_text(encoding="utf-8")
        restore = transaction.split("static func restore(", 1)[1].split(
            "static func resetToAppliedState(", 1)[0]
        write_loop = restore.split("for (index, item) in recordsToRestore.reversed().enumerated()", 1)[1]
        self.assertIn("let currentDigest = try digestFile(item.target)", write_loop)
        self.assertIn("currentDigest == item.record.replacementDigest", write_loop)
        self.assertIn("try digestFile(backup) == originalDigest", write_loop)
        self.assertIn("PatchPackageError.restoreTargetsChanged", write_loop)

    def test_restore_keeps_applied_journal_until_all_targets_are_restored(self):
        transaction = (Path(__file__).resolve().parents[1] /
                       "ThreeOneOSFive/helpers/PatchTransaction.swift").read_text(encoding="utf-8")
        restore = transaction.split("static func restore(", 1)[1].split(
            "static func resetToAppliedState(", 1)[0]
        writes = restore.index("for (index, item) in recordsToRestore.reversed().enumerated()")
        commit = restore.index("journal.status = .restored")
        self.assertLess(writes, commit)
        self.assertNotIn("withCurrentStateRecovery", restore)
        self.assertIn("the next", restore)

    def test_restore_never_automatically_overwrites_unknown_targets(self):
        transaction = (Path(__file__).resolve().parents[1] /
                       "ThreeOneOSFive/helpers/PatchTransaction.swift").read_text(encoding="utf-8")
        restore = transaction.split("static func restore(", 1)[1].split(
            "static func resetToAppliedState(", 1)[0]
        self.assertIn("if allowChangedTargets {", restore)
        self.assertIn("recoverable.append(item)", restore)
        self.assertIn("throw PatchPackageError.restoreTargetsChanged(", restore)

    def test_restore_can_verify_a_relocated_game_container_without_trusting_its_path(self):
        transaction = (Path(__file__).resolve().parents[1] /
                       "ThreeOneOSFive/helpers/PatchTransaction.swift").read_text(encoding="utf-8")
        restore = transaction.split("static func restore(", 1)[1].split(
            "static func resetToAppliedState(", 1)[0]
        self.assertIn("allowContainerRelocation: true", restore)
        self.assertIn("relocatedBundleIDs", restore)
        self.assertIn("currentDigest == item.record.replacementDigest", restore)
        self.assertIn("currentDigest == originalDigest", restore)

    def test_restore_blocks_missing_originals_and_skips_old_directory_cleanup_after_relocation(self):
        transaction = (Path(__file__).resolve().parents[1] /
                       "ThreeOneOSFive/helpers/PatchTransaction.swift").read_text(encoding="utf-8")
        restore = transaction.split("static func restore(", 1)[1].split(
            "static func resetToAppliedState(", 1)[0]
        self.assertIn("A missing file under a newly identified container", restore)
        self.assertIn("safeCreatedDirectories", restore)
        self.assertIn("!relocatedBundleIDs.contains(item.bundleID)", restore)

    def test_restore_inspection_preserves_failure_stage_for_shortcuts(self):
        transaction = (Path(__file__).resolve().parents[1] /
                       "ThreeOneOSFive/helpers/PatchTransaction.swift").read_text(encoding="utf-8")
        inspection = transaction.split("static func inspectRestore(", 1)[1].split(
            "/// Detecta una restauración", 1)[0]
        self.assertIn("Inspección de restauración detenida en etapa", inspection)
        self.assertIn("GREEG3105.PatchRestoreInspection", inspection)
        self.assertNotIn("throw PatchPackageError.restoreFailed", inspection)


    def test_saved_shortcut_profile_uses_verified_preferences_as_primary_store(self):
        profile = SOURCE.split("struct DRTSavedPatchProfile", 1)[1].split(
            "private enum DRTSavedPatchShortcutError", 1)[0]
        load = profile.split("static func load()", 1)[1].split(
            "@discardableResult", 1)[0]
        save = profile.split("@discardableResult", 1)[1]
        self.assertLess(load.index("for key in [storageKey, legacyStorageKey]"),
                        load.index("if let url = profileURL()"))
        self.assertIn('UserDefaults.standard.set(data, forKey: storageKey)', save)
        self.assertIn('UserDefaults.standard.data(forKey: storageKey)', save)
        self.assertIn('try data.write(to: url, options: .atomic)', save)
        self.assertIn('// tratarlo como caché secundaria y no como condición de éxito.', save)

if __name__ == "__main__":
    unittest.main()
