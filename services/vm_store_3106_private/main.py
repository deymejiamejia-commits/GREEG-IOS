"""Private package delivery for VM STORE / 3106.

The protected catalog manifest is shared with 3105; package delivery remains app-scoped.
The files and license secrets must NEVER be committed to GitHub or bundled
into an IPA. The app validates a license against the existing key service
on every download. The client independently checks SHA-256 and packageID.
"""
from __future__ import annotations

import asyncio
import base64
import hashlib
import hmac
import json
import logging
import os
import re
from pathlib import Path
from typing import Literal
from urllib.parse import urlsplit

import httpx
import time
from fastapi import Depends, FastAPI, HTTPException, Request
from services.vm_store_3106_private.bridge import download_private, client_attestation_request, license_validate
from services.greeg_3105_private.main import fetch_freefire_profile
from services.greeg_3105_private.freefire_catalog import discover_freefire_catalog, get_freefire_catalog_items
from services.greeg_3105_private.rate_limit import SlidingWindowLimiter
from services.vm_store_3106_private import security_monitor
from services.external_worker_3d import create_job as create_3d_job, get_job as get_3d_job, signed_model_url, verify_model_signature, download_glb
from fastapi.responses import Response, JSONResponse
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from cryptography.hazmat.primitives.kdf.x963kdf import X963KDF
from pydantic import BaseModel, Field

logger = logging.getLogger(__name__)

# Stable private identifier for the canonical Golden Sakura base GLB.
BASE_GOLDEN_SAKURA_KEY = hashlib.sha256(b"nexus-golden-sakura-base-v1").hexdigest()

def private_asset_api_request(path: str, app_id: Literal["3105", "3106"], asset_key: str | None = None) -> bytes:
    base = os.environ.get("PRIVATE_ASSET_API_URL", "").strip().rstrip("/")
    token = os.environ.get("PRIVATE_ASSET_API_TOKEN", "").strip()
    api_key = os.environ.get("PRIVATE_ASSET_API_KEY", "").strip()
    if not base.startswith("https://") or len(token) < 48 or not api_key:
        raise RuntimeError("Private asset API is not configured.")
    action = "catalog" if path.endswith("/catalog") else "download"
    payload = {"action": action, "app_id": app_id}
    if asset_key is not None:
        payload["asset_key"] = asset_key
    headers = {
        "X-Asset-Gateway-Token": token,
        "apikey": api_key,
        "Content-Type": "application/json",
        "Cache-Control": "no-store",
    }
    response = None
    # El gateway privado puede responder 503 durante una rotación o una
    # recuperación breve de Storage. Reintentar solo fallos transitorios;
    # nunca convertir un 401/403 en una respuesta autorizada.
    for attempt in range(3):
        try:
            candidate = httpx.post(
                base, json=payload, headers=headers,
                timeout=(5.0, 50.0), follow_redirects=False,
            )
        except httpx.TransportError:
            if attempt == 2:
                raise
            time.sleep(0.6 if attempt == 0 else 1.4)
            continue
        if candidate.status_code in (500, 502, 503, 504) and attempt < 2:
            time.sleep(0.6 if attempt == 0 else 1.4)
            continue
        candidate.raise_for_status()
        response = candidate
        break
    if response is None:
        raise httpx.HTTPError("Private asset gateway did not respond after retries.")
    raw = response.content
    if not raw or len(raw) > (256 * 1024 if path.endswith("/catalog") else MAX_PACKAGE_BYTES):
        raise ValueError("Private asset response size is invalid.")
    if action == "download":
        expected = response.headers.get("X-VM-SHA256", "")
        actual = hashlib.sha256(raw).hexdigest()
        if len(expected) != 64 or not hmac.compare_digest(actual, expected):
            raise ValueError("Private asset failed SHA-256 validation.")
    return raw




