#!/usr/bin/env python3
"""Validación sin red del vaquero 3D estilizado y holograma GREGG."""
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
    hologram = base / "Assets.xcassets/DRTGreggPersonalizado.dataset/Holo-2.3105"
    for resource in (screen, renderer, patcher, project, hologram):
        verify(resource.is_file(), "Falta recurso: " + str(resource))

    ui = screen.read_text(encoding="utf-8")
    swift = renderer.read_text(encoding="utf-8")
    patch = patcher.read_text(encoding="utf-8")
    pbx = project.read_text(encoding="utf-8")

    # La nueva geometría se genera en SceneKit y NO depende del FBX antiguo.
    for required in ("cowboyCharacter()", "sombrero-ala-ancha",
                     "sombrero-copa", "mascara-negra", "torso-pecho-3D",
                     "manga-panel-amarillo", "franja-amarilla",
                     "suela-sandalia", "UIGraphicsImageRenderer("):
        verify(required in swift, "Falta parte del vaquero: " + required)
    verify("NSDataAsset(name: meshAsset)" not in swift
           and "GreggCharacterMesh" not in swift
           and "VMOutfitSceneRenderer" not in swift,
           "El visor sigue cargando el modelo antiguo o ropa dinámica")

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
    print(f"OK {target}: vaquero 3D SceneKit, inmóvil y sin base, "
          "holograma Gregg verificado, controles conservados")


if __name__ == "__main__":
    main()
