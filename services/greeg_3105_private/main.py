"""Private package delivery for GREEG-IOS / X TERMINIO 3105.

Server-side key verification is mandatory. No unlicensed raw .3105 access,
package enumeration endpoint or public filesystem mapping is provided.
"""
from __future__ import annotations

import asyncio
import hashlib
import hmac
import json
import os
import re
import time
from pathlib import Path
from urllib.parse import urlsplit

import httpx
from fastapi import Depends, FastAPI, HTTPException, Request
from services.greeg_3105_private.bridge import download_private, fetch_public_ui, signed_request, fetch_remote_config
from services.greeg_3105_private.rate_limit import SlidingWindowLimiter
from services.greeg_3105_private import security_monitor
from fastapi.responses import Response, JSONResponse, HTMLResponse
from pydantic import BaseModel, Field
from typing import Literal

MAX_PACKAGE_BYTES = 32 * 1024 * 1024
SLOT_NAME = re.compile(r"^[a-z][a-z0-9_]{1,49}$")
SUPPORTED_SLOTS = frozenset({
    "head", "neck", "chest", "drag", "magic",
    "neck_antena", "body_antena", "drag_antena",
    "pablo", "mencho", "neblusa", "cuadros", "tocino",
    "gregg_personalizado", "goku", "gordo", "zelika_gordo", "javier_miller", "maduro_preso_2"
})
LEGACY_RECEIPT_SLOTS = frozenset({"morado", "celeste", "mia", "scarface", "cartas"})
# Keep this allowlist in sync with vmstore-private-bridge's catalog upload
# validator. Both legacy route aliases and canonical Storage slots are present
# in the signed catalog; fps144 and aim_custom are optional compatibility entries.
CATALOG_REQUIRED_SLOTS = frozenset({
    "head", "neck", "chest", "drag", "magic", "neck_antena",
    "body_antena", "drag_antena", "pablo", "morty", "bicho_verde",
    "neblusa", "cuadros", "gregg_personalizado", "morado", "celeste",
    "mia", "scarface", "cartas", "mencho", "tocino",
})
CATALOG_OPTIONAL_SLOTS = frozenset({"fps144", "aim_custom", "goku", "gordo", "zelika_gordo", "javier_miller", "maduro_preso_2"})
app = FastAPI(title="GREEG 3105 Protected Delivery", docs_url=None, redoc_url=None, openapi_url=None)

# Per-instance throttling; keep health checks unblocked. IP address and
# license identifiers are never emitted to response bodies or log messages.
_private_request_limiter = SlidingWindowLimiter()


@app.middleware("http")
async def limit_untrusted_api_calls(request: Request, call_next):
    if request.url.path.startswith("/api/v1/"):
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
    key_id: str = Field(min_length=36, max_length=36, pattern=r"^[0-9a-fA-F-]{36}$")
    challenge_id: str = Field(min_length=36, max_length=36, pattern=r"^[0-9a-fA-F-]{36}$")
    challenge: str = Field(pattern=r"^[a-f0-9]{64}$")
    request_scope: str = Field(min_length=1, max_length=120)
    body_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    sent_at_ms: int
    client_signature: str = Field(min_length=80, max_length=128)


class LicenseRequest(BaseModel):
    key: str = Field(min_length=1, max_length=256)
    device_id: str = Field(min_length=1, max_length=128)
    app_id: Literal["3105"]
    attestation: ClientAttestationProof | None = None


class AttestationChallengeRequest(BaseModel):
    key: str = Field(min_length=1, max_length=256)
    device_id: str = Field(min_length=1, max_length=128)
    app_id: Literal["3105"]
    purpose: Literal["enroll", "request"]
    request_scope: str = Field(min_length=1, max_length=120)
    key_id: str | None = None


class AttestationRegisterRequest(BaseModel):
    key: str = Field(min_length=1, max_length=256)
    device_id: str = Field(min_length=1, max_length=128)
    app_id: Literal["3105"]
    challenge_id: str = Field(min_length=36, max_length=36, pattern=r"^[0-9a-fA-F-]{36}$")
    challenge: str = Field(pattern=r"^[a-f0-9]{64}$")
    key_id: str = Field(min_length=36, max_length=36, pattern=r"^[0-9a-fA-F-]{36}$")
    public_key_b64: str = Field(min_length=80, max_length=200)
    client_signature: str = Field(min_length=80, max_length=128)


