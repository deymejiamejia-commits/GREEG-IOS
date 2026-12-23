"""Verify ANTENA and NORMAL contents from Render are independently authenticated."""
import hashlib
import plistlib
import unittest
import uuid
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from services.greeg_3105_private.package_validation import (
    PackageEnvelopeError, inspect_unprotected_replacement, validate_antenna_variant,
    resolve_render_slot_sources, logical_render_catalog,
)

def make_package(identifier, replacement, relative="Documents/contentcache/Compulsory/ios/gameassetbundles/avatar", project_name="AIM HEAD"):
    key = bytes(range(32))
    name = str(uuid.UUID(identifier)).upper()
    rule = {
        "id": str(uuid.uuid4()).upper(),
        "bundleID": "com.dts.freefireth",
        "relativePath": relative,
        "replacementData": replacement,
        "replacementFilename": "avatar",
    }
    payload = {"project": {"id": name, "rules": [rule], "name": project_name}}
    aad = f"3105PATCH/v3/payload/{name}".encode()
    nonce = bytes(range(12))
    sealed = nonce + AESGCM(key).encrypt(nonce, plistlib.dumps(payload, fmt=plistlib.FMT_BINARY), aad)
    envelope = {
        "packageID": name,
        "schemaVersion": 3,
        "isPasswordProtected": False,
        "keyFingerprint": hashlib.sha256(key).digest(),
        "publicContentKey": key,
        "encryptedPayload": sealed,
    }
    return b"3105PATCH" + bytes([0]) + plistlib.dumps(envelope, fmt=plistlib.FMT_BINARY)


class RenderAntennaPackageIntegrityTests(unittest.TestCase):
    def setUp(self):
        self.normal_id = "11111111-1111-4111-8111-111111111111"
        self.antenna_id = "22222222-2222-4222-8222-222222222222"
        self.normal = make_package(self.normal_id, b"normal replacement")
        self.antenna = make_package(self.antenna_id, b"antenna replacement")
        self.catalog = {"slots": {
            "head": {"packageID": self.normal_id, "sha256": hashlib.sha256(self.normal).hexdigest()},
            "head_antena": {"packageID": self.antenna_id, "sha256": hashlib.sha256(self.antenna).hexdigest()},
        }}

    def check(self, data, loader=None):
        return validate_antenna_variant(
            "3105", "head_antena", data, self.catalog,
            loader or (lambda app_id, slot, sha: self.normal),
        )

    def test_distinct_antenna_content_can_share_target_path(self):
        self.assertIsNone(self.check(self.antenna))

    def test_identical_payload_rejected_even_with_different_package_uuid(self):
        duplicate = make_package(self.antenna_id, b"normal replacement")
        with self.assertRaisesRegex(PackageEnvelopeError, "matches normal"):
            self.check(duplicate)

    def test_different_target_accepted(self):
        different_path = make_package(
            self.antenna_id, b"normal replacement", relative="Documents/antenna/avatar",
        )
        self.assertIsNone(self.check(different_path))

    def test_catalog_identity_collision_rejected(self):
        self.catalog["slots"]["head_antena"]["packageID"] = self.normal_id
        with self.assertRaisesRegex(PackageEnvelopeError, "shares normal"):
            self.check(self.antenna)

    def test_corrupted_envelope_rejected(self):
        corrupted = bytearray(self.antenna)
        corrupted[-20] ^= 1
        with self.assertRaises(PackageEnvelopeError):
            inspect_unprotected_replacement(bytes(corrupted), self.antenna_id)

    def test_missing_render_normal_package_rejected(self):
        def missing(_app_id, _slot, _sha):
            raise FileNotFoundError("No Render package")
        with self.assertRaises(FileNotFoundError):
            self.check(self.antenna, loader=missing)



class RenderLogicalPathMappingTests(unittest.TestCase):
    def test_swapped_source_rebinds_both_catalog_and_delivery(self):
        # The real Render audit found the authenticated labels reversed:
        # *_antena stored SIN ANTENA, normal names stored the antenna data.
        normal_id = "11111111-1111-4111-8111-111111111111"
        antenna_id = "22222222-2222-4222-8222-222222222222"
        catalog = {"slots": {}}
        objects = {}
        pairs = (
            ("head_antena", "head"),
            ("neck_antena", "neck"),
            ("body_antena", "chest"),
            ("drag_antena", "drag"),
        )
        for i, (antenna, normal) in enumerate(pairs):
            n_id = str(uuid.UUID(int=i + 100))
            a_id = str(uuid.UUID(int=i + 200))
            # The upload at the ANTENA filename carries the NORMAL content.
            normal_bytes = make_package(a_id, b"normal" + bytes([i]), project_name="AIM HEAD SIN ANTENA")
            antenna_bytes = make_package(n_id, b"antenna" + bytes([i]), project_name="AIM HEAD")
            objects[antenna] = normal_bytes
            objects[normal] = antenna_bytes
            catalog["slots"][antenna] = {
                "packageID": a_id, "sha256": hashlib.sha256(normal_bytes).hexdigest()
            }
            catalog["slots"][normal] = {
                "packageID": n_id, "sha256": hashlib.sha256(antenna_bytes).hexdigest()
            }
        # Make labels explicit, keeping the encrypted project payload valid.
        # The per-pair classifier is exercised with the real native format.
        source = resolve_render_slot_sources(
            "3105", catalog,
            lambda app_id, slot, digest: objects[slot],
        )
        self.assertEqual(len(source), 8)
        logical = logical_render_catalog(catalog, source)
        for antenna, normal in pairs:
            self.assertEqual(source[antenna], normal)
            self.assertEqual(source[normal], antenna)
            self.assertEqual(
                logical["slots"][antenna]["sha256"],
                hashlib.sha256(objects[normal]).hexdigest(),
            )
            self.assertEqual(
                logical["slots"][normal]["sha256"],
                hashlib.sha256(objects[antenna]).hexdigest(),
            )


    def test_unrelated_hologram_does_not_validate_antenna_pairs(self):
        normal_id = "11111111-1111-4111-8111-111111111111"
        antenna_id = "22222222-2222-4222-8222-222222222222"
        catalog = {"slots": {
            "head": {"packageID": normal_id, "sha256": "a" * 64},
            "head_antena": {"packageID": antenna_id, "sha256": "b" * 64},
        }}

        def forbidden_loader(_app_id, _slot, _digest):
            raise AssertionError("Unrelated hologram request inspected an aim pair")

        source = resolve_render_slot_sources(
            "3105", catalog, forbidden_loader, requested_slot="holo_hallowen",
        )
        self.assertEqual(source, {})


if __name__ == "__main__":
    unittest.main()
