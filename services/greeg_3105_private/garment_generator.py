#!/usr/bin/env python3
"""Create a textured, approximate GLB shell from a Free Fire thumbnail.

This is procedural geometry, not image-to-3D reconstruction. It is static and
unrigged; it must never be presented as a fitted or verified wearable garment.
"""
from __future__ import annotations
import argparse, io, json, math, struct
from pathlib import Path
from PIL import Image, UnidentifiedImageError

def _align4(data: bytearray) -> None:
    while len(data) % 4: data.append(0)

def _normalized_image(raw: bytes) -> tuple[bytes, str]:
    if not raw or len(raw) > 8_000_000:
        raise ValueError("thumbnail must be 1 byte to 8 MB")
    try:
        with Image.open(io.BytesIO(raw)) as image:
            if image.width < 2 or image.height < 2 or image.width * image.height > 8_000_000:
                raise ValueError("thumbnail dimensions are invalid")
            image.load()
            fmt = (image.format or "").upper()
            if fmt == "WEBP":
                converted = image.convert("RGBA" if "A" in image.getbands() else "RGB")
                out = io.BytesIO()
                converted.save(out, format="PNG", optimize=True)
                return out.getvalue(), "image/png"
            if fmt == "PNG": return raw, "image/png"
            if fmt in ("JPEG", "JPG"): return raw, "image/jpeg"
            raise ValueError("thumbnail must be PNG, JPEG or WebP")
    except UnidentifiedImageError as exc:
        raise ValueError("thumbnail image format is invalid") from exc

def _mesh(kind: str, segments: int = 32):
    rings = []
    if kind == "lower":
        for side in (-1, 1):
            for y, radius in ((-1.00, .17), (-.82, .19), (-.48, .145), (-.12, .16)):
                cx = side * .19
                ring = []
                for i in range(segments):
                    a = 2 * math.pi * i / segments
                    ring.append((cx + radius * math.cos(a), y, radius * .82 * math.sin(a)))
                rings.append(ring)
        positions, uvs, indices = [], [], []
        for leg in range(2):
            for ri, ring in enumerate(rings[leg * 4:(leg + 1) * 4]):
                for i, p in enumerate(ring):
                    positions.append(p); uvs.append((i / segments, ri / 3))
            off = leg * 4 * segments
            for r in range(3):
                for i in range(segments):
                    a = off + r * segments + i; b = off + r * segments + (i + 1) % segments
                    c, d = a + segments, b + segments
                    indices.extend((a, c, b, b, c, d))
        return positions, uvs, indices
    profile = ((.62, .28, .17), (.48, .34, .19), (.18, .30, .17), (-.18, .25, .15), (-.36, .27, .16))
    positions, uvs, indices = [], [], []
    for ri, (y, rx, rz) in enumerate(profile):
        for i in range(segments):
            a = 2 * math.pi * i / segments
            positions.append((rx * math.cos(a), y, rz * math.sin(a)))
            uvs.append((i / segments, ri / (len(profile) - 1)))
    for r in range(len(profile) - 1):
        for i in range(segments):
            a = r * segments + i; b = r * segments + (i + 1) % segments
            c, d = a + segments, b + segments
            indices.extend((a, c, b, b, c, d))
    return positions, uvs, indices

def build_glb_from_bytes(image_bytes: bytes, output_path: Path, item_type: str) -> None:
    image, mime = _normalized_image(image_bytes)
    kind = "lower" if any(x in item_type.lower() for x in ("pant", "trouser", "lower", "bottom", "pierna", "pantal")) else "upper"
    positions, uvs, indices = _mesh(kind)
    binary = bytearray(); views, accessors = [], []
    def add_blob(blob: bytes, target: int | None = None):
        _align4(binary); offset = len(binary); binary.extend(blob)
        view = {"buffer": 0, "byteOffset": offset, "byteLength": len(blob)}
        if target: view["target"] = target
        views.append(view); return len(views) - 1
    pos_view = add_blob(b"".join(struct.pack("<3f", *p) for p in positions), 34962)
    uv_view = add_blob(b"".join(struct.pack("<2f", *uv) for uv in uvs), 34962)
    idx_view = add_blob(struct.pack("<" + "I" * len(indices), *indices), 34963)
    image_view = add_blob(image)
    accessors.extend((
        {"bufferView": pos_view, "componentType": 5126, "count": len(positions), "type": "VEC3",
         "min": [min(p[i] for p in positions) for i in range(3)],
         "max": [max(p[i] for p in positions) for i in range(3)]},
        {"bufferView": uv_view, "componentType": 5126, "count": len(uvs), "type": "VEC2"},
        {"bufferView": idx_view, "componentType": 5125, "count": len(indices), "type": "SCALAR"},
    ))
    doc = {
        "asset": {"version": "2.0", "generator": "NEXUS Procedural Garment Bootstrapper"},
        "scene": 0, "scenes": [{"nodes": [0]}],
        "nodes": [{"mesh": 0, "name": "Approximate garment shell (unrigged)"}],
        "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "TEXCOORD_0": 1}, "indices": 2, "material": 0}]}],
        "materials": [{"pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicFactor": 0.0, "roughnessFactor": 0.82}, "doubleSided": True}],
        "textures": [{"source": 0, "sampler": 0}],
        "samplers": [{"magFilter": 9729, "minFilter": 9987, "wrapS": 10497, "wrapT": 10497}],
        "images": [{"bufferView": image_view, "mimeType": mime}],
        "buffers": [{"byteLength": 0}],
        "bufferViews": views, "accessors": accessors,
        "extras": {"kind": kind, "generatedFromSingleThumbnail": True, "approximateGeometry": True,
                   "rigged": False, "validationStatus": "3D_PENDING",
                   "warning": "Approximate static shell; not fitted or rigged to Golden Sakura."}
    }
    _align4(binary); doc["buffers"][0]["byteLength"] = len(binary)
    json_chunk = json.dumps(doc, separators=(",", ":")).encode("utf-8")
    while len(json_chunk) % 4: json_chunk += b" "
    _align4(binary)
    total = 12 + 8 + len(json_chunk) + 8 + len(binary)
    glb = (struct.pack("<4sII", b"glTF", 2, total) +
           struct.pack("<I4s", len(json_chunk), b"JSON") + json_chunk +
           struct.pack("<I4s", len(binary), b"BIN\x00") + binary)
    output_path.parent.mkdir(parents=True, exist_ok=True); output_path.write_bytes(glb)

def build_glb(image_path: Path, output_path: Path, item_type: str) -> None:
    build_glb_from_bytes(image_path.read_bytes(), output_path, item_type)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--thumbnail", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--item-type", default="upper")
    args = parser.parse_args()
    build_glb(args.thumbnail, args.output, args.item_type)
    print(f"Generated approximate GLB: {args.output}")

if __name__ == "__main__": main()
