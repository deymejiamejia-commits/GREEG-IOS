#!/usr/bin/env python3
"""Stage a private v2 metadata catalog, including inactive legacy receipt IDs.

This is a migration-only server build step. Neither these IDs nor their hashes
will be copied into the compiled IPA or back into client resource files.
"""
from __future__ import annotations

import hashlib
import json
import re
from pathlib import Path

from scripts.migrate_private_catalog import parse_catalog, SWIFT, APP_ID
from services.greeg_3105_private.bridge import signed_request, download_private

LEGACY = ("morado", "celeste", "mia", "scarface", "cartas")


def migrate(root: Path) -> int:
    source = (root / SWIFT).read_text(encoding="utf-8")
    package = source.split("    var packageID: UUID {", 1)[1].split("    var bundledSHA256: String {", 1)[0]
    checksum = source.split("    var bundledSHA256: String {", 1)[1].split("\nenum DRTBundledPatchError:", 1)[0]
    # The last fallback match is the legacy identity; primary active slots
    # come from the independently verified v1 private catalog.
    identities = dict(re.findall(
        r'case\s+\.(\w+):\s*return UUID\(uuidString:\s*"([0-9A-Fa-f-]{36})"\)',
        package
    ))
    digests = dict(re.findall(
        r'case\s+\.(\w+):\s*return\s+"([a-f0-9]{64})"', checksum
    ))
    verified = parse_catalog(root)
    slots = verified["slots"]
    for slot in LEGACY:
        if slot not in identities or slot not in digests:
            raise ValueError("Legacy receipt metadata is missing.")
        slots[slot] = {"packageID":identities[slot],"sha256":digests[slot]}
    if len(slots) != 19:
        raise ValueError("Unexpected private catalog size.")
    payload = json.dumps(
        {"version":2,"app_id":APP_ID,"slots":slots},
        sort_keys=True,separators=(",",":")
    ).encode("utf-8")
    digest = hashlib.sha256(payload).hexdigest()
    response = signed_request(APP_ID,"catalog_metadata_v2","upload",data=payload,sha256=digest)
    if response.json().get("sha256") != digest:
        raise ValueError("Private metadata upload was not verified.")
    if download_private(APP_ID,"catalog_metadata_v2") != payload:
        raise ValueError("Private metadata round-trip failed.")
    print(f"Private metadata v2 verified for app {APP_ID}: {len(slots)} slots.")
    return len(slots)


if __name__ == "__main__":
    migrate(Path("."))
