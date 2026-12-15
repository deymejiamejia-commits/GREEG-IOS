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
import logging
import os
import re
from pathlib import Path
from urllib.parse import urlsplit

import httpx
import time
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from cryptography.hazmat.primitives.kdf.x963kdf import X963KDF
from fastapi import Depends, FastAPI, HTTPException, Request
from services.greeg_3105_private.bridge import download_private, client_attestation_request, license_validate, license_sync
from services.greeg_3105_private.freefire_catalog import discover_freefire_catalog, get_freefire_catalog_items
from services.greeg_3105_private.nexus_ui import render_nexus_ui
from services.greeg_3105_private.rate_limit import SlidingWindowLimiter
from services.greeg_3105_private import security_monitor
from services.external_worker_3d import create_job as create_3d_job, get_job as get_3d_job, get_player_profile, get_player_stats, signed_model_url, verify_model_signature, download_glb, verify_worker_bridge
from fastapi.responses import Response, JSONResponse, FileResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field
from typing import Literal

MAX_PACKAGE_BYTES = 32 * 1024 * 1024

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



SLOT_NAME = re.compile(r"^[a-z][a-z0-9_]{1,49}$")
SUPPORTED_SLOTS = frozenset({
    # 25 claves activas: controles, hologramas y texturas; CIELO MOD eliminado.
    "head", "neck", "chest", "drag",
    "head_antena", "body_antena", "neck_antena", "drag_antena",
    "holo_calavera", "holo_fuego", "holo_hallowen", "holo_sangre",
    "holo_gregg_logo", "holo_morty", "holo_bicho_raro", "holo_verde",
    "texture_goku", "texture_gordo", "texture_javier_miller",
    "texture_maduro_nike", "texture_maduro_normal", "texture_maduro_preso_2",
    "texture_presidente_el_salvador", "texture_zelika_gordo", "texture_zelika_normal",
})
# Must match the 25 canonical slots emitted by the private Supabase catalog.
CATALOG_REQUIRED_SLOTS = frozenset({
    "head", "neck", "chest", "drag",
    "head_antena", "body_antena", "neck_antena", "drag_antena",
    "holo_calavera", "holo_fuego", "holo_hallowen", "holo_sangre",
    "holo_gregg_logo", "holo_morty", "holo_bicho_raro", "holo_verde",
    "texture_goku", "texture_gordo", "texture_javier_miller",
    "texture_maduro_nike", "texture_maduro_normal", "texture_maduro_preso_2",
    "texture_presidente_el_salvador", "texture_zelika_gordo", "texture_zelika_normal",
})
CATALOG_OPTIONAL_SLOTS = frozenset()
app = FastAPI(title="X TERMINIO 3105 Protected Delivery", docs_url=None, redoc_url=None, openapi_url=None)


@app.on_event("startup")
async def check_external_worker_bridge() -> None:
    try:
        if await verify_worker_bridge():
            logging.getLogger(__name__).info("External 3D worker bridge authentication: ok")
        else:
            logging.getLogger(__name__).error("External 3D worker bridge authentication: rejected")
    except Exception as exc:
        logging.getLogger(__name__).warning(
            "External 3D worker bridge check unavailable error=%s", type(exc).__name__
        )


INTERFACE_DIRECTORY = Path(__file__).with_name("interface_v1")


@app.get("/ui/v1/manifest.json", include_in_schema=False)
async def interface_manifest() -> FileResponse:
    return FileResponse(
        INTERFACE_DIRECTORY / "manifest.json",
        media_type="application/json",
        headers={"Cache-Control": "no-store"},
    )


app.mount("/ui/v1", StaticFiles(directory=INTERFACE_DIRECTORY), name="interface-v1")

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
    crypto_version: Literal[1, 2] = 1
    attestation: ClientAttestationProof | None = None


class FreeFireLookupRequest(LicenseRequest):
    uid: str = Field(pattern=r"^[0-9]{5,15}$")
    region: Literal["sg", "ind", "br"] = "br"

class ModelStatusRequest(FreeFireLookupRequest):
    job_id: str = Field(min_length=1, max_length=80)


class FreeFireCatalogItemsRequest(LicenseRequest):
    region: Literal["sg", "ind", "br"] = "br"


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

@app.get("/nexus-admin", include_in_schema=False)
async def nexus_admin_page() -> FileResponse:
    return FileResponse(
        INTERFACE_DIRECTORY / "nexus-admin.html",
        media_type="text/html",
        headers={"Cache-Control": "no-store", "X-Robots-Tag": "noindex, nofollow"},
    )


