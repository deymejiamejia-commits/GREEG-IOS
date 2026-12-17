"""Run from the repository root with python -m unittest services.greeg_3105_private.test_outfit."""
import io
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import trimesh
from fastapi.testclient import TestClient
from services.greeg_3105_private.main import app, _equipped_model


def sample(folder):
    folder.mkdir(parents=True)
    def piece(name, parts):
        scene = trimesh.Scene()
        for center, size, color in parts:
            mesh = trimesh.creation.icosphere(subdivisions=2)
            mesh.apply_scale(size)
            mesh.visual.vertex_colors = color
            scene.add_geometry(mesh, transform=trimesh.transformations.translation_matrix(center))
        (folder / f"{name}.glb").write_bytes(scene.export(file_type="glb"))

    skin = [172, 113, 82, 255]
    navy = [24, 39, 68, 255]
    piece("body", [([0, 1.64, 0], [.13, .17, .13], skin),
                   ([0, 1.46, 0], [.07, .12, .07], skin)] +
          [([side*.265, 1.1, 0], [.061, .35, .072], skin) for side in (-1, 1)])
    piece(20, [([side*.105, .49, 0], [.115, .51, .125], navy) for side in (-1, 1)])
    for item, color in [(11, [204, 36, 46, 255]), (12, [28, 162, 139, 255])]:
        piece(item, [([0, 1.16, 0], [.24, .36, .16], color)] +
              [([side*.24, 1.32, 0], [.104, .166, .10], color) for side in (-1, 1)])


class Wardrobe(unittest.TestCase):
    def test_profile_to_glb(self):
        with tempfile.TemporaryDirectory() as directory, patch.dict(os.environ, {
            "FREEFIRE_OUTFIT_DIR": directory, "FREEFIRE_OUTFIT_BASE_URL": ""
        }):
            sample(Path(directory) / "7")
            client = TestClient(app)
            def url(items):
                return _equipped_model(dict(avatarId=7, clothes=items))["modelUrl"]
            self.assertIsNone(url([99]))
            self.assertIsNone(url([]))
            first = url(["11", 0, 20])
            response = client.get(first)
            self.assertEqual(response.status_code, 200, response.content[:120])
            self.assertEqual(response.headers["content-type"], "model/gltf-binary")
            scene = trimesh.load_scene(io.BytesIO(response.content), file_type="glb")
            self.assertEqual(len(scene.geometry), 9)
            self.assertGreater(scene.bounds[1, 1], 1.8)
            self.assertEqual(client.get(first).content, response.content)
            second = client.get(url([12, 20]))
            self.assertEqual(second.status_code, 200)
            other = trimesh.load_scene(io.BytesIO(second.content), file_type="glb")
            self.assertEqual(len(other.geometry), 9)
            self.assertNotEqual(second.content, response.content)
            folder = Path(directory) / "7"
            (folder / "12.glb").replace(folder / "11.glb")
            self.assertNotEqual(first, url([11, 0, 20]))
            self.assertEqual(client.get(first).status_code, 404)
            self.assertEqual(client.get(first.replace("11-0", "12-0")).status_code, 404)

    def test_shared_catalog(self):
        from services.greeg_3105_private.wardrobe import catalog
        from services.greeg_3105_private.outfit import assemble, prescription
        with tempfile.TemporaryDirectory() as directory, patch.dict(os.environ, {
            "FREEFIRE_OUTFIT_DIR": directory
        }):
            report = catalog([{"id": 10, "nombre": "Chaqueta roja"},
                              {"11": "Pantalón negro", "12": "Botas",
                               "13": "Camiseta y pantalón"}], Path(directory) / "shared")
            self.assertEqual(report["10"]["color"], "d83744")
            self.assertEqual(report["13"]["estado"], "revisar")
            self.assertIsNone(prescription(42, [13]))
            model = assemble(*prescription(42, [10, 11, 12]))
            scene = trimesh.load_scene(io.BytesIO(model), file_type="glb")
            self.assertEqual(len(scene.geometry), 4)
            self.assertTrue(all(mesh.is_volume for mesh in scene.geometry.values()))
