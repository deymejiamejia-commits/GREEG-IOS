"""Render-only license and device-attestation services."""
from __future__ import annotations

import os
import re

import httpx

from services.greeg_3105_private.attestation_store import client_attestation_request as _attest

KEY_PATTERN = re.compile(r"^ITUNES STORE EXTERNAL TMVM [ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{10}$")
BOLSA_KEY_PATTERN = re.compile(r"^BOLSA EXTERNAL STORE GREGG [ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{10}$")
LUCIO_KEY_PATTERN = re.compile(r"^LUCIO EXTERNAL GREGG [ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{10}$")
BLAZED_X_KEY_PATTERN = re.compile(r"^BLAZED-INYECTOR-PREMIUN-[A-Z0-9]{5}(?:-[A-Z0-9]{5}){2}$")
DEFAULT_LUCIO_LICENSE_API = "https://lucio-exclusive-keys-api.onrender.com"
DEFAULT_LICENSE_API = "https://itunes-store-keys-bot.onrender.com"
DEFAULT_BOLSA_LICENSE_API = "https://x-terminio-gregg-bot-new.onrender.com"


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
    """Validate against the issuer that created the key; never cross issuers."""
    normalized = " ".join(key.strip().upper().split())
    if app_id not in ("3105", "3106", "LUCIO"):
        raise RuntimeError("Unsupported application.")

    if app_id == "LUCIO":
        if not LUCIO_KEY_PATTERN.fullmatch(normalized):
            raise RuntimeError("LUCIO accepts only its own exclusive keys.")
        base = os.environ.get("LUCIO_LICENSE_API_URL", DEFAULT_LUCIO_LICENSE_API).rstrip("/")
    elif BOLSA_KEY_PATTERN.fullmatch(normalized):
        base = os.environ.get("BOLSA_LICENSE_API_URL", DEFAULT_BOLSA_LICENSE_API).rstrip("/")
    elif BLAZED_X_KEY_PATTERN.fullmatch(normalized):
        base = os.environ.get("BLAZED_LICENSE_API_URL", "https://blazedx-license-api.onrender.com").rstrip("/")
    elif KEY_PATTERN.fullmatch(normalized):
        base = os.environ.get("ITUNES_STORE_KEYS_API_URL", DEFAULT_LICENSE_API).rstrip("/")
    else:
        raise RuntimeError("The license key does not match an authorized issuer.")

    if not base.startswith("https://"):
        raise RuntimeError("The Render license API must use HTTPS.")
    validate_path = "/v1/licenses/validate" if BLAZED_X_KEY_PATTERN.fullmatch(normalized) else "/v1/keys/validate"
    response = httpx.post(
        base + validate_path,
        json={"key": normalized, "app_id": app_id, "device_id": device_id},
        headers={"Cache-Control": "no-store"},
        timeout=(5.0, 12.0),
        follow_redirects=False,
    )
    if response.status_code in (401, 403, 404):
        return {"valid": False}
    response.raise_for_status()
    value = response.json()
    if not isinstance(value, dict) or value.get("valid") is not True:
        return {"valid": False}
    if BOLSA_KEY_PATTERN.fullmatch(normalized) or LUCIO_KEY_PATTERN.fullmatch(normalized):
        # The independent issuer returns its own HMAC as license_hash.
        # The gateway stores only this fingerprint in its attestation registry.
        fingerprint = value.get("license_hash")
        if not isinstance(fingerprint, str) or re.fullmatch(r"[a-f0-9]{64}", fingerprint) is None:
            raise ValueError("BOLSA license service returned an invalid fingerprint.")
    return value
