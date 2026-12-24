#!/usr/bin/env python3
"""Reduce 3105 image/model payloads in a disposable CI checkout only."""
from __future__ import annotations
import argparse, json, subprocess
from pathlib import Path

IMAGE_EXTENSIONS = {".png", ".jpg", ".jpeg"}
ALPHA_MAX, OPAQUE_MAX, HIGH_RES_MAX = "1200", "1280", "2048"
JPEG_QUALITY = "78"
MIN_IMAGE_BYTES = 120_000
SMALL_TARGET_IMAGE_SETS = {"DRTTargetChest", "DRTTargetHead", "DRTTargetNeck"}
FULL_RESOLUTION_IMAGE_SETS = {"NexusCharacterStudioBG", "NexusHologramStudioBG", "ITunesLoginBackdrop"}

def run(*args: str) -> str:
    return subprocess.run(args, check=True, text=True, capture_output=True).stdout

def image_has_alpha(path: Path) -> bool:
    return "hasalpha: yes" in run("sips", "-g", "hasAlpha", str(path)).lower()

def image_dimensions(path: Path) -> tuple[int, int]:
    info = run("sips", "-g", "pixelWidth", "-g", "pixelHeight", str(path))
    width = height = 0
    for line in info.splitlines():
        if "pixelWidth:" in line: width = int(line.rsplit(":", 1)[1].strip())
        elif "pixelHeight:" in line: height = int(line.rsplit(":", 1)[1].strip())
    return width, height

def collect_filenames(value):
    if isinstance(value, dict):
        for key, item in value.items():
            if key == "filename" and isinstance(item, str): yield item
            yield from collect_filenames(item)
    elif isinstance(value, list):
        for item in value: yield from collect_filenames(item)

def replace_filename(value, old: str, new: str) -> None:
    if isinstance(value, dict):
        for key, item in list(value.items()):
            if key == "filename" and item == old: value[key] = new
            else: replace_filename(item, old, new)
    elif isinstance(value, list):
        for item in value: replace_filename(item, old, new)

def optimize_images(assets: Path) -> tuple[int, int, int]:
    before = after = changed = 0
    for manifest in assets.rglob("Contents.json"):
        if manifest.parent.suffix != ".imageset": continue
        try: data = json.loads(manifest.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError): continue
        modified = False
        for filename in sorted(set(collect_filenames(data))):
            source = manifest.parent / filename
            if not source.is_file() or source.suffix.lower() not in IMAGE_EXTENSIONS: continue
            original_size = source.stat().st_size
            before += original_size
            asset_name = manifest.parent.stem
            width, height = image_dimensions(source)
            if width <= 0 or height <= 0: raise ValueError(f"Dimensiones inválidas: {source}")

            # Local ITUNES STORE backgrounds are release artwork, not optimizer inputs.
            # Validate their source dimensions, then preserve their bytes exactly.
            expected_dimensions = {
                "NexusCharacterStudioBG": (4096, 4096),
                "NexusHologramStudioBG": (4096, 4096),
                "ITunesLoginBackdrop": (716, 1280),
            }
            if asset_name in FULL_RESOLUTION_IMAGE_SETS:
                expected = expected_dimensions.get(asset_name)
                if expected and (width, height) != expected:
                    raise ValueError(
                        f"Expected {expected[0]}x{expected[1]} for {source}, got {width}x{height}"
                    )
                after += original_size
                continue

            alpha = image_has_alpha(source)
            if asset_name in SMALL_TARGET_IMAGE_SETS: limit = "720"
            elif original_size < MIN_IMAGE_BYTES:
                after += original_size; continue
            else: limit = ALPHA_MAX if alpha else OPAQUE_MAX
            needs_resize = max(width, height) > int(limit)
            is_png = source.suffix.lower() == ".png"
            if alpha:
                if not needs_resize:
                    after += original_size; continue
                tmp = source.with_name(source.stem + ".release-opt.png")
                run("sips", "-s", "format", "png", "-Z", limit, str(source), "--out", str(tmp))
                if tmp.stat().st_size < original_size:
                    tmp.replace(source); changed += 1
                else: tmp.unlink(missing_ok=True)
                after += source.stat().st_size
                continue
            tmp = source.with_name(source.stem + ".release-opt.jpg")
            run("sips", "-s", "format", "jpeg", "-s", "formatOptions", JPEG_QUALITY,
                "-Z", limit, str(source), "--out", str(tmp))
            if tmp.stat().st_size >= original_size:
                tmp.unlink(missing_ok=True); after += original_size; continue
            if is_png:
                target = source.with_name(source.stem + ".release.jpg")
                target.unlink(missing_ok=True); tmp.replace(target); source.unlink()
                replace_filename(data, filename, target.name); modified = True
                after += target.stat().st_size
            else:
                tmp.replace(source); after += source.stat().st_size
            changed += 1
        if modified:
            manifest.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return before, after, changed

def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--ci-ephemeral", action="store_true")
    args = parser.parse_args()
    if not args.ci_ephemeral:
        raise SystemExit("Se requiere --ci-ephemeral; no se modificará el repositorio fuente.")
    assets = (args.root / "ThreeOneOSFive" / "Assets.xcassets").resolve(strict=True)
    ib, ia, count = optimize_images(assets)
    print(f"Imágenes: {count} optimizadas; {ib:,} -> {ia:,} bytes")
    print("Modelo 3D, datasets y recursos de la app conservados íntegramente.")
    print("Solo se optimizaron imágenes referenciadas por sus Contents.json.")

if __name__ == "__main__": main()
