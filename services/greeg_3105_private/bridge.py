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
    seed = os.environ.get("VM_PRIVATE_STORAGE_SIGNING_SEED_B64", "").strip()
    if not url.startswith("https://") or not seed:
        raise RuntimeError("Private storage transport is not configured.")
    if not slot.isascii() or not slot.replace("_", "").isalnum() or len(slot) > 50:
        raise ValueError("Invalid private storage slot.")
    if action not in ("download", "quota", "event", "device", "upload",
                       "attest_challenge", "attest_register", "attest_verify", "remote_config", "public_ui"):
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
            "attest_challenge": {"purpose", "request_scope", "key_id", "license_hash", "device_hash"},
            "attest_register": {"license_hash", "device_hash", "key_id", "challenge_id", "challenge", "public_key_b64", "client_signature"},
            "attest_verify": {"license_hash", "device_hash", "key_id", "challenge_id", "challenge", "request_scope", "method", "path", "body_sha256", "sent_at_ms", "client_signature"},
        }.get(action, set())
        if set(metadata) != allowed:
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


def fetch_remote_config(app_id: Literal["3105", "3106"]) -> dict:
    """Fetch the published, declarative app manifest through the signed bridge."""
    response = signed_request(app_id, "security", "remote_config")
    payload = response.json()
    if not isinstance(payload, dict) or payload.get("app_id") != app_id:
        raise ValueError("Remote app configuration did not match the requested app.")
    if not isinstance(payload.get("catalog"), dict) or not isinstance(payload.get("ui"), dict):
        raise ValueError("Remote app configuration is malformed.")
    return payload


def fetch_public_ui(app_id: Literal["3105", "3106"]) -> dict:
    """Fetch the non-sensitive, public login/menu presentation manifest."""
    response = signed_request(app_id, "security", "public_ui")
    payload = response.json()
    if not isinstance(payload, dict) or payload.get("app_id") != app_id:
        raise ValueError("Public UI configuration did not match the requested app.")
    if not isinstance(payload.get("ui"), dict):
        raise ValueError("Public UI configuration is malformed.")
    return payload
