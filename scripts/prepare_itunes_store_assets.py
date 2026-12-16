#!/usr/bin/env python3
"""Fetch the private ITUNES STORE brand icon and bundle it into the iOS asset catalog."""
from __future__ import annotations

import argparse
import json
import shutil
import struct
import subprocess
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path
from urllib.parse import quote, urlparse, urlunparse

ENDPOINT = "https://klyjjjebzsahehqrlenz.supabase.co/functions/v1/private-catalog?action=login_icon"
ALLOWED_HOST = "klyjjjebzsahehqrlenz.supabase.co"
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
JPEG_SIGNATURE = bytes([255, 216, 255])
MAX_BYTES = 8 * 1024 * 1024

CONTENTS = {
    "images": [
        {"filename": "itunes_store_icon.png", "idiom": "universal", "scale": "1x"}
    ],
    "info": {"author": "xcode", "version": 1},
}


def png_dimensions(data: bytes) -> tuple[int, int]:
    if len(data) < 24 or not data.startswith(PNG_SIGNATURE):
        raise SystemExit("El servidor no entregó un PNG válido para el icono ITUNES STORE.")
    return struct.unpack(">II", data[16:24])


def fetch_icon() -> bytes:
    request = urllib.request.Request(
        ENDPOINT,
        headers={"Accept": "image/png", "Cache-Control": "no-cache"},
    )
    last_error = None
    for attempt in range(5):
        try:
            with urllib.request.urlopen(request, timeout=45) as response:
                content_type = response.headers.get("Content-Type", "").split(";", 1)[0].strip().lower()
                data = response.read(MAX_BYTES + 1)
                if response.status != 200:
                    raise SystemExit(f"No se pudo descargar el icono ITUNES STORE (HTTP {response.status}).")
            if not data or len(data) > MAX_BYTES:
                raise ValueError("El icono ITUNES STORE supera el tamaño permitido.")
            # La firma binaria es la fuente de verdad: el objeto del catálogo es JPEG
            # aunque sus metadatos históricos indiquen image/png.
            if not (data.startswith(PNG_SIGNATURE) or data.startswith(JPEG_SIGNATURE)):
                preview = data[:180].decode("utf-8", errors="replace")
                last_error = f"Formato de imagen no reconocido (Content-Type {content_type or 'ausente'}): {preview}"
                raise ValueError(last_error)
            if data.startswith(PNG_SIGNATURE):
                png_dimensions(data)
            return data
        except urllib.error.HTTPError as error:
            detail = error.read(512).decode("utf-8", errors="replace")
            last_error = f"HTTP {error.code}: {detail}"
            if error.code not in (429, 500, 502, 503, 504) or attempt == 4:
                break
        except (urllib.error.URLError, TimeoutError, ValueError) as error:
            last_error = str(error)
            if attempt == 4:
                break
        time.sleep(2 ** attempt)
    raise SystemExit(f"No se pudo obtener un PNG válido de ITUNES STORE tras 5 intentos: {last_error}")


def make_square_1024(source: Path, destination: Path, work: Path) -> None:
    width, height = png_dimensions(source.read_bytes())
    candidate = source
    if width != height:
        side = min(width, height)
        cropped = work / "itunes-store-icon-cropped.png"
        subprocess.run(
            ["sips", "-c", str(side), str(side), str(source), "--out", str(cropped)],
            check=True, stdout=subprocess.DEVNULL,
        )
        candidate = cropped
    if png_dimensions(candidate.read_bytes()) != (1024, 1024):
        subprocess.run(
            ["sips", "-z", "1024", "1024", str(candidate), "--out", str(destination)],
            check=True, stdout=subprocess.DEVNULL,
        )
    else:
        shutil.copyfile(candidate, destination)
    if png_dimensions(destination.read_bytes()) != (1024, 1024):
        raise SystemExit("El icono final no quedó en 1024x1024.")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--app", choices=("3105", "3106"), required=True)
    args = parser.parse_args()

    project = "ThreeOneOSFive" if args.app == "3105" else "ThreeOneOSSix"
    assets = args.root.resolve() / project / "Assets.xcassets"
    app_icon_dir = assets / "AppIcon.appiconset"
    logo_dir = assets / "ITunesStoreLogo.imageset"
    if not app_icon_dir.is_dir():
        raise SystemExit(f"No existe el catálogo de iconos: {app_icon_dir}")

    image = fetch_icon()
    with tempfile.TemporaryDirectory(prefix="itunes-store-icon-") as temporary:
        work = Path(temporary)
        is_png = image.startswith(PNG_SIGNATURE)
        source = work / ("itunes-store-icon-source.png" if is_png else "itunes-store-icon-source.jpg")
        source.write_bytes(image)
        normalized = source
        if not is_png:
            normalized = work / "itunes-store-icon-normalized.png"
            subprocess.run(
                ["sips", "-s", "format", "png", str(source), "--out", str(normalized)],
                check=True, stdout=subprocess.DEVNULL,
            )
        app_icon = app_icon_dir / "AppIcon-1024.png"
        logo = logo_dir / "itunes_store_icon.png"
        logo_dir.mkdir(parents=True, exist_ok=True)
        make_square_1024(normalized, app_icon, work)
        shutil.copyfile(app_icon, logo)
        (logo_dir / "Contents.json").write_text(
            json.dumps(CONTENTS, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )

    print(f"Icono privado ITUNES STORE integrado en la IPA {args.app}: AppIcon + ITunesStoreLogo (1024x1024).")


if __name__ == "__main__":
    main()