MAX_PACKAGE_BYTES = 32 * 1024 * 1024
SLOT_NAME = re.compile(r"^[a-z][a-z0-9_]{1,49}$")
SUPPORTED_SLOTS = frozenset({
    # 25 active slots shared with the current 3106 iOS client.
    "head", "neck", "chest", "drag",
    "head_antena", "body_antena", "neck_antena", "drag_antena",
    "holo_calavera", "holo_fuego", "holo_hallowen", "holo_sangre",
    "holo_gregg_logo", "holo_morty", "holo_bicho_raro", "holo_verde",
    "texture_goku", "texture_gordo", "texture_javier_miller",
    "texture_maduro_nike", "texture_maduro_normal", "texture_maduro_preso_2",
    "texture_presidente_el_salvador", "texture_zelika_gordo", "texture_zelika_normal",
})
# The 3106 iOS client and private Supabase manifest share these 25 slots.
CATALOG_REQUIRED_SLOTS = frozenset({
    "head", "neck", "chest", "drag",
    "head_antena", "body_antena", "neck_antena", "drag_antena",
    "holo_calavera", "holo_fuego", "holo_hallowen", "holo_sangre",
    "holo_gregg_logo", "holo_morty", "holo_bicho_raro", "holo_verde",
    "texture_goku", "texture_gordo", "texture_javier_miller",
    "texture_maduro_nike", "texture_maduro_normal", "texture_maduro_preso_2",
    "texture_presidente_el_salvador", "texture_zelika_gordo", "texture_zelika_normal"
})
CATALOG_OPTIONAL_SLOTS = frozenset()

vmstore_app = FastAPI(title="VM STORE Private Patch Delivery", docs_url=None, redoc_url=None, openapi_url=None)

# Per-instance throttling; keep health checks unblocked. IP address and
# license identifiers are never emitted to response bodies or log messages.
_private_request_limiter = SlidingWindowLimiter()


@vmstore_app.middleware("http")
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
                identity = security_monitor.fingerprint("ip:" + client)
                if not await security_monitor.allow("ip", identity, 120):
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


def _license_fingerprint(key: str) -> str:
    """Use the same private HMAC fingerprint as the 3105 license registry."""
    secret = os.environ.get("NEXUS_LICENSE_HASH_SECRET", "") or os.environ.get("KEY_HASH_SECRET", "") or os.environ.get("VM_SECURITY_HASH_PEPPER", "")
    if not secret:
        raise HTTPException(503, "License fingerprint service unavailable.")
    normalized = " ".join(key.split()).upper().encode("utf-8")
    return hmac.new(secret.encode("utf-8"), normalized, hashlib.sha256).hexdigest()


class LicenseRequest(BaseModel):
    key: str = Field(min_length=1, max_length=256)
    device_id: str = Field(min_length=1, max_length=128)
    app_id: Literal["3106"]
    crypto_version: Literal[1, 2] = 1
    attestation: ClientAttestationProof | None = None



class FreeFireLookupRequest(LicenseRequest):
    uid: str = Field(pattern=r"^[0-9]{5,15}$")
    region: Literal["sg", "ind", "br"] = "br"

class ModelStatusRequest(FreeFireLookupRequest):
    job_id: str = Field(min_length=1, max_length=80)


