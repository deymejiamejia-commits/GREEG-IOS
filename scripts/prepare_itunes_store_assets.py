#!/usr/bin/env python3
"""Prepare local BLAZED X icon/logo assets without network access."""
from __future__ import annotations

import argparse
import json
import shutil
import struct
from pathlib import Path

PNG_SIGNATURE = b"\\x89PNG\\r\\n\\x1a\\n"
CONTENTS = {
    "images": [
        {"filename": "itunes_store_icon.png", "idiom": "universal", "scale": "1x"}
    ],
    "info": {"author": "xcode", "version": 1},
}


def png_dimensions(data: bytes) -> tuple[int, int]:
    if len(data) < 24 or not data.startswith(PNG_SIGNATURE) or data[12:16] != b"IHDR":
        raise SystemExit("El icono local BLAZED X no es un PNG válido.")
    return struct.unpack(">II", data[16:24])


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--app", choices=("3105", "3106"), required=True)
    args = parser.parse_args()

    root = args.root.resolve()
    project = "ThreeOneOSFive" if args.app == "3105" else "ThreeOneOSSix"
    assets = root / project / "Assets.xcassets"
    app_icon_dir = assets / "AppIcon.appiconset"
    app_icon = app_icon_dir / "AppIcon-1024.PNG"

    # The canonical BLAZED X artwork is also checked in at repository root.
    # Recover the asset-catalog copy if an earlier CI asset-import step removed it.
    if not app_icon.is_file() or png_dimensions(app_icon.read_bytes()) != (1024, 1024):
        canonical_icon = root / "blazed-x-icon.png"
        if args.app == "3105" and canonical_icon.is_file():
            data = canonical_icon.read_bytes()
            if png_dimensions(data) == (1024, 1024):
                app_icon_dir.mkdir(parents=True, exist_ok=True)
                app_icon.write_bytes(data)

    if not app_icon.is_file() or png_dimensions(app_icon.read_bytes()) != (1024, 1024):
        raise SystemExit(f"Falta el icono local PNG 1024x1024: {app_icon}")

    logo_dir = assets / "ITunesStoreLogo.imageset"
    logo_dir.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(app_icon, logo_dir / "itunes_store_icon.png")
    (logo_dir / "Contents.json").write_text(
        json.dumps(CONTENTS, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    print(f"Icono y logo locales BLAZED X preparados para {args.app} (1024x1024).")


if __name__ == "__main__":
    main()
