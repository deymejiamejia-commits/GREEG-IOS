"""Apple App Attest validation.

The custom attestation in this service binds the license to the device. It
cannot tell whether the code asking for the protected packages is the released
one, because that claim comes from the app itself.

App Attest closes that gap: the server asks Apple whether the assertion comes
from the genuine app. A patched or re-signed app cannot produce a valid
assertion, so the key never matters on its own.

Configuration (environment):
    APP_ATTEST_TEAM_ID       Apple team id
    APP_ATTEST_KEY_ID        key id of the App Attest private key
    APP_ATTEST_PRIVATE_KEY   the .p8 private key, PEM
    APP_ATTEST_APP_ID        bundle identifier of the app
    APP_ATTEST_REQUIRED     when "1", a missing or invalid assertion is refused
"""

from __future__ import annotations

import base64
import json
import os
import time
import uuid
from typing import Any

import httpx

VALIDATE_ASSERTION = "https://api.apple.com/appattest/validate_assertion"
VALIDATE_ATTESTATION = "https://api.apple.com/appattest/validate_attestation"


def _env(name: str) -> str:
    return (os.environ.get(name) or "").strip()


def configured() -> bool:
    return bool(
        _env("APP_ATTEST_TEAM_ID")
        and _env("APP_ATTEST_KEY_ID")
        and _env("APP_ATTEST_PRIVATE_KEY")
        and _env("APP_ATTEST_APP_ID")
    )


def required() -> bool:
    return _env("APP_ATTEST_REQUIRED") == "1"


def _b64(value: bytes) -> str:
    return base64.urlsafe_b64encode(value).rstrip(b"=").decode("ascii")


def authorization_header() -> str:
    """ES256 bearer token signed with the App Attest private key."""
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature

    key = serialization.load_pem_private_key(
        _env("APP_ATTEST_PRIVATE_KEY").encode("utf-8"), password=None
    )
    header = {"alg": "ES256", "kid": _env("APP_ATTEST_KEY_ID"), "typ": "JWT"}
    payload = {"iss": _env("APP_ATTEST_TEAM_ID"), "iat": int(time.time())}
    signing_input = "%s.%s" % (
        _b64(json.dumps(header, separators=(",", ":")).encode("utf-8")),
        _b64(json.dumps(payload, separators=(",", ":")).encode("utf-8")),
    )
    der = key.sign(signing_input.encode("ascii"), ec.ECDSA(hashes.SHA256()))
    r, s = decode_dss_signature(der)
    raw = r.to_bytes(32, "big") + s.to_bytes(32, "big")
    return "Bearer %s.%s" % (signing_input, _b64(raw))


def _apple_client_data_hash(body_sha256: str) -> str:
    """Apple expects the client data hash in base64.

    The wire format of the attestation is the hexadecimal digest of the
    request body; the app signs the raw bytes of that digest, so the
    hexadecimal form is converted here before the request reaches Apple.
    """
    try:
        raw = bytes.fromhex((body_sha256 or "").strip())
    except ValueError:
        raw = b""
    return base64.b64encode(raw).decode("ascii")


def _post(url: str, body: dict[str, Any]) -> dict[str, Any]:
    response = httpx.post(
        url,
        json=body,
        headers={
            "Authorization": authorization_header(),
            "X-Apple-Request-UUID": str(uuid.uuid4()).upper(),
        },
        timeout=15.0,
    )
    if response.status_code != 200:
        raise RuntimeError("Apple App Attest rejected the request: %d" % response.status_code)
    payload = response.json()
    if not isinstance(payload, dict):
        raise RuntimeError("Apple App Attest returned an unexpected payload")
    return payload


def validate_assertion(
    assertion: str, client_data_hash: str, challenge: str,
    device_id: str, key_id: str,
) -> bool:
    """True when Apple confirms the assertion comes from the genuine app."""
    body = {
        "assertion": assertion,
        "clientDataHash": _apple_client_data_hash(client_data_hash),
        "challenge": challenge,
        "deviceId": device_id,
        "keyId": key_id or _env("APP_ATTEST_KEY_ID"),
        "appId": _env("APP_ATTEST_APP_ID"),
    }
    result = _post(VALIDATE_ASSERTION, body)
    return result.get("valid") is True


def validate_attestation(
    attestation: str, client_data_hash: str, challenge: str,
    device_id: str, key_id: str,
) -> str:
    """Validate an attestation and return the certificate chain, base64."""
    body = {
        "attestation": attestation,
        "clientDataHash": _apple_client_data_hash(client_data_hash),
        "challenge": challenge,
        "deviceId": device_id,
        "keyId": key_id or _env("APP_ATTEST_KEY_ID"),
        "appId": _env("APP_ATTEST_APP_ID"),
    }
    result = _post(VALIDATE_ATTESTATION, body)
    certificate = result.get("attestationCertificate")
    if not isinstance(certificate, str) or not certificate:
        raise RuntimeError("Apple App Attest returned no attestation certificate")
    return certificate
