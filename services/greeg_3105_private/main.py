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
    "gregg_personalizado"
})
LEGACY_RECEIPT_SLOTS = frozenset({"morado", "celeste", "mia", "scarface", "cartas", "mencho", "tocino"})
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


class LicenseRequest(BaseModel):
    key: str = Field(min_length=1, max_length=256)
    device_id: str = Field(min_length=1, max_length=128)
    app_id: Literal["3105"]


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
            result = await client.post(validator, json=request.model_dump())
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


def _validate_private_metadata(raw: bytes) -> bytes:
    """Validate private Storage catalog; never accept client-supplied metadata."""
    try:
        payload = json.loads(raw)
        if (not isinstance(payload, dict) or payload.get("app_id") != "3105"
                or payload.get("version") != 2):
            raise ValueError("Unexpected metadata format.")
        slots = payload.get("slots")
        if not isinstance(slots, dict) or set(slots) != SUPPORTED_SLOTS | LEGACY_RECEIPT_SLOTS:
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


# Temporary, narrowly scoped publisher for the two approved hologram payloads.
# It is disabled unless VM_PRIVATE_PUBLISH_TOKEN is set in the Render environment.
_PRIVATE_PUBLISH_ITEMS = {
    "morty": {
        "packageID": "D91E48BD-8344-415B-92E8-567ACDBA4D45",
        "sha256": "002e3cf3f2ab513bd2cb9aa13f20e6dde89bcdf24f15de90451b43588ccb3f57",
        "size": 1488266,
    },
    "bicho_verde": {
        "packageID": "8A11203C-A26D-4702-A379-10EEC8DEEBA8",
        "sha256": "41737f11eddea8d068c3e017934d4de9e8e2a96b4f15440eb31f63367226e8d1",
        "size": 1488272,
    },
}


@app.post("/internal/private-publish/{slot}")
async def internal_private_publish(slot: str, request: Request) -> dict:
    configured = os.environ.get("VM_PRIVATE_PUBLISH_TOKEN", "")
    supplied = request.headers.get("X-VM-Publish-Token", "")
    if not configured or not supplied or not hmac.compare_digest(configured, supplied):
        raise HTTPException(404, "Not found.")
    item = _PRIVATE_PUBLISH_ITEMS.get(slot)
    if item is None:
        raise HTTPException(404, "Unknown package.")
    payload = await request.body()
    if (len(payload) != item["size"]
            or not payload.startswith(b"3105PATCH" + bytes([0]))
            or not hmac.compare_digest(hashlib.sha256(payload).hexdigest(), item["sha256"])):
        raise HTTPException(400, "Package integrity check failed.")
    try:
        await asyncio.to_thread(
            upload_private, "3105", slot, payload,
            item["packageID"], item["sha256"]
        )
        # Do not publish catalog metadata until both package objects are
        # present and match the pinned package identities.
        for candidate, expected in _PRIVATE_PUBLISH_ITEMS.items():
            downloaded = await asyncio.to_thread(download_private, "3105", candidate)
            if not hmac.compare_digest(hashlib.sha256(downloaded).hexdigest(), expected["sha256"]):
                raise ValueError("Stored package integrity check failed.")
        raw_catalog = await asyncio.to_thread(download_private, "3105", "catalog_metadata_v2")
        catalog = json.loads(raw_catalog)
        if (not isinstance(catalog, dict)
                or catalog.get("version") != 2
                or catalog.get("app_id") != "3105"
                or not isinstance(catalog.get("slots"), dict)
                or set(catalog["slots"]) != SUPPORTED_SLOTS | LEGACY_RECEIPT_SLOTS):
            raise ValueError("Existing private catalog does not match the app allowlist.")
        for candidate, expected in _PRIVATE_PUBLISH_ITEMS.items():
            catalog["slots"][candidate] = {
                "packageID": expected["packageID"],
                "sha256": expected["sha256"],
            }
        updated = json.dumps(catalog, sort_keys=True, separators=(",", ":")).encode("utf-8")
        digest = hashlib.sha256(updated).hexdigest()
        await asyncio.to_thread(
            upload_private, "3105", "catalog_metadata_v2",
            updated, "catalog_metadata_v2", digest
        )
        verified = await asyncio.to_thread(download_private, "3105", "catalog_metadata_v2")
        if not hmac.compare_digest(hashlib.sha256(verified).hexdigest(), digest):
            raise ValueError("Updated catalog verification failed.")
    except (httpx.HTTPError, ValueError, RuntimeError, KeyError, TypeError):
        raise HTTPException(503, "Private publish operation failed.")
    return {"ok": True, "uploaded": slot, "catalog_updated": True}
