from __future__ import annotations

import base64
import json
import plistlib
import tempfile
import unittest
import uuid
from pathlib import Path

from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from scripts.prepare_greeg_3105_offline_build import MAGIC, SLOTS, prepare


class OfflinePackageBuildTests(unittest.TestCase):
    def test_encrypts_exactly_17_packages_and_removes_plaintext_from_checkout(self):
        key = bytes(range(32))
        key_b64 = base64.b64encode(key).decode("ascii")
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / "private_packages_3105"
            source.mkdir()
            for filename in SLOTS.values():
                envelope = {"packageID": str(uuid.uuid4())}
                (source / filename).write_bytes(
                    b"3105PATCH\\0" + plistlib.dumps(envelope, fmt=plistlib.FMT_BINARY)
                )

            self.assertEqual(prepare(root, key_b64, disposable=True), 17)
            output = root / "ThreeOneOSFive" / "ProtectedPackages"
            manifest = json.loads((output / "manifest.json").read_text())
            self.assertEqual(manifest["app_id"], "3105")
            self.assertEqual(len(manifest["packages"]), 17)
            self.assertFalse(source.exists())
            self.assertEqual(len(list(output.glob("*.3105.enc"))), 17)

            aes = AESGCM(key)
            for slot, entry in manifest["packages"].items():
                raw = (output / (entry["resource"] + ".enc")).read_bytes()
                self.assertTrue(raw.startswith(MAGIC))
                nonce_and_ciphertext = raw[len(MAGIC):]
                plaintext = aes.decrypt(
                    nonce_and_ciphertext[:12],
                    nonce_and_ciphertext[12:],
                    f"ITUNES-STORE|3105|{slot}|1".encode(),
                )
                self.assertTrue(plaintext.startswith(b"3105PATCH\\0"))

    def test_rejects_wrong_key_length_and_non_ephemeral_checkout(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            with self.assertRaises(ValueError):
                prepare(root, base64.b64encode(b"short").decode(), disposable=True)
            with self.assertRaises(ValueError):
                prepare(root, base64.b64encode(bytes(32)).decode(), disposable=False)


if __name__ == "__main__":
    unittest.main()
