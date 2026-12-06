"""Regression tests for the 3106 Render/Supabase private catalog contract."""
import ast
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
MAIN = ROOT / "services/vm_store_3106_private/main.py"


def assigned_set(source: str, name: str) -> set[str]:
    tree = ast.parse(source)
    for node in tree.body:
        if isinstance(node, ast.Assign) and any(
            isinstance(target, ast.Name) and target.id == name
            for target in node.targets
        ):
            call = node.value
            if isinstance(call, ast.Call) and isinstance(call.func, ast.Name):
                if call.func.id == "frozenset":
                    return set(ast.literal_eval(call.args[0]))
    raise AssertionError(f"Could not find {name} as a frozenset")


class PrivateCatalogContractTests(unittest.TestCase):
    def test_render_requires_exact_native_3106_catalog_slots(self):
        source = MAIN.read_text(encoding="utf-8")
        required = assigned_set(source, "CATALOG_REQUIRED_SLOTS")
        expected = {
            "head", "neck", "chest", "drag",
            "head_antena", "body_antena", "neck_antena", "drag_antena",
            "bubbles", "nexus_logo", "holo_personaje", "pablo", "mencho",
            "sky_mia", "sky_scarface", "sky_nexus",
            "texture_goku", "texture_gordo", "texture_javier_miller",
            "texture_maduro_nike", "texture_maduro_normal", "texture_maduro_preso_2",
            "texture_presidente_el_salvador", "texture_zelika_gordo", "texture_zelika_normal",
        }
        self.assertEqual(required, expected)
        self.assertEqual(assigned_set(source, "SUPPORTED_SLOTS"), expected)

    def test_render_catalog_is_fetched_from_3106_private_partition(self):
        source = MAIN.read_text(encoding="utf-8")
        self.assertIn('download_private, "3106", "catalog_metadata_v2"', source)
        self.assertNotIn('download_private, "3105", "catalog_metadata_v2"', source)

    def test_missing_3106_attestation_key_is_recoverable(self):
        source = MAIN.read_text(encoding="utf-8")
        self.assertIn(
            'reason in {"client_key_unavailable", "client_key_not_registered"}',
            source,
        )

    def test_no_legacy_texture_slots_are_supported(self):
        source = MAIN.read_text(encoding="utf-8")
        self.assertNotIn('"texture_maduro_preso"', source)
        self.assertNotIn('"texture_presidente_del_salvador"', source)
        self.assertIn('"texture_maduro_preso_2"', source)
        self.assertIn('"texture_presidente_el_salvador"', source)


if __name__ == "__main__":
    unittest.main()
