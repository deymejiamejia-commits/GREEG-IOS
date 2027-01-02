"""Validate a user fit draft and, with --write, add its values to revisados.json.

Review the visual result and the printed piece IDs before using --write. This
never stores the UID in the shared catalog.
"""

import argparse
import json
import math
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1] / "avatar-lab"
LIMITS = [(-200, 200)] * 3 + [(-180, 180)] * 3 + [(25, 200)]


def checked_pieces(draft):
    if draft.get("schema") != 1 or not isinstance(draft.get("pieces"), list):
        raise ValueError("Borrador inválido o versión desconocida")
    if len(draft["pieces"]) > 30:
        raise ValueError("Demasiadas piezas en un borrador")
    known = set(json.loads((ROOT / "mapa.json").read_text()))
    known.update(json.loads((ROOT / "aproximadas.json").read_text()))
    result = {}
    for piece in draft["pieces"]:
        item_id, variant, key = piece.get("id"), piece.get("variant"), piece.get("key")
        values = piece.get("values")
        if not isinstance(item_id, str) or not re.fullmatch(r"[A-Za-z0-9_]{1,64}", item_id):
            raise ValueError("ID de pieza inválido")
        if item_id not in known:
            raise ValueError(f"La pieza {item_id} no pertenece al catálogo publicado")
        if variant not in ("M", "F", "base") or key != f"ajuste10-{item_id}-{variant}":
            raise ValueError(f"Variante o clave inválida para {item_id}")
        if not isinstance(values, list) or len(values) != 7 or any(
            isinstance(v, bool) or not isinstance(v, (int, float)) or
            not math.isfinite(v) or not low <= v <= high
            for v, (low, high) in zip(values, LIMITS)
        ):
            raise ValueError(f"Ajuste fuera de rango para {item_id}")
        result[key] = values
    if not result:
        raise ValueError("El borrador no contiene ajustes")
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("draft", type=Path)
    parser.add_argument("--write", action="store_true", help="Incorporar ajustes revisados")
    args = parser.parse_args()
    updates = checked_pieces(json.loads(args.draft.read_text()))
    for key, values in updates.items():
        print(key, values)
    if args.write:
        target = ROOT / "revisados.json"
        current = json.loads(target.read_text())
        current.update(updates)
        target.write_text(json.dumps(current, ensure_ascii=False, indent=2) + "\n")
        print(f"Aprobadas {len(updates)} piezas en {target}")
    else:
        print("Solo revisión. Usa --write después de comprobar visualmente cada pieza.")


if __name__ == "__main__":
    main()