class FreeFireCatalogItemsRequest(LicenseRequest):
    region: Literal["sg", "ind", "br"] = "br"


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
        except RuntimeError as exc:
            logger.error("3106 authorize stage=security_fingerprint error=%s", type(exc).__name__)
            raise HTTPException(503, "Security control unavailable.")
    if os.environ.get("VM_DISTRIBUTED_QUOTA_ENABLED") == "1":
        if not await security_monitor.allow("key", private_fingerprint, 45):
            raise HTTPException(429, "Rate limit exceeded.",
                                headers={"Retry-After": "60"})
    try:
        claims = await asyncio.to_thread(license_validate, request.app_id, request.key, request.device_id)
    except (httpx.HTTPError, ValueError, RuntimeError) as exc:
        logger.error(
            "3106 authorize stage=license_validate error=%s bot_url_configured=%s bridge_url_configured=%s signing_seed_configured=%s hash_secret_configured=%s",
            type(exc).__name__,
            bool(os.environ.get("NEXUS_LICENSE_HASH_SECRET") or os.environ.get("KEY_HASH_SECRET") or os.environ.get("VM_SECURITY_HASH_PEPPER")),
            bool(os.environ.get("VM_PRIVATE_STORAGE_BRIDGE_URL")),
            bool(os.environ.get("VM_PRIVATE_STORAGE_SIGNING_SEED_3106_B64")),
            bool(os.environ.get("NEXUS_LICENSE_HASH_SECRET") or os.environ.get("KEY_HASH_SECRET") or os.environ.get("VM_SECURITY_HASH_PEPPER")),
        )
        raise HTTPException(503, "License validation service unavailable.")
    if not isinstance(claims, dict) or claims.get("valid") is not True:
        if private_fingerprint and os.environ.get("VM_SECURITY_AUDIT_ENABLED") == "1":
            await security_monitor.record("license_denied", private_fingerprint)
        raise HTTPException(403, "License denied.")
    if (http_request is not None and (
            http_request.url.path == "/api/v1/catalog"
            or http_request.url.path == "/api/v1/freefire/profile"
            or http_request.url.path == "/api/v1/freefire/model/status"
            or http_request.url.path.startswith("/api/v1/freefire/catalog")
            or http_request.url.path.startswith("/api/v1/patches/")
            or http_request.url.path.startswith("/api/v1/ui-assets/")
    )):
        proof = request.attestation
        if proof is None or proof.request_scope != http_request.url.path:
            raise HTTPException(403, "Client attestation required.")
        canonical_payload = {
            "app_id": request.app_id,
            "device_id": request.device_id,
            "key": request.key,
        }
        # Bind the negotiated response cipher into the device signature.
        # Omitted by legacy clients, which remain on protocol v1.
        if "crypto_version" in request.model_fields_set:
            canonical_payload["crypto_version"] = request.crypto_version
        canonical_body = json.dumps(
            canonical_payload, sort_keys=True, separators=(",", ":")
        ).encode("utf-8")
        expected_body_hash = hashlib.sha256(canonical_body).hexdigest()
        if proof.body_sha256 != expected_body_hash:
            raise HTTPException(403, "Client attestation body mismatch.")
        metadata = {
            "license_hash": claims["license_hash"],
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
                client_attestation_request, "3106", "attest_verify", metadata
            )
        except httpx.HTTPStatusError as exc:
            reason = "non_json_response"
            try:
                payload = exc.response.json()
                candidate = payload.get("error") if isinstance(payload, dict) else None
                if isinstance(candidate, str) and candidate and len(candidate) <= 80:
                    reason = candidate
            except (ValueError, TypeError):
                pass
            logger.error("3106 authorize stage=attestation_verify bridge_status=%s reason=%s", exc.response.status_code, reason)
            raise HTTPException(503, "Client attestation service unavailable.")
        except (httpx.HTTPError, ValueError, RuntimeError) as exc:
            logger.error("3106 authorize stage=attestation_verify error=%s", type(exc).__name__)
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
    """Encrypt each protected response to the requesting device's Secure Enclave ECDH key."""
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
        if request.crypto_version == 2:
            info = "\n".join([
                "VMSTORE-PATCH-ECDH-HKDF-V2", request.app_id, request.device_id,
                key_id, challenge_id, path, slot
            ]).encode("utf-8")
            key = HKDF(
                algorithm=hashes.SHA256(), length=32, salt=salt, info=info
            ).derive(shared_secret)
        else:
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
            "v": request.crypto_version, "app_id": request.app_id, "device_id": request.device_id,
            "key_id": key_id, "challenge_id": challenge_id, "path": path, "slot": slot,
            "ephemeral_public_key_b64": base64.b64encode(ephemeral_public).decode("ascii"),
            "salt_b64": base64.b64encode(salt).decode("ascii"),
            "nonce_b64": base64.b64encode(nonce).decode("ascii"),
            "ciphertext_b64": base64.b64encode(ciphertext).decode("ascii"),
        }
        return json.dumps(envelope, separators=(",", ":"), sort_keys=True).encode("utf-8")
    except (ValueError, TypeError):
        raise HTTPException(503, "Unable to encrypt private response.")


