#!/usr/bin/env python3
"""Validación estática del vestuario 3D (no sustituye xcodebuild)."""
import json
import pathlib
import re
import shutil
import subprocess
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
        # Los IDs públicos deben permitir resolver su icono sin assets 3D.
        expected_url = (
            "https://cdn.jsdelivr.net/gh/Duenss/clothers@main/"
            "ROPA/imagenes/" + item_id + ".png"
        )
        require(garment.get("iconURL") == expected_url,
                f"URL de icono ausente o incorrecta: {item_id}")
        require(bool(garment.get("procedural"))
                or bool(garment.get("scene"))
                or bool(garment.get("node"))
                or bool(garment.get("texture")),
                f"prenda sin recurso 3D: {item_id}")
    require({"head", "mask", "top", "pants", "shoes", "backpack"}
            .issubset(seen_slots), "faltan prendas 3D para ranuras principales")

    swift = (folder / "VMOutfit3DSystem.swift").read_text(encoding="utf-8")
    # Capturar decimales inválidos Swift como -.55, .25 y * .30
    # ANTES de ejecutar el costoso xcodebuild.
    invalid_floats = re.findall(r"(?<![\w.])\.\d+", swift)
    require(not invalid_floats,
            "Literales Swift sin cero inicial: " +
            ", ".join(invalid_floats[:12]))
    require("enum VMStylizedGarmentFactory" in swift, "fábrica de mallas ausente")
    require("VMOutfitUIDService" in swift, "normalizador Codable ausente")
    require("VMOutfitLocalCatalog" in swift, "catálogo local ausente")
    require("VMOutfitSceneRenderer" in swift, "renderer de slots ausente")
    require('forResource: "catalogo_ropa"' in swift,
            "Bundle.main no carga catalogo_ropa.json")
    require("VMExactOutfitIconStore" in swift, "falta caché de iconos")
    require("NSCache<NSString, UIImage>" in swift, "falta NSCache")
    require("CGImageSourceCreateWithData" in swift,
            "falta decodificador ImageIO de imágenes")
    require("VMExactOutfitCatalog" in swift,
            "falta catálogo de íconos por ID")

    interface = (folder / ("DRTExternalUI.swift" if source == "ThreeOneOSFive"
                          else "ContentView.swift")).read_text(encoding="utf-8")
    require("(snapshot.slotIDs ?? [:]).sorted(by:" in interface,
            "slotIDs opcional sin desempaquetar en resolver UID")
    require("snapshot.slotIDs.sorted(by:" not in interface,
            "iteración insegura sobre slotIDs opcional")
    require("private struct VMWardrobeExactSlotCard: View" in interface,
            "tarjeta de vestuario debe estar extraída del Grid para reducir type-checking")
    require("private var slotCards: some View" in interface
            and "private var itemTitle: some View" in interface,
            "faltan subvistas SwiftUI ligeras")
    require("VMWardrobeExactSlotGrid" in interface, "falta cuadrícula UID")
    require("vmstore.wardrobe.exact-slot-grid" in interface,
            "falta identificador accesible de cuadrícula")
    require("VMExactWardrobeSlotResolver" in interface,
            "falta correspondencia de ranuras por tipo")
    require('VMAlokModelView(uid: uid' in interface,
            "se eliminó el visor de Alok")
    require('vmstore.uid.submit' in interface,
            "se eliminó CONSULTAR ID")
    require('onChange(of: scenePhase)' in interface,
            "se eliminó el refresco al regresar a la app")


    # El parser de Swift detecta errores de sintaxis sin firmar ni enlazar.
    # En Codemagic se utiliza el swiftc instalado con Xcode.
    xcrun = shutil.which("xcrun")
    swiftc = shutil.which("swiftc")
    command = (["xcrun", "swiftc"] if xcrun
               else [swiftc] if swiftc else None)
    if command:
        files = [folder / "VMOutfit3DSystem.swift",
                 folder / ("DRTExternalUI.swift"
                           if source == "ThreeOneOSFive" else "ContentView.swift")]
        result = subprocess.run(
            command + ["-frontend", "-parse"] + [str(p) for p in files],
            capture_output=True, text=True, timeout=90)
        require(result.returncode == 0,
                "Swift parse falló en UID/SceneKit:\\n" + result.stderr[-5000:])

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
    print(f"OK {source}: {len(items)} IDs con iconos, "
          f"{len(defaults)} fallbacks, geometría SceneKit y bundle configurados")


if __name__ == "__main__":
    main()
