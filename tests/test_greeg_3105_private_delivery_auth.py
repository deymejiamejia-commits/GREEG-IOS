"""The private delivery API must fail closed before touching private Storage."""
import os
import unittest
from unittest.mock import patch

import httpx

from services.greeg_3105_private import main


class DeniedValidator:
    async def __aenter__(self):
        return self

    async def __aexit__(self, exc_type, exc, traceback):
        return False

    async def post(self, url, json, headers=None):
        assert headers is not None
        assert headers.get("Authorization") == "Bearer test-validator-token-3105-ci-secret"
        request = httpx.Request("POST", url)
        return httpx.Response(
            200,
            json={"valid": False, "state": "invalid"},
            request=request,
        )



class RestrictedValidator(DeniedValidator):
    async def post(self, url, json, headers=None):
        assert headers is not None
        assert headers.get("Authorization") == "Bearer test-validator-token-3105-ci-secret"
        request = httpx.Request("POST", url)
        return httpx.Response(
            200,
            json={"valid": True, "allowed_slots": ["neck"]},
            request=request,
        )


class WakingValidator:
    """Simulate a Render Free service returning 503 while it starts."""
    def __init__(self):
        self.calls = 0

    async def __aenter__(self):
        return self

    async def __aexit__(self, exc_type, exc, traceback):
        return False

    async def post(self, url, json, headers=None):
        self.calls += 1
        assert headers is not None
        assert headers.get("Authorization") == "Bearer test-validator-token-3105-ci-secret"
        request = httpx.Request("POST", url)
        if self.calls < 5:
            return httpx.Response(503, json={"error": "waking"}, request=request)
        return httpx.Response(200, json={"valid": True, "state": "active"}, request=request)

