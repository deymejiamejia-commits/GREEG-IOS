"""Render-only license and device-attestation services."""
from __future__ import annotations

import os
import re

import httpx

from services.greeg_3105_private.attestation_store import client_attestation_request as _attest

KEY_PATTERN = re.compile(r"^BLAZED-INYECTOR-PREMIUN-[A-Z0-9]{5}(?:-[A-Z0-9]{5}){2}$")
DEFAULT_LICENSE_API = "https://blazedx-license-api.onrender.com"


def client_attestation_request(app_id: str, operation: str, metadata: dict) -> dict:
    try:
        return _attest(app_id, operation, metadata)
    except LookupError as exc:
        response = httpx.Response(409, json={"error": str(exc), "re_enroll": str(exc) == "client_key_not_registered"})
        raise httpx.HTTPStatusError("Local attestation conflict", request=httpx.Request("POST", "https://render.local/attestation"), response=response) from exc
    except PermissionError as exc:
        response = httpx.Response(403, json={"error": str(exc)})
        raise httpx.HTTPStatusError("Local attestation rejected", request=httpx.Request("POST", "https://render.local/attestation"), response=response) from exc
    except (ValueError, TypeError) as exc:
        response = httpx.Response(400, json={"error": str(exc)})
        raise httpx.HTTPStatusError("Invalid local attestation request", request=httpx.Request("POST", "https://render.local/attestation"), response=response) from exc


def license_validate(app_id: str, key: str, device_id: str) -> dict:
    """Activate/check a BLAZED X bot-issued key against its license issuer."""
    normalized = " ".join(key.strip().upper().split())
    if app_id not in ("3105", "3106") or not KEY_PATTERN.fullmatch(normalized):
        raise RuntimeError("The license key was not issued by the current BLAZED X bot.")
    base = os.environ.get("BLAZED_X_LICENSE_API_URL", DEFAULT_LICENSE_API).rstrip("/")
    if not base.startswith("https://"):
        raise RuntimeError("The Render license API must use HTTPS.")
    response = httpx.post(
        base + "/v1/licenses/activate",
        json={"key": normalized, "app_id": app_id, "device_id": device_id},
        headers={"Cache-Control": "no-store"},
        timeout=(5.0, 12.0),
        follow_redirects=False,
    )
    if response.status_code in (401, 403, 404):
        return {"valid": False}
    response.raise_for_status()
    value = response.json()
    if not isinstance(value, dict):
        raise ValueError("Invalid Render license service response.")
    return value