def read_manifest() -> tuple[Path, dict]:
    directory = os.environ.get("VM_PATCH_DIRECTORY", "")
    manifest_file = os.environ.get("VM_PATCH_MANIFEST", "")
    if not directory or not manifest_file:
        raise HTTPException(503, "Private patch storage not configured.")
    root = Path(directory).resolve()
    try:
        if not root.is_dir():
            raise ValueError("Missing private directory.")
        mapping = json.loads(Path(manifest_file).read_text(encoding="utf-8"))
        if not isinstance(mapping, dict) or not isinstance(mapping.get("slots"), dict):
            raise ValueError("Invalid manifest.")
        return root, mapping["slots"]
    except (OSError, ValueError, TypeError):
        raise HTTPException(503, "Private patch catalog unavailable.")


@vmstore_app.head("/")
@vmstore_app.get("/")
@vmstore_app.head("/health")
@vmstore_app.get("/health")
async def health() -> dict:
    # Do not disclose slots, storage locations, SHA digests or secrets.
    return {"status": "ok"}

@vmstore_app.post("/api/validate")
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
        if (not isinstance(payload, dict) or payload.get("app_id") != "3106"
                or payload.get("version") != 2):
            raise ValueError("Unexpected metadata format.")
        slots = payload.get("slots")
        if (not isinstance(slots, dict)
                or not CATALOG_REQUIRED_SLOTS.issubset(slots)
                or not all(isinstance(key, str) and SLOT_NAME.fullmatch(key) for key in slots)):
            raise ValueError("Incomplete private catalog.")
        # Drop retired/unknown metadata before encrypting the catalog response.
        slots = {key: slots[key] for key in CATALOG_REQUIRED_SLOTS}
        payload["slots"] = slots
        for key, entry in slots.items():
            if not isinstance(entry, dict):
                raise ValueError("Malformed catalog entry.")
            target_path = entry.get("targetPath")
            if target_path is not None and (
                not isinstance(target_path, str)
                or not target_path
                or target_path.startswith("/")
                or "\\" in target_path
                or "?" in target_path
                or "#" in target_path
                or ".." in target_path.split("/")
            ):
                raise ValueError("Invalid declared target path.")
            if re.fullmatch(r"[0-9a-fA-F-]{36}", str(entry.get("packageID", ""))) is None:
                raise ValueError("Invalid package identity.")
            sha256 = str(entry.get("sha256", ""))
            tombstone = entry.get("deleted") is True and entry.get("enabled") is False
            if tombstone:
                if sha256 and re.fullmatch(r"[a-f0-9]{64}", sha256) is None:
                    raise ValueError("Invalid tombstone hash.")
            elif re.fullmatch(r"[a-f0-9]{64}", sha256) is None:
                raise ValueError("Invalid expected hash.")
        return json.dumps(payload, separators=(",", ":"), sort_keys=True).encode("utf-8")
    except (UnicodeDecodeError, ValueError, TypeError) as exc:
        logger.error("3106 catalog metadata validation failed error=%s", type(exc).__name__)
        raise HTTPException(503, "Private metadata unavailable.")


async def require_resource_quota(request: LicenseRequest, kind: str) -> None:
    if os.environ.get("VM_DISTRIBUTED_QUOTA_ENABLED") != "1":
        return
    identity = security_monitor.fingerprint(
        request.app_id + ":" + request.device_id + ":" + request.key
    )
    if not await security_monitor.allow(kind, identity,
                                        30 if kind == "download" else 20):
        raise HTTPException(429, "Download limit exceeded.",
                            headers={"Retry-After": "60"})