@app.post("/api/nexus-admin", include_in_schema=False)
async def nexus_admin_proxy(request: Request) -> Response:
    configured = os.environ.get("NEXUS_CATALOG_ADMIN_TOKEN", "").strip()
    presented = request.headers.get("X-Nexus-Admin-Token", "").strip()
    if len(configured) < 40 or not hmac.compare_digest(presented, configured):
        raise HTTPException(401, "Acceso administrador no autorizado.")
    raw = await request.body()
    if not raw or len(raw) > 48_000_000:
        raise HTTPException(413, "Solicitud demasiado grande.")
    base = os.environ.get("PRIVATE_ASSET_API_URL", "").strip()
    api_key = os.environ.get("PRIVATE_ASSET_API_KEY", "").strip()
    if not base.startswith("https://") or not api_key:
        raise HTTPException(503, "Catálogo privado no configurado.")
    try:
        async with httpx.AsyncClient(timeout=httpx.Timeout(75.0, connect=8.0), follow_redirects=False) as client:
            upstream = await client.post(
                base,
                content=raw,
                headers={
                    "apikey": api_key,
                    "X-Nexus-Admin-Token": configured,
                    "Content-Type": "application/json",
                    "Cache-Control": "no-store",
                },
            )
    except httpx.HTTPError:
        raise HTTPException(503, "Servidor del catálogo no disponible.")
    try:
        payload = upstream.json()
    except ValueError:
        payload = {"error": "Respuesta inválida del catálogo."}
    return JSONResponse(
        status_code=upstream.status_code,
        content=payload,
        headers={"Cache-Control": "no-store", "X-Content-Type-Options": "nosniff"},
    )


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
        # NEXUS keys are valid for both apps, but each app keeps an isolated
        # license row and must be signed with its own Ed25519 service identity.
        for app_id in ("3105", "3106"):
            await asyncio.to_thread(
                license_sync, app_id, payload.license_hash, payload.expires_at
            )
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
        if (not isinstance(slots, dict)
                or not CATALOG_REQUIRED_SLOTS.issubset(slots)
                or not all(isinstance(key, str) and SLOT_NAME.fullmatch(key) for key in slots)):
            raise ValueError("Incomplete private catalog.")
        # Strip retired/unknown metadata before encryption; clients receive only
        # the 25 slots supported by the current 3105 app.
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
        if not request.key_id or not (
            request.request_scope == "/api/v1/catalog"
            or request.request_scope == "/api/v1/freefire/profile"
            or request.request_scope == "/api/v1/freefire/model/status"
            or request.request_scope.startswith("/api/v1/freefire/catalog")
            or request.request_scope.startswith("/api/v1/patches/")
        ):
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
            client_attestation_request, "3105", "attest_challenge", metadata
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
        logging.getLogger(__name__).error(
            "3105 attestation stage=challenge bridge_status=%s reason=%s",
            exc.response.status_code, reason
        )
        # A stale local key id can outlive its server-side registration.
        # Tell the client to rotate and enroll once instead of masking this
        # recoverable state as an upstream outage.
        if exc.response.status_code == 403 and reason in {
            "client_key_unavailable", "client_key_not_registered"
        }:
            raise HTTPException(409, "Client attestation key must be re-enrolled.")
        raise HTTPException(503, "Attestation challenge service unavailable.")
    except (httpx.HTTPError, ValueError, RuntimeError) as exc:
        logging.getLogger(__name__).error(
            "3105 attestation stage=challenge error=%s", type(exc).__name__
        )
        raise HTTPException(503, "Attestation challenge service unavailable.")


@app.post("/api/v1/attestation/register")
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
        raw = await asyncio.to_thread(private_asset_api_request, "/internal/catalog", "3105")
    except httpx.HTTPStatusError as exc:
        reason = "non_json_response"
        try:
            payload = exc.response.json()
            candidate = payload.get("error") if isinstance(payload, dict) else None
            if isinstance(candidate, str) and candidate and len(candidate) <= 80:
                reason = candidate
        except (ValueError, TypeError):
            pass
        logging.getLogger(__name__).error(
            "3105 catalog bridge rejected status=%s reason=%s",
            exc.response.status_code, reason
        )
        raise HTTPException(503, "Private metadata unavailable.")
    except (httpx.HTTPError, ValueError, RuntimeError) as exc:
        logging.getLogger(__name__).error(
            "3105 catalog bridge failed error=%s", type(exc).__name__
        )
        raise HTTPException(503, "Private metadata unavailable.")
    raw = _validate_private_metadata(raw)
    encrypted = encrypt_private_response(raw, request, claims, "catalog")
    return Response(encrypted, media_type="application/json", headers={
        "Cache-Control": "no-store, private",
        "Pragma": "no-cache",
        "X-Content-Type-Options": "nosniff",
    })


