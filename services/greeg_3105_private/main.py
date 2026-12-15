"""Private package delivery for GREEG-IOS / X TERMINIO 3105.

Server-side key verification is mandatory. No unlicensed raw .3105 access,
package enumeration endpoint or public filesystem mapping is provided.
"""
from __future__ import annotations

import asyncio
import base64
import hashlib
import hmac
import json
import os
import re
from pathlib import Path
from urllib.parse import urlsplit

import httpx
from fastapi import Depends, FastAPI, HTTPException, Request
from services.greeg_3105_private.bridge import download_private, client_attestation_request, license_validate, license_sync
from services.greeg_3105_private.nexus_ui import render_nexus_ui
from services.greeg_3105_private.rate_limit import SlidingWindowLimiter
from services.greeg_3105_private import security_monitor
from fastapi.responses import Response, JSONResponse
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.x963kdf import X963KDF
from pydantic import BaseModel, Field
from typing import Literal

MAX_PACKAGE_BYTES = 32 * 1024 * 1024
SLOT_NAME = re.compile(r"^[a-z][a-z0-9_]{1,49}$")
SUPPORTED_SLOTS = frozenset({
    # 25 claves activas: 8 controles, 8 hologramas y 9 texturas.
    # Debe coincidir exactamente con requiredSlots del cliente iOS.
    "head", "neck", "chest", "drag",
    "head_antena", "body_antena", "neck_antena", "drag_antena",
    "holo_calavera", "holo_fuego", "holo_hallowen", "holo_sangre",
    "holo_gregg_logo", "holo_morty", "holo_bicho_raro", "holo_verde",
    "texture_goku", "texture_gordo", "texture_javier_miller",
    "texture_maduro_nike", "texture_maduro_normal", "texture_maduro_preso_2",
    "texture_presidente_el_salvador", "texture_zelika_gordo", "texture_zelika_normal",
})
# Must match the 25-slot catalog emitted by nexus-private-storage-bridge.
CATALOG_REQUIRED_SLOTS = SUPPORTED_SLOTS
CATALOG_OPTIONAL_SLOTS = frozenset()

app = FastAPI(title="GREEG 3105 Protected Delivery", docs_url=None, redoc_url=None, openapi_url=None)

# Per-instance throttling; keep health checks unblocked. IP address and
# license identifiers are never emitted to response bodies or log messages.
_private_request_limiter = SlidingWindowLimiter()


def _license_fingerprint(key: str) -> str:
    """Match bridge.license_validate: same private HMAC fingerprint for every license path."""
    secret = os.environ.get("NEXUS_LICENSE_HASH_SECRET", "") or os.environ.get("KEY_HASH_SECRET", "")
    if not secret:
        raise HTTPException(503, "License fingerprint service unavailable.")
    normalized = " ".join(key.split()).upper().encode("utf-8")
    return hmac.new(secret.encode("utf-8"), normalized, hashlib.sha256).hexdigest()


@app.middleware("http")
async def limit_untrusted_api_calls(request: Request, call_next):
    if request.url.path.startswith("/api/v1/") or request.url.path == "/api/validate":
        client = request.client.host if request.client is not None else "unknown"
        ip_fingerprint = hashlib.sha256(client.encode("utf-8")).hexdigest()
        if not _private_request_limiter.allow("ip:" + ip_fingerprint, limit=120):
            return JSONResponse(
                status_code=429,
                content={"error": "rate_limited"},
                headers={"Retry-After": "60", "Cache-Control": "no-store"},
            )
        if os.environ.get("VM_DISTRIBUTED_QUOTA_ENABLED") == "1":
            try:
                private_id = security_monitor.fingerprint("ip:" + client)
                if not await security_monitor.allow("ip", private_id, 120):
                    return JSONResponse(status_code=429,
                        content={"error": "rate_limited"},
                        headers={"Retry-After": "60", "Cache-Control": "no-store"})
            except RuntimeError:
                return JSONResponse(status_code=503,
                    content={"error": "monitor_not_configured"})
    return await call_next(request)


class ClientAttestationProof(BaseModel):
    key_id: str
    challenge_id: str
    challenge: str
    request_scope: str
    body_sha256: str
    sent_at_ms: int
    client_signature: str


class LicenseRequest(BaseModel):
    key: str = Field(min_length=1, max_length=256)
    device_id: str = Field(min_length=1, max_length=128)
    app_id: Literal["3105"]
    attestation: ClientAttestationProof | None = None


