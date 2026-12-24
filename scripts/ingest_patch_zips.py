#!/usr/bin/env python3
"""Ingest patch ZIPs into the local payload of the ITUNES 27.3 app.

The app ships every option as a plain file plus the route where it has to be
written. This script takes the ZIPs that carry those files and swaps the bytes
into the bundle, keeping the routes untouched: the manifest decides where a
file goes, the ZIP only decides what the file contains.

Each ZIP is one option:

    holo_neblusa.zip     ->  files/holo_neblusa.bin
    neck.zip             ->  files/neck.bin          (AIM NORMAL)
    neck_antena.zip      ->  files/neck_antena.bin   (AIM ANTENA)

The name may also be the label the interface shows ("HOLO NEBLUSA"). Inside
the ZIP there is one file: the asset bundle, with no .3105 wrapper.

Usage:
    python3 scripts/ingest_patch_zips.py --zips ./incoming --dry-run
    python3 scripts/ingest_patch_zips.py --zips ./incoming
"""
from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import shutil
import sys
import unicodedata
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
PAYLOAD = ROOT / "ITUNES273Patches"
MANIFEST = PAYLOAD / "catalog.json"
FILES = PAYLOAD / "files"

IGNORED = {"__MACOSX", ".DS_Store", "Thumbs.db"}


def slug(value: str) -> str:
    text = unicodedata.normalize("NFKD", value).encode("ascii", "ignore").decode("ascii")
    out = []
    for ch in text.lower():
        out.append(ch if ch.isalnum() else "_")
    slugged = "".join(out)
    while "__" in slugged:
        slugged = slugged.replace("__", "_")
    return slugged.strip("_")


def match_slot(stem: str, slots: dict) -> str | None:
    """Find the manifest slot a ZIP name refers to."""
    key = slug(stem)
    if key in slots:
        return key
    for candidate, entry in slots.items():
        if slug(entry.get("displayName", "")) == key:
            return candidate
    # "AIM CUELLO ANTENA" and "holo_cuello_antena" must not collide.
    for candidate, entry in slots.items():
        label = slug(entry.get("displayName", ""))
        if label and (key.startswith(label) or label.startswith(key)):
            return candidate
    return None


def read_members(archive: zipfile.ZipFile) -> list[str]:
    names = [
        info.filename for info in archive.infolist()
        if not info.is_dir()
        and info.filename not in IGNORED
        and not any(part in IGNORED for part in info.filename.split("/"))
    ]
    return names


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--zips", type=pathlib.Path, required=True, help="folder with the ZIPs")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    slots = manifest["slots"]

    archives = sorted(p for p in args.zips.iterdir() if p.suffix.lower() == ".zip")
    if not archives:
        raise SystemExit("no ZIP found in " + str(args.zips))

    planned: list[tuple[str, pathlib.Path, str]] = []
    problems: list[str] = []
    for archive_path in archives:
        slot = match_slot(archive_path.stem, slots)
        if slot is None:
            problems.append(
                "%s: no option matches that name" % archive_path.name)
            continue
        with zipfile.ZipFile(archive_path) as archive:
            names = read_members(archive)
            if len(names) != 1:
                problems.append(
                    "%s: expected one file inside, found %d (%s)"
                    % (archive_path.name, len(names), ", ".join(names)))
                continue
            member = names[0]
            target = PAYLOAD / slots[slot]["file"]
            planned.append((slot, target, member))

    if problems:
        print("Nothing was changed:")
        for problem in problems:
            print("  - " + problem)
        print()
        print("Valid option names:")
        for slot in sorted(slots):
            print("  %-18s %s" % (slot, slots[slot].get("displayName", "")))
        raise SystemExit(1)

    for slot, target, member in planned:
        source = None
        for archive_path in archives:
            if match_slot(archive_path.stem, slots) != slot:
                continue
            with zipfile.ZipFile(archive_path) as archive:
                if member in read_members(archive):
                    source = archive.read(member)
            break
        if source is None:
            raise SystemExit("cannot read the file of " + slot)
        digest = hashlib.sha256(source).hexdigest()
        magic = source[:8]
        print("%-18s %-34s %9d bytes  %s%s"
              % (slot, target.name, len(source), digest[:16],
                 "  [UnityFS]" if magic == b"UnityFS\x00" else ""))
        if args.dry_run:
            continue
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(source)
        slots[slot]["sha256"] = digest
        slots[slot]["size_bytes"] = len(source)

    if args.dry_run:
        print("\n[dry-run] nothing written")
        return

    MANIFEST.write_text(
        json.dumps(manifest, indent=2, ensure_ascii=False, sort_keys=True) + "\n",
        encoding="utf-8",
    )
    print("\nUpdated %d option(s) in %s" % (len(planned), MANIFEST))


if __name__ == "__main__":
    main()
