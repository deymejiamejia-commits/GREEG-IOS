#!/usr/bin/env python3
"""Verificar el FBX UV original, sus seis atlas y tarjetas doradas."""
from __future__ import annotations
import hashlib
import pathlib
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
    # Los paquetes .3105 privados ya no se incluyen en Assets.xcassets.
    # En la IPA protegida se descargan bajo autorización desde el servidor.
    for resource in (screen, renderer, patcher, project):
        verify(resource.is_file(), "Falta recurso: " + str(resource))

    ui = screen.read_text(encoding="utf-8")
    swift = renderer.read_text(encoding="utf-8")
    patch = patcher.read_text(encoding="utf-8")
    pbx = project.read_text(encoding="utf-8")

    # El FBX ASD(3) coincide byte a byte con la malla convertida ya incluida.
    # Verificar los 6 atlas exactos para que no vuelva a aparecer un material gris.
    mesh = base / "Assets.xcassets/GreggCharacterMesh.dataset/mesh.bin"
    verify(mesh.is_file(), "Falta la malla FBX convertida con UV: " + str(mesh))
    geometry = mesh.read_bytes()
    verify(hashlib.sha256(geometry).hexdigest() ==
           "76a28c1116fd1067f2cd26bbafdce855c9ae923546ba3cd1e01124fb87d14b1f",
           "Malla convertida no coincide con ASD(3).fbx")
    verify(geometry[:4] == b"G3D1" and struct.unpack_from("<I", geometry, 4)[0] == 6,
           "Faltan las seis submallas UV del FBX")
    offset = 8
    labels = []
    for index in range(6):
        length = geometry[offset]
        offset += 1
        label = geometry[offset:offset + length].decode("ascii")
        labels.append(label)
        offset += length
        vertices = struct.unpack_from("<I", geometry, offset)[0]
        offset += 4
        verify(vertices > 0 and vertices % 3 == 0 and vertices < 100_000,
               "Geometría FBX inválida: " + label)
        offset += vertices * 32  # posición, normal, UV: 8 float32 por vértice
        verify(offset <= len(geometry), "Datos UV incompletos")
    verify(offset == len(geometry) and labels == [
        "footwear", "footwear", "pants", "skin", "jacket", "hair"],
        "Orden/materiales de submallas inesperados")

    textures = {
    "GreggAtlasFootwear.dataset/Tex_0000_0out.png": "ebf5246e3d319bd81ce594fb9e52bb24b34c6311d3322d9ab9d659c492270821",
    "GreggAtlasSkinDetail.dataset/Tex_0027_0out.png": "e8cdd335cd596460980b770f67c0224b5656534cdd2e2d5ef2973d35ecc358dc",
    "GreggAtlasJacket.dataset/Tex_0045_0out.png": "543e4adc441cbe8d887cdbd5892c490c74049d9f2b08c83a591dc0f469f331d8",
    "GreggAtlasFace.dataset/Tex_0063_0out.png": "debc2f8c21bdebffe047d73bd5f41bc5de56835ef783ae4b9c9588e63cb43561",
    "GreggAtlasSkinStylized.dataset/Tex_0225_0out.png": "4b9b5b9e233bbe3899a1c8010a76626c7b863340d225ca0d3e03b82dda795c21",
    "GreggAtlasHair.dataset/Tex_0261_0out.png": "41182cd37f2cf71f854b447f5a4dfc136b5e97bfb1248d3b06f377336e960be9"
}
    for relative, expected in textures.items():
        png = base / "Assets.xcassets" / relative
        verify(png.is_file(), "Falta atlas UV: " + relative)
        data = png.read_bytes()
        verify(data[:8] == b"\x89PNG\r\n\x1a\n"
               and hashlib.sha256(data).hexdigest() == expected,
               "Atlas original ausente o modificado: " + relative)

    for required in (
        'NSDataAsset(name: meshAsset)',
        'dataStride: vertexStride',
        'SCNGeometrySource(',
        'SCNGeometryElement(',
        'SCNMaterial()',
        'm.lightingModel = .constant',
        'let material = textile(label)',
    ):
        verify(required in swift, "Falta render FBX/texturizado: " + required)
    verify("cowboyCharacter()" not in swift
           and "UIColor(white: 0.56" not in swift
           and "VMOutfitSceneRenderer" not in swift,
           "Se restauró un personaje de prueba o un material gris")

    verify("DRTPatchUX.goldGradient" in patch
           and "GUARDAR SELECCIÓN" in patch,
           "Falta el acabado metálico dorado o la configuración guardada")
    verify("PERSONAJE ORIGINAL · FBX 3D" in ui,
        # Gregg Personalizado se entrega por el canal privado: exigir que el
    # slot exista y que el paquete remoto pase SHA-256 y PackageID al descargar.
    verify('case greggPersonalizado = "GREGG_PERSONALIZADO"' in patch,
           "Falta el slot privado de Gregg Personalizado")
    verify("static func download(_ slot: DRTBundledPatchSlot) throws -> Data" in patch
           and 'appendingPathComponent(slot.rawValue.lowercased())' in patch,
           "Falta la ruta de descarga privada por slot")
    verify("data = try GREEGProtectedPatchDelivery.download(slot)" in patch,
           "El slot no utiliza la entrega privada protegida")
    verify("digest == slot.bundledSHA256" in patch
           and "summary.packageID == slot.packageID" in patch,
           "Falta la validación SHA-256 y PackageID del paquete privado")
A382",
           "PackageID del holograma incorrecto")

    verify("VMFixedCharacterRenderer.install" in ui,
           "Falta el visor del personaje estático")
    verify("view.allowsCameraControl = false" in ui
           and "view.isUserInteractionEnabled = false" in ui,
           "El visor permite gestos no solicitados")
    start = ui.find("private struct VMCharacterModelView:")
    verify(start >= 0, "Falta el visor SceneKit")
    end = ui.find("\nprivate ", start + 40)
    viewer = ui[start:end if end >= 0 else len(ui)]
    verify("SCNAction.rotateBy" not in viewer
           and "SCNTorus" not in viewer
           and "vm-rotating-pedestal" not in viewer,
           "Todavía hay rotación o plataforma")
    verify("private enum VMWardrobeAPI" not in ui
           and "VMOutfitSceneRenderer" not in swift
           and "gameskinbo-ff-backend.onrender.com" not in ui,
           "Permanece el sistema de ropa por UID")
    verify("GREGG PERZONALIZADO" in ui
           and "case .greggPersonalizado" in patch,
           "Falta la opción de holograma")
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
    print(f"OK {target}: FBX original (6 mallas UV, 6 PNG), inmóvil, sin base, "
          "holograma Gregg con entrega privada verificada, controles conservados")


if __name__ == "__main__":
    main()
