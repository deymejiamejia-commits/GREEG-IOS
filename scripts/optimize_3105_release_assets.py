#!/usr/bin/env python3
"""Reduce 3105 image/model payloads in a disposable CI checkout only."""
from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import zlib
from pathlib import Path

MAGIC = b"NOBJZ1"
MODEL_PREFIX = "XTerminioCharacterModelPart"
IMAGE_EXTENSIONS = {".png", ".jpg", ".jpeg"}
OPAQUE_MAX = "1280"
ALPHA_MAX = "1200"
HIGH_RES_MAX = "2048"
JPEG_QUALITY = "78"
MIN_IMAGE_BYTES = 120_000
SMALL_TARGET_IMAGES = {"DRTTargetChest", "DRTTargetHead", "DRTTargetNeck"}
PREMIUM_SQUARE_IMAGE_SETS = {"NexusCharacterStudioBG", "NexusHologramStudioBG"}
FULL_RESOLUTION_IMAGE_SETS = PREMIUM_SQUARE_IMAGE_SETS | {"ITunesLoginBackdrop"}


def run(*args: str) -> str:
    result = subprocess.run(args, check=True, text=True, capture_output=True)
    return result.stdout


def image_has_alpha(path: Path) -> bool:
    info = run("sips", "-g", "hasAlpha", str(path)).lower()
    return "hasalpha: yes" in info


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
            if zlib.decompress(packed[len(MAGIC) + 4:]) != raw:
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


def replace_filename(value, old: str, new: str) -> None:
    if isinstance(value, dict):
        for key, item in list(value.items()):
            if key == "filename" and item == old:
                value[key] = new
            else:
                replace_filename(item, old, new)
    elif isinstance(value, list):
        for item in value:
            replace_filename(item, old, new)


def optimize_images(assets: Path) -> tuple[int, int, int]:
    before = after = changed = 0
    # Only image sets are transcoded. NSDataAsset datasets (model textures,
    # avatar frames, videos and audio) retain their original formats.
    for manifest in assets.rglob("Contents.json"):
        if manifest.parent.suffix != ".imageset":
            continue
        try:
            data = json.loads(manifest.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue

        modified = False
        for filename in sorted(set(collect_filenames(data))):
            source = manifest.parent / filename
            if not source.is_file() or source.suffix.lower() not in IMAGE_EXTENSIONS:
                continue

            original_size = source.stat().st_size
            before += original_size
            has_alpha = image_has_alpha(source)
            if manifest.parent.stem in FULL_RESOLUTION_IMAGE_SETS:
                width, height = image_dimensions(source)
                if width <= 0 or height <= 0:
                    raise ValueError(f"Invalid local background dimensions: {source}")
                # Keep aspect ratio and cap large backgrounds at 2048 px.
                max_dimension = HIGH_RES_MAX
            elif manifest.parent.stem in SMALL_TARGET_IMAGES:
                max_dimension = "720"
            elif original_size < MIN_IMAGE_BYTES:
                after += original_size
                continue
            else:
                max_dimension = ALPHA_MAX if has_alpha else OPAQUE_MAX

            width, height = image_dimensions(source)
                if width <= 0 or height <= 0:
                    raise ValueError(f"Invalid local background dimensions: {source}")
                # Keep the original aspect ratio but cap oversized 4K backgrounds
                # at 2048 px for phone screens. This substantially reduces IPA size.
                max_dimension = HIGH_RES_MAX
            elif original_size < MIN_IMAGE_BYTES:
                after += original_size
                continue
            else:
                after += original_size
                continue

            has_alpha = image_has_alpha(source)
            if manifest.parent.stem in SMALL_TARGET_IMAGES:
                max_dimension = "720"
            else:
                max_dimension = ALPHA_MAX if has_alpha else OPAQUE_MAX
            width, height = image_dimensions(source)
            needs_resize = max(width, height) > int(max_dimension)
            is_png = source.suffix.lower() == ".png"

            if has_alpha:
                if not needs_resize:
                    after += original_size
                    continue
                temporary = source.with_name(source.stem + ".release-opt.png")
                run("sips", "-s", "format", "png", "-Z", max_dimension,
                    str(source), "--out", str(temporary))
                if temporary.stat().st_size < original_size:
                    temporary.replace(source)
                    changed += 1
                else:
                    temporary.unlink(missing_ok=True)
                after += source.stat().st_size
                continue

            # Opaque PNGs become JPEGs; JPEGs are re-encoded at a controlled
            # quality and resolution. Keep the source if the result is larger.
            temporary = source.with_name(source.stem + ".release-opt.jpg")
            run("sips", "-s", "format", "jpeg", "-s", "formatOptions",
                JPEG_QUALITY, "-Z", max_dimension, str(source), "--out", str(temporary))
            if temporary.stat().st_size >= original_size:
                temporary.unlink(missing_ok=True)
                after += original_size
                continue

            if is_png:
                target = source.with_name(source.stem + ".release.jpg")
                if target.exists():
                    target.unlink()
                temporary.replace(target)
                source.unlink()
                replace_filename(data, filename, target.name)
                modified = True
                after += target.stat().st_size
            else:
                temporary.replace(source)
                after += source.stat().st_size
            changed += 1

        if modified:
            manifest.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n",
                                encoding="utf-8")
    return before, after, changed


