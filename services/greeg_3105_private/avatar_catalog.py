"""Independent avatar preview catalog. Image-derived GLBs are not true garment meshes."""
import json
import re
from pathlib import Path

SLOTS = {"211": "head", "214": "face", "203": "torso", "204": "legs", "205": "feet"}

def resolve_outfit(profile: dict, names: dict, asset_root: Path) -> dict:
    info = profile.get("profileInfo")
    if not isinstance(info, dict) or not isinstance(info.get("clothes"), list):
        raise ValueError("Provider did not supply clothing data")
    items = []
    for raw in info["clothes"]:
        item_id = str(raw)
        if not re.fullmatch(r"[0-9]{9}", item_id):
            continue
        asset = asset_root / (item_id + ".glb")
        items.append({"id": item_id, "name": names.get(item_id),
                      "slot": SLOTS.get(item_id[:3], "other"),
                      "available": asset.is_file()})
    return {"avatar_id": info.get("avatarId"), "items": items,
            "representation": "image_based_preview",
            "complete": all(item["available"] for item in items)}

def load_names(path: Path) -> dict:
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError("Invalid catalog")
    return data