@vmstore_app.post("/api/v1/attestation/challenge")
async def create_client_attestation_challenge(
    request: AttestationChallengeRequest
) -> dict:
    claims = await authorize(LicenseRequest(key=request.key, device_id=request.device_id, app_id=request.app_id))
    if request.purpose == "enroll":
        if request.key_id is not None or request.request_scope != "register":
            raise HTTPException(400, "Invalid enrollment challenge.")
    else:
        if not request.key_id or request.request_scope not in {
            "/api/v1/catalog", "/api/v1/freefire/profile", "/api/v1/freefire/catalog", "/api/v1/freefire/model/status"
        } and not request.request_scope.startswith("/api/v1/freefire/catalog") and not request.request_scope.startswith("/api/v1/patches/") and not request.request_scope.startswith("/api/v1/ui-assets/"):
            raise HTTPException(400, "Invalid protected request scope.")
    metadata = {
        "purpose": request.purpose,
        "request_scope": request.request_scope,
        "license_hash": claims["license_hash"],
        "license_signing_hash": hashlib.sha256(request.key.encode("utf-8")).hexdigest(),
        "device_hash": hashlib.sha256(request.device_id.encode("utf-8")).hexdigest(),
        "key_id": request.key_id,
    }
    try:
        return await asyncio.to_thread(
            client_attestation_request, "3106", "attest_challenge", metadata
        )
    except httpx.HTTPStatusError as exc:
        reason = "non_json_response"
        try:
            payload = exc.response.json()
            candidate = payload.get("error") if isinstance(payload, dict) else None
            if isinstance(candidate, str) and candidate and len(candidate) <= 100:
                reason = candidate
        except (ValueError, TypeError):
            pass
        logger.error(
            "3106 attestation stage=challenge bridge_status=%s reason=%s",
            exc.response.status_code, reason
        )
        # A missing device key is a recoverable client state, not an outage.
        # Give the iOS client a distinct status so it can rotate and re-enroll
        # once; keep all other upstream failures closed as 503.
        if exc.response.status_code == 403 and reason in {"client_key_unavailable", "client_key_not_registered"}:
            raise HTTPException(409, "Client attestation key must be re-enrolled.")
        raise HTTPException(503, "Attestation challenge service unavailable.")
    except (httpx.HTTPError, ValueError, RuntimeError) as exc:
        logger.error(
            "3106 attestation stage=challenge error=%s",
            type(exc).__name__
        )
        raise HTTPException(503, "Attestation challenge service unavailable.")


@vmstore_app.post("/api/v1/attestation/register")
async def register_client_attestation_key(
    request: AttestationRegistrationRequest
) -> dict:
    claims = await authorize(LicenseRequest(key=request.key, device_id=request.device_id, app_id=request.app_id))
    metadata = {
        "license_hash": claims["license_hash"],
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
            client_attestation_request, "3106", "attest_register", metadata
        )
    except (httpx.HTTPError, ValueError, RuntimeError):
        raise HTTPException(503, "Attestation registration unavailable.")


@vmstore_app.post("/api/v1/catalog")
async def get_protected_catalog(
    request: LicenseRequest, claims: dict = Depends(authorize)
) -> Response:
    """Authorised metadata only. No public endpoint lists UUIDs or hashes."""
    await require_resource_quota(request, "catalog")
    if os.environ.get("VM_PRIVATE_STORAGE_BACKEND") != "bridge":
        raise HTTPException(503, "Private catalog backend unavailable.")
    try:
        raw = await asyncio.to_thread(private_asset_api_request, "/internal/catalog", "3106")
    except httpx.HTTPStatusError as exc:
        reason = "non_json_response"
        try:
            payload = exc.response.json()
            candidate = payload.get("error") if isinstance(payload, dict) else None
            if isinstance(candidate, str) and candidate and len(candidate) <= 80:
                reason = candidate
        except (ValueError, TypeError):
            pass
        logger.error("3106 catalog bridge rejected status=%s reason=%s", exc.response.status_code, reason)
        raise HTTPException(503, "Private metadata unavailable.")
    except (httpx.HTTPError, ValueError, RuntimeError) as exc:
        logger.error("3106 catalog bridge failed error=%s", type(exc).__name__)
        raise HTTPException(503, "Private metadata unavailable.")
    raw = _validate_private_metadata(raw)
    encrypted = encrypt_private_response(raw, request, claims, "catalog")
    return Response(encrypted, media_type="application/json", headers={
        "Cache-Control": "no-store, private",
        "Pragma": "no-cache",
        "X-Content-Type-Options": "nosniff",
    })


