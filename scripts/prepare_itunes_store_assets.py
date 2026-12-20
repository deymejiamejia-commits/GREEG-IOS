#!/usr/bin/env python3
"""Use the checked-in icon and logo; no network required to build Bolsa."""
from __future__ import annotations

import argparse
import json
import shutil
import struct
import subprocess
from pathlib import Path

PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
CONTENTS = {
    "images": [
        {"filename": "itunes_store_icon.png", "idiom": "universal", "scale": "1x"}
    ],
    "info": {"author": "xcode", "version": 1},
}


def png_dimensions(data: bytes) -> tuple[int, int]:
    if len(data) < 24 or not data.startswith(PNG_SIGNATURE) or data[12:16] != b"IHDR":
        raise SystemExit("El icono local Bolsa no es un PNG válido.")
    return struct.unpack(">II", data[16:24])


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--app", choices=("3105", "3106"), required=True)
    args = parser.parse_args()

    project = "ThreeOneOSFive" if args.app == "3105" else "ThreeOneOSSix"
    assets = args.root.resolve() / project / "Assets.xcassets"
    app_icon = assets / "AppIcon.appiconset" / "AppIcon-1024.png"
    supplied_icon = args.root.resolve() / "branding" / "BolsaOriginal.jpg"
    if args.app == "3105":
        if not supplied_icon.is_file():
            raise SystemExit(f"Falta el icono original de Bolsa: {supplied_icon}")
        # Rebuild the icon from the user's chart artwork instead of the
        # generic icon that shipped with the original iTunes application.
        subprocess.run(
            ["sips", "-s", "format", "png", "-z", "1024", "1024",
             str(supplied_icon), "--out", str(app_icon)],
            check=True, stdout=subprocess.DEVNULL
        )
    if not app_icon.is_file() or png_dimensions(app_icon.read_bytes()) != (1024, 1024):
        raise SystemExit(f"Falta el icono local PNG 1024x1024: {app_icon}")

    logo_dir = assets / "ITunesStoreLogo.imageset"
    logo_dir.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(app_icon, logo_dir / "itunes_store_icon.png")
    (logo_dir / "Contents.json").write_text(
        json.dumps(CONTENTS, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    print(f"Icono y logo locales preparados para Bolsa {args.app} (1024x1024).")


if __name__ == "__main__":
    main()
