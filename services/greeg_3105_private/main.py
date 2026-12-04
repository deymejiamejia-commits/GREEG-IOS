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
from pydantic import BaseModel, Field
from typing import Literal

MAX_PACKAGE_BYTES = 32 * 1024 * 1024
SLOT_NAME = re.compile(r"^[a-z][a-z0-9_]{1,49}$")
SUPPORTED_SLOTS = frozenset({
    "head", "neck", "chest", "drag",
    "bubbles", "nexus_logo", "holo_personaje",
    "sky_mia", "sky_scarface", "sky_nexus",
    "texture_goku", "texture_gordo", "texture_javier_miller",
    "texture_maduro_preso_2", "texture_maduro_normal", "texture_zelika_gordo", "texture_zelika_normal", "texture_presidente_el_salvador"
})
LEGACY_RECEIPT_SLOTS = frozenset({"morado", "celeste", "mia", "scarface", "cartas"})
# Must match the current 18-slot catalog emitted by nexus-private-storage-bridge.
# Legacy texture slots are intentionally excluded from the 3105 production catalog.
CATALOG_REQUIRED_SLOTS = frozenset({
    "head", "neck", "chest", "drag",
    "bubbles", "nexus_logo", "holo_personaje",
    "sky_mia", "sky_scarface", "sky_nexus",
    "texture_goku", "texture_gordo", "texture_javier_miller",
    "texture_maduro_preso_2", "texture_maduro_normal", "texture_zelika_gordo", "texture_zelika_normal", "texture_presidente_el_salvador"
})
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


class FreeFireLookupRequest(LicenseRequest):
    uid: str = Field(pattern=r"^[0-9]{5,15}$")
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
    if (http_request is not None
            and http_request.url.path.startswith("/api/v1/")
            and not http_request.url.path.startswith("/api/v1/attestation/")
            and os.environ.get("VM_CLIENT_ATTESTATION_REQUIRED") == "1"):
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
    if os.environ.get("VM_SECURITY_AUDIT_ENABLED") == "1":
        await security_monitor.observe_device(request.key, request.device_id)
    return claims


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
            or request.request_scope.startswith("/api/v1/patches/")
        ):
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
    return Response(raw, media_type="application/json", headers={
        "Cache-Control": "no-store, private",
        "Pragma": "no-cache",
        "X-Content-Type-Options": "nosniff",
    })


