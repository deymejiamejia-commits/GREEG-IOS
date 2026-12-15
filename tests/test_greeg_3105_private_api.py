from __future__ import annotations

import base64
import hashlib
import json
import os
import tempfile
import unittest

import httpx
from pathlib import Path

from fastapi.testclient import TestClient
from fastapi import Request
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.x963kdf import X963KDF
from services.greeg_3105_private.main import app, authorize


class Private3105APITests(unittest.TestCase):
    def _claims(self, request: Request, allowed_slots=None) -> dict:
        public = self.device_private_key.public_key().public_bytes(
            serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint
        )
        claims = {
            "valid": True,
            "_device_encryption_public_key_b64": base64.b64encode(public).decode("ascii"),
            "_attestation_key_id": "test-key-id",
            "_attestation_challenge_id": "test-challenge-id",
            "_attestation_path": request.url.path,
        }
        if allowed_slots is not None:
            claims["allowed_slots"] = allowed_slots
        return claims

    def decrypt_response(self, response, device_id: str, slot: str) -> bytes:
        envelope = response.json()
        self.assertEqual(envelope["v"], 1)
        self.assertEqual(envelope["app_id"], "3105")
        self.assertEqual(envelope["device_id"], device_id)
        self.assertEqual(envelope["key_id"], "test-key-id")
        self.assertEqual(envelope["challenge_id"], "test-challenge-id")
        self.assertEqual(envelope["slot"], slot)
        info = "\\n".join([
            "VMSTORE-PATCH-ECDH-V1", "3105", device_id,
            "test-key-id", "test-challenge-id", envelope["path"], slot
        ]).encode("utf-8")
        ephemeral = ec.EllipticCurvePublicKey.from_encoded_point(
            ec.SECP256R1(), base64.b64decode(envelope["ephemeral_public_key_b64"])
        )
        shared = self.device_private_key.exchange(ec.ECDH(), ephemeral)
        salt = base64.b64decode(envelope["salt_b64"])
        key = X963KDF(algorithm=hashes.SHA256(), length=32, sharedinfo=info + salt).derive(shared)
        return AESGCM(key).decrypt(
            base64.b64decode(envelope["nonce_b64"]),
            base64.b64decode(envelope["ciphertext_b64"]),
            info,
        )

    def setUp(self) -> None:
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        self.root = Path(self.folder.name)
        self.raw = b"3105PATCH\x00test"
        (self.root / "head.3105").write_bytes(self.raw)
        manifest = self.root / "manifest.json"
        manifest.write_text(json.dumps({"slots": {
            "head": {"file": "head.3105", "sha256": hashlib.sha256(self.raw).hexdigest()}
        }}))
        self.previous = {k: os.environ.get(k) for k in (
            "GREEG_3105_PATCH_DIRECTORY", "GREEG_3105_PATCH_MANIFEST", "VM_PRIVATE_STORAGE_BACKEND", "VM_TEST_LOCAL_PATCHES", "VM_DISTRIBUTED_QUOTA_ENABLED", "VM_SECURITY_AUDIT_ENABLED", "VM_SECURITY_LOCKDOWN"
        )}
        os.environ["GREEG_3105_PATCH_DIRECTORY"] = str(self.root)
        os.environ["GREEG_3105_PATCH_MANIFEST"] = str(manifest)
        os.environ["VM_PRIVATE_STORAGE_BACKEND"] = "local"
        os.environ["VM_TEST_LOCAL_PATCHES"] = "1"
        os.environ["VM_DISTRIBUTED_QUOTA_ENABLED"] = "0"
        os.environ["VM_SECURITY_AUDIT_ENABLED"] = "0"
        os.environ["VM_SECURITY_LOCKDOWN"] = "0"
        self.device_private_key = ec.generate_private_key(ec.SECP256R1())
        app.dependency_overrides[authorize] = self._claims
        self.client = TestClient(app)

    def tearDown(self) -> None:
        self.client.close()
        app.dependency_overrides.clear()
        for key, value in self.previous.items():
            if value is None:
                os.environ.pop(key, None)
            else:
                os.environ[key] = value

    def fetch(self, slot: str):
        return self.client.post("/api/v1/patches/" + slot, json={
            "key": "TEST-KEY", "device_id": "test-3105", "app_id": "3105"
        })

    def test_openapi_schema_not_public(self) -> None:
        self.assertEqual(self.client.get("/openapi.json").status_code, 404)
        self.assertEqual(self.client.get("/docs").status_code, 404)

    def test_production_rejects_local_package_fallback(self) -> None:
        os.environ["VM_TEST_LOCAL_PATCHES"] = "0"
        response = self.fetch("head")
        self.assertEqual(response.status_code, 503)

    def test_returns_verified_original_with_no_store(self) -> None:
        response = self.fetch("head")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(self.decrypt_response(response, "test-3105", "head"), self.raw)
        self.assertIn("no-store", response.headers["cache-control"])

    def test_slot_entitlement(self) -> None:
        app.dependency_overrides[authorize] = lambda: {
            "valid": True, "allowed_slots": ["neck"]
        }
        self.assertEqual(self.fetch("head").status_code, 403)

    def test_unknown_slot_rejected(self) -> None:
        self.assertEqual(self.fetch("missing").status_code, 404)

    def test_modified_package_rejected(self) -> None:
        (self.root / "head.3105").write_bytes(b"modified")
        self.assertEqual(self.fetch("head").status_code, 503)

    def test_authorized_catalog_loads_verified_private_v2(self) -> None:
        from unittest.mock import patch
        from services.greeg_3105_private.main import (
            CATALOG_REQUIRED_SLOTS, CATALOG_OPTIONAL_SLOTS
        )
        os.environ["VM_PRIVATE_STORAGE_BACKEND"] = "bridge"
        # Mirror the 25 active private-bridge entries; old unknown keys are filtered.
        names = CATALOG_REQUIRED_SLOTS | CATALOG_OPTIONAL_SLOTS
        assert len(names) == 25
        document = {
            "version": 2, "app_id": "3105", "slots": {
                slot: {
                    "packageID": "00000000-0000-4000-8000-000000000001",
                    "sha256": "a" * 64
                } for slot in names
            }
        }
        document["slots"]["retired_option"] = {
            "packageID": "00000000-0000-4000-8000-000000000001",
            "sha256": "b" * 64
        }
        with patch("services.greeg_3105_private.main.download_private",
                   return_value=json.dumps(document).encode("utf-8")):
            result = self.client.post("/api/v1/catalog", json={
                "key":"TEST", "device_id":"test-device", "app_id":"3105"
            })
        self.assertEqual(result.status_code, 200)
        decrypted = json.loads(self.decrypt_response(result, "test-device", "catalog"))
        self.assertEqual(len(decrypted["slots"]), 25)
        self.assertNotIn("retired_option", decrypted["slots"])
        self.assertIn("no-store", result.headers.get("cache-control", ""))

    def test_catalog_allowlist_matches_all_published_slots(self) -> None:
        from services.greeg_3105_private.main import SUPPORTED_SLOTS, CATALOG_REQUIRED_SLOTS
        from scripts.export_greeg_3105_private import SLOTS
        expected = {
            "head", "neck", "chest", "drag",
            "head_antena", "body_antena", "neck_antena", "drag_antena",
            "bubbles", "nexus_logo", "holo_personaje", "pablo",
            "mencho", "holo_morty", "holo_bicho_verde", "holo_gregg",
            "texture_goku", "texture_gordo", "texture_javier_miller",
            "texture_maduro_nike", "texture_maduro_normal", "texture_maduro_preso_2",
            "texture_presidente_el_salvador", "texture_zelika_gordo", "texture_zelika_normal",
        }
        self.assertEqual(SUPPORTED_SLOTS, expected)
        self.assertEqual(CATALOG_REQUIRED_SLOTS, expected)
        self.assertEqual(len(SLOTS), 25)
        self.assertEqual(set(SLOTS), expected)

    def test_private_catalog_rejects_malformed_or_missing_slots(self) -> None:
        from unittest.mock import patch
        os.environ["VM_PRIVATE_STORAGE_BACKEND"] = "bridge"
        invalid = json.dumps({"version":1,"app_id":"3105","slots":{}}).encode()
        with patch("services.greeg_3105_private.main.download_private", return_value=invalid):
            response = self.client.post("/api/v1/catalog", json={
                "key":"TEST", "device_id":"test-device", "app_id":"3105"
            })
        self.assertEqual(response.status_code, 503)

    def test_private_catalog_requires_authorization_and_bridge(self) -> None:
        from unittest.mock import patch
        os.environ["VM_PRIVATE_STORAGE_BACKEND"] = "local"
        response = self.client.post("/api/v1/catalog", json={
            "key":"TEST", "device_id":"test-device", "app_id":"3105"
        })
        self.assertEqual(response.status_code, 503)
        os.environ["VM_PRIVATE_STORAGE_BACKEND"] = "bridge"
        from fastapi import HTTPException
        def deny():
            raise HTTPException(status_code=403, detail="Unauthorized")
        app.dependency_overrides[authorize] = deny
        with patch("services.greeg_3105_private.main.download_private", side_effect=RuntimeError("unreachable")):
            response = self.client.post("/api/v1/catalog", json={
                "key":"TEST", "device_id":"test-device", "app_id":"3105"
            })
        self.assertEqual(response.status_code, 403)

    def test_private_storage_bridge_does_not_depend_on_bundled_files(self) -> None:
        from unittest.mock import patch
        os.environ["VM_PRIVATE_STORAGE_BACKEND"] = "bridge"
        with patch("services.greeg_3105_private.main.download_private", return_value=self.raw) as remote:
            response = self.fetch("head")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(self.decrypt_response(response, "test-3105", "head"), self.raw)
        remote.assert_called_once_with("3105", "head")
        os.environ["VM_PRIVATE_STORAGE_BACKEND"] = "local"

    def test_stale_attestation_key_returns_reenrollment_status(self) -> None:
        from unittest.mock import AsyncMock, patch
        from services.greeg_3105_private import main as private_main

        upstream = httpx.Response(
            403,
            json={"error": "client_key_not_registered"},
            request=httpx.Request("POST", "https://private-bridge.invalid"),
        )
        with patch.object(
            private_main, "authorize",
            new=AsyncMock(return_value={"license_hash": "a" * 64}),
        ), patch.object(
            private_main, "client_attestation_request",
            side_effect=httpx.HTTPStatusError(
                "client key is not registered",
                request=upstream.request,
                response=upstream,
            ),
        ):
            response = self.client.post("/api/v1/attestation/challenge", json={
                "key": "TEST-KEY",
                "device_id": "test-3105",
                "app_id": "3105",
                "purpose": "request",
                "request_scope": "/api/v1/catalog",
                "key_id": "stale-client-key-id",
            })
        self.assertEqual(response.status_code, 409)
        self.assertIn("re-enrolled", response.text)

    def test_invalid_app_id(self) -> None:
        response = self.client.post("/api/v1/patches/head", json={
            "key": "TEST-KEY", "device_id": "test-3105", "app_id": "3106"
        })
        self.assertEqual(response.status_code, 422)


if __name__ == "__main__":
    unittest.main()
