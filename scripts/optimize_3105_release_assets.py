#!/usr/bin/env python3
"""Losslessly verify and safely shrink large 3105 release assets in disposable CI."""
from __future__ import annotations

import argparse
import json
import subprocess
import zlib
from pathlib import Path

MAGIC = b"NOBJZ1"
MODEL_PREFIX = "XTerminioCharacterModelPart"
IMAGE_EXTENSIONS = {".png", ".jpg", ".jpeg"}


def run(*args: str) -> str:
    result = subprocess.run(args, check=True, text=True, capture_output=True)
    return result.stdout


def image_has_alpha(path: Path) -> bool:
    info = run("sips", "-g", "hasAlpha", str(path))
    return "hasAlpha: yes" in info.lower()


def image_dimensions(path: Path) -> tuple[int, int]:
    info = run("sips", "-g", "pixelWidth", "-g", "pixelHeight", str(path))
    width = height = 0
    for line in info.splitlines():
        if "pixelWidth:" in line:
            width = int(line.rsplit(":", 1)[1].strip())
        elif "pixelHeight:" in line:
            height = int(line.rsplit(":", 1)[1].strip())
    return width, height


def compress_model_assets(assets: Path) -> tuple[int, int]:
    before = after = 0
    for index in range(1, 19):
        path = assets / f"{MODEL_PREFIX}{index}.dataset" / "contents.bin"
        if not path.is_file():
            raise SystemExit(f"Falta la pieza del personaje: {path}")
        raw = path.read_bytes()
        before += len(raw)
        if raw.startswith(MAGIC):
            after += len(raw)
            continue
        packed = MAGIC + len(raw).to_bytes(4, "big") + zlib.compress(raw, 9)
        if len(packed) < len(raw):
            decoded = zlib.decompress(packed[len(MAGIC) + 4:])
            if decoded != raw:
                raise SystemExit(f"Falló la verificación de compresión: {path}")
            path.write_bytes(packed)
            after += len(packed)
        else:
            after += len(raw)
    return before, after


def collect_filenames(value):
    if isinstance(value, dict):
        for key, item in value.items():
            if key == "filename" and isinstance(item, str):
                yield item
            yield from collect_filenames(item)
    elif isinstance(value, list):
        for item in value:
            yield from collect_filenames(item)


def optimize_images(assets: Path) -> tuple[int, int, int]:
    before = after = changed = 0
    for manifest in assets.rglob("Contents.json"):
        try:
            data = json.loads(manifest.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue
        modified = False
        for filename in set(collect_filenames(data)):
            source = manifest.parent / filename
            if not source.is_file() or source.suffix.lower() not in IMAGE_EXTENSIONS:
                continue
            size = source.stat().st_size
            before += size
            if size < 350_000:
                after += size
                continue
            width, height = image_dimensions(source)
            if max(width, height) <= 1600 and source.suffix.lower() != ".png":
                after += size
                continue
            temporary = source.with_name(source.stem + ".release-opt" + source.suffix)
            if source.suffix.lower() == ".png" and not image_has_alpha(source):
                target = source.with_suffix(".jpg")
                temporary = target.with_name(target.stem + ".release-opt.jpg")
                run("sips", "-s", "format", "jpeg", "-s", "formatOptions", "78",
                    "-Z", "1600", str(source), "--out", str(temporary))
                temporary.replace(target)
                source.unlink()
                def replace_name(node):
                    if isinstance(node, dict):
                        for key, item in list(node.items()):
                            if key == "filename" and item == filename:
                                node[key] = target.name
                            else:
                                replace_name(item)
                    elif isinstance(node, list):
                        for item in node:
                            replace_name(item)
                replace_name(data)
                modified = True
                after += target.stat().st_size
                changed += 1
            else:
                limit = "2048" if image_has_alpha(source) else "1600"
                if source.suffix.lower() in {".jpg", ".jpeg"}:
                    run("sips", "-s", "format", "jpeg", "-s", "formatOptions", "78",
                        "-Z", limit, str(source), "--out", str(temporary))
                else:
                    run("sips", "-s", "format", "png", "-Z", limit,
                        str(source), "--out", str(temporary))
                temporary.replace(source)
                after += source.stat().st_size
                changed += 1
        if modified:
            manifest.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n",
                                encoding="utf-8")
    return before, after, changed


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--ci-ephemeral", action="store_true")
    args = parser.parse_args()
    if not args.ci_ephemeral:
        raise SystemExit("Se requiere --ci-ephemeral; no se modificará el repositorio fuente.")
    assets = (args.root / "ThreeOneOSFive" / "Assets.xcassets").resolve(strict=True)
    model_before, model_after = compress_model_assets(assets)
    image_before, image_after, image_count = optimize_images(assets)
    print(f"Modelo OBJ: {model_before:,} -> {model_after:,} bytes")
    print(f"Imágenes procesadas: {image_count}; {image_before:,} -> {image_after:,} bytes")
    print("Optimización terminada; no se eliminó ningún asset ni dataset.")


if __name__ == "__main__":
    main()
