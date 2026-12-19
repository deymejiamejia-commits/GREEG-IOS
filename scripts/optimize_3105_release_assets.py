#!/usr/bin/env python3
"""Reduce 3105 image/model payloads in a disposable CI checkout only."""
from __future__ import annotations
import argparse, json, shutil, subprocess, zlib
from pathlib import Path

MAGIC = b"NOBJZ1"
MODEL_PREFIX = "XTerminioCharacterModelPart"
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

def compress_model_assets(assets: Path) -> tuple[int, int]:
    before = after = 0
    for index in range(1, 19):
        path = assets / f"{MODEL_PREFIX}{index}.dataset" / "contents.bin"
        if not path.is_file(): raise SystemExit(f"Falta la pieza del personaje: {path}")
        raw = path.read_bytes()
        before += len(raw)
        if raw.startswith(MAGIC):
            after += len(raw); continue
        packed = MAGIC + len(raw).to_bytes(4, "big") + zlib.compress(raw, 9)
        if len(packed) < len(raw):
            if zlib.decompress(packed[len(MAGIC)+4:]) != raw:
                raise SystemExit(f"Falló la verificación de compresión: {path}")
            path.write_bytes(packed); after += len(packed)
        else: after += len(raw)
    return before, after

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
            alpha = image_has_alpha(source)
            width, height = image_dimensions(source)
            if width <= 0 or height <= 0: raise ValueError(f"Dimensiones inválidas: {source}")
            if manifest.parent.stem in FULL_RESOLUTION_IMAGE_SETS: limit = HIGH_RES_MAX
            elif manifest.parent.stem in SMALL_TARGET_IMAGE_SETS: limit = "720"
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

def prune_unreferenced_image_sets(project_root: Path, assets: Path) -> list[tuple[str, int]]:
    suffixes = {".swift", ".m", ".mm", ".h", ".hpp", ".plist", ".storyboard",
                ".xib", ".html", ".js", ".json", ".strings", ".md"}
    chunks = []
    for path in project_root.rglob("*"):
        if not path.is_file() or assets in path.parents or path.suffix.lower() not in suffixes: continue
        try: chunks.append(path.read_text(encoding="utf-8", errors="ignore"))
        except OSError: pass
    source_text = "\n".join(chunks)
    removed = []
    for image_set in sorted(assets.rglob("*.imageset")):
        if image_set == assets / "AppIcon.appiconset": continue
        name = image_set.name[:-len(".imageset")]
        if name in source_text: continue
        size = sum(f.stat().st_size for f in image_set.rglob("*") if f.is_file())
        shutil.rmtree(image_set); removed.append((name, size))
    return removed

def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--ci-ephemeral", action="store_true")
    args = parser.parse_args()
    if not args.ci_ephemeral:
        raise SystemExit("Se requiere --ci-ephemeral; no se modificará el repositorio fuente.")
    assets = (args.root / "ThreeOneOSFive" / "Assets.xcassets").resolve(strict=True)
    mb, ma = compress_model_assets(assets)
    ib, ia, count = optimize_images(assets)
    removed = prune_unreferenced_image_sets(args.root.resolve(), assets)
    swift = list(assets.parent.rglob("*.swift"))
    if not any("NexusHomeAvatar" in f.read_text(encoding="utf-8") for f in swift):
        for i in range(36):
            folder = assets / f"NexusHomeAvatar{i}.dataset"
            if folder.is_dir():
                size = sum(f.stat().st_size for f in folder.iterdir() if f.is_file())
                removed.append((folder.stem, size)); shutil.rmtree(folder)
    print(f"Modelo 3D: {mb:,} -> {ma:,} bytes")
    print(f"Imágenes: {count} optimizadas; {ib:,} -> {ia:,} bytes")
    print(f"Recursos sin referencia retirados solo del build temporal: {len(removed)}")
    for name, size in removed: print(f"  - {name}: {size:,} bytes")
    print("Icono, modelo 3D y recursos referenciados conservados.")

if __name__ == "__main__": main()
