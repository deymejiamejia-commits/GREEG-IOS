"""Regression tests for the 3106 Render/Supabase private catalog contract."""
import ast
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
MAIN = ROOT / "services/vm_store_3106_private/main.py"
EDGE = ROOT / "supabase/functions/vmstore-private-bridge/index.ts"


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
    def test_render_requires_the_same_3106_core_slots_as_supabase(self):
        source = MAIN.read_text(encoding="utf-8")
        required = assigned_set(source, "CATALOG_REQUIRED_SLOTS")
        self.assertEqual(required, {
            "head", "neck", "chest", "drag", "mia", "scarface",
            "goku", "gordo", "zelika_gordo", "javier_miller", "maduro_preso_2",
        })

    def test_render_optional_slots_are_accepted_by_supabase_contract(self):
        source = MAIN.read_text(encoding="utf-8")
        optional = assigned_set(source, "CATALOG_OPTIONAL_SLOTS")
        self.assertEqual(optional, {
            "bubbles", "nexus_logo", "holo_personaje",
            "sky_mia", "sky_scarface", "sky_nexus",
            "aim_custom", "body_antena", "drag_antena", "neck_antena", "cartas",
        })
        self.assertFalse(optional & assigned_set(source, "CATALOG_REQUIRED_SLOTS"))


if __name__ == "__main__":
    unittest.main()
