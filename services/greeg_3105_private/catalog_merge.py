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

SlotEntry = dict[str, str]
PackageOnDisk = Callable[[str, str], bool]


def valid_slot_entry(entry: object) -> SlotEntry | None:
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


def merge_seed_catalog(
    verified: Mapping[str, SlotEntry],
    stored_slots: Mapping[str, object],
    required_slots: Iterable[str],
    package_on_disk: PackageOnDisk,
) -> tuple[dict[str, SlotEntry], list[str]]:
    """Publish the packages of the source and keep the uploaded ones.

    ``verified`` holds the slots that the pinned source carries and that were
    validated byte by byte. ``stored_slots`` is the catalog that is already on
    disk. ``package_on_disk`` tells whether the bytes of an uploaded package
    are still stored, so an option whose package is gone is dropped instead
    of being published with an identity nobody can check.

    Returns the merged catalog slots and the required slots that are still
    missing, sorted, so the caller can fail with an actionable message.
    """
    published: dict[str, SlotEntry] = {
        slot: {"packageID": str(entry.get("packageID", "")),
               "sha256": str(entry.get("sha256", ""))}
        for slot, entry in verified.items()
        if isinstance(entry, Mapping)
    }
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
        published[slot] = identity
    missing = sorted(set(required_slots) - set(published))
    return published, missing
