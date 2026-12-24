#!/usr/bin/env python3
"""Build a .3105 hologram package from a Unity asset bundle.

The payload of a hologram package is the Unity asset bundle that replaces the
game shader bundle, so a PNG cannot replace it. Export the bundle from the
Unity project and run this script:

    python3 scripts/build_hologram_package.py --bundle MiHolograma.unity3d \
        --slot holo_electrico --package-name "HOLO ELECTRICO.3105"

It writes the package, checks it with the delivery service's own validator and
registers the slot in the catalog, so the next seed publishes it.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import plistlib
import sys
import uuid

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from services.greeg_3105_private.package_validation import (
    inspect_unprotected_replacement, validate_package_envelope,
)

MAGIC = b"3105PATCH\x00"
SERVER = ROOT / "services" / "greeg_3105_private" / "main.py"


def read_template(path: pathlib.Path):
    raw = path.read_bytes()
    envelope = plistlib.loads(raw[len(MAGIC):])
    key = envelope["publicContentKey"]
    package_id = str(envelope["packageID"])
    aad = ("3105PATCH/v%d/payload/%s" % (envelope["schemaVersion"], package_id)).encode("utf-8")
    sealed = envelope["encryptedPayload"]
    payload = plistlib.loads(AESGCM(key).decrypt(sealed[:12], sealed[12:], aad))
    return envelope, payload, package_id


def build(bundle: bytes, template: pathlib.Path, package_id: str) -> bytes:
    _, payload, _ = read_template(template)
    project = payload["project"]
    project["id"] = package_id
    rule = project["rules"][0]
    rule["id"] = str(uuid.uuid4()).upper()
    rule["replacementData"] = bundle

    key = hashlib.sha256(bundle + package_id.encode("utf-8")).digest()[:32]
    aad = ("3105PATCH/v2/payload/%s" % package_id).encode("utf-8")
    nonce = bytes(range(12))
    sealed = AESGCM(key).encrypt(nonce, plistlib.dumps(payload, fmt=plistlib.FMT_BINARY), aad)
    envelope = {
        "schemaVersion": 2,
        "packageID": package_id,
        "isPasswordProtected": False,
        "publicContentKey": key,
        "keyFingerprint": hashlib.sha256(key).digest(),
        "encryptedPayload": nonce + sealed,
    }
    return MAGIC + plistlib.dumps(envelope, fmt=plistlib.FMT_BINARY)


def register_slot(slot: str, package_name: str, server: pathlib.Path) -> bool:
    """Add the slot to the catalog seed of the delivery service."""
    text = server.read_text(encoding="utf-8")
    entry = '        "%s": "%s",\n' % (slot, package_name)
    if entry in text:
        return False
    anchor = '        "holo_relieve": "HOLO RELIEVE.3105",\n'
    if anchor not in text:
        raise SystemExit("no se encontro el anchor del catalogo en %s" % server)
    text = text.replace(anchor, anchor + entry, 1)

    slots_anchor = 'THREE_HOLOGRAM_SLOTS = frozenset({'
    if slots_anchor in text:
        start = text.index(slots_anchor)
        end = text.index("})", start)
        block = text[start:end]
        if ('"%s"' % slot) not in block:
            first = block.index('"')
            block = block[:first] + '"%s", ' % slot + block[first:]
            text = text[:start] + block + text[end:]
    server.write_text(text, encoding="utf-8")
    return True


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--bundle", type=pathlib.Path, required=True,
                        help="Unity asset bundle exported from the project")
    parser.add_argument("--slot", default="holo_electrico")
    parser.add_argument("--package-name", default="HOLO ELECTRICO.3105")
    parser.add_argument("--template", type=pathlib.Path,
                        default=ROOT / "private_packages_3105" / "HOLO PLASMATIC.3105")
    parser.add_argument("--output-dir", type=pathlib.Path,
                        default=ROOT / "private_packages_3105")
    parser.add_argument("--server", type=pathlib.Path, default=SERVER)
    parser.add_argument("--no-register", action="store_true")
    args = parser.parse_args()

    bundle = args.bundle.read_bytes()
    if not bundle.startswith(b"UnityFS"):
        raise SystemExit("el bundle no es un asset bundle de Unity")

    package_id = str(uuid.uuid4()).upper()
    package = build(bundle, args.template, package_id)

    validate_package_envelope(package, package_id)
    target, relative, digest = inspect_unprotected_replacement(package, package_id)

    args.output_dir.mkdir(parents=True, exist_ok=True)
    output = args.output_dir / args.package_name
    output.write_bytes(package)

    registered = False
    if not args.no_register:
        registered = register_slot(args.slot, args.package_name, args.server)

    print(json.dumps({
        "status": "HOLOGRAM_PACKAGE_BUILT",
        "output": str(output),
        "size": len(package),
        "sha256": hashlib.sha256(package).hexdigest(),
        "package_id": package_id,
        "target_bundle": target,
        "target_path": relative,
        "replacement_sha256": digest,
        "slot_registered": registered,
    }, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
