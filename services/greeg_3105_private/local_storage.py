"""Local persistent storage for ITUNES STORE private packages and catalogs.

All durable data lives below the Render disk mount (/var/data). No object
All package and catalog bytes are stored on the Render persistent disk.
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import tempfile
from pathlib import Path
from typing import Literal

APP_IDS = ("3105", "3106", "LUCIO")
SLOT_RE = re.compile(r"^[a-z][a-z0-9_]{1,49}$")
MAX_PACKAGE_BYTES = 32 * 1024 * 1024


def storage_root() -> Path:
    raw = os.environ.get("ITUNES_STORE_PRIVATE_STORAGE_ROOT", "/var/data/itunes-store/private")
    root = Path(raw).resolve()
    root.mkdir(parents=True, exist_ok=True)
    return root


def _app_root(app_id: Literal["3105", "3106", "LUCIO"]) -> Path:
    if app_id not in APP_IDS:
        raise ValueError("Unsupported app id")
    path = storage_root() / app_id
    path.mkdir(parents=True, exist_ok=True)
    return path


def catalog_path(app_id: Literal["3105", "3106"]) -> Path:
    return _app_root(app_id) / "catalog_metadata_v2.json"


def load_catalog(app_id: Literal["3105", "3106"]) -> bytes:
    path = catalog_path(app_id)
    raw = path.read_bytes()
    if not raw or len(raw) > 2_000_000:
        raise ValueError("Invalid private catalog size")
    return raw


def save_catalog(app_id: Literal["3105", "3106"], raw: bytes) -> None:
    if not raw or len(raw) > 2_000_000:
        raise ValueError("Invalid private catalog size")
    # Validate JSON shape here; app-specific slot/hash checks remain in main.py.
    value = json.loads(raw)
    if not isinstance(value, dict) or value.get("app_id") != app_id or value.get("version") != 2:
        raise ValueError("Invalid private catalog")
    if not isinstance(value.get("slots"), dict):
        raise ValueError("Invalid private catalog slots")
    _atomic_write(catalog_path(app_id), raw)


def package_path(app_id: Literal["3105", "3106"], slot: str) -> Path:
    if app_id not in APP_IDS or not SLOT_RE.fullmatch(slot):
        raise ValueError("Invalid package identity")
    folder = _app_root(app_id) / "packages"
    folder.mkdir(parents=True, exist_ok=True)
    return folder / f"{slot}.{app_id}"


def save_package(app_id: Literal["3105", "3106"], slot: str, raw: bytes,
                 expected_sha256: str) -> str:
    if not raw or len(raw) > MAX_PACKAGE_BYTES:
        raise ValueError("Invalid package size")
    actual = hashlib.sha256(raw).hexdigest()
    if not re.fullmatch(r"[a-f0-9]{64}", expected_sha256) or actual != expected_sha256:
        raise ValueError("Package SHA-256 mismatch")
    _atomic_write(package_path(app_id, slot), raw)
    return actual


def load_package(app_id: Literal["3105", "3106"], slot: str,
                 expected_sha256: str) -> bytes:
    path = package_path(app_id, slot)
    raw = path.read_bytes()
    if not raw or len(raw) > MAX_PACKAGE_BYTES:
        raise ValueError("Invalid package size")
    actual = hashlib.sha256(raw).hexdigest()
    if not re.fullmatch(r"[a-f0-9]{64}", expected_sha256) or actual != expected_sha256:
        raise ValueError("Package SHA-256 mismatch")
    return raw


def _atomic_write(path: Path, raw: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, temporary = tempfile.mkstemp(prefix=".upload-", dir=str(path.parent))
    try:
        with os.fdopen(fd, "wb") as stream:
            stream.write(raw)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, path)
    finally:
        try:
            os.unlink(temporary)
        except FileNotFoundError:
            pass
"""Private storage helpers for the App Attest certificates."""


def app_attest_certificate_path(app_id: str, device_id: str):
    import hashlib
    import re

    digest = hashlib.sha256(device_id.encode("utf-8")).hexdigest()[:32]
    if not re.fullmatch(r"[a-f0-9]{32}", digest):
        raise ValueError("Invalid device id")
    return storage_root() / app_id / ("app_attest_%s.cer" % digest)


def save_app_attest_certificate(app_id: str, device_id: str, certificate: str) -> str:
    path = app_attest_certificate_path(app_id, device_id)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(certificate, encoding="utf-8")
    return certificate


def load_app_attest_certificate(app_id: str, device_id: str) -> str | None:
    try:
        path = app_attest_certificate_path(app_id, device_id)
    except ValueError:
        return None
    if not path.exists():
        return None
    return path.read_text(encoding="utf-8")