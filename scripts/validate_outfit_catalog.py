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
    require("LookupError.unavailable(diagnostics)" in screen
            and "sin IDs equipados" in screen
            and 'result["equipedItems"]' in screen,
            "Falta diagnóstico o normalización de proveedores")
    # Contratos públicos actualizados y no reutilización de rutas 404 muertas.
    require('urlString = "https://freefireapis.lat/GetPlayer"' in screen,
            "Falta la ruta FreeFireAPIs")
    require('URLQueryItem(name: "formatar", value: "false")' in screen
            and 'URLQueryItem(name: "forceRefresh",' in screen,
            "Parámetros FreeFireAPIs incorrectos")
    require('urlString = "https://freefireinfo-zy9l.onrender.com/api/v1/player-profile"' in screen,
            "Falta fallback de perfil público documentado")
    require('URLQueryItem(name: "server", value: server)' in screen,
            "Fallback debe usar server en lugar de region")
    require('regionValue = provider == .alternateSAC ? "sac" : "latam"' in screen,
            "No se prueban ambos alias de LATAM en FWX")
    require("private actor RouteHealth" in screen
            and "routeHealth.markDead" in screen
            and "errorCode == \"not found\"" in screen,
            "Falta manejo de 404 de ruta versus player_not_found")
    require('let errorInfo = errorDetails(parsed)' in screen,
            "Se pierden error/message/solution de la API")
    # Evitar mostrar un error gigante, y ofrecer reintento/region manual.
    require('private struct VMWardrobeRegionControls: View' in screen
            and 'vmstore.uid.region-and-retry' in screen
            and 'Label("REINTENTAR"' in screen,
            "No hay control de región/reintento en la interfaz")
    require('DisclosureGroup(' in screen
            and 'VER DETALLES DE LOS SERVICIOS' in screen
            and 'providerDetails = lookupError?.technicalDetails' in screen,
            "Falta detalle expandible para HTTP/stock")
    # Fuentes gratuitas documentadas con ropa en el propio JSON.
    require('urlString = "https://api2.nftoken.info/player-info"' in screen
            and 'urlString = "https://api2.nftoken.info/get"' in screen,
            "Faltan rutas NFToken con región automática/manual")
    require('urlString = "https://free-ff-api-src-5plp.onrender.com/api/v1/account"' in screen,
            "Falta ruta FreeFF account")
    require('profile["EquippedOutfit"]' in screen
            and 'result["AccountProfileInfo"]' in screen
            and 'result["AccountInfo"]' in screen,
            "Falta parseo de NFToken EquippedOutfit")
    require('let noStock = errorCode == "ACCOUNTS_EMPTY"' in screen
            and 'routeHealth.isStockEmpty(stockKey)' in screen
            and 'routeHealth.markStockEmpty(stockKey)' in screen,
            "ACCOUNTS_EMPTY debe activar failover/cooldown por región")
    require('URLQueryItem(name: "region",' in screen
            and 'region == "EU" ? "EUROPE" : region' in screen,
            "Falta compatibilidad de regiones NFT")
    require('(result["basicinfo"] as? [String: Any])' in screen
            and '(result["profileinfo"] as? [String: Any])' in screen,
            "Falta parseo del proveedor de JSON en minúsculas")
    # 2026-11: tres fuentes principales de perfil y ropa equipados.
    require('urlString = "https://glob-info2.vercel.app/info"' in screen,
            "Falta Paulafredo /info por UID")
    require('urlString = "https://freefireinfo-zy9l.onrender.com/api/v1/player-profile"' in screen,
            "Falta PRINCE-LKTEAM por UID y server")
    require('urlString = "https://freefire-api-six.vercel.app/get_player_personal_show"' in screen,
            "Falta 0xMe get_player_personal_show")
    require('URLQueryItem(name: "server", value: region.lowercased())' in screen,
            "0xMe requiere server en minúsculas")
    require('request.timeoutInterval = 8' in screen,
            "Los tres proveedores principales requieren timeout de 8 s")
    require('let info = (result["basicInfo"]' in screen
            and '(result["basicinfo"] as? [String: Any])' in screen
            and '(result["profileInfo"] as? [String: Any])' in screen
            and '(result["profileinfo"] as? [String: Any])' in screen,
            "Los perfiles JSON camelCase/minúsculas deben ser compatibles")
    require('VMVerifiedOutfitSlots.slot(for: id)' in screen
            and 'enum VMVerifiedOutfitSlots' in swift,
            "Falta mapa de IDs reales hacia ranuras verificadas")
    load_begin = screen.index('static func load(uid: String, preferredRegion:')
    load_end = screen.index('private static func extractIDs(', load_begin)
    load_section = screen[load_begin:load_end]
    require('(.paulafredo, "AUTO")' in load_section
            and 'candidates.append((.publicProfile, server))' in load_section
            and 'candidates.append((.zeroXMe, server))' in load_section,
            "Los tres proveedores principales no tienen prioridad")
    require('candidates.append((.secondary, region))' not in load_section
            and 'candidates.append((.alternate, region))' not in load_section,
            "No repetir rutas FWX/HostFreeFire que daban HTTP 404")
    require('VMStylizedGarmentFactory' not in swift
            and '.repeatForever(spin)' in screen,
            "El visor Alok debe seguir girando sin prendas inventadas")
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
