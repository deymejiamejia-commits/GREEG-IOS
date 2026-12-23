#!/usr/bin/env python3
"""Verificar el GLB ROPA BLAZED y el modelo OBJ local de respaldo."""
from __future__ import annotations
import hashlib
import json
import pathlib
import plistlib
import shutil
import struct
import subprocess
import sys


def verify(condition, message):
    if not condition:
        raise RuntimeError(message)


def main():
    root = pathlib.Path(__file__).resolve().parent.parent
    target = sys.argv[1] if len(sys.argv) > 1 else "ThreeOneOSFive"
    verify(target in ("ThreeOneOSFive", "ThreeOneOSSix"), "Proyecto inesperado")
    base = root / target
    screen = base / ("DRTExternalUI.swift" if target.endswith("Five")
                     else "ContentView.swift")
    renderer = base / "VMOutfit3DSystem.swift"
    patcher = base / "DRTBundledPatchService.swift"
    project = root / (target + ".xcodeproj") / "project.pbxproj"
    manifest_path = root / "private_patch_updates/hologram_replacements/manifest.json"
    for resource in (screen, renderer, patcher, project, manifest_path):
        verify(resource.is_file(), "Falta recurso: " + str(resource))

    ui = screen.read_text(encoding="utf-8")
    swift = renderer.read_text(encoding="utf-8")
    patch = patcher.read_text(encoding="utf-8")
    pbx = project.read_text(encoding="utf-8")

    # El GLB ROPA BLAZED es el modelo principal; el OBJ fragmentado se conserva
    # como respaldo local para dispositivos donde el GLB no pueda cargarse.
    assets = base / "Assets.xcassets"
    object_parts = []
    for index in range(1, 19):
        part = assets / f"XTerminioCharacterModelPart{index}.dataset/contents.bin"
        verify(part.is_file(), f"Falta la pieza OBJ ROUK {index}")
        data = part.read_bytes()
        verify(data, f"La pieza OBJ ROUK {index} está vacía")
        object_parts.append(data)
    object_text = b"".join(object_parts).decode("utf-8")
    for required in ("mtllib model.mtl", "usemtl ", "\nv ", "\nvt ", "\nvn ", "\nf "):
        verify(required in object_text, "OBJ ROUK incompleto: " + required)

    material_path = assets / "XTerminioCharacterMaterial.dataset/model.mtl"
    verify(material_path.is_file(), "Falta el MTL original del modelo ROUK")
    material = material_path.read_text(encoding="utf-8")
    texture_files = (
        ("XTerminioCharacterTexture1.dataset/1ad89bc7-5135-4a6b-a76f-ebb61da71c14.png",
         "1ad89bc7-5135-4a6b-a76f-ebb61da71c14.png"),
        ("XTerminioCharacterTexture2.dataset/bca60fc9-309e-4ff5-812b-9dcdf4598933.png",
         "bca60fc9-309e-4ff5-812b-9dcdf4598933.png"),
        ("XTerminioCharacterTexture3.dataset/2538eda4-0d95-41d5-8d5c-7d43bf3670e5.png",
         "2538eda4-0d95-41d5-8d5c-7d43bf3670e5.png"),
        ("XTerminioCharacterTexture4.dataset/9eebecb0-e3c0-42cb-92ba-ef697483a410.png",
         "9eebecb0-e3c0-42cb-92ba-ef697483a410.png"),
        ("XTerminioCharacterTexture5.dataset/938f0bd8-1573-4bf6-afa8-af6868ed94f8.png",
         "938f0bd8-1573-4bf6-afa8-af6868ed94f8.png"),
        ("XTerminioCharacterTexture6.dataset/rouk-texture-06.png", "rouk-texture-06.png"),
    )
    for relative, filename in texture_files:
        png = assets / relative
        verify(png.is_file(), "Falta textura original ROUK: " + relative)
        verify(png.read_bytes().startswith(b"\x89PNG\r\n\x1a\n"),
               "Textura ROUK inválida: " + relative)
        verify(filename in material, "El MTL no referencia la textura: " + filename)
    verify(len([line for line in material.splitlines() if line.startswith("map_Kd ")]) == len(texture_files),
           "El MTL ROUK no contiene todas las texturas esperadas")

    for required in (
        'NSDataAsset(name: "XTerminioCharacterModelPart\\(index)")',
        'NSDataAsset(name: "XTerminioCharacterMaterial")',
        'SCNSceneSource(url: objectURL, options: nil)',
        'material.lightingModel = .constant',
        'model.boundingBox',
    ):
        verify(required in swift, "Falta render ROUK GLB/texturizado: " + required)
    verify("GreggCharacterMesh" not in swift
           and "GreggAtlas" not in swift
           and "FBX" not in swift
           and "cowboyCharacter()" not in swift
           and "UIColor(white: 0.56" not in swift
           and "VMOutfitSceneRenderer" not in swift,
           "Se restauró el personaje Gregg/FBX o un material de respaldo")

    verify(not (assets / "GreggCharacterMesh.dataset").exists()
           and not list(assets.glob("GreggAtlas*.dataset")),
           "Los recursos 3D antiguos de Gregg siguen empaquetados")

    verify("DRTPatchUX.goldGradient" in patch
           and "GUARDAR SELECCIÓN" in patch,
           "Falta el acabado metálico dorado o la configuración guardada")
    if target == "ThreeOneOSFive":
        glb = root / "ROPA BLAZED.glb"
        verify(glb.is_file() and glb.stat().st_size > 12
               and glb.read_bytes().startswith(b"glTF"),
               "Falta el GLB principal ROPA BLAZED")
        verify('Bundle.main.url(forResource: "ROPA BLAZED", withExtension: "glb")' in swift,
               "El visor no carga ROPA BLAZED.glb desde el bundle")
        verify("ROPA BLAZED.glb in Resources" in pbx,
               "ROPA BLAZED.glb no está enlazado en Resources")
        verify("ROPA BLAZED · GLB 3D" in ui,
               "El visor no identifica el modelo ROPA BLAZED")

    # Los hologramas se distribuyen desde Storage privado, no dentro de Assets.xcassets.
    # Validar los paquetes reales versionados y sus metadatos contra el manifiesto.
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    verify(manifest.get("schema") == 1
           and set(manifest.get("intended_app_ids", [])) == {"3105", "3106"},
           "Manifiesto de hologramas inválido")
    expected_slots = {
        "mencho": {
            "payload_file": "bicho_raro.3105",
            "packageID": "8A11203C-A26D-4702-A379-10EEC8DEEBA8",
            "sha256": "41737f11eddea8d068c3e017934d4de9e8e2a96b4f15440eb31f63367226e8d1",
            "size_bytes": 1488272,
        },
        "tocino": {
            "payload_file": "morty.3105",
            "packageID": "D91E48BD-8344-415B-92E8-567ACDBA4D45",
            "sha256": "002e3cf3f2ab513bd2cb9aa13f20e6dde89bcdf24f15de90451b43588ccb3f57",
            "size_bytes": 1488266,
        },
    }
    slots = manifest.get("slots", {})
    for slot, expected in expected_slots.items():
        entry = slots.get(slot, {})
        verify(all(entry.get(key) == value for key, value in expected.items()),
               "Metadatos incorrectos para el holograma " + slot)
        payload = root / "private_patch_updates/hologram_replacements" / expected["payload_file"]
        verify(payload.is_file(), "Falta paquete privado: " + str(payload))
        bundle = payload.read_bytes()
        verify(len(bundle) == expected["size_bytes"]
               and bundle.startswith(b"3105PATCH\x00")
               and hashlib.sha256(bundle).hexdigest() == expected["sha256"],
               "Paquete privado ausente o modificado: " + expected["payload_file"])
        obj = plistlib.loads(bundle[len(b"3105PATCH\x00"):])
        verify(str(obj.get("packageID")).upper() == expected["packageID"],
               "PackageID incorrecto: " + expected["payload_file"])

    verify("VMFixedCharacterRenderer.install" in ui,
           "Falta el visor del personaje estático")
    start = ui.find("private struct VMCharacterModelView:")
    verify(start >= 0, "Falta el visor SceneKit")
    end = ui.find("\nprivate ", start + 40)
    viewer = ui[start:end if end >= 0 else len(ui)]
    if target == "ThreeOneOSFive":
        home_start = ui.find("private struct NexusNativeHome:")
        home_end = ui.find("\nprivate struct DRTExternalPanel:", home_start)
        verify(0 <= home_start < home_end, "Falta el Inicio nativo")
        home = ui[home_start:home_end]
        verify('Text("BLAZED X")' in home
               and home.find('Text("BLAZED X")') < home.find("characterStage.aspectRatio"),
               "El título BLAZED X debe quedar fuera y encima del cuadro del personaje")
        verify("RadialGradient" in home and "Canvas" in home,
               "Falta el escenario nativo del personaje")
        for index in range(36):
            frame = assets / f"NexusHomeAvatar{index}.dataset" / "frame.webp"
            verify(frame.is_file() and frame.stat().st_size > 0,
                   f"Falta la vista del personaje Nexus {index}")
        verify("DragGesture(" in home
               and "value.translation.width" in home
               and "VMCharacterModelView(rotation: rotation + dragOffset)" in home
               and "truncatingRemainder(dividingBy: 2 * .pi)" in home
               and "sin(rotation)" in viewer
               and "cos(rotation)" in viewer
               and "camera.look(at: SCNVector3Zero)" in viewer,
               "El gesto de Inicio debe girar la cámara del visor ROUK 360 grados")
    else:
        verify("view.allowsCameraControl = true" in ui
               and "view.isUserInteractionEnabled = true" in ui,
               "El visor ROUK debe permitir rotación táctil 360 grados")
    verify("SCNAction.rotateBy" not in viewer
           and "SCNTorus" not in viewer
           and "vm-rotating-pedestal" not in viewer,
           "El visor aún contiene rotación automática o plataforma")
    verify("private enum VMWardrobeAPI" not in ui
           and "VMOutfitSceneRenderer" not in swift
           and "gameskinbo-ff-backend.onrender.com" not in ui,
           "Permanece el sistema de ropa por UID")
    # El catálogo actual ofrece exactamente los tres hologramas aprobados.
    # Los slots antiguos pueden permanecer en el enum por compatibilidad interna,
    # pero no deben exigirse como opciones visibles de la interfaz.
    approved_holograms = (
        "HOLOGRAMA NEXUS LOGO",
        "HOLOGRAMA PERSONAJE",
        "HOLOGRAMA BURBUJAS",
    )
    for name in approved_holograms:
        verify(name in ui, "Falta la opción de holograma: " + name)
    for declaration in (
        'case nexusLogo = "NEXUS_LOGO"',
        'case holoPersonaje = "HOLO_PERSONAJE"',
        'case bubbles = "BUBBLES"',
    ):
        verify(declaration in patch,
               "Falta el slot interno de holograma: " + declaration)
    verify("GREGG PERZONALIZADO" not in ui,
           "Sigue visible el holograma Gregg personalizado")
    # La interfaz actual ofrece los ocho hologramas del catálogo privado.
    # Comparar como conjunto evita fallos falsos por el orden de los casos Swift.
    valid_start = patch.find("private static let validHolograms: Set<DRTBundledPatchSlot> = [")
    valid_end = patch.find("\n    ]", valid_start)
    verify(valid_start >= 0 and valid_end > valid_start,
           "Falta la lista de hologramas permitidos")
    valid_block = patch[valid_start:valid_end]
    declared_holograms = {
        ".bubbles", ".nexusLogo", ".holoPersonaje", ".pablo",
        ".holoGreggLogo", ".holoMorty", ".holoBichoRaro", ".mencho",
    }
    verify(all(slot in valid_block for slot in declared_holograms),
           "La lista de hologramas permitidos no coincide con el catálogo de ocho opciones")
    approved_catalog_names = (
        "HOLO CALAVERA", "HOLO FUEGO", "HOLO HALLOWEN", "HOLO SANGRE",
        "HOLO GREGG LOGO", "HOLO MORTY", "HOLO BICHO RARO", "HOLO VERDE",
    )
    for name in approved_catalog_names:
        verify(name in ui, "Falta el holograma del catálogo: " + name)
    verify("HOLOGRAMA MORADO" not in ui
           and "HOLOGRAMA CELESTE" not in ui,
           "Siguen visibles los hologramas eliminados")
    verify("HEAD" in ui and "NECK" in ui
           and ("BODY" in ui or "CHEST" in ui),
           "Faltan los botones de controles existentes")
    verify("VMOutfit3DSystem.swift in Sources" in pbx,
           "El motor SceneKit no está en Sources")

    xcrun = shutil.which("xcrun")
    if xcrun:
        process = subprocess.run(
            [xcrun, "swiftc", "-frontend", "-parse",
             str(renderer), str(screen)],
            capture_output=True, text=True, timeout=90)
        verify(process.returncode == 0,
               "Swift parse falló:\n" + process.stderr[-5000:])
    print(f"OK {target}: GLB ROUK original (18 piezas OBJ, 6 PNG), sin giro automático ni base, "
          "tres hologramas aprobados, controles conservados")


if __name__ == "__main__":
    main()