class LicenseSyncRequest(BaseModel):
    license_hash: str = Field(pattern=r"^[a-f0-9]{64}$")
    expires_at: str = Field(min_length=20, max_length=64)



class AttestationChallengeRequest(LicenseRequest):
    purpose: Literal["enroll", "request"]
    request_scope: str = Field(min_length=1, max_length=120)
    key_id: str | None = None


class AttestationRegistrationRequest(LicenseRequest):
    challenge_id: str
    challenge: str
    key_id: str
    public_key_b64: str
    encryption_public_key_b64: str
    client_signature: str


async def authorize(request: LicenseRequest, http_request: Request = None) -> dict:
    if os.environ.get("VM_SECURITY_LOCKDOWN") == "1":
        raise HTTPException(503, "Service temporarily suspended.")
    subject = f"{request.app_id}:{request.device_id}:{request.key}"
    fingerprint = hashlib.sha256(subject.encode("utf-8")).hexdigest()
    if not _private_request_limiter.allow("key:" + fingerprint, limit=45):
        raise HTTPException(status_code=429, detail="Rate limit exceeded.",
                            headers={"Retry-After": "60"})
    private_fingerprint: str | None = None
    if (os.environ.get("VM_DISTRIBUTED_QUOTA_ENABLED") == "1"
            or os.environ.get("VM_SECURITY_AUDIT_ENABLED") == "1"):
        try:
            private_fingerprint = security_monitor.fingerprint(subject)
        except RuntimeError:
            raise HTTPException(503, "Security control unavailable.")
    if os.environ.get("VM_DISTRIBUTED_QUOTA_ENABLED") == "1":
        if not await security_monitor.allow("key", private_fingerprint, 45):
            raise HTTPException(429, "Rate limit exceeded.",
                                headers={"Retry-After": "60"})
    try:
        claims = await asyncio.to_thread(license_validate, request.app_id, request.key, request.device_id)
    except (httpx.HTTPError, ValueError, RuntimeError):
        raise HTTPException(503, "License validation service unavailable.")
    if not isinstance(claims, dict) or claims.get("valid") is not True:
        if private_fingerprint and os.environ.get("VM_SECURITY_AUDIT_ENABLED") == "1":
            await security_monitor.record("license_denied", private_fingerprint)
        raise HTTPException(403, "License denied.")
    if (http_request is not None and (
            http_request.url.path == "/api/v1/catalog"
            or http_request.url.path.startswith("/api/v1/patches/")
            or http_request.url.path.startswith("/api/v1/ui-assets/")
    )):
        proof = request.attestation
        if proof is None or proof.request_scope != http_request.url.path:
            raise HTTPException(403, "Client attestation required.")
        canonical_body = json.dumps({
            "app_id": request.app_id,
            "device_id": request.device_id,
            "key": request.key,
        }, sort_keys=True, separators=(",", ":")).encode("utf-8")
        expected_body_hash = hashlib.sha256(canonical_body).hexdigest()
        if proof.body_sha256 != expected_body_hash:
            raise HTTPException(403, "Client attestation body mismatch.")
        metadata = {
            "license_hash": _license_fingerprint(request.key),
            "license_signing_hash": hashlib.sha256(request.key.encode("utf-8")).hexdigest(),
            "device_hash": hashlib.sha256(request.device_id.encode("utf-8")).hexdigest(),
            "key_id": proof.key_id,
            "challenge_id": proof.challenge_id,
            "challenge": proof.challenge,
            "request_scope": proof.request_scope,
            "method": http_request.method,
            "path": http_request.url.path,
            "body_sha256": proof.body_sha256,
            "sent_at_ms": proof.sent_at_ms,
            "client_signature": proof.client_signature,
        }
        try:
            result = await asyncio.to_thread(
                client_attestation_request, "3105", "attest_verify", metadata
            )
        except (httpx.HTTPError, ValueError, RuntimeError):
            raise HTTPException(503, "Client attestation service unavailable.")
        if result.get("attested") is not True:
            raise HTTPException(403, "Client attestation rejected.")
        encryption_public_key_b64 = result.get("encryption_public_key_b64")
        if not isinstance(encryption_public_key_b64, str) or not encryption_public_key_b64:
            raise HTTPException(403, "Device encryption key is not registered.")
        claims = dict(claims)
        claims["_device_encryption_public_key_b64"] = encryption_public_key_b64
        claims["_attestation_key_id"] = proof.key_id
        claims["_attestation_challenge_id"] = proof.challenge_id
        claims["_attestation_path"] = proof.request_scope
    if os.environ.get("VM_SECURITY_AUDIT_ENABLED") == "1":
        await security_monitor.observe_device(request.key, request.device_id)
    return claims



