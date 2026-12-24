"""Merge of the catalog that is stored on disk with the pinned source.

The private service publishes one catalog per app. The catalog is written
when the packages are seeded from a pinned commit of the repository, but the
repository does not host every package of the profile: the rest were
uploaded directly to the service and are stored on its disk.

This module holds the merge as pure logic so it can be reasoned about and
tested without the web stack. Nothing here touches the network or the disk.
"""
from __future__ import annotations

import re
from typing import Callable, Iterable, Mapping

PACKAGE_ID_PATTERN = re.compile(r"[0-9a-fA-F-]{36}")
DIGEST_PATTERN = re.compile(r"[a-f0-9]{64}")

SlotEntry = dict[str, object]
PackageOnDisk = Callable[[str, str], bool]

# The display metadata of every option the service publishes. The client
# only lists an option when the catalog carries its name and its category,
# so a catalog that is rebuilt from the packages alone would come back
# without a single option to show.
SLOT_METADATA: dict[str, dict[str, object]] = {
    "head": {"displayName": "AIM CABEZA", "category": "control"},
    "neck": {"displayName": "AIM CUELLO", "category": "control"},
    "chest": {"displayName": "AIM PECHO", "category": "control"},
    "drag": {"displayName": "AIM DRAG", "category": "control"},
    "head_antena": {"displayName": "AIM CABEZA ANTENA", "category": "control"},
    "neck_antena": {"displayName": "AIM CUELLO ANTENA", "category": "control"},
    "body_antena": {"displayName": "AIM PECHO ANTENA", "category": "control"},
    "drag_antena": {"displayName": "AIM DRAG ANTENA", "category": "control"},
    "holo_relieve": {"displayName": "HOLO RELIEVE", "category": "hologram"},
    "holo_neblusa": {"displayName": "HOLO NEBLUSA", "category": "hologram"},
    "holo_tocino": {"displayName": "HOLO TOCINO", "category": "hologram"},
    "holo_marihuana": {"displayName": "HOLO MARIHUANA", "category": "hologram"},
    "holo_fantasmas": {"displayName": "HOLO FANTASMA", "category": "hologram"},
    "holo_electrico": {"displayName": "HOLO ELECTRICO", "category": "hologram"},
    "holo_calavera": {"displayName": "HOLO CALAVERA", "category": "hologram"},
    "holo_fuego": {"displayName": "HOLO FUEGO", "category": "hologram"},
    "holo_hallowen": {"displayName": "HOLO HALLOWEN", "category": "hologram"},
    "holo_sangre": {"displayName": "HOLO SANGRE", "category": "hologram"},
    "holo_verde": {"displayName": "HOLO VERDE", "category": "hologram"},
    "holo_plasmatic": {"displayName": "HOLO PLASMATIC", "category": "hologram"},
}

# The identity of a package is never taken from the metadata of the
# catalog: it is always the one that was verified with the bytes.
IDENTITY_FIELDS = ("packageID", "sha256")


def valid_slot_entry(entry: object) -> dict[str, str] | None:
    """Return the identity of a stored entry when it is well formed.

    A malformed entry carries no verifiable identity, so it can never be
    published. It is discarded instead of failing the whole catalog.
    """
    if not isinstance(entry, Mapping):
        return None
    package_id = str(entry.get("packageID", ""))
    digest = str(entry.get("sha256", ""))
    if PACKAGE_ID_PATTERN.fullmatch(package_id) is None:
        return None
    if DIGEST_PATTERN.fullmatch(digest) is None:
        return None
    return {"packageID": package_id, "sha256": digest}


def slot_metadata(slot: str, stored_slots: Mapping[str, object]) -> dict[str, object]:
    """The display metadata of an option.

    The metadata that was uploaded with the option wins over the default of
    the server, so a rebuild never renames or hides an option.
    """
    metadata: dict[str, object] = dict(SLOT_METADATA.get(slot, {}))
    stored = stored_slots.get(slot)
    if isinstance(stored, Mapping):
        for key, value in stored.items():
            if key in IDENTITY_FIELDS:
                continue
            metadata[key] = value
    metadata.setdefault("enabled", True)
    metadata.setdefault("deleted", False)
    metadata.setdefault("generation", 1)
    return metadata


def merge_seed_catalog(
    verified: Mapping[str, Mapping[str, object]],
    stored_slots: Mapping[str, object],
    required_slots: Iterable[str],
    package_on_disk: PackageOnDisk,
    source_details: Mapping[str, Mapping[str, object]] | None = None,
) -> tuple[dict[str, SlotEntry], list[str]]:
    """Publish the packages of the source and keep the uploaded ones.

    ``verified`` holds the slots that the pinned source carries and that were
    validated byte by byte. ``stored_slots`` is the catalog that is already on
    disk. ``package_on_disk`` tells whether the bytes of an uploaded package
    are still stored, so an option whose package is gone is dropped instead
    of being published with an identity nobody can check.

    ``source_details`` carries what the source knows about the package, like
    the name of the file and its size.

    Returns the merged catalog slots and the required slots that are still
    missing, sorted, so the caller can fail with an actionable message.
    """
    details = source_details or {}
    published: dict[str, SlotEntry] = {}
    for slot, source in verified.items():
        entry = slot_metadata(slot, stored_slots)
        entry["packageID"] = str(source.get("packageID", ""))
        entry["sha256"] = str(source.get("sha256", ""))
        detail = details.get(slot)
        if isinstance(detail, Mapping):
            for key in ("source_filename", "size_bytes"):
                if key in detail:
                    entry[key] = detail[key]
        published[slot] = entry
    for slot, entry in stored_slots.items():
        if slot in published:
            continue
        identity = valid_slot_entry(entry)
        if identity is None:
            continue
        try:
            available = package_on_disk(slot, identity["sha256"])
        except Exception:
            available = False
        if not available:
            continue
        merged = slot_metadata(slot, stored_slots)
        merged.update(identity)
        published[slot] = merged
    missing = sorted(set(required_slots) - set(published))
    return published, missing
