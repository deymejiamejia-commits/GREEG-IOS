from __future__ import annotations

import hashlib
import json
import os
import tempfile
import unittest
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
        self.manifest = self.root / "manifest.json"
        self.manifest.write_text(json.dumps({"slots": {
            "head": {"file": "head.3105", "sha256": hashlib.sha256(self.raw).hexdigest()}
        }}))
        self.previous = {k: os.environ.get(k) for k in (
            "GREEG_3105_PATCH_DIRECTORY", "GREEG_3105_PATCH_MANIFEST", "VM_PRIVATE_STORAGE_BACKEND", "VM_TEST_LOCAL_PATCHES", "VM_DISTRIBUTED_QUOTA_ENABLED", "VM_SECURITY_AUDIT_ENABLED", "VM_SECURITY_LOCKDOWN"
        )}
        os.environ["GREEG_3105_PATCH_DIRECTORY"] = str(self.root)
        os.environ["GREEG_3105_PATCH_MANIFEST"] = str(self.manifest)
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

    def test_fps144_is_a_separately_authorized_private_slot(self) -> None:
        payload = b"3105PATCH\x00fps144"
        (self.root / "fps144.3105").write_bytes(payload)
        self.manifest.write_text(json.dumps({"slots": {
            "fps144": {"file": "fps144.3105", "sha256": hashlib.sha256(payload).hexdigest()}
        }}))
        response = self.fetch("fps144")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.content, payload)

    def test_unknown_slot_rejected(self) -> None:
        self.assertEqual(self.fetch("missing").status_code, 404)

    def test_modified_package_rejected(self) -> None:
        (self.root / "head.3105").write_bytes(b"modified")
        self.assertEqual(self.fetch("head").status_code, 503)

    def test_authorized_catalog_loads_verified_private_v2(self) -> None:
        from unittest.mock import patch
        from services.greeg_3105_private.main import SUPPORTED_SLOTS, LEGACY_RECEIPT_SLOTS
        os.environ["VM_PRIVATE_STORAGE_BACKEND"] = "bridge"
        names = SUPPORTED_SLOTS | LEGACY_RECEIPT_SLOTS
        assert len(names) == 22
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
        self.assertEqual(len(result.json()["slots"]), 22)
        self.assertIn("fps144", result.json()["slots"])
        self.assertIn("no-store", result.headers.get("cache-control", ""))

    def test_legacy_catalog_without_optional_fps_slot_remains_accepted(self) -> None:
        from unittest.mock import patch
        from services.greeg_3105_private.main import SUPPORTED_SLOTS, LEGACY_RECEIPT_SLOTS
        os.environ["VM_PRIVATE_STORAGE_BACKEND"] = "bridge"
        names = (SUPPORTED_SLOTS | LEGACY_RECEIPT_SLOTS) - {"fps144"}
        document = {"version": 2, "app_id": "3105", "slots": {
            slot: {"packageID": "00000000-0000-4000-8000-000000000001", "sha256": "a" * 64}
            for slot in names
        }}
        with patch("services.greeg_3105_private.main.download_private",
                   return_value=json.dumps(document).encode("utf-8")):
            result = self.client.post("/api/v1/catalog", json={
                "key": "TEST", "device_id": "test-device", "app_id": "3105"
            })
        self.assertEqual(result.status_code, 200)
        self.assertNotIn("fps144", result.json()["slots"])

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

    def test_invalid_app_id(self) -> None:
        response = self.client.post("/api/v1/patches/head", json={
            "key": "TEST-KEY", "device_id": "test-3105", "app_id": "3106"
        })
        self.assertEqual(response.status_code, 422)


if __name__ == "__main__":
    unittest.main()