def encrypt_private_response(payload: bytes, request: LicenseRequest, claims: dict, slot: str) -> bytes:
    """Encrypt one authorized response to the requesting device's Secure Enclave ECDH key."""
    public_key_b64 = claims.get("_device_encryption_public_key_b64")
    key_id = claims.get("_attestation_key_id")
    challenge_id = claims.get("_attestation_challenge_id")
    path = claims.get("_attestation_path")
    if not all(isinstance(value, str) and value for value in (public_key_b64, key_id, challenge_id, path)):
        raise HTTPException(403, "Device encryption binding unavailable.")
    try:
        raw_public = base64.b64decode(public_key_b64, validate=True)
        if len(raw_public) != 65 or raw_public[0] != 4:
            raise ValueError("Invalid P-256 public key.")
        device_public = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), raw_public)
        ephemeral_private = ec.generate_private_key(ec.SECP256R1())
        shared_secret = ephemeral_private.exchange(ec.ECDH(), device_public)
        salt = os.urandom(32)
        nonce = os.urandom(12)
        info = "\n".join([
            "VMSTORE-PATCH-ECDH-V1", request.app_id, request.device_id,
            key_id, challenge_id, path, slot
        ]).encode("utf-8")
        key = X963KDF(
            algorithm=hashes.SHA256(), length=32, sharedinfo=info + salt
        ).derive(shared_secret)
        ciphertext = AESGCM(key).encrypt(nonce, payload, info)
        ephemeral_public = ephemeral_private.public_key().public_bytes(
            serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint
        )
        envelope = {
            "v": 1, "app_id": request.app_id, "device_id": request.device_id,
            "key_id": key_id, "challenge_id": challenge_id, "path": path, "slot": slot,
            "ephemeral_public_key_b64": base64.b64encode(ephemeral_public).decode("ascii"),
            "salt_b64": base64.b64encode(salt).decode("ascii"),
            "nonce_b64": base64.b64encode(nonce).decode("ascii"),
            "ciphertext_b64": base64.b64encode(ciphertext).decode("ascii"),
        }
        return json.dumps(envelope, separators=(",", ":"), sort_keys=True).encode("utf-8")
    except (ValueError, TypeError):
        raise HTTPException(503, "Unable to encrypt private response.")


def private_catalog() -> tuple[Path, dict]:
    directory = os.environ.get("GREEG_3105_PATCH_DIRECTORY", "")
    manifest = os.environ.get("GREEG_3105_PATCH_MANIFEST", "")
    if not directory or not manifest:
        raise HTTPException(503, "Private storage not configured.")
    try:
        root = Path(directory).resolve(strict=True)
        if not root.is_dir():
            raise ValueError("Not a directory")
        parsed = json.loads(Path(manifest).read_text(encoding="utf-8"))
        if not isinstance(parsed, dict) or not isinstance(parsed.get("slots"), dict):
            raise ValueError("Malformed private catalog")
        return root, parsed["slots"]
    except (OSError, ValueError, TypeError):
        raise HTTPException(503, "Private catalog unavailable.")


@app.get("/nexus-ui")
async def nexus_ui() -> Response:
    """Serve the visual shell; protected data/actions remain behind the signed API."""
    return render_nexus_ui("3105")


@app.head("/")
@app.get("/")
@app.head("/health")
@app.get("/health")
async def health() -> dict:
    return {"status": "ok"}

@app.post("/internal/nexus-license-sync")
async def sync_nexus_license(payload: LicenseSyncRequest, http_request: Request) -> dict:
    """Authenticated bot-to-bridge mirror; raw license keys never cross this endpoint."""
    configured = os.environ.get("NEXUS_LICENSE_SYNC_SECRET", "")
    presented = http_request.headers.get("Authorization", "")
    if len(configured) < 48 or not hmac.compare_digest(presented, "Bearer " + configured):
        raise HTTPException(401, "Unauthorized.")
    try:
        # This Render service owns the 3105 Ed25519 signing seed/public key.
        # Do not sign a 3106 request with the 3105 seed: the private bridge
        # correctly rejects it because each app has a distinct signing identity.
        await asyncio.to_thread(license_sync, "3105", payload.license_hash, payload.expires_at)
    except (httpx.HTTPError, ValueError, RuntimeError):
        raise HTTPException(503, "Private license registry unavailable.")
    return {"ok": True}

