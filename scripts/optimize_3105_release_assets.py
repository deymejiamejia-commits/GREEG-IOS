#!/usr/bin/env python3
"""Trim the protected 3105 IPA to the assets used by the NEXUS shell.

Runs only in Codemagic's disposable checkout. The app keeps its login artwork,
starfield backdrop and complete ROUK 3D model; legacy native-screen artwork is
not shipped because the active NEXUS interface is served by the private UI.
The OBJ text chunks are zlib-compressed and decoded by VMOutfit3DSystem.
"""
from __future__ import annotations

import argparse
import json
import shutil
import struct
import subprocess
import zlib
from pathlib import Path

MAGIC = b"NOBJZ1"
MODEL_PARTS = tuple(f"XTerminioCharacterModelPart{i}.dataset" for i in range(1, 19))
KEEP = {
    "AppIcon.appiconset",
    "KeyLogin.imageset",
    "DRTBackdropEstrellas.dataset",
    "XTerminioCharacterMaterial.dataset",
    *MODEL_PARTS,
    *(f"XTerminioCharacterTexture{i}.dataset" for i in range(1, 6)),
}


def _compress_model_parts(assets: Path) -> tuple[int, int]:
    before = after = 0
    for name in MODEL_PARTS:
        path = assets / name / "contents.bin"
        if not path.is_file():
            raise FileNotFoundError(f"Missing ROUK model part: {path}")
        raw = path.read_bytes()
        before += len(raw)
        if raw.startswith(MAGIC):
            if len(raw) < 10:
                raise ValueError(f"Invalid compressed model part: {path}")
            expected = struct.unpack(">I", raw[6:10])[0]
            decoded = zlib.decompress(raw[10:])
            if len(decoded) != expected:
                raise ValueError(f"Model part length mismatch: {path}")
            after += len(raw)
            continue
        compressed = zlib.compress(raw, level=9)
        if zlib.decompress(compressed) != raw:
            raise ValueError(f"ROUK model compression round-trip failed: {path}")
        packed = MAGIC + struct.pack(">I", len(raw)) + compressed
        # Only keep the compressed form when it is actually smaller.
        if len(packed) < len(raw):
            path.write_bytes(packed)
            after += len(packed)
        else:
            after += len(raw)
    return before, after


def _optimize_login_art(assets: Path) -> tuple[int, int]:
    folder = assets / "KeyLogin.imageset"
    manifest = folder / "Contents.json"
    config = json.loads(manifest.read_text(encoding="utf-8"))
    images = config.get("images")
    if not isinstance(images, list):
        raise ValueError("KeyLogin imageset has no images array.")
    changed = False
    before = after = 0
    for item in images:
        filename = item.get("filename") if isinstance(item, dict) else None
        if not filename:
            continue
        source = folder / filename
        if not source.is_file():
            raise FileNotFoundError(f"Missing login image: {source}")
        before += source.stat().st_size
        alpha_result = subprocess.run(
            ["sips", "-g", "hasAlpha", str(source)],
            check=True, capture_output=True, text=True
        ).stdout.lower()
        has_alpha = "hasalpha: yes" in alpha_result
        if has_alpha:
            target = source.with_name(source.stem + "-optimized" + source.suffix)
            subprocess.run(["sips", "-Z", "2048", str(source), "--out", str(target)],
                           check=True, capture_output=True)
            target.replace(source)
            after += source.stat().st_size
        else:
            target = source.with_suffix(".jpg")
            subprocess.run(
                ["sips", "-s", "format", "jpeg", "-s", "formatOptions", "80",
                 "-Z", "2048", str(source), "--out", str(target)],
                check=True, capture_output=True
            )
            source.unlink()
            item["filename"] = target.name
            changed = True
            after += target.stat().st_size
    if changed:
        manifest.write_text(json.dumps(config, indent=2) + "\n", encoding="utf-8")
    return before, after


def optimize(root: Path, *, disposable_build: bool) -> None:
    if not disposable_build:
        raise ValueError("Refusing to prune assets outside a disposable CI checkout.")
    assets = (root / "ThreeOneOSFive" / "Assets.xcassets").resolve(strict=True)
    for name in KEEP:
        if not (assets / name).is_dir():
            raise FileNotFoundError(f"Required active NEXUS asset is missing: {name}")

    removed = []
    for child in assets.iterdir():
        if child.name == "Contents.json" or child.name in KEEP:
            continue
        if child.is_dir():
            shutil.rmtree(child)
        else:
            child.unlink()
        removed.append(child.name)

    model_before, model_after = _compress_model_parts(assets)
    login_before, login_after = _optimize_login_art(assets)

    remaining = {p.name for p in assets.iterdir() if p.is_dir()}
    if remaining != KEEP:
        raise RuntimeError(
            "Release asset allowlist mismatch: "
            f"missing={sorted(KEEP - remaining)}, extra={sorted(remaining - KEEP)}"
        )
    total = sum(p.stat().st_size for p in assets.rglob("*") if p.is_file())
    print(
        "3105 release assets optimized: "
        f"removed {len(removed)} legacy asset sets; "
        f"ROUK model {model_before:,} -> {model_after:,} bytes; "
        f"login art {login_before:,} -> {login_after:,} bytes; "
        f"remaining Assets.xcassets={total:,} bytes"
    )


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, default=Path("."))
    parser.add_argument("--ci-ephemeral", action="store_true")
    args = parser.parse_args()
    optimize(args.root.resolve(), disposable_build=args.ci_ephemeral)


if __name__ == "__main__":
    main()
