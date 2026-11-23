#!/usr/bin/env python3
"""One-time archive of historical patch sources, to private Supabase Storage.

Includes legacy .3105 packages and original dataset files. Does not archive
unrelated UI images, videos or 3D models. Every chunk is re-downloaded and
hash-verified before the source branch can be cleaned.
"""
from __future__ import annotations

import hashlib
import json
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

from services.greeg_3105_private.bridge import signed_request, download_private

APP_ID = "3105"
APP_DIR = "ThreeOneOSFive"
PREFIXES = ("DRTVault", "DRTUpdated", "DRTAntenna", "DRTGreggPersonalizado", "DRTLocal", "CieloMod")
CHUNK_SIZE = 2 * 1024 * 1024


def archive(root: Path) -> tuple[int, int]:
    root = root.resolve()
    assets = root / APP_DIR / "Assets.xcassets"
    candidates: list[Path] = []
    for folder in assets.iterdir():
        if folder.is_dir() and folder.name.endswith(".dataset") and folder.name.startswith(PREFIXES):
            candidates.extend(p for p in folder.rglob("*") if p.is_file())
    candidates += [p for p in (root / APP_DIR / "DRTPatches").glob("*.3105") if p.is_file()]
    candidates += [p for p in root.glob("*.3105") if p.is_file()]
    candidates = sorted(set(candidates))
    if len(candidates) < 30:
        raise ValueError("Expected historical package sources not present; archive aborted.")

    manifest: dict[str, dict] = {}
    uploads: list[tuple[str, bytes, str]] = []
    total = 0
    for source in candidates:
        rel = source.relative_to(root).as_posix()
        raw = source.read_bytes()
        if not raw:
            raise ValueError("Empty source artifact.")
        total += len(raw)
        token = hashlib.sha256(rel.encode("utf-8")).hexdigest()[:20]
        chunkNames = []
        for i, offset in enumerate(range(0, len(raw), CHUNK_SIZE)):
            chunk = raw[offset:offset+CHUNK_SIZE]
            slot = f"archive_{token}_{i:02d}"
            digest = hashlib.sha256(chunk).hexdigest()
            uploads.append((slot, chunk, digest))
            chunkNames.append(slot)
        manifest[rel] = {
            "sha256": hashlib.sha256(raw).hexdigest(),
            "size": len(raw),
            "parts": chunkNames
        }

    def upload_one(entry: tuple[str, bytes, str]) -> None:
        slot, raw, digest = entry
        res = signed_request(APP_ID, slot, "upload", data=raw, sha256=digest)
        if res.json().get("sha256") != digest:
            raise ValueError("Private archive upload was not acknowledged.")
        if hashlib.sha256(download_private(APP_ID, slot)).hexdigest() != digest:
            raise ValueError("Private archive chunk verification failed.")

    with ThreadPoolExecutor(max_workers=3) as pool:
        pending = [pool.submit(upload_one, item) for item in uploads]
        for job in as_completed(pending):
            job.result()

    rawCatalog = json.dumps({"version":1,"app_id":APP_ID,"files":manifest},
                            separators=(",",":"),sort_keys=True).encode("utf-8")
    result = signed_request(APP_ID, "archive_manifest", "upload", data=rawCatalog)
    if result.json().get("sha256") != hashlib.sha256(rawCatalog).hexdigest():
        raise ValueError("Archive catalog upload failed.")
    if download_private(APP_ID, "archive_manifest") != rawCatalog:
        raise ValueError("Archive catalog round-trip verification failed.")
    print(f"Archived and verified {len(candidates)} source objects ({total} bytes) for {APP_ID}; no originals deleted yet.")
    return len(candidates), total


if __name__ == "__main__":
    import argparse
    p = argparse.ArgumentParser()
    p.add_argument("--root", type=Path, default=Path("."))
    args = p.parse_args()
    archive(args.root)
