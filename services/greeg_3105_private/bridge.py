"""Server-only authenticated transport to private Supabase Storage.

Only a Render service has the private Ed25519 seed. The IPA never receives
that seed, a Storage secret key, or an unrestricted Storage URL.
"""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import os
import time
import uuid
from typing import Literal

import httpx
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey


def signed_request(
    app_id: Literal["3105", "3106"], slot: str, action: str,
    data: bytes | None = None, sha256: str | None = None,
    metadata: dict | None = None,
) -> httpx.Response:
    url = os.environ.get("VM_PRIVATE_STORAGE_BRIDGE_URL", "").strip()
    seed_name = "VM_PRIVATE_STORAGE_SIGNING_SEED_B64" if app_id == "3105" else "VM_PRIVATE_STORAGE_SIGNING_SEED_3106_B64"
    seed = os.environ.get(seed_name, "").strip()
    if not url.startswith("https://") or not seed:
        raise RuntimeError("Private storage transport is not configured.")
    if not slot.isascii() or not slot.replace("_", "").isalnum() or len(slot) > 50:
        raise ValueError("Invalid private storage slot.")
    if action not in ("download", "quota", "event", "device", "upload", "attest_challenge", "attest_register", "attest_verify", "license", "license_sync"):
        raise ValueError("Unsupported signed storage operation.")
    key_bytes = base64.b64decode(seed, validate=True)
    if len(key_bytes) != 32:
        raise RuntimeError("Invalid private storage signing seed.")
    payload: dict = {
        "op": action, "app_id": app_id, "slot": slot,
        "sent_at": int(time.time() * 1000),
        "nonce": uuid.uuid4().hex,
    }
    if metadata:
        allowed = {
            "quota": {"kind", "subject_hash", "limit"},
            "event": {"event_code", "subject_hash", "severity"},
            "device": {"license_hash", "device_hash"},
            "upload": {"package_id"},
            "attest_challenge": {"purpose", "request_scope", "license_hash", "license_signing_hash", "device_hash", "key_id"},
            "attest_register": {"license_hash", "license_signing_hash", "device_hash", "key_id", "challenge_id", "challenge", "public_key_b64", "encryption_public_key_b64", "client_signature"},
            "attest_verify": {"license_hash", "license_signing_hash", "device_hash", "key_id", "challenge_id", "challenge", "request_scope", "method", "path", "body_sha256", "sent_at_ms", "client_signature"},
            "license": {"license_hash", "device_hash"},
            "license_sync": {"license_hash", "device_hash", "expires_at"},
        }.get(action, set())
        if action == "license_sync":
            allowed_shapes = (
                {"license_hash", "expires_at"},
                {"license_hash", "device_hash", "expires_at"},
            )
            if set(metadata) not in allowed_shapes:
                raise ValueError("Invalid signed security metadata fields.")
        elif set(metadata) != allowed:
            raise ValueError("Invalid signed security metadata fields.")
        payload.update(metadata)
    if action == "upload":
        if data is None or sha256 is None or len(data) > 2_000_000:
            raise ValueError("Invalid package upload.")
        payload.update({
            "sha256": sha256,
            "data_b64": base64.b64encode(data).decode("ascii"),
        })
    raw = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode("utf-8")
    signature = base64.b64encode(
        Ed25519PrivateKey.from_private_bytes(key_bytes).sign(raw)
    ).decode("ascii")
    response = httpx.post(
        url, content=raw, headers={
            "Content-Type": "application/json",
            "X-VM-Signature": signature,
            "Cache-Control": "no-store"
        }, timeout=(6.0 if action in ("quota", "event") else 55.0),
        follow_redirects=False
    )
    response.raise_for_status()
    return response


def download_private(app_id: Literal["3105", "3106"], slot: str) -> bytes:
    response = signed_request(app_id, slot, "download")
    data = response.content
    expected = response.headers.get("X-VM-SHA256", "")
    actual = hashlib.sha256(data).hexdigest()
    if not data or len(data) > 32 * 1024 * 1024:
        raise ValueError("Invalid private download size.")
    if len(expected) != 64 or not hmac.compare_digest(actual, expected):
        raise ValueError("Downloaded package did not pass integrity validation.")
    return data


def upload_private(
    app_id: Literal["3105", "3106"], slot: str, data: bytes,
    package_id: str, expected_sha256: str,
) -> None:
    actual = hashlib.sha256(data).hexdigest()
    if not hmac.compare_digest(actual, expected_sha256):
        raise ValueError("Package did not match its expected SHA-256.")
    response = signed_request(
        app_id, slot, "upload", data=data, sha256=expected_sha256,
        metadata={"package_id": package_id},
    )
    receipt = response.json()
    if receipt.get("ok") is not True or receipt.get("sha256") != expected_sha256:
        raise ValueError("Private storage did not confirm the uploaded package.")



