#!/usr/bin/env python3
"""Ingest patch ZIPs into the local payload of the ITUNES 27.3 app.

Two shapes are accepted.

Flat: one ZIP per option. The name of the ZIP is the option (the slot key
`holo_neblusa` or the label "HOLO NEBLUSA") and the ZIP holds one file: the
asset bundle, with no .3105 wrapper.

Structured: one ZIP with a folder per option, each holding
    ARCHIVO_DEL_JUEGO/...   the file to write in the game, in its exact route
    CONTENIDO_INTERNO/...   the same bundle unpacked (CAB-*)
    PAQUETE_3105/...        the original .3105 package
Here the option is resolved with the package UUID inside the .3105 envelope,
not with the name of the folder: the original upload names label the standard
variant "SIN ANTENA" and the antenna variant without that suffix, so the name
alone points at the wrong option.

The manifest decides where a file goes; the ZIP only decides what it contains.
The routes never change.

Usage:
    python3 scripts/ingest_patch_zips.py --zips ./incoming --dry-run
    python3 scripts/ingest_patch_zips.py --zips ./incoming
"""
from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import plistlib
import sys
import unicodedata
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
PAYLOAD = ROOT / "ITUNES273Patches"
MANIFEST = PAYLOAD / "catalog.json"
MAGIC = b"3105PATCH\x00"

IGNORED = {"__MACOSX", ".DS_Store", "Thumbs.db"}


def slug(value: str) -> str:
    text = unicodedata.normalize("NFKD", value).encode("ascii", "ignore").decode("ascii")
    out = ["_" if not ch.isalnum() else ch for ch in text.lower()]
    while "__" in "".join(out):
        out = "".join(out).replace("__", "_")
    return "".join(out).strip("_")


def match_label(stem: str, slots: dict) -> str | None:
    key = slug(stem)
    if key in slots:
        return key
    for candidate, entry in slots.items():
        label = slug(entry.get("displayName", ""))
        if label and key == label:
            return candidate
    return None


def package_id(raw: bytes) -> str | None:
    """The UUID of a 3105 envelope, read without decrypting it."""
    if not raw.startswith(MAGIC):
        return None
    try:
        envelope = plistlib.loads(raw[len(MAGIC):])
    except Exception:  # noqa: BLE001 - a damaged package is simply not a source
        return None
    value = envelope.get("packageID")
    return str(value).lower() if value else None


def members(archive: zipfile.ZipFile) -> list[str]:
    return [
        info.filename for info in archive.infolist()
        if not info.is_dir()
        and info.filename not in IGNORED
        and not any(part in IGNORED for part in info.filename.split("/"))
    ]


def plan_flat(archive: zipfile.ZipFile, slots: dict, source: pathlib.Path):
    """One ZIP, one option."""
    names = members(archive)
    if len(names) != 1:
        return None, ["%s: expected one file inside, found %d" % (source.name, len(names))]
    slot = match_label(source.stem, slots)
    if slot is None:
        return None, ["%s: no option matches that name" % source.name]
    return [(slot, names[0])], []


def plan_structured(archive: zipfile.ZipFile, slots: dict, source: pathlib.Path):
    """One folder per option, resolved with the package UUID."""
    by_package = {entry["packageID"]: slot for slot, entry in slots.items()}
    planned = []
    problems = []
    for folder in sorted({name.split("/")[0] for name in members(archive)}):
        names = [n for n in members(archive) if n.split("/")[0] == folder]
        game = [n for n in names if "/ARCHIVO_DEL_JUEGO/" in n]
        packages = [n for n in names if "/PAQUETE_3105/" in n]
        if not game:
            continue
        if len(game) != 1:
            problems.append("%s/%s: expected one game file, found %d" % (source.name, folder, len(game)))
            continue
        if not packages:
            slot = match_label(folder, slots)
            if slot is None:
                problems.append("%s/%s: no option matches that name" % (source.name, folder))
                continue
            planned.append((slot, game[0]))
            continue
        raw = archive.read(packages[0])
        uuid = package_id(raw)
        slot = by_package.get(uuid) if uuid else None
        if slot is None:
            problems.append("%s/%s: package %s does not match any option" % (source.name, folder, uuid))
            continue
        planned.append((slot, game[0]))
    if not planned and not problems:
        problems.append("%s: no option folder found" % source.name)
    return planned, problems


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

    planned = []
    problems = []
    for path in archives:
        with zipfile.ZipFile(path) as archive:
            if any("/ARCHIVO_DEL_JUEGO/" in name for name in members(archive)):
                found, issues = plan_structured(archive, slots, path)
            else:
                found, issues = plan_flat(archive, slots, path)
        planned.extend(found)
        problems.extend(issues)

    if problems:
        print("Nothing was changed:")
        for problem in problems:
            print("  - " + problem)
        print()
        print("Valid option names:")
        for slot in sorted(slots):
            print("  %-18s %s" % (slot, slots[slot].get("displayName", "")))
        raise SystemExit(1)

    seen = set()
    for slot, member in planned:
        if slot in seen:
            problems.append("option %s appears twice" % slot)
        seen.add(slot)

    for slot, member in planned:
        source = None
        for path in archives:
            with zipfile.ZipFile(path) as archive:
                if member in members(archive):
                    source = archive.read(member)
                    break
        if source is None:
            raise SystemExit("cannot read the file of " + slot)
        digest = hashlib.sha256(source).hexdigest()
        current = slots[slot]["sha256"]
        mark = "igual" if digest == current else "cambia"
        print("%-18s %9d bytes  %s  %s" % (slot, len(source), digest[:16], mark))
        if args.dry_run:
            continue
        target = PAYLOAD / slots[slot]["file"]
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