@app.post("/api/validate")
async def validate_license(request: LicenseRequest) -> dict:
    """Compatibility endpoint used by the iOS login screen."""
    claims = await authorize(request)
    return {
        "valid": True,
        "state": "active",
        "expires_at": claims.get("expires_at"),
    }


def _validate_private_metadata(raw: bytes) -> bytes:
    """Validate private Storage catalog; never accept client-supplied metadata."""
    try:
        payload = json.loads(raw)
        if (not isinstance(payload, dict) or payload.get("app_id") != "3105"
                or payload.get("version") != 2):
            raise ValueError("Unexpected metadata format.")
        slots = payload.get("slots")
        if not isinstance(slots, dict):
            raise ValueError("Incomplete private catalog.")
        # Only current server-approved slots are returned. Old catalog keys
        # are discarded before the manifest is encrypted for the iOS client.
        allowed_slots = CATALOG_REQUIRED_SLOTS | CATALOG_OPTIONAL_SLOTS
        slots = {key: entry for key, entry in slots.items() if key in allowed_slots}
        payload["slots"] = slots
        if not CATALOG_REQUIRED_SLOTS.issubset(slots):
            raise ValueError("Incomplete private catalog.")
        for key, entry in slots.items():
            if not isinstance(entry, dict):
                raise ValueError("Malformed catalog entry.")
            if re.fullmatch(r"[0-9a-fA-F-]{36}", str(entry.get("packageID", ""))) is None:
                raise ValueError("Invalid package identity.")
            if re.fullmatch(r"[a-f0-9]{64}", str(entry.get("sha256", ""))) is None:
                raise ValueError("Invalid expected hash.")
        return json.dumps(payload, separators=(",", ":"), sort_keys=True).encode("utf-8")
    except (UnicodeDecodeError, ValueError, TypeError):
        raise HTTPException(503, "Private metadata unavailable.")


async def require_resource_quota(request: LicenseRequest, kind: str) -> None:
    if os.environ.get("VM_DISTRIBUTED_QUOTA_ENABLED") != "1":
        return
    key_hash = security_monitor.fingerprint(
        request.app_id + ":" + request.device_id + ":" + request.key
    )
    limit = 30 if kind == "download" else 20
    if not await security_monitor.allow(kind, key_hash, limit):
        raise HTTPException(429, "Download limit exceeded.",
                            headers={"Retry-After": "60"})



@app.post("/api/v1/attestation/challenge")
async def create_client_attestation_challenge(
    request: AttestationChallengeRequest
) -> dict:
    claims = await authorize(LicenseRequest(key=request.key, device_id=request.device_id, app_id=request.app_id))
    if request.purpose == "enroll":
        if request.key_id is not None or request.request_scope != "register":
            raise HTTPException(400, "Invalid enrollment challenge.")
    else:
        if not request.key_id or request.request_scope not in {
            "/api/v1/catalog"
        } and not request.request_scope.startswith("/api/v1/patches/"):
            raise HTTPException(400, "Invalid protected request scope.")
    metadata = {
        "purpose": request.purpose,
        "request_scope": request.request_scope,
        "license_hash": _license_fingerprint(request.key),
        "license_signing_hash": hashlib.sha256(request.key.encode("utf-8")).hexdigest(),
        "device_hash": hashlib.sha256(request.device_id.encode("utf-8")).hexdigest(),
        "key_id": request.key_id,
    }
    try:
        return await asyncio.to_thread(
            client_attestation_request, "3105", "attest_challenge", metadata
        )
    except (httpx.HTTPError, ValueError, RuntimeError):
        raise HTTPException(503, "Attestation challenge service unavailable.")