def _siambhau_career_stats(payload: object, uid: str) -> dict:
    if not isinstance(payload, dict) or payload.get("success") is not True:
        return {}
    if str(payload.get("uid")) != uid or payload.get("gamemode") != "br" or payload.get("matchmode") != "CAREER":
        return {}
    source = payload.get("stats")
    if not isinstance(source, dict):
        return {}

    result = {}
    for source_mode, target_mode in (
        ("solostats", "brCareer_solo"),
        ("duostats", "brCareer_duo"),
        ("quadstats", "brCareer_squad"),
    ):
        mode = source.get(source_mode)
        if not isinstance(mode, dict) or str(mode.get("accountid")) != uid:
            continue
        details = mode.get("detailedstats")
        details = details if isinstance(details, dict) else {}
        counters = {
            "Partidas": mode.get("gamesplayed"),
            "Victorias": mode.get("wins"),
            "Eliminaciones": mode.get("kills"),
            "Muertes": details.get("deaths"),
            "Eliminaciones de cabeza": details.get("headshotkills"),
            "Daño total": details.get("damage"),
        }
        metrics = {label: value for label, value in counters.items() if type(value) is int and value >= 0}
        for label, numerator, denominator, percent in (
            ("Victorias %", "Victorias", "Partidas", True),
            ("K/D", "Eliminaciones", "Muertes", False),
            ("Eliminaciones de cabeza %", "Eliminaciones de cabeza", "Eliminaciones", True),
            ("Daño por partida", "Daño total", "Partidas", False),
        ):
            if numerator in metrics and metrics.get(denominator, 0) > 0:
                ratio = metrics[numerator] / metrics[denominator]
                metrics[label] = f"{ratio:.2%}" if percent else round(ratio, 2)
        if metrics:
            result[target_mode] = metrics
    return result


async def _load_siambhau_profile(client: httpx.AsyncClient, uid: str, region: str) -> dict | None:
    key = os.environ.get("SIAMBHAU_API_KEY", "").strip()
    if not key:
        return None
    try:
        response = await client.get(
            "https://siambhau69.eu.cc/freefireinfo/bhau",
            params={"uid": uid, "region": region.upper(), "key": key},
            timeout=6.0,
        )
        if response.status_code != 200:
            return None
        payload = response.json()
    except (httpx.HTTPError, ValueError):
        return None

    basic_info = payload.get("basicInfo") if isinstance(payload, dict) else None
    if not isinstance(basic_info, dict) or str(basic_info.get("accountId")) != uid:
        return None
    nickname = basic_info.get("nickname")
    return payload if isinstance(nickname, str) and nickname.strip() else None


async def _load_siambhau_outfit(client: httpx.AsyncClient, uid: str, region: str) -> str | None:
    """Return only the official provider's outfit preview image; never expose the provider key."""
    key = os.environ.get("SIAMBHAU_API_KEY", "").strip()
    if not key:
        return None
    try:
        response = await client.get(
            "https://siambhau69.eu.cc/outfits/outfit",
            params={"uid": uid, "region": region.upper(), "key": key},
            timeout=12.0,
        )
        content_type = response.headers.get("content-type", "").lower()
        if (response.status_code != 200 or not content_type.startswith("image/")
                or not response.content or len(response.content) > 4 * 1024 * 1024):
            logging.getLogger(__name__).warning(
                "SiamBhau outfit preview unavailable (HTTP %s)", response.status_code
            )
            return None
        return base64.b64encode(response.content).decode("ascii")
    except (httpx.HTTPError, ValueError):
        logging.getLogger(__name__).warning("SiamBhau outfit preview unavailable")
        return None


async def _load_siambhau_career(client: httpx.AsyncClient, uid: str, region: str) -> dict:
    key = os.environ.get("SIAMBHAU_API_KEY", "").strip()
    if not key:
        return {}
    try:
        response = await client.get(
            "https://siambhau69.eu.cc/freefireinfo/stats",
            params={"uid": uid, "region": region.upper(), "gamemode": "br",
                    "matchmode": "CAREER", "key": key},
            timeout=6.0,
        )
        if response.status_code == 200:
            return _siambhau_career_stats(response.json(), uid)
        logging.getLogger(__name__).warning("SiamBhau career stats unavailable (HTTP %s)", response.status_code)
    except (httpx.HTTPError, ValueError):
        logging.getLogger(__name__).warning("SiamBhau career stats unavailable")
    return {}


