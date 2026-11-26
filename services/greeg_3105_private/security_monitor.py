"""Pseudonymous server-side monitoring and cross-instance traffic quotas.

The server signs security requests to private Supabase; no signing seed or
Supabase credentials are ever sent to mobile clients. A temporary outage of
distributed monitoring never removes the existing per-instance local limits.
"""
from __future__ import annotations

import asyncio
import hashlib
import hmac
import json
import logging
import os
from urllib.parse import urlsplit

import httpx

from services.greeg_3105_private.bridge import signed_request
from services.greeg_3105_private.rate_limit import SlidingWindowLimiter

logger = logging.getLogger("private_delivery.security")
_alerts = SlidingWindowLimiter(window_seconds=1800, max_subjects=4096)
_device_observations = SlidingWindowLimiter(window_seconds=600, max_subjects=4096)
APP_ID = "3105"
KINDS = {"ip", "key", "download", "catalog"}
CODES = {"license_denied", "device_mismatch", "suspicious_traffic",
         "private_storage_failure", "integrity_failure",
         "multiple_devices", "distributed_quota_exceeded"}


def fingerprint(text: str) -> str:
    pepper = os.environ.get("VM_SECURITY_HASH_PEPPER", "")
    if len(pepper) < 32:
        # Never log client-supplied credentials and never persist a weak hash.
        raise RuntimeError("Security hash pepper is missing or too short.")
    return hmac.new(pepper.encode("utf-8"), text.encode("utf-8"),
                    hashlib.sha256).hexdigest()


def _check_quota(kind: str, identity_hash: str, limit: int) -> bool:
    if kind not in KINDS or len(identity_hash) != 64 or not 1 <= limit <= 500:
        raise ValueError("Invalid quota request")
    if os.environ.get("VM_DISTRIBUTED_QUOTA_ENABLED") != "1":
        return True
    try:
        response = signed_request(
            APP_ID, "security", "quota", metadata={
                "kind": kind, "subject_hash": identity_hash, "limit": limit
            }
        )
        return response.json().get("allowed") is True
    except httpx.HTTPStatusError as exc:
        if exc.response.status_code == 429:
            _record("distributed_quota_exceeded", identity_hash, "warning")
            return False
        logger.warning("distributed_quota_unreachable", extra={"app": APP_ID})
    except (httpx.HTTPError, OSError, ValueError, RuntimeError, KeyError):
        logger.warning("distributed_quota_unreachable", extra={"app": APP_ID})
    # Security-sensitive distributed quotas fail closed. The caller will
    # reject the request rather than silently bypassing cross-instance limits.
    return False


async def allow(kind: str, identity_hash: str, limit: int) -> bool:
    return await asyncio.to_thread(_check_quota, kind, identity_hash, limit)


def _record(code: str, identity_hash: str, severity: str) -> None:
    if code not in CODES or severity not in ("warning", "critical"):
        raise ValueError("Invalid security event")
    if not _alerts.allow(code + ":" + identity_hash, 1):
        return
    if os.environ.get("VM_SECURITY_AUDIT_ENABLED") == "1":
        try:
            signed_request(APP_ID, "security", "event", metadata={
                "event_code": code, "subject_hash": identity_hash,
                "severity": severity
            })
        except (httpx.HTTPError, OSError, ValueError, RuntimeError, KeyError):
            logger.warning("security_audit_delivery_unavailable",
                           extra={"app": APP_ID, "event_code": code})
    # Optional admin-controlled webhook. Never include the raw key,
    # device ID, request body, original paths, or patch bytes.
    url = os.environ.get("VM_SECURITY_ALERT_WEBHOOK_URL", "")
    token = os.environ.get("VM_SECURITY_ALERT_WEBHOOK_TOKEN", "")
    parsed = urlsplit(url)
    if (parsed.scheme == "https" and parsed.hostname
            and not parsed.username and not parsed.password and token):
        try:
            response = httpx.post(
                url, json={"app_id": APP_ID, "event_code": code,
                           "severity": severity},
                headers={"Authorization": "Bearer " + token},
                timeout=4.0, follow_redirects=False,
            )
            response.raise_for_status()
        except httpx.HTTPError:
            logger.warning("security_alert_webhook_unavailable",
                           extra={"app": APP_ID, "event_code": code})


async def record(code: str, identity_hash: str,
                 severity: str = "warning") -> None:
    await asyncio.to_thread(_record, code, identity_hash, severity)


def _observe_device(license_hash: str, device_hash: str) -> None:
    """Report one successful licensed device pair per 10-minute interval."""
    if os.environ.get("VM_SECURITY_AUDIT_ENABLED") != "1":
        return
    pair = license_hash + ":" + device_hash
    if not _device_observations.allow(pair, limit=1):
        return
    try:
        response = signed_request(APP_ID, "security", "device", metadata={
            "license_hash": license_hash, "device_hash": device_hash
        })
        if response.json().get("anomaly") is True:
            _record("multiple_devices", license_hash, "warning")
    except (httpx.HTTPError, OSError, ValueError, RuntimeError, KeyError):
        logger.warning("device_anomaly_monitor_unavailable",
                       extra={"app": APP_ID})


async def observe_device(license_key: str, device_id: str) -> None:
    # Only call after the central license backend confirms a valid key.
    license_hash = fingerprint("license:" + license_key)
    device_hash = fingerprint("device:" + device_id)
    await asyncio.to_thread(_observe_device, license_hash, device_hash)