async def authorize(request: LicenseRequest) -> dict:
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
    validator = os.environ.get("GREEG_3105_LICENSE_VALIDATE_URL", "")
    url = urlsplit(validator)
    if url.scheme != "https" or not url.hostname:
        raise HTTPException(503, "License validation is not configured.")
    try:
        async with httpx.AsyncClient(timeout=30, follow_redirects=False) as client:
            result = await client.post(validator, json=request.model_dump(include={"key", "device_id", "app_id"}))
    except httpx.HTTPError:
        raise HTTPException(503, "License validator unreachable.")
    if result.status_code != 200:
        if private_fingerprint and os.environ.get("VM_SECURITY_AUDIT_ENABLED") == "1":
            await security_monitor.record(
                "device_mismatch" if (isinstance(locals().get("claims"), dict)
                    and claims.get("state") == "device_mismatch") else "license_denied",
                private_fingerprint)
        raise HTTPException(403, "Not authorized.")
    try:
        claims = result.json()
    except ValueError:
        raise HTTPException(503, "License validator returned invalid JSON.")
    if not isinstance(claims, dict) or claims.get("valid") is not True:
        if private_fingerprint and os.environ.get("VM_SECURITY_AUDIT_ENABLED") == "1":
            await security_monitor.record(
                "device_mismatch" if (isinstance(locals().get("claims"), dict)
                    and claims.get("state") == "device_mismatch") else "license_denied",
                private_fingerprint)
        raise HTTPException(403, "Not authorized.")
    if os.environ.get("VM_SECURITY_AUDIT_ENABLED") == "1":
        await security_monitor.observe_device(request.key, request.device_id)
    return claims


def _client_hash(value: str) -> str:
    # The client signs SHA-256(raw license/device ID), so the server must use
    # the same deterministic digest for the registered key identity.
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def _attestation_bridge(action: str, metadata: dict) -> dict:
    try:
        response = signed_request("3105", "security", action, metadata=metadata)
        payload = response.json()
        if not isinstance(payload, dict):
            raise ValueError("Invalid attestation bridge response.")
        return payload
    except httpx.HTTPStatusError as exc:
        status = exc.response.status_code
        if status in (400, 403, 409):
            raise HTTPException(status, "Client attestation rejected.")
        raise HTTPException(503, "Attestation service unavailable.")
    except (httpx.HTTPError, OSError, ValueError, RuntimeError):
        raise HTTPException(503, "Attestation service unavailable.")


@app.post("/api/v1/attestation/challenge")
async def create_client_attestation_challenge(request: AttestationChallengeRequest) -> dict:
    await authorize(request)
    if request.purpose == "enroll" and request.key_id is not None:
        raise HTTPException(400, "Invalid enrollment request.")
    if request.purpose == "request" and not request.key_id:
        raise HTTPException(400, "Missing registered key identifier.")
    return _attestation_bridge("attest_challenge", {
        "purpose": request.purpose,
        "request_scope": request.request_scope,
        "key_id": request.key_id,
        "license_hash": _client_hash(request.key),
        "device_hash": _client_hash(request.device_id),
    })


@app.post("/api/v1/attestation/register")
async def register_client_attestation_key(request: AttestationRegisterRequest) -> dict:
    await authorize(request)
    return _attestation_bridge("attest_register", {
        "license_hash": _client_hash(request.key),
        "device_hash": _client_hash(request.device_id),
        "key_id": request.key_id.lower(),
        "challenge_id": request.challenge_id.lower(),
        "challenge": request.challenge,
        "public_key_b64": request.public_key_b64,
        "client_signature": request.client_signature,
    })


