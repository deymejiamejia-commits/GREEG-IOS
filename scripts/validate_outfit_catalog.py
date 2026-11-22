#!/usr/bin/env python3
"""Preflight de UID/SceneKit. Esta prueba no sustituye xcodebuild."""
import json
import pathlib
import re
import shutil
import subprocess
import sys


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def main():
    root = pathlib.Path(__file__).resolve().parent.parent
    target = sys.argv[1] if len(sys.argv) > 1 else "ThreeOneOSFive"
    require(target in {"ThreeOneOSFive", "ThreeOneOSSix"}, "target inválido")
    folder = root / target
    ui = folder / ("DRTExternalUI.swift" if target == "ThreeOneOSFive"
                   else "ContentView.swift")
    system = folder / "VMOutfit3DSystem.swift"
    catalog = folder / "AlokModel" / "catalogo_ropa.json"
    pbx = root / (target + ".xcodeproj") / "project.pbxproj"
    for file in (ui, system, catalog, pbx):
        require(file.is_file(), "Falta: " + str(file.relative_to(root)))

    profile = json.loads(catalog.read_text(encoding="utf-8"))
    items = profile.get("items", {})
    required_slots = {
        "head", "mask", "top", "pants",
        "shoes", "facepaint", "accessory", "backpack"
    }
    require(profile.get("version") == 1, "Versión de catálogo inválida")
    require(len(items) >= 40, "Ítems del catálogo ausentes")
    require(required_slots.issubset(profile.get("defaults", {}).keys()),
            "Faltan ranuras de respaldo")
    for item_id, item in items.items():
        require(item_id.isascii() and item_id.isdecimal(),
                "ID inválido " + item_id)
        require(item.get("slot") in required_slots,
                "Ranura inválida " + item_id)
        require(bool(item.get("name")), "Nombre ausente " + item_id)
        require(item.get("procedural") is not True,
                "Se encontró malla demo " + item_id)

    swift = system.read_text(encoding="utf-8")
    screen = ui.read_text(encoding="utf-8")
    project = pbx.read_text(encoding="utf-8")
    require(not re.search(r"(?<![\w.])\.\d+", swift),
            "Literales decimales sin cero inicial")
    require("VMStylizedGarmentFactory" not in swift,
            "La fábrica de bloques demo debe estar eliminada")
    require("VMOutfitProfileNormalizer" in swift
            and "VMOutfitUIDService" in swift
            and "VMOutfitSceneRenderer" in swift,
            "Faltan normalizador, servicio de UID o SceneKit")
    require("view.allowsCameraControl = false" in screen,
            "La cámara permite movimientos")
    require("view.isUserInteractionEnabled = false" in screen,
            "SCNView admite gestos")
    require(".repeatForever(spin)" in screen,
            "Falta giro 360 continuo del personaje")
    require("VMAlokModelView(uid: uid" in screen,
            "Falta Alok en el panel del UID")
    require('vmstore.uid.submit' in screen,
            "Se eliminó el botón CONSULTAR ID")
    require("DEMO LOCAL" not in screen
            and "PROBAR ROPA 3D" not in screen
            and "VMWardrobeExactSlotGrid" not in screen,
            "Persisten componentes demo o cuadrícula")
    require("LookupError.unavailable(failures)" in screen
            and 'HTTP 200 sin IDs de ropa' in screen
            and 'result["equipedItems"]' in screen,
            "Falta diagnóstico o normalización de proveedores")
    require("VMOutfit3DSystem.swift in Sources" in project,
            "VMOutfit3DSystem.swift no se compila")
    require("AlokModel in Resources" in project,
            "AlokModel no está en Copy Bundle Resources")

    # Parser en el Mac de Codemagic, sin necesidad de firma.
    compiler = shutil.which("xcrun")
    if compiler:
        result = subprocess.run(
            ["xcrun", "swiftc", "-frontend", "-parse", str(system), str(ui)],
            capture_output=True, text=True, timeout=90
        )
        require(result.returncode == 0,
                "Swift parse falló:\n" + result.stderr[-6000:])

    obj = folder / "AlokModel" / "Alok.obj"
    if obj.exists():
        require(obj.stat().st_size >= 10000, "Alok.obj demasiado pequeño")
    print(f"OK {target}: {len(items)} ítems, Alok fijo, sin demos, "
          "proveedores con failover y recursos incluidos")


if __name__ == "__main__":
    main()
