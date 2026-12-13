"""Authenticated server-to-server bridge to EXTERNAL-WORKER-3D.

The worker bearer token and URL-signing secret exist only in Render environment
variables. iOS receives a short-lived signed URL for a single generated GLB.
"""
from __future__ import annotations

import base64
import hashlib
import hmac
import os
import re
import time
from urllib.parse import urlencode

import httpx


def _settings() -> tuple[str, str]:
    base = os.environ.get("EXTERNAL_WORKER_3D_URL", "").strip().rstrip("/")
    token = os.environ.get("EXTERNAL_WORKER_3D_TOKEN", "").strip()
    if not token:
        # Derive a dedicated bridge credential from the provider key shared by
        # the active gateway and worker; the raw provider key never leaves Render.
        provider_key = (os.environ.get("FREEFIRE_API_KEY", "") or os.environ.get("FREE_FIRE_API_KEY", "")).strip()
        if provider_key:
            token = hmac.new(
                provider_key.encode("utf-8"),
                b"X-TERMINIO-EXTERNAL-WORKER-3D-V1",
                hashlib.sha256,
            ).hexdigest()
    if not base.startswith("https://") or not token:
        raise RuntimeError("EXTERNAL_WORKER_3D is not configured")
    return base, token


async def _worker_json(path: str, payload: dict) -> dict:
    base, token = _settings()
    async with httpx.AsyncClient(timeout=httpx.Timeout(30.0, connect=8.0)) as client:
        response = await client.post(
            base + path,
            json=payload,
            headers={"Authorization": "Bearer " + token, "Cache-Control": "no-store"},
        )
        response.raise_for_status()
        result = response.json()
    if not isinstance(result, dict):
        raise RuntimeError("Worker returned an invalid provider response")
    return result


async def get_player_profile(uid: str, region: str) -> dict:
    return await _worker_json("/v1/profile", {"uid": uid, "region": region})


async def get_player_stats(uid: str, region: str) -> dict:
    return await _worker_json("/v1/stats", {"uid": uid, "region": region})


async def create_job(uid: str, region: str, snapshot: dict, base_model_glb: bytes) -> dict:
    base, token = _settings()
    profile = snapshot.get("profileInfo") if isinstance(snapshot, dict) else None
    if not isinstance(profile, dict):
        raise ValueError("Missing equipment profile")
    if not isinstance(base_model_glb, bytes) or not base_model_glb.startswith(b"glTF") or not 1024 <= len(base_model_glb) <= 24 * 1024 * 1024:
        raise ValueError("Golden Sakura rigged base GLB is invalid")
    payload = {
        "uid": uid,
        "region": region,
        "avatar_id": profile.get("avatarId"),
        "equipment_snapshot": snapshot,
        "base_model_glb_b64": base64.b64encode(base_model_glb).decode("ascii"),
    }
    async with httpx.AsyncClient(timeout=httpx.Timeout(35.0, connect=8.0)) as client:
        response = await client.post(
            base + "/v1/jobs",
            json=payload,
            headers={"Authorization": "Bearer " + token, "Cache-Control": "no-store"},
        )
        response.raise_for_status()
        result = response.json()
    if not isinstance(result, dict) or result.get("status") not in {"queued", "processing", "ready"}:
        raise RuntimeError("Worker returned an invalid job response")
    return result


async def get_job(job_id: str) -> dict:
    if not re.fullmatch(r"[A-Za-z0-9_-]{1,80}", job_id):
        raise ValueError("Invalid model job identifier")
    base, token = _settings()
    async with httpx.AsyncClient(timeout=httpx.Timeout(20.0, connect=8.0)) as client:
        response = await client.get(
            base + "/v1/jobs/" + job_id,
            headers={"Authorization": "Bearer " + token, "Cache-Control": "no-store"},
        )
        response.raise_for_status()
        result = response.json()
    if not isinstance(result, dict):
        raise RuntimeError("Worker returned an invalid job response")
    return result


def signed_model_url(public_base: str, cache_key: str) -> str:
    if not re.fullmatch(r"[a-f0-9]{64}", cache_key):
        raise ValueError("Invalid GLB cache key")
    secret = os.environ.get("EXTERNAL_WORKER_3D_PROXY_SECRET", "").strip()
    if len(secret) < 48:
        provider_key = (os.environ.get("FREEFIRE_API_KEY", "") or os.environ.get("FREE_FIRE_API_KEY", "")).strip()
        if provider_key:
            secret = hmac.new(
                provider_key.encode("utf-8"),
                b"X-TERMINIO-GLB-PROXY-V1",
                hashlib.sha256,
            ).hexdigest()
    if len(secret) < 48:
        raise RuntimeError("GLB proxy signing secret is not configured")
    expires = int(time.time()) + 1800
    message = f"{cache_key}:{expires}".encode("ascii")
    signature = hmac.new(secret.encode("utf-8"), message, hashlib.sha256).hexdigest()
    base = public_base.rstrip("/")
    if not base.startswith("https://"):
        raise RuntimeError("Public model proxy must use HTTPS")
    return f"{base}/api/v1/freefire/model/file/{cache_key}.glb?{urlencode({'expires': expires, 'signature': signature})}"


def verify_model_signature(cache_key: str, expires: int, signature: str) -> bool:
    if not re.fullmatch(r"[a-f0-9]{64}", cache_key):
        return False
    if expires < int(time.time()) or expires > int(time.time()) + 1860:
        return False
    secret = os.environ.get("EXTERNAL_WORKER_3D_PROXY_SECRET", "").strip()
    if len(secret) < 48:
        provider_key = (os.environ.get("FREEFIRE_API_KEY", "") or os.environ.get("FREE_FIRE_API_KEY", "")).strip()
        if provider_key:
            secret = hmac.new(
                provider_key.encode("utf-8"),
                b"X-TERMINIO-GLB-PROXY-V1",
                hashlib.sha256,
            ).hexdigest()
    if len(secret) < 48:
        return False
    expected = hmac.new(
        secret.encode("utf-8"),
        f"{cache_key}:{expires}".encode("ascii"),
        hashlib.sha256,
    ).hexdigest()
    return hmac.compare_digest(expected, signature)


async def download_glb(cache_key: str) -> bytes:
    if not re.fullmatch(r"[a-f0-9]{64}", cache_key):
        raise ValueError("Invalid GLB cache key")
    base, token = _settings()
    async with httpx.AsyncClient(timeout=httpx.Timeout(90.0, connect=8.0)) as client:
        response = await client.get(
            base + "/v1/files/" + cache_key + ".glb",
            headers={"Authorization": "Bearer " + token, "Cache-Control": "no-store"},
        )
        response.raise_for_status()
        content_type = response.headers.get("content-type", "").split(";", 1)[0].lower()
        if content_type != "model/gltf-binary" or not response.content or len(response.content) > 32 * 1024 * 1024:
            raise RuntimeError("Worker returned an invalid GLB file")
        if not response.content.startswith(b"glTF"):
            raise RuntimeError("Worker returned a malformed GLB file")
        return response.content



async def verify_worker_bridge() -> bool:
    """Check bearer auth without creating a job or exposing any credential."""
    base, token = _settings()
    async with httpx.AsyncClient(timeout=httpx.Timeout(12.0, connect=5.0)) as client:
        response = await client.get(
            base + "/v1/jobs/__bridge_probe__",
            headers={"Authorization": "Bearer " + token, "Cache-Control": "no-store"},
        )
    if response.status_code == 404:
        return True
    if response.status_code == 401:
        return False
    response.raise_for_status()
    return True
