#!/usr/bin/env python3
"""Convert the verified Alok GLB to a static OBJ during the CI build.

The source includes the base character only, not every garment in Free Fire.
"""
from __future__ import annotations
import hashlib
import io
from pathlib import Path
import sys
import urllib.request

PINNED_URL = ("https://raw.githubusercontent.com/iamdinhduchuy/3d-free-fire/"
              "7fda93bc90579a6e15afee0f0a71b6b6fe293659/"
              "Alok/Alok_Default_Lobby.glb")
EXPECTED_SIZE = 1798008
EXPECTED_SHA256 = "9772614ac30a1e3f5768c82e884b38a55fbda7073b6882c9a7e3974513960fce"

def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("Usage: build_alok_static.py <AlokModel output folder>")
    dest = Path(sys.argv[1])
    dest.mkdir(parents=True, exist_ok=True)
    for file in dest.iterdir():
        if file.is_file() and file.name != "catalogo_ropa.json":
            file.unlink()
    req = urllib.request.Request(PINNED_URL,
                                 headers={"User-Agent": "VMStoreModelBuilder/1.0"})
    with urllib.request.urlopen(req, timeout=80) as response:
        data = response.read(EXPECTED_SIZE + 1)
    actual_hash = hashlib.sha256(data).hexdigest()
    if len(data) != EXPECTED_SIZE or actual_hash != EXPECTED_SHA256:
        raise RuntimeError("Alok GLB changed or is incomplete")
    import trimesh
    scene = trimesh.load(io.BytesIO(data), file_type="glb",
                         force="scene", process=False)
    if not isinstance(scene, trimesh.Scene) or len(scene.geometry) == 0:
        raise RuntimeError("The GLB has no renderable geometry")
    output = trimesh.exchange.obj.export_obj(
        scene, include_texture=True, return_texture=True)
    obj, assets = output if isinstance(output, tuple) else (output, {})
    if not isinstance(obj, str) or len(obj) < 1000:
        raise RuntimeError("OBJ conversion failed")
    (dest / "Alok.obj").write_text(obj, encoding="utf-8")
    for name, content in (assets or {}).items():
        filename = Path(name).name
        if filename != name or not filename or filename.startswith("."):
            continue
        if isinstance(content, str):
            content = content.encode("utf-8")
        if isinstance(content, bytes):
            (dest / filename).write_bytes(content)
    if (dest / "Alok.obj").stat().st_size < 10000:
        raise RuntimeError("Converted Alok mesh is incomplete")
    print("Alok static OBJ ready:",
          (dest / "Alok.obj").stat().st_size, "bytes.",
          "Files:", sorted(f.name for f in dest.iterdir()))

if __name__ == "__main__":
    main()
