#!/usr/bin/env python3
"""Preflight para UID/Render + Alok (no sustituye xcodebuild)."""
import json
import pathlib
import re
import shutil
import subprocess
import sys


def check(ok: bool, message: str) -> None:
    if not ok:
        raise RuntimeError(message)


def main() -> None:
    root = pathlib.Path(__file__).resolve().parent.parent
    target = sys.argv[1] if len(sys.argv) > 1 else "ThreeOneOSFive"
    check(target in {"ThreeOneOSFive", "ThreeOneOSSix"}, "Target inesperado")
    folder = root / target
    ui = folder / ("DRTExternalUI.swift" if target == "ThreeOneOSFive"
                   else "ContentView.swift")
    system = folder / "VMOutfit3DSystem.swift"
    catalog = folder / "AlokModel" / "catalogo_ropa.json"
    project = root / (target + ".xcodeproj") / "project.pbxproj"
    for path in (ui, system, catalog, project):
        check(path.is_file(), "Archivo faltante: " + str(path))

    screen = ui.read_text(encoding="utf-8")
    swift = system.read_text(encoding="utf-8")
    pbx = project.read_text(encoding="utf-8")
    manifest = json.loads(catalog.read_text(encoding="utf-8"))
    items = manifest.get("items", {})
    check(manifest.get("version") == 1 and len(items) >= 40,
          "El catálogo local de prendas no está completo")
    for item_id, garment in items.items():
        check(item_id.isascii() and item_id.isdecimal(),
              "ID no numérico en el catálogo: " + item_id)
        check(garment.get("procedural") is not True,
              "El catálogo contiene geometría inventada: " + item_id)

    expected_render_url = (
        'private let RENDER_BASE_URL = '
        '"https://gameskinbo-ff-backend.onrender.com"'
    )
    check(expected_render_url in screen,
          "La URL de producción RENDER_BASE_URL no coincide con Render")
    check(screen.count("private let RENDER_BASE_URL") == 1,
          "RENDER_BASE_URL debe definirse una sola vez")
    check('request.timeoutInterval = 12' in screen,
          "La consulta Render debe mantener timeout de 12 segundos")
    check('"/api/player"' in screen
          and 'URLQueryItem(name: "uid", value: uid)' in screen
          and 'URLQueryItem(name: "region", value: region)' in screen,
          "Render debe ser el único backend de perfiles")
    check("request.timeoutInterval = 12" in screen,
          "Timeout Render diferente de 12 segundos")
    check("(8...12).contains(uid.count)" in screen
          and "value.filter { $0.isASCII && $0.isNumber }.prefix(12)" in screen,
          "Falta validación de UID entre 8 y 12 dígitos")
    check('vmexternal.wardrobe.cachedUID.render.v3.' in screen,
          "Se están reutilizando cachés de proveedores públicos")
    check("VMVerifiedOutfitSlots.slot(for: id)" in screen
          and "enum VMVerifiedOutfitSlots" in swift,
          "Falta mapa exacto de IDs a ranuras")
    # Un ID de ropa ahora cambia los materiales de la malla Alok existente.
    # La solución no genera geometría ficticia y restaura el aspecto anterior
    # cuando el UID o los slots cambian.
    check("VMAlokMaterialVariants.apply(" in swift
          and "private enum VMAlokMaterialVariants" in swift
          and "var appliedSlots = Set<VMClothingSlot>()" in swift,
          "Falta la integración de variantes visuales por UID")
    check("material.multiply.contents = color" in swift
          and "material.emission.contents = color" in swift
          and "VMClothingSlot.allCases.compactMap" in swift,
          "El color del Alok no depende de los IDs/slots recibidos")
    check("coordinator.originalGeometries[node] = original" in swift
          and "for (node, original) in coordinator.originalGeometries" in swift,
          "El visor no restaura las superficies originales al cambiar UID")
    check("Alok aplica variantes de color" in screen,
          "La interfaz debe distinguir materiales visuales de prendas originales")
    check("view.allowsCameraControl = false" in screen
          and "view.isUserInteractionEnabled = false" in screen,
          "No se bloquearon los gestos del visor Alok")
    check("SCNAction.rotateBy(x: 0, y: CGFloat.pi * 2" in screen
          and ".repeatForever(spin)" in screen,
          "No hay rotación continua de 360 grados")
    check("VMStylizedGarmentFactory" not in swift
          and "DEMO LOCAL" not in screen
          and "PROBAR ROPA 3D" not in screen,
          "Hay restos del modo demo o de geometría falsa")
    check('vmstore.uid.submit' in screen
          and 'vmstore.uid.region-and-retry' in screen,
          "Faltan CONSULTAR ID o el selector de región")
    check("VMOutfit3DSystem.swift in Sources" in pbx
          and "AlokModel in Resources" in pbx,
          "Faltan Engine/AlokModel en el proyecto Xcode")

    # Se elimina el tráfico de perfil a todos los proveedores públicos antiguos.
    legacy_domains = (
        "glob-info2.vercel.app", "freefireinfo-zy9l.onrender.com",
        "freefire-api-six.vercel.app", "nftoken.info",
        "freefireapis.lat", "hostfreefire-api.squareweb.app",
        "freefirefwx-beta.squareweb.app", "free-ff-api-src-5plp.onrender.com",
        "raw.githubusercontent.com/Duenss/clothers",
        "cdn.jsdelivr.net/gh/Duenss/clothers",
    )
    for domain in legacy_domains:
        check(domain not in screen, "Proveedor público residual: " + domain)

    begin = screen.index("private enum VMWardrobeAPI {")
    end = screen.index("private struct VMWardrobeCatalogEntry:", begin)
    network = screen[begin:end]
    check("URLSession.shared.data(for: request)" in network
          and "RENDER_BASE_URL" in network,
          "No se encontró el cliente Render")
    check("https://" not in network,
          "No deben existir proveedores hardcodeados en el cliente")
    check(not re.search(r"(?<![\w.])\.\d+", swift),
          "Swift contiene decimales sin cero inicial")

    if target == "ThreeOneOSFive":
        check("private enum DRTOutfitService" in screen
              and "VMWardrobeAPI.load(" in screen,
              "La pantalla secundaria de 3105 no consulta Render")
    xcrun = shutil.which("xcrun")
    if xcrun:
        parse = subprocess.run(
            ["xcrun", "swiftc", "-frontend", "-parse", str(system), str(ui)],
            capture_output=True, text=True, timeout=90, check=False
        )
        check(parse.returncode == 0, "Swift parse falló:\n" + parse.stderr[-6000:])
    print(f"OK {target}: Render único, UID 8-12, timeout 12s, "
          f"{len(items)} ítems locales, Alok 360 bloqueado y variantes por UID")


if __name__ == "__main__":
    main()