async def verify_client_attestation(
    request: LicenseRequest, raw_request: Request
) -> None:
    proof = request.attestation
    if proof is None:
        raise HTTPException(401, "Client attestation required.")
    expected_scope = raw_request.url.path
    if proof.request_scope != expected_scope:
        raise HTTPException(403, "Attestation scope mismatch.")
    canonical_body = json.dumps({
        "app_id": request.app_id,
        "device_id": request.device_id,
        "key": request.key,
    }, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
    expected_hash = hashlib.sha256(canonical_body).hexdigest()
    if not hmac.compare_digest(proof.body_sha256, expected_hash):
        raise HTTPException(403, "Attestation body hash mismatch.")
    if abs(int(time.time() * 1000) - proof.sent_at_ms) > 90_000:
        raise HTTPException(403, "Attestation timestamp expired.")
    _attestation_bridge("attest_verify", {
        "license_hash": _client_hash(request.key),
        "device_hash": _client_hash(request.device_id),
        "key_id": proof.key_id.lower(),
        "challenge_id": proof.challenge_id.lower(),
        "challenge": proof.challenge,
        "request_scope": proof.request_scope,
        "method": raw_request.method,
        "path": expected_scope,
        "body_sha256": proof.body_sha256,
        "sent_at_ms": proof.sent_at_ms,
        "client_signature": proof.client_signature,
    })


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


@app.head("/")
@app.get("/")
@app.head("/health")
@app.get("/health")
async def health() -> dict:
    return {"status": "ok"}


@app.get("/nexus-ui", response_class=HTMLResponse)
async def get_nexus_remote_interface() -> HTMLResponse:
    """Serve the remotely hosted NEXUS interface; no private catalog data is embedded."""
    try:
        page = Path(__file__).with_name("nexus_ui.html").read_text(encoding="utf-8")
    except OSError:
        raise HTTPException(503, "Remote interface unavailable.")
    return HTMLResponse(page, headers={
        "Cache-Control": "no-store, private",
        "Pragma": "no-cache",
        "X-Content-Type-Options": "nosniff",
        "Referrer-Policy": "no-referrer",
    })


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
                or not set(slots).issubset(CATALOG_REQUIRED_SLOTS | CATALOG_OPTIONAL_SLOTS)):
            raise ValueError("Incomplete private catalog.")
        for key, entry in slots.items():
            if not isinstance(entry, dict):
                raise ValueError("Malformed catalog entry.")
            if re.fullmatch(r"[0-9a-fA-F-]{36}", str(entry.get("packageID", ""))) is None:
                raise ValueError("Invalid package identity.")
            if re.fullmatch(r"[a-f0-9]{64}", str(entry.get("sha256", ""))) is None:
                raise ValueError("Invalid expected hash.")
        return raw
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


@app.post("/api/v1/catalog")
async def get_protected_catalog(
    request: LicenseRequest, raw_request: Request, claims: dict = Depends(authorize)
) -> Response:
    """Authorised metadata only. No public endpoint lists UUIDs or hashes."""
    await verify_client_attestation(request, raw_request)
    await require_resource_quota(request, "catalog")
    if os.environ.get("VM_PRIVATE_STORAGE_BACKEND") != "bridge":
        raise HTTPException(503, "Private catalog backend unavailable.")
    try:
        raw = await asyncio.to_thread(download_private, "3105", "catalog_metadata_v2")
    except (httpx.HTTPError, ValueError, RuntimeError):
        raise HTTPException(503, "Private metadata unavailable.")
    raw = _validate_private_metadata(raw)
    return Response(raw, media_type="application/json", headers={
        "Cache-Control": "no-store, private",
        "Pragma": "no-cache",
        "X-Content-Type-Options": "nosniff",
    })


@app.get("/api/v1/public-ui")
async def get_public_ui() -> Response:
    """Expose only published visual tokens/assets; never expose catalog paths or licenses."""
    try:
        payload = await asyncio.to_thread(fetch_public_ui, "3105")
    except (httpx.HTTPError, ValueError, RuntimeError):
        raise HTTPException(503, "Public UI configuration unavailable.")
    return JSONResponse(payload, headers={
        "Cache-Control": "no-store",
        "X-Content-Type-Options": "nosniff",
    })


@app.post("/api/v1/remote-config")
async def get_remote_app_config(
    request: LicenseRequest, raw_request: Request, claims: dict = Depends(authorize)
) -> Response:
    """Return the published declarative catalog and UI after license + P-256 attestation."""
    await verify_client_attestation(request, raw_request)
    await require_resource_quota(request, "catalog")
    try:
        payload = await asyncio.to_thread(fetch_remote_config, "3105")
    except (httpx.HTTPError, ValueError, RuntimeError):
        raise HTTPException(503, "Remote app configuration unavailable.")
    return JSONResponse(payload, headers={
        "Cache-Control": "no-store, private",
        "Pragma": "no-cache",
        "X-Content-Type-Options": "nosniff",
    })


@app.post("/api/v1/patches/{slot}")
async def get_package(
    slot: str, request: LicenseRequest, raw_request: Request,
    claims: dict = Depends(authorize)
) -> Response:
    await verify_client_attestation(request, raw_request)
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
        return Response(data, media_type="application/octet-stream", headers={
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
    return Response(contents, media_type="application/octet-stream", headers={
        "Cache-Control": "no-store, private",
        "Pragma": "no-cache",
        "X-Content-Type-Options": "nosniff",
    })
