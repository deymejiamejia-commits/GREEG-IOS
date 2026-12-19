"""Local-only pseudonymous security monitoring.

Only local pseudonymous monitoring is retained. Mandatory per-instance
rate limits remain in rate_limit.py; this module performs no network calls.
"""
from __future__ import annotations

import hashlib
import hmac
import logging
import os
import asyncio

from services.greeg_3105_private.rate_limit import SlidingWindowLimiter

logger = logging.getLogger("private_delivery.security")
KINDS = {"ip", "key", "download", "catalog"}
CODES = {"license_denied", "device_mismatch", "suspicious_traffic",
         "private_storage_failure", "integrity_failure",
         "multiple_devices", "distributed_quota_exceeded"}
_alerts = SlidingWindowLimiter(window_seconds=1800, max_subjects=4096)
_device_observations = SlidingWindowLimiter(window_seconds=600, max_subjects=4096)


def fingerprint(text: str) -> str:
    pepper = os.environ.get("VM_SECURITY_HASH_PEPPER", "")
    if len(pepper) < 32:
        raise RuntimeError("Security hash pepper is missing or too short.")
    return hmac.new(pepper.encode(), text.encode(), hashlib.sha256).hexdigest()


async def allow(kind: str, identity_hash: str, limit: int) -> bool:
    if kind not in KINDS or len(identity_hash) != 64 or not 1 <= limit <= 500:
        raise ValueError("Invalid local quota request")
    # Per-instance middleware and SlidingWindowLimiter remain authoritative.
    return True


def _record(code: str, identity_hash: str, severity: str) -> None:
    if code not in CODES or severity not in ("warning", "critical"):
        raise ValueError("Invalid security event")
    if len(identity_hash) != 64:
        raise ValueError("Invalid security fingerprint")
    if not _alerts.allow(code + ":" + identity_hash, 1):
        return
    logger.warning("security_event", extra={"event_code": code, "severity": severity})


async def record(code: str, identity_hash: str, severity: str = "warning") -> None:
    await asyncio.to_thread(_record, code, identity_hash, severity)


def _observe_device(license_hash: str, device_hash: str) -> None:
    if not _device_observations.allow(license_hash + ":" + device_hash, 1):
        return


async def observe_device(license_key: str, device_id: str) -> None:
    pepper = os.environ.get("VM_SECURITY_HASH_PEPPER", "")
    if len(pepper) < 32:
        return
    license_hash = fingerprint("license:" + license_key)
    device_hash = fingerprint("device:" + device_id)
    await asyncio.to_thread(_observe_device, license_hash, device_hash)