@app.post("/api/v1/attestation/register")
async def register_client_attestation_key(
    request: AttestationRegistrationRequest
) -> dict:
    claims = await authorize(LicenseRequest(key=request.key, device_id=request.device_id, app_id=request.app_id))
    metadata = {
        "license_hash": _license_fingerprint(request.key),
        "license_signing_hash": hashlib.sha256(request.key.encode("utf-8")).hexdigest(),
        "device_hash": hashlib.sha256(request.device_id.encode("utf-8")).hexdigest(),
        "key_id": request.key_id,
        "challenge_id": request.challenge_id,
        "challenge": request.challenge,
        "public_key_b64": request.public_key_b64,
        "encryption_public_key_b64": request.encryption_public_key_b64,
        "client_signature": request.client_signature,
    }
    try:
        return await asyncio.to_thread(
            client_attestation_request, "3105", "attest_register", metadata
        )
    except (httpx.HTTPError, ValueError, RuntimeError):
        raise HTTPException(503, "Attestation registration unavailable.")


@app.post("/api/v1/catalog")
async def get_protected_catalog(
    request: LicenseRequest, claims: dict = Depends(authorize)
) -> Response:
    """Authorised metadata only. No public endpoint lists UUIDs or hashes."""
    await require_resource_quota(request, "catalog")
    if os.environ.get("VM_PRIVATE_STORAGE_BACKEND") != "bridge":
        raise HTTPException(503, "Private catalog backend unavailable.")
    try:
        raw = await asyncio.to_thread(download_private, "3105", "catalog_metadata_v2")
    except (httpx.HTTPError, ValueError, RuntimeError):
        raise HTTPException(503, "Private metadata unavailable.")
    raw = _validate_private_metadata(raw)
    encrypted = encrypt_private_response(raw, request, claims, "catalog")
    return Response(encrypted, media_type="application/json", headers={
        "Cache-Control": "no-store, private",
        "Pragma": "no-cache",
        "X-Content-Type-Options": "nosniff",
    })


@app.post("/api/v1/patches/{slot}")
async def get_package(
    slot: str, request: LicenseRequest, claims: dict = Depends(authorize)
) -> Response:
    await require_resource_quota(request, "download")
    if SLOT_NAME.fullmatch(slot) is None:
        raise HTTPException(404, "Unknown package.")
    if slot not in SUPPORTED_SLOTS:
        raise HTTPException(404, "Unknown package.")
    permitted = claims.get("allowed_slots")
    if permitted is not None and (not isinstance(permitted, list) or slot not in permitted):
        raise HTTPException(403, "Slot not permitted for this key.")
    # Every request is independently license-checked above. Only the Render
    # server holds the private signing key. Do NOT reveal Storage URLs/keys
    # to the iOS application. The bridge is the canonical storage source.
    if os.environ.get("VM_PRIVATE_STORAGE_BACKEND") == "bridge":
        try:
            data = await asyncio.to_thread(download_private, "3105", slot)
        except (httpx.HTTPError, ValueError, RuntimeError):
            raise HTTPException(503, "Private package storage unavailable.")
        encrypted = encrypt_private_response(data, request, claims, slot)
        return Response(encrypted, media_type="application/json", headers={
            "Cache-Control": "no-store, private",
            "Pragma": "no-cache",
            "X-Content-Type-Options": "nosniff",
        })
    # No local patch directory in production. The only supported production
    # source is authenticated private Storage; test fixtures opt in explicitly.
    if os.environ.get("VM_TEST_LOCAL_PATCHES") != "1":
        raise HTTPException(503, "Private Storage required.")
    root, slots = private_catalog()
    entry = slots.get(slot)
    if not isinstance(entry, dict):
        raise HTTPException(404, "Unknown package.")
    filename, expected = entry.get("file"), entry.get("sha256")
    if not isinstance(filename, str) or not filename.endswith(".3105"):
        raise HTTPException(503, "Private catalog entry invalid.")
    if not isinstance(expected, str) or re.fullmatch(r"[a-f0-9]{64}", expected) is None:
        raise HTTPException(503, "Private digest invalid.")
    target = (root / filename).resolve()
    if not target.is_relative_to(root) or not target.is_file():
        raise HTTPException(503, "Private package unavailable.")
    try:
        if not 0 < target.stat().st_size <= MAX_PACKAGE_BYTES:
            raise ValueError("Package size invalid")
        contents = target.read_bytes()
    except (OSError, ValueError):
        raise HTTPException(503, "Private package unavailable.")
    if hashlib.sha256(contents).hexdigest() != expected:
        raise HTTPException(503, "Package failed SHA-256 verification.")
    encrypted = encrypt_private_response(contents, request, claims, slot)
    return Response(encrypted, media_type="application/json", headers={
        "Cache-Control": "no-store, private",
        "Pragma": "no-cache",
        "X-Content-Type-Options": "nosniff",
    })
