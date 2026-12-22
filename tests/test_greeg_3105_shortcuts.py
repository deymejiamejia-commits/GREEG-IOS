"""Brújula: la activación es nativa y la selección se guarda como pendiente.

Esta app no usa App Intents para activar parches: los dos botones nativos de la
interfaz son los que aplican o deshacen la combinación elegida, y lo que llega
por el puente de NEXUS o por un atajo solo modifica la selección pendiente.
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
SERVICE = (ROOT / "ThreeOneOSFive/DRTBundledPatchService.swift").read_text(encoding="utf-8")
UI = (ROOT / "ThreeOneOSFive/DRTExternalUI.swift").read_text(encoding="utf-8")


class ShortcutSelectionTests(unittest.TestCase):
    def test_app_intents_are_not_required_to_activate(self):
        # La activacion la ejecutan los botones nativos de la app.
        for obsolete in ("DRTPatchAppShortcuts", "AppShortcut(", "DRTBackgroundProbeIntent"):
            self.assertNotIn(obsolete, SERVICE)
        self.assertIn("Button(action: activateSelection)", SERVICE)
        self.assertIn("Button(action: deactivateSelection)", SERVICE)

    def test_native_buttons_apply_and_undo_the_selection(self):
        self.assertIn("DRTCombinedPatchCoordinator.apply(selected)", SERVICE)
        self.assertIn("DRTCombinedPatchCoordinator.deactivate(selected)", SERVICE)

    def test_selection_is_only_modified_until_activation(self):
        # El Inicio y el puente solo tocan la seleccion pendiente.
        self.assertIn("INICIO modifica únicamente la selección pendiente", UI)
        self.assertIn("ACTIVAR aplica los cambios", UI)
        self.assertIn("selectShortcutAim(", UI)

    def test_pending_selection_is_persisted_with_its_catalog_generation(self):
        self.assertIn("DRTSavedPatchProfile.save(", SERVICE)
        self.assertIn("DRTSavedPatchProfile.load()", SERVICE)
        for state in ("shortcutHologramSelection", "shortcutAimSelection"):
            self.assertIn(state, UI)

    def test_antenna_variant_is_selected_by_its_explicit_name(self):
        for antenna in (".headAntenna", ".neckAntenna", ".chestAntenna", ".dragAntenna"):
            self.assertIn("antennaSlot = " + antenna, UI)


if __name__ == "__main__":
    unittest.main()
