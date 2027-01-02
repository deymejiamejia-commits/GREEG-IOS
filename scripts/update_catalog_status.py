"""Recount the published 3D catalog after importing or generating pieces."""

import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "avatar-lab"


def update_status(root=ROOT):
    read = lambda name: json.loads((root / name).read_text())
    inventory = read("ropa.json")
    catalog = read("mapa.json")
    generated = read("aproximadas.json")
    ready = read("ready.json")
    pending = {row[0] for row in read("pendientes.json")}
    complete = {
        item_id for item_id, variants in catalog.items()
        if any(isinstance(spec, list) and len(spec) > 3 and spec[3] == "directa"
               for spec in variants.values())
    } | set(ready)
    (root / "complete-ids-v1.json").write_text(
        json.dumps(sorted(complete), separators=(",", ":")) + "\n"
    )
    generated_pending = set(generated) & pending
    total = len({row[0] for row in inventory})
    status = read("catalog-status.json")
    status.update({
        "total": total,
        "available": total - len(pending),
        "pending": len(pending),
        "uploaded_glb": len(ready),
        "complete_3d": len(complete),
        "available_3d": total - len(pending) + len(generated_pending),
        "generated_approximate": len(generated_pending),
        "still_without_3d": len(pending) - len(generated_pending),
    })
    payload = json.dumps(status, ensure_ascii=False, indent=2) + "\n"
    (root / "catalog-status.json").write_text(payload)
    (root / "catalog-status-v2.json").write_text(payload)
    return status


if __name__ == "__main__":
    print(update_status())
