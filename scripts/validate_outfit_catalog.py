#!/usr/bin/env python3
"""Validación estática del vestuario 3D (no sustituye xcodebuild)."""
import json
import pathlib
import sys


def require(condition: bool, message: str) -> None:
    if not condition:
        raise RuntimeError(message)


def main() -> None:
    root = pathlib.Path(__file__).resolve().parent.parent
    source = sys.argv[1] if len(sys.argv) > 1 else "ThreeOneOSFive"
    folder = root / source
    project = root / ("ThreeOneOSFive.xcodeproj" if source == "ThreeOneOSFive"
                      else "ThreeOneOSSix.xcodeproj")
    require(source in {"ThreeOneOSFive", "ThreeOneOSSix"},
            f"target inválido: {source}")
    manifest_path = folder / "AlokModel" / "catalogo_ropa.json"
    require(manifest_path.is_file(), "catalogo_ropa.json faltante")
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    require(manifest.get("version") == 1, "versión de catálogo inesperada")

    required = {"head", "mask", "top", "pants", "shoes",
                "backpack", "facepaint", "accessory"}
    defaults = manifest.get("defaults", {})
    require(required.issubset(defaults.keys()), "faltan fallback de ranuras")
    items = manifest.get("items", {})
    require(len(items) >= 40, "faltan IDs catalogados")
    seen_slots = set()
    for item_id, garment in items.items():
        require(item_id.isascii() and item_id.isdecimal()
                and 5 <= len(item_id) <= 15, f"ID no numérico: {item_id}")
        slot = garment.get("slot")
        require(slot in required, f"ranura inválida {item_id}")
        seen_slots.add(slot)
        require(bool(garment.get("name")), f"sin nombre {item_id}")
        require(bool(garment.get("procedural"))
                or bool(garment.get("scene"))
                or bool(garment.get("node"))
                or bool(garment.get("texture")),
                f"prenda sin recurso 3D: {item_id}")
    require({"head", "mask", "top", "pants", "shoes", "backpack"}
            .issubset(seen_slots), "faltan prendas 3D para ranuras principales")

    swift = (folder / "VMOutfit3DSystem.swift").read_text(encoding="utf-8")
    require("enum VMStylizedGarmentFactory" in swift, "fábrica de mallas ausente")
    require("VMOutfitUIDService" in swift, "normalizador Codable ausente")
    require("VMOutfitLocalCatalog" in swift, "catálogo local ausente")
    require("VMOutfitSceneRenderer" in swift, "renderer de slots ausente")
    require('forResource: "catalogo_ropa"' in swift,
            "Bundle.main no carga catalogo_ropa.json")

    pbx = (project / "project.pbxproj").read_text(encoding="utf-8")
    require("VMOutfit3DSystem.swift in Sources" in pbx,
            "Swift no incluido en Compile Sources")
    require("AlokModel in Resources" in pbx,
            "AlokModel no incluido en Copy Bundle Resources")
    require("lastKnownFileType = folder; path = AlokModel;" in pbx,
            "AlokModel debe copiarse como folder reference")

    # Se genera un OBJ real en macOS. Al testear fuera del build no se exige.
    obj_path = folder / "AlokModel" / "Alok.obj"
    if obj_path.exists():
        require(obj_path.stat().st_size >= 10000,
                "OBJ generado demasiado pequeño")
    print(f"OK {source}: {len(items)} IDs públicos, "
          f"{len(defaults)} fallbacks, geometría SceneKit y bundle configurados")


if __name__ == "__main__":
    main()