def prune_unreferenced_image_sets(project_root: Path, assets: Path) -> list[tuple[str, int]]:
    """Drop only image sets whose asset name is absent from every project source.

    Runs only in Codemagic's disposable checkout. Datasets (including 3D model
    parts, avatar frames, videos, sounds and remotely selected texture previews)
    and app icons are never pruned by this function.
    """
    source_suffixes = {".swift", ".m", ".mm", ".h", ".hpp", ".plist",
                       ".storyboard", ".xib", ".html", ".js", ".json",
                       ".strings", ".md"}
    source_chunks = []
    for path in project_root.rglob("*"):
        if not path.is_file() or assets in path.parents:
            continue
        if path.suffix.lower() not in source_suffixes:
            continue
        try:
            source_chunks.append(path.read_text(encoding="utf-8", errors="ignore"))
        except OSError:
            continue
    source_text = "\\n".join(source_chunks)

    removed = []
    for image_set in sorted(assets.rglob("*.imageset")):
        if image_set == assets / "AppIcon.appiconset":
            continue
        asset_name = image_set.name[:-len(".imageset")]
        if asset_name in source_text:
            continue
        byte_count = sum(p.stat().st_size for p in image_set.rglob("*") if p.is_file())
        # A set with no explicit source reference is not safe to include in
        # this build's compiled catalog. Original files remain untouched in Git.
        shutil.rmtree(image_set)
        removed.append((asset_name, byte_count))
    return removed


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
    removed = prune_unreferenced_image_sets(args.root.resolve(), assets)
    # The native home renders the SceneKit model directly. Keep its former
    # frame sequence in the source catalog for the asset validator, but omit
    # it from this build when no iOS source references it.
    swift_sources = (assets.parent).rglob("*.swift")
    if not any("NexusHomeAvatar" in path.read_text(encoding="utf-8") for path in swift_sources):
        for index in range(36):
            directory = assets / f"NexusHomeAvatar{index}.dataset"
            if directory.is_dir():
                removed.append((directory.stem, sum(p.stat().st_size for p in directory.iterdir() if p.is_file())))
                shutil.rmtree(directory)
    print(f"Modelo OBJ: {model_before:,} -> {model_after:,} bytes")
    print(f"Imágenes de presentación optimizadas: {image_count}; "
          f"{image_before:,} -> {image_after:,} bytes")
    print(f"Recursos sin referencia retirados solo del build temporal: {len(removed)}")
    for name, size in removed:
        print(f"  - {name}: {size:,} bytes")
    print("Iconos, modelo 3D, texturas y archivos originales del repositorio conservados.")


if __name__ == "__main__":
    main()
