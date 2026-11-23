#!/usr/bin/env python3
"""Validación sin red del personaje FBX fijo y el paquete GREGG PERZONALIZADO."""
from __future__ import annotations
import hashlib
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
    model = base / "Assets.xcassets/GreggCharacterMesh.dataset/mesh.bin"
    hologram = base / "Assets.xcassets/DRTGreggPersonalizado.dataset/Holo-2.3105"
    for path in (screen, renderer, patcher, project, model, hologram):
        verify(path.is_file(), "Falta recurso: " + str(path))

    ui = screen.read_text(encoding="utf-8")
    swift = renderer.read_text(encoding="utf-8")
    patch = patcher.read_text(encoding="utf-8")
    pbx = project.read_text(encoding="utf-8")

    data = model.read_bytes()
    verify(data[:4] == b"G3D1", "Firma incorrecta de malla FBX")
    verify(hashlib.sha256(data).hexdigest() ==
           "76a28c1116fd1067f2cd26bbafdce855c9ae923546ba3cd1e01124fb87d14b1f",
           "La malla no corresponde a ASD(1).fbx convertido")
    offset = 4
    mesh_count = struct.unpack_from("<I", data, offset)[0]
    offset += 4
    verify(mesh_count == 6, "El FBX debe conservar las seis submallas")
    for _ in range(mesh_count):
        length = data[offset]
        offset += 1
        kind = data[offset:offset + length].decode("ascii")
        offset += length
        count = struct.unpack_from("<I", data, offset)[0]
        offset += 4
        verify(kind in {"footwear", "pants", "jacket", "skin", "hair"},
               "Material 3D inesperado")
        verify(0 < count < 100_000 and count % 3 == 0,
               "Índices de triángulo incorrectos")
        offset += count * 32
    verify(offset == len(data), "Malla binaria truncada o mal alineada")

    bundle = hologram.read_bytes()
    verify(bundle.startswith(b"3105PATCH\x00"), "Paquete .3105 inválido")
    verify(hashlib.sha256(bundle).hexdigest() ==
           "e7d8321f487e0d4fa1f1d718eed4e8395bbecac4b446b89b59a365c902aa0ce6",
           "El holograma no coincide con Holo-2(1).3105")
    obj = plistlib.loads(bundle[len(b"3105PATCH\x00"):])
    verify(str(obj.get("packageID")).upper() ==
           "287F92E9-1F78-41CD-9E04-AE0A6730A382",
           "PackageID del holograma incorrecto")

    verify("VMFixedCharacterRenderer.install" in ui,
           "Falta el visor del personaje estático")
    verify("NSDataAsset(name: meshAsset)" in swift
           and "dataStride: vertexStride" in swift
           and "SCNGeometrySource(" in swift,
           "El modelo FBX no se carga con geometría y UV reales")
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
    print(f"OK {target}: FBX 6 mallas UV, personaje inmóvil, sin base, "
          "holograma Gregg verificado, controles conservados")


if __name__ == "__main__":
    main()