@vmstore_app.post("/api/v1/ui-assets/save-button")
async def get_save_button_image(
    request: LicenseRequest, claims: dict = Depends(authorize)
) -> Response:
    """Serve the 3106 GUARDAR artwork only after license + device attestation."""
    await require_resource_quota(request, "download")
    if os.environ.get("VM_PRIVATE_STORAGE_BACKEND") != "bridge":
        raise HTTPException(503, "Private Storage required.")
    try:
        data = await asyncio.to_thread(download_private, "3106", "ui_save_button")
    except (httpx.HTTPError, ValueError, RuntimeError):
        raise HTTPException(503, "Private save-button image unavailable.")
    if not data or len(data) > 2 * 1024 * 1024:
        raise HTTPException(503, "Invalid private image size.")
    encrypted = encrypt_private_response(data, request, claims, "save-button")
    return Response(encrypted, media_type="application/json", headers={
        "Cache-Control": "no-store, private",
        "Pragma": "no-cache",
        "X-Content-Type-Options": "nosniff",
    })


@vmstore_app.post("/api/v1/freefire/catalog")
async def freefire_catalog(request: FreeFireLookupRequest, claims: dict = Depends(authorize)) -> dict:
    await require_resource_quota(request, "catalog")
    return await discover_freefire_catalog(request.uid, request.region, "3106")


@vmstore_app.post("/api/v1/freefire/catalog/items")
async def freefire_catalog_items(request: FreeFireCatalogItemsRequest, claims: dict = Depends(authorize)) -> dict:
    await require_resource_quota(request, "catalog")
    return await get_freefire_catalog_items(request.region, "3106")


@vmstore_app.post("/api/v1/freefire/profile")
async def freefire_profile(
    request: FreeFireLookupRequest, http_request: Request, claims: dict = Depends(authorize)
) -> dict:
    await require_resource_quota(request, "catalog")
    payload = await fetch_freefire_profile(request.uid, request.region)
    snapshot = payload.get("equipmentSnapshot")
    profile_snapshot = snapshot.get("profileInfo") if isinstance(snapshot, dict) else None
    equipped_ids = profile_snapshot.get("clothes") if isinstance(profile_snapshot, dict) else None
    if not isinstance(equipped_ids, list) or not equipped_ids:
        payload["modelJob"] = {"status": "no_equipment_ids"}
        return payload
    if isinstance(snapshot, dict) and isinstance(snapshot.get("profileInfo"), dict):
        # Return the canonical rig immediately; Blender replaces it with the
        # approximate equipped outfit when the background job is ready.
        base_model_url = signed_model_url(str(http_request.base_url), BASE_GOLDEN_SAKURA_KEY)
        payload["baseModelURL"] = base_model_url
        payload["modelURL"] = base_model_url
        try:
            base_model = await asyncio.to_thread(
                private_asset_api_request, "/internal/download", "3106", "golden_sakura_model"
            )
            job = await create_3d_job(request.uid, request.region, snapshot, base_model)
            payload["modelJob"] = {
                "job_id": job.get("job_id"),
                "status": job.get("status"),
                "cache_key": job.get("cache_key"),
            }
            if job.get("status") == "ready" and job.get("cache_key"):
                payload["modelURL"] = signed_model_url(str(http_request.base_url), job["cache_key"])
        except (httpx.HTTPError, ValueError, RuntimeError) as exc:
            logger.warning("3106 Golden Sakura outfit generation unavailable error=%s", type(exc).__name__)
            payload["modelJob"] = {"status": "unavailable"}
    return payload


@vmstore_app.post("/api/v1/freefire/model/status")
async def freefire_model_status(
    request: ModelStatusRequest, http_request: Request, claims: dict = Depends(authorize)
) -> dict:
    await require_resource_quota(request, "catalog")
    try:
        job = await get_3d_job(request.job_id)
    except httpx.HTTPStatusError as exc:
        if exc.response.status_code == 404:
            raise HTTPException(404, "Model generation job not found.")
        raise HTTPException(503, "3D model worker unavailable.")
    except (httpx.HTTPError, ValueError, RuntimeError):
        raise HTTPException(503, "3D model worker unavailable.")
    result = {"job_id": job.get("job_id"), "status": job.get("status"), "error": job.get("error")}
    if job.get("status") == "ready" and job.get("cache_key"):
        try:
            result["modelURL"] = signed_model_url(str(http_request.base_url), job["cache_key"])
        except (ValueError, RuntimeError):
            raise HTTPException(503, "Signed model delivery is not configured.")
    return result


