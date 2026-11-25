"""Private package delivery for GREEG-IOS / X TERMINIO 3105.

Server-side key verification is mandatory. No unlicensed raw .3105 access,
package enumeration endpoint or public filesystem mapping is provided.
"""
from __future__ import annotations

import asyncio
from datetime import datetime, timezone
import hashlib
import json
import logging
import os
import re
from pathlib import Path
from urllib.parse import urlsplit

import httpx
from fastapi import Depends, FastAPI, HTTPException, Request
from services.greeg_3105_private.bridge import download_private, upload_private
from services.greeg_3105_private.rate_limit import SlidingWindowLimiter
from services.greeg_3105_private import security_monitor
from fastapi.responses import Response, JSONResponse
from pydantic import BaseModel, Field
from typing import Literal

MAX_PACKAGE_BYTES = 32 * 1024 * 1024
SLOT_NAME = re.compile(r"^[a-z][a-z0-9_]{1,49}$")
SUPPORTED_SLOTS = frozenset({
    "head", "neck", "chest", "drag", "magic",
    "neck_antena", "body_antena", "drag_antena",
    "pablo", "morty", "bicho_verde", "neblusa", "cuadros",
    "gregg_personalizado", "fps144"
})
LEGACY_RECEIPT_SLOTS = frozenset({"morado", "celeste", "mia", "scarface", "cartas", "mencho", "tocino"})
app = FastAPI(title="GREEG 3105 Protected Delivery", docs_url=None, redoc_url=None, openapi_url=None)
logger = logging.getLogger("private_delivery.auth")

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


class LicenseRequest(BaseModel):
    key: str = Field(min_length=1, max_length=256)
    device_id: str = Field(min_length=1, max_length=128)
    app_id: Literal["3105"]


async def authorize(request: LicenseRequest) -> dict:
    if os.environ.get("VM_SECURITY_LOCKDOWN") == "1":
        logger.warning("license_validation_blocked reason=security_lockdown")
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
            logger.error("license_validation_unavailable reason=security_hash_pepper_missing")
            raise HTTPException(503, "Security control unavailable.")
    if os.environ.get("VM_DISTRIBUTED_QUOTA_ENABLED") == "1":
        if not await security_monitor.allow("key", private_fingerprint, 45):
            raise HTTPException(429, "Rate limit exceeded.",
                                headers={"Retry-After": "60"})
    validator = os.environ.get("GREEG_3105_LICENSE_VALIDATE_URL", "")
    validator_token = os.environ.get("GREEG_3105_LICENSE_VALIDATOR_TOKEN", "").strip()
    url = urlsplit(validator)
    if url.scheme != "https" or not url.hostname or len(validator_token) < 32:
        logger.error(
            "license_validator_configuration_invalid",
            extra={
                "https_url_configured": url.scheme == "https" and bool(url.hostname),
                "validator_token_configured": len(validator_token) >= 32,
            },
        )
        raise HTTPException(503, "License validation is not configured.")

    # Render Free web services sleep after 15 minutes idle and can need
    # about a minute to wake. The iOS client allows 100 seconds, so use a
    # bounded retry window that fits inside that budget without weakening
    # authorization or accepting any non-200 validator response.
    # A sleeping Render Free validator may need close to a minute to wake.
    # Five short attempts cover that cold-start window while keeping the
    # complete operation under the iOS client's 110-second wait limit:
    # 5 x 8s request budget + 65s backoff = 105s worst case.
    retry_delays = (12.0, 15.0, 18.0, 20.0)
    result = None
    for attempt in range(5):
        try:
            async with httpx.AsyncClient(
                timeout=httpx.Timeout(8.0, connect=5.0),
                follow_redirects=False,
            ) as client:
                result = await client.post(
                    validator,
                    json=request.model_dump(),
                    headers={"Authorization": "Bearer " + validator_token},
                )
        except httpx.HTTPError as exc:
            if attempt < 4:
                logger.warning(
                    "license_validator_transport_retry attempt=%s error_type=%s",
                    attempt + 1, type(exc).__name__,
                )
                await asyncio.sleep(retry_delays[attempt])
                continue
            logger.error(
                "license_validator_unreachable error_type=%s",
                type(exc).__name__,
            )
            raise HTTPException(503, "License validator unreachable.")

        if result.status_code in {500, 502, 503, 504} and attempt < 4:
            logger.warning(
                "license_validator_transient_status status_code=%s attempt=%s",
                result.status_code, attempt + 1,
            )
            await asyncio.sleep(retry_delays[attempt])
            continue
        break

    if result is None:
        logger.error("license_validator_unreachable reason=no_response")
        raise HTTPException(503, "License validator unreachable.")
    if result.status_code != 200:
        if result.status_code == 429:
            raise HTTPException(429, "License validation rate limited.",
                                headers={"Retry-After": "60"})
        logger.error(
            "license_validator_rejected_request status_code=%s",
            result.status_code,
        )
        raise HTTPException(503, "License validator authentication or service failure.")
    try:
        claims = result.json()
    except ValueError:
        raise HTTPException(503, "License validator returned invalid JSON.")
    if not isinstance(claims, dict) or claims.get("valid") is not True:
        state = claims.get("state") if isinstance(claims, dict) else "invalid"
        if private_fingerprint and os.environ.get("VM_SECURITY_AUDIT_ENABLED") == "1":
            await security_monitor.record(
                "device_mismatch" if state == "device_mismatch" else "license_denied",
                private_fingerprint)
        raise HTTPException(403, detail={
            "message": "Not authorized.",
            "state": state if isinstance(state, str) else "invalid",
        })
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


