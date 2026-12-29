"""Regression: el catalogo de LUCIO lleva el manifiesto de interfaz que espera la app.

El cliente solo rellena `catalogEntries` (y con el la lista de hologramas)
cuando `ui_config` decodifica como manifiesto. Sin el, el catalogo se acepta
igual pero la app muestra "0 DISPONIBLES" en la seccion de hologramas.
"""
from __future__ import annotations

import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "private_patch_updates/catalog/catalog_metadata_v2.LUCIO.json"

# Los mismos limites que aplica el cliente al decodificar el manifiesto.
MAX_UI_CONFIG_BYTES = 64_000
MAX_LABELS = 100
MAX_ARTWORK = 100


class CatalogUIConfigTests(unittest.TestCase):
    def setUp(self) -> None:
        self.catalog = json.loads(CATALOG.read_text(encoding="utf-8"))
        self.slots = self.catalog["slots"]

    def test_catalog_ships_a_ui_config(self):
        self.assertEqual(self.catalog["app_id"], "LUCIO")
        self.assertEqual(self.catalog["version"], 2)
        self.assertIsInstance(
            self.catalog.get("ui_config"), str,
            "sin ui_config la app acepta el catalogo pero muestra 0 hologramas")

    def test_ui_config_decodes_as_the_client_manifest(self):
        raw = self.catalog["ui_config"]
        self.assertLessEqual(len(raw.encode("utf-8")), MAX_UI_CONFIG_BYTES)
        manifest = json.loads(raw)
        # Campos obligatorios del Manifest del cliente.
        self.assertIn(manifest["version"], (1, 2))
        self.assertTrue(manifest["revision"])
        self.assertIsInstance(manifest["accent"], str)
        self.assertIsInstance(manifest["labels"], dict)
        self.assertIsInstance(manifest["artwork"], dict)
        self.assertLessEqual(len(manifest["labels"]), MAX_LABELS)
        self.assertLessEqual(len(manifest["artwork"]), MAX_ARTWORK)

    def test_optional_manifest_fields_stay_absent(self):
        # tabs, remotePages y components se omiten a proposito: el cliente
        # usa sus valores por defecto y no cambia el aspecto de la app.
        manifest = json.loads(self.catalog["ui_config"])
        for field in ("tabs", "remotePages", "components", "previewHolograms",
                      "model3DURL", "backgroundURL"):
            self.assertNotIn(field, manifest, field)

    def test_hologram_entries_are_selectable(self):
        self.assertNotIn("holo_fantasmas", self.slots)
        self.assertNotIn("holo_marihuana", self.slots)
        holograms = {
            key: entry for key, entry in self.slots.items()
            if entry.get("category") == "hologram"
        }
        self.assertGreaterEqual(len(holograms), 9)
        for key, entry in holograms.items():
            self.assertIsNot(entry.get("enabled"), False, key)
            self.assertIsNot(entry.get("deleted"), True, key)
            name = entry.get("displayName")
            self.assertTrue(name and name.strip(), key)
            self.assertLessEqual(len(name.encode("utf-8")), 48, key)

    def test_builder_emits_the_same_ui_config(self):
        import sys
        sys.path.insert(0, str(ROOT))
        from scripts.build_private_catalog import LUCIO_UI_CONFIG
        self.assertEqual(
            self.catalog["ui_config"],
            json.dumps(LUCIO_UI_CONFIG, separators=(",", ":")),
            "el catalogo publicado y el que genera el script deben coincidir")


if __name__ == "__main__":
    unittest.main()
