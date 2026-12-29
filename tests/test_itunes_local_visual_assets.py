"""Offline visual resources used by the Bolsa SwiftUI interface."""
import importlib.util
import json
import re
import shutil
import struct
import tempfile
import unittest
from unittest.mock import patch
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "ThreeOneOSFive" / "Assets.xcassets"
UI = (ROOT / "ThreeOneOSFive" / "DRTExternalUI.swift").read_text(encoding="utf-8")
NAMES = ("Calavera", "Fuego", "Hallowen", "Sangre", "Neblusa", "Tocino",
         "Relieve", "Plasmatic", "Verde")


class LocalVisualAssetsTests(unittest.TestCase):
    def image_file(self, name, extension="imageset"):
        folder = ASSETS / f"{name}.{extension}"
        entries = json.loads((folder / "Contents.json").read_text())["images"]
        files = [folder / entry["filename"] for entry in entries if "filename" in entry]
        self.assertTrue(files, name)
        self.assertTrue(all(p.is_file() and p.stat().st_size > 0 for p in files), name)
        return files[0]

    def test_local_holograms(self):
        for name in NAMES:
            asset = "ITunesHolo" + name
            self.assertIn(f'"{asset}"', UI)
            self.assertTrue(self.image_file(asset).read_bytes().startswith(b"\xff\xd8\xff"))
        card = UI.split("private func hologramCardArtwork(", 1)[1].split(
            "private func nativeHologramCard(", 1)[0]
        self.assertIn("ITunesBundledArtwork.hologram(artwork)", card)
        self.assertNotIn("NexusRemoteArtwork", card)

    def test_local_backgrounds(self):
        # Los tres fondos se versionan; la interfaz de Brújula usa el fondo de
        # login y el fondo del visor de hologramas.
        for name in ("ITunesLoginBackdrop", "NexusCharacterStudioBG", "NexusHologramStudioBG"):
            self.assertTrue(self.image_file(name).read_bytes().startswith(b"\xff\xd8\xff"))
        for name in ("ITunesLoginBackdrop", "NexusHologramStudioBG"):
            self.assertIn(name, UI)
        editorial = UI.split("private struct NexusEditorialBackground:", 1)[1].split(
            "private struct DRTExternalLogin:", 1)[0]
        self.assertNotIn("URLSession", editorial)
        self.assertNotIn("https://", editorial)

    def test_optimizer_preserves_bolsa_backgrounds_at_their_native_sizes(self):
        script = ROOT / "scripts" / "optimize_3105_release_assets.py"
        spec = importlib.util.spec_from_file_location("local_visual_optimizer", script)
        self.assertIsNotNone(spec)
        optimizer = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(optimizer)
        sizes = {
            "NexusCharacterStudioBG": (1280, 1083),
            "NexusHologramStudioBG": (1280, 1083),
            "ITunesLoginBackdrop": (1280, 1083),
        }
        with tempfile.TemporaryDirectory() as folder:
            assets = Path(folder)
            original = {}
            for name in sizes:
                destination = assets / f"{name}.imageset"
                shutil.copytree(ASSETS / destination.name, destination)
                original[destination / "background.jpg"] = (destination / "background.jpg").read_bytes()
            with patch.object(optimizer, "image_dimensions", side_effect=lambda path: sizes[path.parent.stem]), \
                 patch.object(optimizer, "run", side_effect=AssertionError("Local artwork must not be transcoded")):
                before, after, changed = optimizer.optimize_images(assets)
                self.assertEqual(before, after)
                self.assertEqual(changed, 0)
                for path, data in original.items():
                    self.assertEqual(path.read_bytes(), data)
                # Dimension changes must not trigger optimizer failures or destroy
                # user-supplied imagery; preservation, not fixed size, is required.
                sizes["NexusCharacterStudioBG"] = (2048, 2048)
                before, after, changed = optimizer.optimize_images(assets)
                self.assertEqual((before, after, changed), (before, before, 0))
                for path, data in original.items():
                    self.assertEqual(path.read_bytes(), data)

    def test_startup_does_not_depend_on_retired_editor(self):
        app = (ROOT / "ThreeOneOSFive" / "App.swift").read_text(encoding="utf-8")
        for obsolete in ("refreshMaintenanceStatus", "ITunesVisualMaintenanceView",
                         "itunes_maintenance_status", "maintenanceStatus"):
            self.assertNotIn(obsolete, app)
        self.assertIn("DRTExternalRootView(onAuthorized:", app)
        self.assertIn("gateOpened = true", app)
        self.assertIn("enabled: gateOpened)", app)

    def test_retired_editor_has_no_remote_controls(self):
        panel = ROOT / "visual-admin"
        html = (panel / "index.html").read_text(encoding="utf-8")
        js = (panel / "app.js").read_text(encoding="utf-8")
        self.assertIn("Panel retirado", html)
        self.assertNotIn("<script", html)
        self.assertNotIn("fetch(", js)
        self.assertNotIn("supabase", js.lower())

    def test_login_is_native(self):
        login = UI.split("private struct VMExternalExactLoginView:", 1)[1].split(
            "private var officialLinks:", 1)[0]
        # La brújula abre un formulario nativo sobre el morado a pantalla
        # completa: sin video de fondo.
        for string in ('TextField(', 'onEnter()', 'Text("ENTRAR")',
                       'LUCIO EXTERNAL'):
            self.assertIn(string, login)
        self.assertIn("LinearGradient(colors: [.black, deepPurple, .black]", login)
        self.assertNotIn("DRTLoopingBackdropView(", login)
        self.assertNotIn('BOLSA EXTERNAL', login)
        self.assertNotIn('ITunesLoginBackdrop', login)

    def test_compass_gate_opens_fullscreen_before_key(self):
        login = UI.split("private struct VMExternalExactLoginView:", 1)[1].split(
            "private var officialLinks:", 1
        )[0]
        compass = UI.split("private struct LucioCompassGateView:", 1)[1].split(
            "/// Login nativo:", 1
        )[0]
        # La pantalla de brújula va primero y el campo de key después.
        self.assertIn("compassGate", login)
        self.assertIn("compassGate.unlocked && !busy", login)
        self.assertIn("if compassGate.unlocked {", login)
        self.assertIn("LucioCompassGateView(gate: compassGate)", login)
        self.assertIn("Color.black.ignoresSafeArea()", compass)
        self.assertIn('Image(systemName: "triangle.fill")', compass)
        self.assertNotIn("LUCIO CHEATS", compass)
        # Fuera del login no se instancia ni se usa la brújula.
        resto = UI.replace(login, "")
        self.assertNotIn("compassGate", resto)
        self.assertNotIn("LucioCompassGateView(", resto)
        self.assertEqual(UI.count("LucioCompassGate()"), 1)
        # Se desbloquea a los 67 grados: margen de 5 y un momento de espera.
        self.assertIn("value - 67", UI)
        self.assertIn("distance <= 5", UI)
        self.assertIn(">= 0.8", UI)
        self.assertIn("Gira el iPhone hasta 67 grados", compass)

    def test_local_icon(self):
        icon = self.image_file("AppIcon", "appiconset").read_bytes()
        # El icono viaja dentro del IPA (PNG o JPEG), nunca se descarga.
        self.assertTrue(icon.startswith(b"\x89PNG") or icon.startswith(b"\xff\xd8\xff"),
                        "el icono de la app debe ser un PNG o un JPEG local")
        script = (ROOT / "scripts" / "prepare_itunes_store_assets.py").read_text()
        self.assertNotIn("urllib", script)
        self.assertNotIn("supabase", script.lower())


if __name__ == "__main__":
    unittest.main()