@app.post("/api/v1/freefire/catalog")
async def freefire_catalog(request: FreeFireLookupRequest, claims: dict = Depends(authorize)) -> dict:
    await require_resource_quota(request, "catalog")
    return await discover_freefire_catalog(request.uid, request.region, "3105")


@app.post("/api/v1/freefire/catalog/items")
async def freefire_catalog_items(request: FreeFireCatalogItemsRequest, claims: dict = Depends(authorize)) -> dict:
    await require_resource_quota(request, "catalog")
    return await get_freefire_catalog_items(request.region, "3105")


@app.post("/api/v1/freefire/profile")
async def freefire_profile(
    request: FreeFireLookupRequest, http_request: Request, claims: dict = Depends(authorize)
) -> dict:
    """Return profile data and queue a rigged outfit on the private Golden Sakura base."""
    await require_resource_quota(request, "catalog")
    payload = await fetch_freefire_profile(request.uid, request.region)
    snapshot = payload.get("equipmentSnapshot")
    profile_snapshot = snapshot.get("profileInfo") if isinstance(snapshot, dict) else None
    equipped_ids = profile_snapshot.get("clothes") if isinstance(profile_snapshot, dict) else None
    if not isinstance(equipped_ids, list) or not equipped_ids:
        payload["modelJob"] = {"status": "no_equipment_ids"}
        return payload
    if isinstance(snapshot, dict) and isinstance(snapshot.get("profileInfo"), dict):
        # Return the canonical rig immediately as the first renderable model.
        # Outfit reconstruction is queued separately and may replace it later.
        base_model_url = signed_model_url(str(http_request.base_url), BASE_GOLDEN_SAKURA_KEY)
        payload["baseModelURL"] = base_model_url
        payload["modelURL"] = base_model_url
        try:
            # Queueing returns a job ID; it must never hold the UI waiting for Blender.
            base_model = await asyncio.to_thread(
                download_private, "3105", "golden_sakura_model"
            )
            job = await create_3d_job(request.uid, request.region, snapshot, base_model)
            payload["modelJob"] = {
                "job_id": job.get("job_id"),
                "status": job.get("status"),
                "cache_key": job.get("cache_key"),
            }
            if job.get("status") == "ready" and job.get("cache_key"):
                payload["modelURL"] = signed_model_url(str(http_request.base_url), job["cache_key"])
            else:
                # Preserve the immediately available Sakura while the outfit job runs.
                payload["modelURL"] = base_model_url
        except (httpx.HTTPError, ValueError, RuntimeError) as exc:
            logging.getLogger(__name__).warning("3105 rigged outfit generation unavailable error=%s", type(exc).__name__)
            payload["modelJob"] = {"status": "unavailable"}
            payload["modelURL"] = base_model_url
    return payload


@app.post("/api/v1/freefire/model/status")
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


@app.get("/api/v1/freefire/model/file/{filename}")
async def freefire_model_file(filename: str, expires: int, signature: str) -> Response:
    if not filename.endswith(".glb"):
        raise HTTPException(404, "Generated model file not found.")
    cache_key = filename[:-4]
    if not verify_model_signature(cache_key, expires, signature):
        raise HTTPException(403, "Signed model URL expired or invalid.")
    try:
        if hmac.compare_digest(cache_key, BASE_GOLDEN_SAKURA_KEY):
            # Serve the canonical Sakura rig directly from private storage.
            # This path does not wait for Blender or outfit reconstruction.
            data = await asyncio.to_thread(
                download_private, "3105", "golden_sakura_model"
            )
        else:
            data = await download_glb(cache_key)
    except httpx.HTTPStatusError as exc:
        if exc.response.status_code == 404:
            raise HTTPException(404, "Generated model file not found.")
        raise HTTPException(503, "Model delivery unavailable.")
    except (httpx.HTTPError, ValueError, RuntimeError):
        raise HTTPException(503, "Model delivery unavailable.")
    if not data.startswith(b"glTF"):
        raise HTTPException(502, "Private model payload is not a valid GLB.")
    return Response(data, media_type="model/gltf-binary", headers={
        "Cache-Control": "private, max-age=300",
        "X-Content-Type-Options": "nosniff",
    })


