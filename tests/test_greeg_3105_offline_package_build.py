from __future__ import annotations

import base64
import json
import plistlib
import tempfile
import unittest
import uuid
from pathlib import Path

from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat
from scripts.prepare_greeg_3105_offline_build import MAGIC, SLOTS, prepare


class OfflinePackageBuildTests(unittest.TestCase):
    def test_encrypts_17_plaintext_sources_then_removes_them(self):
        key = bytes(range(32))
        key_b64 = base64.b64encode(key).decode("ascii")
        signing_seed = bytes(range(32, 64))
        signing_seed_b64 = base64.b64encode(signing_seed).decode("ascii")
        aes = AESGCM(key)
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / "private_packages_3105"
            source.mkdir()
            swift_dir = root / "ThreeOneOSFive"
            swift_dir.mkdir()
            (swift_dir / "DRTBundledPatchService.swift").write_text(
                'static let manifestPublicKeyBase64 = "BUILD_GENERATED_ED25519_PUBLIC_KEY"'
            )
            originals = {}
            for slot, filename in SLOTS.items():
                envelope = {
                    "packageID": str(uuid.uuid4()),
                    "schemaVersion": 3,
                    "isPasswordProtected": False,
                }
                plaintext = b"3105PATCH\0" + plistlib.dumps(
                    envelope, fmt=plistlib.FMT_BINARY
                )
                originals[slot] = plaintext
                (source / filename).write_bytes(plaintext)

            self.assertEqual(prepare(root, key_b64, signing_seed_b64, disposable=True), 17)
            output = root / "ThreeOneOSFive" / "ProtectedPackages"
            signed = json.loads((output / "manifest.json").read_text())
            payload = base64.b64decode(signed["signed_payload"])
            signature = base64.b64decode(signed["signature"])
            signing_key = Ed25519PrivateKey.from_private_bytes(signing_seed)
            signing_key.public_key().verify(signature, payload)
            with self.assertRaises(Exception):
                signing_key.public_key().verify(signature, payload + b"tampered")
            manifest = json.loads(payload)
            self.assertEqual(manifest["app_id"], "3105")
            self.assertEqual(len(manifest["packages"]), 17)
            swift_source = (root / "ThreeOneOSFive" / "DRTBundledPatchService.swift").read_text()
            public_b64 = base64.b64encode(signing_key.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)).decode()
            self.assertIn(public_b64, swift_source)
            self.assertFalse(source.exists())
            self.assertFalse(list(root.rglob("*.3105")))
            self.assertEqual(len(list(output.glob("*.3105.enc"))), 17)

            for slot, entry in manifest["packages"].items():
                raw = (output / (entry["resource"] + ".enc")).read_bytes()
                self.assertTrue(raw.startswith(MAGIC))
                nonce = raw[len(MAGIC):len(MAGIC) + 12]
                sealed = raw[len(MAGIC) + 12:]
                plaintext = aes.decrypt(
                    nonce, sealed, f"ITUNES-STORE|3105|{slot}|1".encode()
                )
                self.assertEqual(plaintext, originals[slot])

    def test_rejects_wrong_key_length_and_non_ephemeral_checkout(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            with self.assertRaises(ValueError):
                prepare(root, base64.b64encode(b"short").decode(), base64.b64encode(bytes(32)).decode(), disposable=True)
            with self.assertRaises(ValueError):
                prepare(root, base64.b64encode(bytes(32)).decode(), base64.b64encode(bytes(32)).decode(), disposable=False)


if __name__ == "__main__":
    unittest.main()