@app.post("/api/v1/freefire/profile")
async def freefire_profile(request: FreeFireLookupRequest, claims: dict = Depends(authorize)) -> dict:
    """Return public profile/rank/career data; provider credentials remain server-side."""
    await require_resource_quota(request, "catalog")
    api_key = os.environ.get("FREEFIRE_API_KEY", "").strip()
    if not api_key:
        raise HTTPException(503, "Free Fire profile service is not configured.")
    params = {"uid": request.uid, "region": request.region}
    headers = {
        "x-api-key": api_key,
        "User-Agent": "Nexus3105App/1.0",
        "Accept": "application/json, image/*",
    }
    timeout = httpx.Timeout(18.0, connect=6.0)
    try:
        async with httpx.AsyncClient(timeout=timeout, follow_redirects=False) as client:
            info_response = await client.get(
                "https://developers.freefirecommunity.com/api/v1/info",
                params=params, headers=headers
            )
            if info_response.status_code != 200:
                raise HTTPException(
                    info_response.status_code if info_response.status_code in (400, 401, 403, 404, 429) else 502,
                    "Free Fire profile provider rejected the request."
                )
            info = info_response.json()
            stats_response = await client.get(
                "https://developers.freefirecommunity.com/api/v1/stats",
                params=params, headers=headers
            )
            # Retry once for transient provider throttling or server failures.
            if stats_response.status_code == 429 or stats_response.status_code >= 500:
                await asyncio.sleep(0.6)
                stats_response = await client.get(
                    "https://developers.freefirecommunity.com/api/v1/stats",
                    params=params, headers=headers
                )
            if stats_response.status_code != 200:
                # Read only a documented, bounded provider error code. Never log
                # UID, API key, arbitrary response text, or response headers.
                import logging
                provider_code = None
                provider_message = None
                try:
                    error_payload = stats_response.json()
                    if isinstance(error_payload, dict):
                        candidate = error_payload.get("code")
                        if isinstance(candidate, str) and re.fullmatch(r"[A-Z0-9_]{3,24}", candidate):
                            provider_code = candidate
                        message_candidate = (
                            error_payload.get("message")
                            or error_payload.get("error")
                            or error_payload.get("detail")
                        )
                        if isinstance(message_candidate, str):
                            provider_message = message_candidate
                except ValueError:
                    provider_message = stats_response.text
                # Keep diagnostics useful while preventing secrets/identifiers from
                # entering logs. Never log arbitrary headers or the full body.
                if provider_message:
                    provider_message = provider_message[:240]
                    provider_message = re.sub(r"ffc_[A-Za-z0-9_-]{20,}", "[REDACTED_KEY]", provider_message)
                    provider_message = provider_message.replace(api_key, "[REDACTED_KEY]")
                    provider_message = provider_message.replace(request.uid, "[REDACTED_UID]")
                    provider_message = re.sub(r"[\\r\\n\\t]+", " ", provider_message)
                    provider_message = re.sub(r"[^A-Za-z0-9 _.,:;!?()\\[\\]{}<>/=+-]", "?", provider_message)
                logging.getLogger(__name__).warning(
                    "Free Fire stats provider returned HTTP %s (code=%s, message=%s, content_type=%s)",
                    stats_response.status_code,
                    provider_code or "unreported",
                    provider_message or "unreported",
                    stats_response.headers.get("content-type", "unknown")[:80],
                )
                if stats_response.status_code in (400, 404):
                    raise HTTPException(
                        stats_response.status_code,
                        "La API no encontró estadísticas para ese UID o región."
                    )
                if stats_response.status_code in (401, 403):
                    raise HTTPException(
                        503,
                        "La autenticación del proveedor de estadísticas necesita revisión."
                    )
                if stats_response.status_code == 429:
                    raise HTTPException(
                        503,
                        "La API de estadísticas está temporalmente limitada. Inténtalo más tarde."
                    )
                raise HTTPException(
                    502,
                    "El proveedor de estadísticas de Free Fire no está respondiendo correctamente."
                )
            try:
                stats = stats_response.json()
            except ValueError:
                raise HTTPException(502, "El proveedor devolvió estadísticas en un formato no válido.")
            if not isinstance(stats, dict):
                raise HTTPException(502, "El proveedor devolvió estadísticas con un formato no válido.")

            # Ban status is separate from rank/profile data. Failure to obtain
            # it is represented as unknown, never as a fabricated SAFE result.
            ban_data = None
            try:
                ban_response = await client.get(
                    "https://developers.freefirecommunity.com/api/v1/bancheck",
                    params={"uid": request.uid}, headers=headers
                )
                if ban_response.status_code == 200:
                    ban_data = ban_response.json()
            except (httpx.HTTPError, ValueError):
                ban_data = None

            basic = info.get("basicInfo") if isinstance(info, dict) else None
            profile_info = info.get("profileInfo") if isinstance(info, dict) else None
            if not isinstance(basic, dict) or not basic.get("nickname"):
                raise HTTPException(404, "Free Fire player was not found.")

            async def load_asset(item_id):
                if item_id in (None, "", 0, "0"):
                    return None
                try:
                    asset_response = await client.get(
                        "https://developers.freefirecommunity.com/api/v1/image",
                        params={"itemID": str(item_id)}, headers=headers
                    )
                    content_type = asset_response.headers.get("content-type", "").lower()
                    if asset_response.status_code == 200 and content_type.startswith("image/"):
                        return base64.b64encode(asset_response.content).decode("ascii")
                except httpx.HTTPError:
                    pass
                return None

            avatar_id = (
                basic.get("headPic")
                or (profile_info.get("avatarId") if isinstance(profile_info, dict) else None)
            )
            banner_id = basic.get("bannerId")
            avatar_image, banner_image = await asyncio.gather(
                load_asset(avatar_id), load_asset(banner_id)
            )
    except HTTPException:
        raise
    except (httpx.HTTPError, ValueError):
        raise HTTPException(502, "Free Fire profile provider is unavailable.")

    clan = info.get("clanBasicInfo") if isinstance(info, dict) else None
    credit = info.get("creditScoreInfo") if isinstance(info, dict) else None
    ban_result = ban_data.get("data") if isinstance(ban_data, dict) else None
    is_banned = ban_result.get("is_banned") if isinstance(ban_result, dict) else None
    game_version = (
        basic.get("releaseVersion")
        or os.environ.get("FREEFIRE_GAME_VERSION", "").strip()
        or None
    )
    return {
        "accountId": str(basic.get("accountId") or request.uid),
        "nickname": str(basic.get("nickname") or ""),
        "level": basic.get("level"),
        "region": str(basic.get("region") or request.region).lower(),
        "rank": basic.get("rank"),
        "maxRank": basic.get("maxRank"),
        "rankingPoints": basic.get("rankingPoints"),
        "csRank": basic.get("csRank"),
        "csMaxRank": basic.get("csMaxRank"),
        "csRankingPoints": basic.get("csRankingPoints"),
        "likes": basic.get("liked"),
        "seasonId": basic.get("seasonId"),
        "badgeId": basic.get("badgeId"),
        "bannerId": banner_id,
        "headPic": avatar_id,
        "title": basic.get("title"),
        "clanName": str(clan.get("clanName") or "Sin clan") if isinstance(clan, dict) else "Sin clan",
        "clanLevel": clan.get("clanLevel") if isinstance(clan, dict) else None,
        "clanMembers": clan.get("memberNum") if isinstance(clan, dict) else None,
        "creditScore": credit.get("creditScore") if isinstance(credit, dict) else None,
        "isBanned": is_banned,
        "gameVersion": game_version,
        "avatarImageBase64": avatar_image,
        "bannerImageBase64": banner_image,
        "stats": stats,
    }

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