@vmstore_app.get("/api/v1/freefire/model/file/{filename}")
async def freefire_model_file(filename: str, expires: int, signature: str) -> Response:
    if not filename.endswith(".glb"):
        raise HTTPException(404, "Generated model file not found.")
    cache_key = filename[:-4]
    if not verify_model_signature(cache_key, expires, signature):
        raise HTTPException(403, "Signed model URL expired or invalid.")
    try:
        if hmac.compare_digest(cache_key, BASE_GOLDEN_SAKURA_KEY):
            # Serve the 3106-scoped canonical Golden Sakura rig from private storage.
            data = await asyncio.to_thread(
                private_asset_api_request, "/internal/download", "3106", "golden_sakura_model"
            )
        else:
            data = await download_glb(cache_key)
    except httpx.HTTPStatusError as exc:
        if exc.response.status_code == 404:
            raise HTTPException(404, "Generated model file not found.")
        raise HTTPException(503, "Generated model delivery unavailable.")
    except (httpx.HTTPError, ValueError, RuntimeError):
        raise HTTPException(503, "Generated model delivery unavailable.")
    if not data.startswith(b"glTF"):
        raise HTTPException(502, "Private model payload is not a valid GLB.")
    return Response(data, media_type="model/gltf-binary", headers={
        "Cache-Control": "private, no-store, max-age=0",
        "X-Content-Type-Options": "nosniff",
    })


@vmstore_app.post("/api/v1/patches/{slot}")
async def get_patch(slot: str, request: LicenseRequest, claims: dict = Depends(authorize)) -> Response:
    await require_resource_quota(request, "download")
    slot = slot.lower()
    if SLOT_NAME.fullmatch(slot) is None:
        raise HTTPException(404, "Unknown package.")
    allowed = claims.get("allowed_slots")
    if allowed is not None and (not isinstance(allowed, list) or slot not in allowed):
        raise HTTPException(403, "Package not authorized for license.")
    # Every request is independently license-checked above. Only the Render
    # server holds the private signing key. Do NOT reveal Storage URLs/keys
    # to the iOS application. The bridge is the canonical storage source.
    if os.environ.get("VM_PRIVATE_STORAGE_BACKEND") == "bridge":
        try:
            data = await asyncio.to_thread(private_asset_api_request, "/internal/download", "3106", slot)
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
    root, slots = read_manifest()
    entry = slots.get(slot)
    if not isinstance(entry, dict):
        raise HTTPException(404, "Unknown package.")
    filename, expected = entry.get("file"), entry.get("sha256")
    if not isinstance(filename, str) or not filename.endswith(".3105") or not isinstance(expected, str):
        raise HTTPException(503, "Invalid private package entry.")
    if re.fullmatch(r"[a-f0-9]{64}", expected) is None:
        raise HTTPException(503, "Invalid package digest.")
    target = (root / filename).resolve()
    if not target.is_relative_to(root) or not target.is_file():
        raise HTTPException(503, "Private package file unavailable.")
    try:
        size = target.stat().st_size
        if size == 0 or size > MAX_PACKAGE_BYTES:
            raise ValueError("Invalid package size.")
        raw = target.read_bytes()
    except (OSError, ValueError):
        raise HTTPException(503, "Private package file unavailable.")
    if hashlib.sha256(raw).hexdigest() != expected:
        raise HTTPException(503, "Private package digest mismatch.")
    encrypted = encrypt_private_response(raw, request, claims, slot)
    return Response(encrypted, media_type="application/json", headers={
        "Cache-Control": "no-store, private",
        "Pragma": "no-cache",
        "X-Content-Type-Options": "nosniff",
    })
