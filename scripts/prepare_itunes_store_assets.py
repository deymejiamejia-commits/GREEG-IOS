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


def signed_icon_url() -> str:
    request = urllib.request.Request(
        ENDPOINT,
        headers={"Accept": "application/json", "Cache-Control": "no-cache"},
    )
    last_error = None
    for attempt in range(5):
        try:
            with urllib.request.urlopen(request, timeout=35) as response:
                payload = json.loads(response.read().decode("utf-8"))
            url = payload.get("url")
            parsed = urlparse(url or "")
            if parsed.scheme != "https" or parsed.hostname != ALLOWED_HOST or not parsed.path.startswith("/storage/v1/object/sign/"):
                raise SystemExit("El servidor devolvió una URL de icono no autorizada.")
            # Supabase may return an object path containing spaces or other
            # reserved characters (for example, "itunes icono.png"). Encode
            # only the URL path; leave the signed query/token byte-for-byte intact.
            encoded_path = quote(parsed.path, safe="/%:@!            return url
'()*+,;=-._~")
            return urlunparse(parsed._replace(path=encoded_path))
        except urllib.error.HTTPError as error:
            detail = error.read(2048).decode("utf-8", errors="replace")
            last_error = f"HTTP {error.code}: {detail}"
            if error.code not in (429, 500, 502, 503, 504) or attempt == 4:
                break
        except (urllib.error.URLError, TimeoutError) as error:
            last_error = str(error)
            if attempt == 4:
                break
        time.sleep(2 ** attempt)
    raise SystemExit(f"No se pudo obtener el icono ITUNES STORE tras 5 intentos: {last_error}")


def fetch_icon() -> bytes:
    request = urllib.request.Request(signed_icon_url(), headers={"Accept": "image/png"})
    with urllib.request.urlopen(request, timeout=35) as response:
        if response.status != 200:
            raise SystemExit(f"No se pudo descargar el icono ITUNES STORE (HTTP {response.status}).")
        data = response.read(MAX_BYTES + 1)
    if not data or len(data) > MAX_BYTES:
        raise SystemExit("El icono ITUNES STORE supera el tamaño permitido.")
    png_dimensions(data)
    return data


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
        source = work / "itunes-store-icon-source.png"
        source.write_bytes(image)
        app_icon = app_icon_dir / "AppIcon-1024.png"
        logo = logo_dir / "itunes_store_icon.png"
        logo_dir.mkdir(parents=True, exist_ok=True)
        make_square_1024(source, app_icon, work)
        shutil.copyfile(app_icon, logo)
        (logo_dir / "Contents.json").write_text(
            json.dumps(CONTENTS, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )

    print(f"Icono privado ITUNES STORE integrado en la IPA {args.app}: AppIcon + ITunesStoreLogo (1024x1024).")


if __name__ == "__main__":
    main()
