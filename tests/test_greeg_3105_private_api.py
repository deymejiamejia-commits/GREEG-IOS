from __future__ import annotations

import hashlib
import json
import os
import tempfile
import unittest

import httpx
from pathlib import Path

from fastapi.testclient import TestClient
from services.greeg_3105_private.main import app, authorize


class Private3105APITests(unittest.TestCase):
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
        app.dependency_overrides[authorize] = lambda: {"valid": True}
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
        self.assertEqual(response.content, self.raw)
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
        # Mirror the canonical private-bridge catalog: 18 required entries.
        names = CATALOG_REQUIRED_SLOTS | CATALOG_OPTIONAL_SLOTS
        assert len(names) == 18
        document = {
            "version": 2, "app_id": "3105", "slots": {
                slot: {
                    "packageID": "00000000-0000-4000-8000-000000000001",
                    "sha256": "a" * 64
                } for slot in names
            }
        }
        with patch("services.greeg_3105_private.main.download_private",
                   return_value=json.dumps(document).encode("utf-8")):
            result = self.client.post("/api/v1/catalog", json={
                "key":"TEST", "device_id":"test-device", "app_id":"3105"
            })
        self.assertEqual(result.status_code, 200)
        self.assertEqual(len(result.json()["slots"]), 18)
        self.assertIn("no-store", result.headers.get("cache-control", ""))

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
        self.assertEqual(response.content, self.raw)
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