class PrivateDeliveryAuthorizationTests(unittest.IsolatedAsyncioTestCase):
    async def test_invalid_license_gets_no_catalog_or_package_bytes(self):
        transport = httpx.ASGITransport(app=main.app)
        client = httpx.AsyncClient(transport=transport, base_url="http://testserver")
        self.addAsyncCleanup(client.aclose)

        env = {
            "GREEG_3105_LICENSE_VALIDATE_URL": "https://validator.example/api/validate",
            "GREEG_3105_LICENSE_VALIDATOR_TOKEN": "test-validator-token-3105-ci-secret",
            "VM_PRIVATE_STORAGE_BACKEND": "bridge",
            "VM_SECURITY_LOCKDOWN": "0",
            "VM_SECURITY_AUDIT_ENABLED": "0",
            "VM_DISTRIBUTED_QUOTA_ENABLED": "0",
        }
        with patch.dict(os.environ, env):
            with patch.object(main.httpx, "AsyncClient", return_value=DeniedValidator()):
                with patch.object(main, "download_private") as private_download:
                    payload = {
                        "key": "invalid-test-key",
                        "device_id": "test-device",
                        "app_id": "3105",
                    }
                    validation = await client.post("/api/v1/validate", json=payload)
                    catalog = await client.post("/api/v1/catalog", json=payload)
                    package = await client.post("/api/v1/patches/head", json=payload)

        self.assertEqual(validation.status_code, 200)
        self.assertFalse(validation.json()["valid"])
        self.assertNotIn(b'"slots"', validation.content)
        self.assertEqual(catalog.status_code, 403)
        self.assertEqual(package.status_code, 403)
        self.assertNotIn(b'"slots"', catalog.content)
        self.assertNotIn(b'packageID', catalog.content)
        self.assertEqual(private_download.call_count, 0)

    async def test_valid_license_proxy_returns_access_status_without_package_data(self):
        transport = httpx.ASGITransport(app=main.app)
        client = httpx.AsyncClient(transport=transport, base_url="http://testserver")
        self.addAsyncCleanup(client.aclose)
        env = {
            "GREEG_3105_LICENSE_VALIDATE_URL": "https://validator.example/api/validate",
            "GREEG_3105_LICENSE_VALIDATOR_TOKEN": "test-validator-token-3105-ci-secret",
            "VM_SECURITY_LOCKDOWN": "0",
            "VM_SECURITY_AUDIT_ENABLED": "0",
            "VM_DISTRIBUTED_QUOTA_ENABLED": "0",
        }
        with patch.dict(os.environ, env):
            with patch.object(main.httpx, "AsyncClient", return_value=RestrictedValidator()):
                with patch.object(main, "download_private") as private_download:
                    response = await client.post("/api/v1/validate", json={
                        "key": "valid-test-key", "device_id": "test-device", "app_id": "3105",
                    })
        self.assertEqual(response.status_code, 200)
        self.assertTrue(response.json()["valid"])
        self.assertEqual(response.json()["state"], "active")
        self.assertNotIn(b'"slots"', response.content)
        self.assertEqual(private_download.call_count, 0)

    async def test_validator_retries_transient_cold_start_503(self):
        transport = httpx.ASGITransport(app=main.app)
        client = httpx.AsyncClient(transport=transport, base_url="http://testserver")
        self.addAsyncCleanup(client.aclose)
        validator = WakingValidator()

        async def no_sleep(_seconds):
            return None

        env = {
            "GREEG_3105_LICENSE_VALIDATE_URL": "https://validator.example/api/validate",
            "GREEG_3105_LICENSE_VALIDATOR_TOKEN": "test-validator-token-3105-ci-secret",
            "VM_SECURITY_LOCKDOWN": "0",
            "VM_SECURITY_AUDIT_ENABLED": "0",
            "VM_DISTRIBUTED_QUOTA_ENABLED": "0",
        }
        with patch.dict(os.environ, env):
            with patch.object(main.httpx, "AsyncClient", return_value=validator):
                with patch.object(main.asyncio, "sleep", side_effect=no_sleep):
                    response = await client.post("/api/v1/validate", json={
                        "key": "valid-test-key", "device_id": "test-device", "app_id": "3105",
                    })

        self.assertEqual(response.status_code, 200)
        self.assertTrue(response.json()["valid"])
        self.assertEqual(validator.calls, 5)

    async def test_missing_validator_secret_fails_closed(self):
        transport = httpx.ASGITransport(app=main.app)
        client = httpx.AsyncClient(transport=transport, base_url="http://testserver")
        self.addAsyncCleanup(client.aclose)
        with patch.dict(os.environ, {
            "GREEG_3105_LICENSE_VALIDATE_URL": "https://validator.example/api/validate",
            "VM_SECURITY_LOCKDOWN": "0",
        }, clear=True):
            with patch.object(main.httpx, "AsyncClient") as validator_client:
                with patch.object(main, "download_private") as private_download:
                    response = await client.post("/api/v1/catalog", json={
                        "key": "valid-test-key",
                        "device_id": "test-device",
                        "app_id": "3105",
                    })
        self.assertEqual(response.status_code, 503)
        validator_client.assert_not_called()
        self.assertEqual(private_download.call_count, 0)

    async def test_valid_license_cannot_download_unassigned_slot(self):
        transport = httpx.ASGITransport(app=main.app)
        client = httpx.AsyncClient(transport=transport, base_url="http://testserver")
        self.addAsyncCleanup(client.aclose)
        env = {
            "GREEG_3105_LICENSE_VALIDATE_URL": "https://validator.example/api/validate",
            "GREEG_3105_LICENSE_VALIDATOR_TOKEN": "test-validator-token-3105-ci-secret",
            "VM_PRIVATE_STORAGE_BACKEND": "bridge",
            "VM_SECURITY_LOCKDOWN": "0",
            "VM_SECURITY_AUDIT_ENABLED": "0",
            "VM_DISTRIBUTED_QUOTA_ENABLED": "0",
        }
        with patch.dict(os.environ, env):
            with patch.object(main.httpx, "AsyncClient", return_value=RestrictedValidator()):
                with patch.object(main, "download_private") as private_download:
                    response = await client.post("/api/v1/patches/head", json={
                        "key": "valid-test-key",
                        "device_id": "test-device",
                        "app_id": "3105",
                    })
        self.assertEqual(response.status_code, 403)
        self.assertEqual(private_download.call_count, 0)


if __name__ == "__main__":
    unittest.main()
