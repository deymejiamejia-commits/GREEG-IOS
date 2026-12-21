"""Create clearly labeled 3D stand-ins for IDs without an identified game mesh.

The stand-ins reuse compatible, already exported posed meshes. They are never
written into mapa.json, which remains the map of recovered game resources.
"""

from collections import Counter
from copy import deepcopy
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "avatar-lab"
catalog = json.loads((ROOT / "mapa.json").read_text())
pending = json.loads((ROOT / "pendientes.json").read_text())
textures = json.loads((ROOT / "texturas.json").read_text())
status = json.loads((ROOT / "catalog-status.json").read_text())
references = {row[0]: row[2] for row in json.loads((ROOT / "ropa.json").read_text())}

templates = {
    "203": {"M": "203000010", "F": "203000041"},
    "204": {"M": "204000023", "F": "204000023"},
    "205": {"M": "205000003", "F": "205033033"},
    "hair": {"M": "211000018", "F": "211000001"},
    "mask": {"M": "211000168", "F": "211000064"},
}

generated = {}
counts = Counter()
for item_id, name, _zone in pending:
    if item_id[:3] == "214":
        continue  # Face paint needs an actual face overlay, not a clothing mesh.
    refs = " ".join(references.get(item_id, [])).lower()
    label = name.lower()
    category = item_id[:3]
    if category == "211":
        category = "mask" if any(word in refs + " " + label for word in
                                  ("accessory", "mask", "face_", "beard", "glasses")) else "hair"
    if category not in templates:
        continue

    available = textures.get(item_id, {})
    if available:
        genders = [gender for gender in ("M", "F") if gender in available]
    elif "female" in refs and "male" not in refs:
        genders = ["F"]
    elif "male" in refs and "female" not in refs:
        genders = ["M"]
    else:
        genders = ["M", "F"]

    variants = {}
    for gender in genders:
        template_id = templates[category][gender]
        template = deepcopy(catalog[template_id][gender])
        template[2] = available.get(gender, f"generated:{item_id}:{gender}")
        template[3] = "generada"
        # Keep the template's internal name for slot detection in the viewer.
        mesh_path = ROOT / "armario" / f"{template[0]}.bin"
        assert mesh_path.is_file(), mesh_path
        if not template[2].startswith("generated:"):
            image_path = ROOT / "armario" / f"{template[2]}.jpg"
            assert image_path.is_file(), image_path
        variants[gender] = template
    generated[item_id] = variants
    counts[category] += 1

assert status["available"] + len(generated) >= 9000, "The 9,000 viewable target was not reached"
(ROOT / "aproximadas.json").write_text(json.dumps(generated, ensure_ascii=False, separators=(",", ":")))
status.update({
    "available_3d": status["available"] + len(generated),
    "generated_approximate": len(generated),
    "still_without_3d": status["pending"] - len(generated),
    "generated_by_slot": dict(counts),
})
(ROOT / "catalog-status.json").write_text(json.dumps(status, ensure_ascii=False, indent=2) + "\n")
print("generated", len(generated), "by_slot", dict(counts), "viewable", status["available_3d"])