def client_attestation_request(
    app_id: Literal["3105", "3106"], operation: Literal["attest_challenge", "attest_register", "attest_verify"],
    metadata: dict,
) -> dict:
    """Call the private Supabase bridge for a client Secure Enclave proof.

    The bridge's Ed25519 service signature authenticates Render to Supabase;
    the payload carries the independently verifiable P-256 client proof.
    """
    if operation not in ("attest_challenge", "attest_register", "attest_verify"):
        raise ValueError("Unsupported client attestation operation.")
    response = signed_request(app_id, "security", operation, metadata=metadata)
    value = response.json()
    if not isinstance(value, dict):
        raise ValueError("Invalid attestation service response.")
    return value


_LICENSE_VALIDATION_CACHE: dict[str, tuple[float, dict]] = {}
_LICENSE_VALIDATION_CACHE_TTL = 8.0


def license_validate(app_id: Literal["3105", "3106"], key: str, device_id: str) -> dict:
    """Validate with the new bot and mirror the device grant privately."""
    normalized_key = " ".join(key.split()).upper()
    normalized_device = device_id.strip()
    if not normalized_key or not normalized_device:
        raise ValueError("Missing license or device identity.")
    cache_subject = f"{app_id}:{normalized_device}:{normalized_key}"
    cache_key = hashlib.sha256(cache_subject.encode("utf-8")).hexdigest()
    cached = _LICENSE_VALIDATION_CACHE.get(cache_key)
    now = time.monotonic()
    if cached and now - cached[0] < _LICENSE_VALIDATION_CACHE_TTL:
        return dict(cached[1])
    response = None
    for attempt in range(3):
        try:
            license_api_url = os.environ.get(
                "GREGG_LICENSE_API_URL",
                "https://x-terminio-gregg-bot-new.onrender.com/v1/keys/activate",
            ).strip()
            candidate = httpx.post(
                license_api_url,
                json={"key": normalized_key, "device_id": normalized_device, "app_id": app_id},
                headers={"Content-Type": "application/json", "Cache-Control": "no-store"},
                timeout=(5.0, 30.0),
                follow_redirects=False,
            )
        except httpx.TransportError:
            if attempt == 2:
                raise
            time.sleep(0.6 if attempt == 0 else 1.4)
            continue
        if candidate.status_code in (500, 502, 503, 504) and attempt < 2:
            time.sleep(0.6 if attempt == 0 else 1.4)
            continue
        response = candidate
        break
    if response is None:
        raise httpx.HTTPError("New license service did not respond after retries.")
    if response.status_code in (401, 403):
        return {"valid": False}
    response.raise_for_status()
    value = response.json()
    if not isinstance(value, dict) or value.get("valid") is not True:
        return {"valid": False}
    expires_at = value.get("expires_at")
    if not isinstance(expires_at, str) or not expires_at.strip():
        raise ValueError("Bot license response is missing its expiry.")
    license_hash = value.get("license_hash")
    if not isinstance(license_hash, str) or len(license_hash) != 64 or any(c not in "0123456789abcdef" for c in license_hash):
        raise ValueError("Bot license response is missing its canonical fingerprint.")
    metadata = {
        "license_hash": license_hash,
        "device_hash": hashlib.sha256(normalized_device.encode("utf-8")).hexdigest(),
        "expires_at": expires_at,
    }
    mirror = signed_request(app_id, "security", "license_sync", metadata=metadata).json()
    if not isinstance(mirror, dict) or mirror.get("ok") is not True:
        raise RuntimeError("Private device authorization mirror failed.")
    value["valid"] = True
    _LICENSE_VALIDATION_CACHE[cache_key] = (now, dict(value))
    return value


def license_sync(app_id: Literal["3105", "3106"], license_hash: str, expires_at: str) -> None:
    """Mirror a newly issued universal NEXUS key into the private license registry."""
    if len(license_hash) != 64 or any(c not in "0123456789abcdef" for c in license_hash):
        raise ValueError("Invalid license fingerprint.")
    response = signed_request(
        app_id, "security", "license_sync",
        metadata={"license_hash": license_hash, "expires_at": expires_at},
    )
    value = response.json()
    if not isinstance(value, dict) or value.get("ok") is not True:
        raise RuntimeError("Private license registry rejected the new license.")
