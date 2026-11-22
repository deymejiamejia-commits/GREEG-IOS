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
    # Cada ID equipado crea mallas distintas y texturas UV en seis ranuras.
    # Se sustituyen los nodos anteriores en una única transacción SceneKit.
    for slot in ("head", "mask", "top", "pants", "shoes", "facepaint"):
        check(f"case .{slot}:" in swift,
              "Falta la geometría para ranura: " + slot)
    check("private static let garmentSlots: [VMClothingSlot]" in swift
          and "VMModularWardrobeFactory.garment(slot: slot, id: id)" in swift
          and 'replacement.name = "vm-modular-equipped"' in swift
          and 'modular.addChildNode(replacement)' in swift,
          "No se reemplazan simultáneamente las seis piezas por UID")
    check("SCNGeometrySource(textureCoordinates: uvs)" in swift
          and "SCNGeometryElement(indices: faces, primitiveType: .triangles)" in swift
          and "VMModularTextiles.image(" in swift
          and "UIImage(cgImage: clipped" in swift,
          "Faltan mallas UV o carga de texturas reales por ID")
    check("VMAlokMaterialVariants" not in swift
          and "material.multiply.contents" not in swift
          and "material.emission.contents = color" not in swift,
          "Permanecen los tintes de color planos")
    check("vm-alok-base" in swift and ".isHidden = true" in swift,
          "El OBJ original debe permanecer intacto y oculto tras las prendas")
    check("Personaje 3D modular:" in screen
          and "no son prendas originales de Free Fire" in screen,
          "La interfaz debe diferenciar mallas artísticas de ropa oficial")
    check("view.allowsCameraControl = false" in screen
          and "view.isUserInteractionEnabled = false" in screen,
          "No se bloquearon los gestos del visor Alok")
    check("SCNAction.rotateBy(x: 0, y: CGFloat.pi * 2" in screen
          and ".repeatForever(spin)" in screen,
          "No hay rotación continua de 360 grados")
    check("VMStylizedGarmentFactory" not in swift
          and "DEMO LOCAL" not in screen
          and "PROBAR ROPA 3D" not in screen,
          "Hay restos de la interfaz demo anterior")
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
    # Los atlas JPEG convertidos desde los PNG/JPEG aportados se empaquetan
    # a través del folder reference AlokModel, sin descargas en el dispositivo.
    textures = folder / "AlokModel" / "Textures"
    for filename in ("rambut.jpg", "20210528_115100.jpg",
                     "kacamata.jpg", "kulit.jpg", "celana.jpg"):
        path = textures / filename
        check(path.is_file() and path.stat().st_size > 1000,
              "Atlas UV faltante: " + str(path))
        check(path.read_bytes().startswith(bytes.fromhex("ffd8ff")),
              "El atlas UV no es un JPEG válido: " + filename)
    check('subdirectory: "AlokModel/Textures"' in swift
          and "UIImage(contentsOfFile: url.path)" in swift
          and "atlasName(for slot:" in swift,
          "El visor no carga los atlas UV locales")
    check("material.name = \"uv-\"" in swift
          and "UIColor(hue:" not in swift
          and "VMAlokMaterialVariants" not in swift,
          "Permanecen tintes generativos para la ropa")

    xcrun = shutil.which("xcrun")
    if xcrun:
        parse = subprocess.run(
            ["xcrun", "swiftc", "-frontend", "-parse", str(system), str(ui)],
            capture_output=True, text=True, timeout=90, check=False
        )
        check(parse.returncode == 0, "Swift parse falló:\n" + parse.stderr[-6000:])
    print(f"OK {target}: Render único, UID 8-12, timeout 12s, "
          f"{len(items)} ítems locales, atlas UV empaquetados y 360 bloqueado")


if __name__ == "__main__":
    main()
