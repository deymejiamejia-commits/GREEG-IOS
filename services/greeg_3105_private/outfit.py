"""Static GLB assembly. Inputs are operator-provided, aligned, self-contained assets."""
import hashlib
import os
import re
from functools import lru_cache
from pathlib import Path
from threading import Lock

from fastapi import APIRouter, HTTPException, Response

router = APIRouter()
_gate = Lock()
LIMIT = 32 * 1024 * 1024


@lru_cache(maxsize=2048)
def _digest(path, size, modified, inode):
    # Metadata invalidates this local cache. Only content determines the shared URL.
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").digest()


def prescription(avatar, items):
    if not items or len(items) > 32 or not any(items):
        return None
    root = Path(os.getenv("FREEFIRE_OUTFIT_DIR") or Path(__file__).with_name("outfits"))
    folder = root / str(avatar)
    if not (folder / "body.glb").is_file():
        folder = root / "shared"
    paths = [folder / "body.glb"]
    paths.extend(folder / f"{item}.glb" for item in dict.fromkeys(items) if item)
    try:
        stats = [p.stat() for p in paths]
    except OSError:
        return None
    if sum(s.st_size for s in stats) > LIMIT:
        return None
    version = hashlib.sha256(b"static-v1")
    for path, stat in zip(paths, stats):
        version.update(path.name.encode())
        try:
            version.update(_digest(path, stat.st_size, stat.st_mtime_ns, stat.st_ino))
        except OSError:
            return None
    return version.hexdigest()[:24], tuple(paths)


def model_path(avatar, items):
    recipe = prescription(avatar, items)
    if recipe:
        return f"/api/v1/outfits/{recipe[0]}/{avatar}/{'-'.join(map(str, items))}.glb"


@lru_cache(maxsize=2)
def assemble(version, paths):
    import trimesh

    result = trimesh.Scene()
    for index, path in enumerate(paths):
        source = trimesh.load_scene(path, process=False)
        if not source.graph.nodes_geometry:
            raise ValueError("Empty GLB")
        for number, node in enumerate(source.graph.nodes_geometry):
            matrix, name = source.graph[node]
            geometry = source.geometry[name]
            if not isinstance(geometry, trimesh.Trimesh) or geometry.is_empty:
                raise ValueError("Expected triangular meshes")
            label = f"part_{index}_{number}_{path.stem}"
            result.add_geometry(geometry, transform=matrix, node_name=label, geom_name=label)
    data = result.export(file_type="glb")
    if len(data) > LIMIT:
        raise ValueError("GLB exceeds iOS limit")
    return data


@router.get("/api/v1/outfits/{version}/{avatar}/{items}.glb")
def outfit_glb(version: str, avatar: str, items: str):
    if not re.fullmatch(r"[0-9]{1,12}", avatar) or not re.fullmatch(
        r"[0-9]{1,12}(?:-[0-9]{1,12}){0,31}", items
    ):
        raise HTTPException(404)
    recipe = prescription(int(avatar), list(map(int, items.split("-"))))
    if not recipe or version != recipe[0]:
        raise HTTPException(404)
    try:
        with _gate:
            data = assemble(*recipe)
    except (ValueError, OSError, IndexError, KeyError, TypeError) as exc:
        raise HTTPException(422, "Invalid outfit assets") from exc
    return Response(data, media_type="model/gltf-binary",
                    headers={"Cache-Control": "private, max-age=86400"})