@app.get("/health")
async def health() -> dict:
    return {"status": "ok"}


@app.post("/api/v1/validate")
async def validate_license(request: LicenseRequest) -> Response:
    """Mobile license proxy; validator credentials remain server-side."""
    try:
        claims = await authorize(request)
    except HTTPException as exc:
        if exc.status_code != 403:
            raise
        detail = exc.detail if isinstance(exc.detail, dict) else {}
        state = detail.get("state", "invalid")
        if state not in {"invalid", "expired", "revoked", "device_mismatch",
                         "device_required", "not_found", "invalid_key"}:
            state = "invalid"
        return JSONResponse(
            {"valid": False, "state": state},
            headers={
                "Cache-Control": "no-store",
                "Pragma": "no-cache",
                "X-Content-Type-Options": "nosniff",
            },
        )

    payload = {
        "valid": True,
        "state": claims.get("state") if isinstance(claims.get("state"), str) else "active",
    }
    expires = claims.get("expires")
    if isinstance(expires, (int, float)) and expires > 0:
        payload["expires_at"] = datetime.fromtimestamp(
            expires / 1000, tz=timezone.utc
        ).isoformat(timespec="milliseconds").replace("+00:00", "Z")
    return JSONResponse(
        payload,
        headers={
            "Cache-Control": "no-store",
            "Pragma": "no-cache",
            "X-Content-Type-Options": "nosniff",
        },
    )


def _validate_private_metadata(raw: bytes) -> bytes:
    """Validate private Storage catalog; never accept client-supplied metadata."""
    try:
        payload = json.loads(raw)
        if (not isinstance(payload, dict) or payload.get("app_id") != "3105"
                or payload.get("version") != 2):
            raise ValueError("Unexpected metadata format.")
        slots = payload.get("slots")
        expected_slots = SUPPORTED_SLOTS | LEGACY_RECEIPT_SLOTS
        if not isinstance(slots, dict) or set(slots) not in (expected_slots, expected_slots - {"fps144"}):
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



@app.on_event("startup")
async def publish_fps144_catalog_entry() -> None:
    """Publish FPS144 metadata only after the private object passes integrity checks."""
    package_id = os.environ.get("VM_FPS144_PACKAGE_ID", "").strip()
    expected_sha256 = os.environ.get("VM_FPS144_SHA256", "").strip().lower()
    if not package_id and not expected_sha256:
        return
    if (re.fullmatch(r"[0-9a-fA-F-]{36}", package_id) is None
            or re.fullmatch(r"[a-f0-9]{64}", expected_sha256) is None):
        raise RuntimeError("FPS144 catalog metadata is not configured correctly.")

    package = await asyncio.to_thread(download_private, "3105", "fps144")
    if (len(package) != 166889
            or not package.startswith(b"3105PATCH\x00")
            or hashlib.sha256(package).hexdigest() != expected_sha256):
        raise RuntimeError("FPS144 private package failed integrity verification.")

    current_catalog = await asyncio.to_thread(
        download_private, "3105", "catalog_metadata_v2"
    )
    _validate_private_metadata(current_catalog)
    catalog = json.loads(current_catalog)
    catalog["slots"]["fps144"] = {
        "packageID": package_id,
        "sha256": expected_sha256,
    }
    updated_catalog = json.dumps(
        catalog, sort_keys=True, separators=(",", ":")
    ).encode("utf-8")
    catalog_sha256 = hashlib.sha256(updated_catalog).hexdigest()

    if updated_catalog != current_catalog:
        await asyncio.to_thread(
            upload_private, "3105", "catalog_metadata_v2",
            updated_catalog, "catalog_metadata_v2", catalog_sha256
        )

    verified_catalog = await asyncio.to_thread(
        download_private, "3105", "catalog_metadata_v2"
    )
    _validate_private_metadata(verified_catalog)
    if verified_catalog != updated_catalog:
        raise RuntimeError("FPS144 catalog update was not confirmed.")

    verified_package = await asyncio.to_thread(download_private, "3105", "fps144")
    if hashlib.sha256(verified_package).hexdigest() != expected_sha256:
        raise RuntimeError("FPS144 package verification failed after catalog publication.")
    print("FPS144 private package and catalog entry verified for 3105.")