async def fetch_freefire_profile(uid: str, region: str) -> dict:
    """Return the verified live profile and equipped IDs from Free Fire Community API."""
    try:
        provider_region = {"sac": "br", "latam": "br", "na": "br", "us": "br"}.get(
            str(region or "").strip().lower(), str(region or "").strip().lower()
        )
        info, stats = await asyncio.gather(
            get_player_profile(uid, provider_region),
            get_player_stats(uid, provider_region),
            return_exceptions=True,
        )
        if isinstance(info, Exception):
            raise HTTPException(502, "Free Fire Community profile provider is unavailable.")
        basic = info.get("basicInfo") if isinstance(info, dict) else None
        profile_info = info.get("profileInfo") if isinstance(info, dict) else None
        if not isinstance(basic, dict) or str(basic.get("accountId", "")) != uid:
            raise HTTPException(404, "Free Fire player was not found or UID did not match.")
        if not isinstance(profile_info, dict):
            raise HTTPException(502, "Free Fire provider returned no profileInfo.")
        clothes_source = profile_info.get("clothes", [])
        equipped_clothing_ids: list[str] = []
        if isinstance(clothes_source, list):
            for item in clothes_source[:32]:
                candidate = item.get("id", item.get("itemId")) if isinstance(item, dict) else item
                text_id = str(candidate) if candidate is not None else ""
                if text_id.isdigit() and len(text_id) <= 16 and text_id not in equipped_clothing_ids:
                    equipped_clothing_ids.append(text_id)
        profile_region = str(basic.get("region") or region).lower()
        clan = info.get("clanBasicInfo") if isinstance(info, dict) else None
        credit = info.get("creditScoreInfo") if isinstance(info, dict) else None
        stats_data = stats if isinstance(stats, dict) else {}
    except HTTPException:
        raise
    except Exception as exc:
        logging.getLogger(__name__).warning(
            "Free Fire Community profile request failed error=%s", type(exc).__name__
        )
        raise HTTPException(502, "Free Fire Community profile provider is unavailable.")

    avatar_id = profile_info.get("avatarId") or basic.get("headPic")
    return {
        "accountId": uid,
        "nickname": str(basic.get("nickname") or ""),
        "level": basic.get("level"),
        "region": profile_region,
        "rank": basic.get("rank"),
        "maxRank": basic.get("maxRank"),
        "rankingPoints": basic.get("rankingPoints"),
        "csRank": basic.get("csRank"),
        "csMaxRank": basic.get("csMaxRank"),
        "csRankingPoints": basic.get("csRankingPoints"),
        "likes": basic.get("liked"),
        "seasonId": basic.get("seasonId"),
        "badgeId": basic.get("badgeId"),
        "bannerId": basic.get("bannerId"),
        "headPic": avatar_id,
        "title": basic.get("title"),
        "clanName": str(clan.get("clanName") or "Sin clan") if isinstance(clan, dict) else "Sin clan",
        "clanLevel": clan.get("clanLevel") if isinstance(clan, dict) else None,
        "clanMembers": clan.get("memberNum") if isinstance(clan, dict) else None,
        "creditScore": credit.get("creditScore") if isinstance(credit, dict) else None,
        "isBanned": None,
        "gameVersion": basic.get("releaseVersion"),
        "avatarImageBase64": None,
        "bannerImageBase64": None,
        "equippedClothingIDs": equipped_clothing_ids,
        "equipmentSnapshot": {"profileInfo": {"avatarId": avatar_id, "clothes": equipped_clothing_ids}},
        "outfitPreviewImageBase64": None,
        "stats": stats_data,
        "statsAvailable": bool(stats_data),
    }

@app.post("/api/v1/patches/{slot}")
async def get_package(
    slot: str, request: LicenseRequest, claims: dict = Depends(authorize)
) -> Response:
    await require_resource_quota(request, "download")
    if SLOT_NAME.fullmatch(slot) is None:
        raise HTTPException(404, "Unknown package.")
    permitted = claims.get("allowed_slots")
    if permitted is not None and (not isinstance(permitted, list) or slot not in permitted):
        raise HTTPException(403, "Slot not permitted for this key.")
    # Every request is independently license-checked above. Only the Render
    # server holds the private signing key. Do NOT reveal Storage URLs/keys
    # to the iOS application. The bridge is the canonical storage source.
    if os.environ.get("VM_PRIVATE_STORAGE_BACKEND") == "bridge":
        try:
            data = await asyncio.to_thread(private_asset_api_request, "/internal/download", "3105", slot)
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
