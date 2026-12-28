"""Private package delivery for ITUNES STORE apps 3105 and 3106.

Server-side key verification is mandatory. No unlicensed raw .3105 access,
package enumeration endpoint or public filesystem mapping is provided.
"""
from __future__ import annotations

import asyncio
import base64
import hashlib
import io
import hmac
import json
import logging
import os
import plistlib
import re
import time
import zipfile
from pathlib import Path

import httpx
from fastapi import Depends, FastAPI, HTTPException, Request
from services.greeg_3105_private.render_services import client_attestation_request, license_validate
from services.greeg_3105_private import app_attest
from services.greeg_3105_private import local_storage
from services.greeg_3105_private.catalog_merge import merge_seed_catalog, valid_slot_entry
from services.greeg_3105_private.package_validation import (
    validate_package_envelope, validate_antenna_variant, ANTENNA_NORMAL_PAIRS,
    resolve_render_slot_sources, logical_render_catalog, classify_native_package_variant,
)
from services.greeg_3105_private.nexus_ui import render_nexus_ui
from services.greeg_3105_private.rate_limit import SlidingWindowLimiter
from services.greeg_3105_private import security_monitor
from fastapi.responses import Response, JSONResponse, FileResponse
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from pydantic import BaseModel, Field
from typing import Literal

# Digests of the released builds, published by the CI pipeline with
# scripts/app_build_digest.py. Format: {"3105": "<sha256>", ...}. When an app
# id is missing the check is skipped and logged instead of blocking release.
try:
    RELEASED_APP_DIGESTS = json.loads(
        os.environ.get("ITUNES_STORE_RELEASED_DIGESTS", "") or "{}"
    )
except ValueError:
    RELEASED_APP_DIGESTS = {}

MAX_PACKAGE_BYTES = 32 * 1024 * 1024
# The commit of the repository the packages of the catalog are read from.
# It is moved forward whenever a package is added to the repository.
SEED_SOURCE_COMMIT = "b021629f0b25f4e183f6657b262b688b3522a429"
SLOT_NAME = re.compile(r"^[a-z][a-z0-9_]{1,49}$")
BASE_REQUIRED_SLOTS = frozenset({
    "head", "neck", "chest", "drag",
    "head_antena", "body_antena", "neck_antena", "drag_antena",
})
# The five holograms the client requires. HOLO ELECTRICO was added later
# and is published as an additional option: a catalog that does not carry it
# yet stays valid, so the app keeps working until the catalog is rebuilt.
REQUIRED_HOLOGRAM_SLOTS = frozenset({
    "holo_relieve", "holo_neblusa", "holo_tocino",
    "holo_marihuana", "holo_fantasmas",
})
THREE_HOLOGRAM_SLOTS = REQUIRED_HOLOGRAM_SLOTS | frozenset({"holo_electrico"})
# Published by the seed in addition to the required slots. The app does not
# require them, but the catalog is rebuilt when they are missing.
EXTRA_PUBLISHED_SLOTS = frozenset({"holo_electrico"})
LEGACY_HOLOGRAM_SLOTS = frozenset({
    "holo_calavera", "holo_fuego", "holo_hallowen", "holo_sangre",
    "holo_verde", "holo_plasmatic",
})
# This profile is enabled only on the dedicated CATAlGO DE ITUNES Render
# service. The existing private service keeps its legacy catalog by default.
THREE_HOLOGRAM_PROFILE = (
    os.environ.get("ITUNES_STORE_CATALOG_PROFILE", "").strip().lower()
    == "three_holograms"
)
CORE_REQUIRED_SLOTS = (
    BASE_REQUIRED_SLOTS | REQUIRED_HOLOGRAM_SLOTS
    if THREE_HOLOGRAM_PROFILE
    else BASE_REQUIRED_SLOTS | REQUIRED_HOLOGRAM_SLOTS | LEGACY_HOLOGRAM_SLOTS
)
# Optional packages are advertised only when metadata and package bytes exist.
CATALOG_OPTIONAL_SLOTS = frozenset({
    "magic", "aim_custom", "cuadros", "morado", "celeste",
    "goku", "gordo", "zelika_gordo", "javier_miller", "maduro_preso_2",
    "holo_morty", "holo_bicho_raro", "holo_gregg_logo",
    "holo_electrico",
    "texture_goku", "texture_gordo", "texture_javier_miller",
    "texture_maduro_nike", "texture_maduro_preso_2", "texture_maduro_normal",
    "texture_presidente_el_salvador", "texture_zelika_gordo", "texture_zelika_normal",
})
if THREE_HOLOGRAM_PROFILE:
    CATALOG_OPTIONAL_SLOTS = CATALOG_OPTIONAL_SLOTS - {
        "holo_morty", "holo_bicho_raro", "holo_gregg_logo",
    }
CATALOG_REQUIRED_SLOTS = CORE_REQUIRED_SLOTS
SUPPORTED_SLOTS = CATALOG_REQUIRED_SLOTS | CATALOG_OPTIONAL_SLOTS

app = FastAPI(title="Protected Private Package Delivery", docs_url=None, redoc_url=None, openapi_url=None)

def _audit_render_antenna_pairs() -> None:
    """Audit only the Render disk on startup; never log paths, hashes or payloads."""
    from services.greeg_3105_private.package_validation import (
        ANTENNA_NORMAL_PAIRS, inspect_unprotected_replacement,
        classify_native_package_variant,
    )

    logger = logging.getLogger(__name__)
    for app_id in ("3105", "3106"):
        try:
            metadata = json.loads(local_storage.load_catalog(app_id))
            entries = metadata["slots"]
        except (OSError, ValueError, KeyError, TypeError) as exc:
            logger.warning("render_antenna_audit app=%s catalog=unavailable reason=%s",
                           app_id, type(exc).__name__)
            continue
        for antenna, normal in ANTENNA_NORMAL_PAIRS.items():
            try:
                a_entry, n_entry = entries[antenna], entries[normal]
                a_raw = local_storage.load_package(app_id, antenna, a_entry["sha256"])
                n_raw = local_storage.load_package(app_id, normal, n_entry["sha256"])
                a_rule = inspect_unprotected_replacement(a_raw, a_entry["packageID"])
                n_rule = inspect_unprotected_replacement(n_raw, n_entry["packageID"])
                same_target = a_rule[:2] == n_rule[:2]
                same_data = a_rule[2] == n_rule[2]
                antenna_label = classify_native_package_variant(a_raw, a_entry["packageID"])
                normal_label = classify_native_package_variant(n_raw, n_entry["packageID"])
                logger.warning(
                    "render_antenna_audit app=%s pair=%s/%s status=%s same_target=%s same_payload=%s antenna_label=%s normal_label=%s",
                    app_id, antenna, normal,
                    "DUPLICATE" if same_target and same_data else "DISTINCT",
                    same_target, same_data, antenna_label, normal_label,
                )
            except (OSError, KeyError, ValueError, TypeError) as exc:
                logger.warning(
                    "render_antenna_audit app=%s pair=%s/%s status=UNREADABLE reason=%s",
                    app_id, antenna, normal, type(exc).__name__,
                )


def _seed_lucio_private_namespace() -> None:
    """Copy all shared package paths into LUCIO's isolated disk namespace once."""
    target = local_storage.catalog_path("LUCIO")
    if target.exists():
        return
    source_catalog = json.loads(local_storage.load_catalog("3105"))
    source_slots = source_catalog.get("slots")
    if not isinstance(source_slots, dict):
        raise ValueError("Shared source catalog is malformed")
    lucio_catalog = dict(source_catalog)
    lucio_catalog["app_id"] = "LUCIO"
    validated = _validate_private_metadata(
        json.dumps(lucio_catalog, separators=(",", ":"), sort_keys=True).encode("utf-8"),
        "LUCIO",
    )
    copied = 0
    unavailable = 0
    for slot, entry in lucio_catalog["slots"].items():
        if not isinstance(entry, dict) or not isinstance(entry.get("sha256"), str):
            unavailable += 1
            continue
        try:
            package = local_storage.load_package("3105", slot, entry["sha256"])
            local_storage.save_package("LUCIO", slot, package, entry["sha256"])
            copied += 1
        except (OSError, ValueError, KeyError, TypeError):
            unavailable += 1
    # Publish metadata last, so an interrupted copy can be retried on restart.
    local_storage.save_catalog("LUCIO", validated)
    logging.getLogger(__name__).info(
        "lucio_private_namespace status=READY copied=%s unavailable=%s",
        copied, unavailable,
    )


@app.on_event("startup")
async def audit_render_antenna_on_startup() -> None:
    # Seed only the dedicated service when explicitly enabled in its Render environment.
    if THREE_HOLOGRAM_PROFILE:
        try:
            needs_seed = True
            try:
                existing = json.loads(local_storage.load_catalog("3105"))
                existing_slots = existing.get("slots", {}) if isinstance(existing, dict) else {}
                # The same predicate the request path uses: a catalog that
                # no longer covers the profile is rebuilt on startup too.
                needs_seed = _catalog_needs_rebuild(existing)
                if not needs_seed:
                    # A catalog whose stored packages no longer match their
                    # published digest blocks every activation: re-seed it.
                    for slot, entry in existing_slots.items():
                        if not isinstance(entry, dict):
                            needs_seed = True
                            break
                        try:
                            local_storage.load_package("3105", slot, entry["sha256"])
                        except ValueError:
                            needs_seed = True
                            break
                        except (OSError, KeyError, TypeError):
                            needs_seed = True
                            break
            except (OSError, ValueError, TypeError):
                needs_seed = True
            if needs_seed:
                result = await _seed_private_storage_from_github_impl()
                logging.getLogger(__name__).info(
                    "github_private_seed status=READY packages=%s", result.get("packages_verified")
                )
        except Exception as exc:
            logging.getLogger(__name__).warning(
                "github_private_seed status=FAILED reason=%s detail=%s",
                type(exc).__name__, str(getattr(exc, "detail", exc))[:240]
            )
    # Diagnostics are non-blocking: a broken catalog must not disable the service.
    try:
        _seed_lucio_private_namespace()
    except Exception as exc:
        logging.getLogger(__name__).warning(
            "lucio_private_namespace status=UNAVAILABLE reason=%s", type(exc).__name__
        )
    try:
        _audit_render_antenna_pairs()
    except Exception as exc:
        logging.getLogger(__name__).warning(
            "render_antenna_audit status=FAILED reason=%s", type(exc).__name__
        )
    for app_id in ("3105", "3106", "LUCIO"):
        try:
            stored = json.loads(local_storage.load_catalog(app_id))
            mapping = resolve_render_slot_sources(
                app_id, stored, local_storage.load_package
            )
            logging.getLogger(__name__).warning(
                "render_catalog_slot_binding app=%s status=READY remapped=%s",
                app_id, len(mapping),
            )
        except (OSError, ValueError, KeyError, TypeError) as exc:
            logging.getLogger(__name__).warning(
                "render_catalog_slot_binding app=%s status=UNAVAILABLE reason=%s",
                app_id, type(exc).__name__,
            )


# Per-instance throttling; keep health checks unblocked. IP address and
# license identifiers are never emitted to response bodies or log messages.
_private_request_limiter = SlidingWindowLimiter()


def _license_fingerprint(key: str, claims: dict | None = None) -> str:
    """Keep each license system's fingerprint namespace independent."""
    normalized_text = " ".join(key.strip().upper().split())
    if (re.fullmatch(r"BOLSA EXTERNAL STORE GREGG [ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{10}", normalized_text)
            or re.fullmatch(r"LUCIO EXTERNAL GREGG [ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{10}", normalized_text)):
        # BOLSA and LUCIO each return their own issuer-scoped HMAC fingerprint.
        fingerprint = claims.get("license_hash") if isinstance(claims, dict) else None
        if not isinstance(fingerprint, str) or re.fullmatch(r"[a-f0-9]{64}", fingerprint) is None:
            raise HTTPException(503, "Private license fingerprint unavailable.")
        return fingerprint
    if re.fullmatch(r"BLAZED-INYECTOR-PREMIUN-[A-Z0-9]{5}(?:-[A-Z0-9]{5}){2}", normalized_text):
        secret = (os.environ.get("ITUNES_STORE_LICENSE_HASH_SECRET", "")
                  or os.environ.get("NEXUS_LICENSE_HASH_SECRET", "")
                  or os.environ.get("KEY_HASH_SECRET", ""))
        if not secret:
            raise HTTPException(503, "BLAZED X license fingerprint service unavailable.")
        scoped = ("BLAZED_X\\n" + normalized_text).encode("utf-8")
        return hmac.new(secret.encode("utf-8"), scoped, hashlib.sha256).hexdigest()
    if not re.fullmatch(r"ITUNES STORE EXTERNAL TMVM [ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{10}", normalized_text):
        raise HTTPException(403, "La key no pertenece a un emisor autorizado.")
    # The issuer already returns the exact HMAC fingerprint used by its
    # PostgreSQL key digest. Reuse it so the gateway does not need a second
    # copy of the issuer's pepper and cannot return 503 for a missing mirror.
    fingerprint = claims.get("license_hash") if isinstance(claims, dict) else None
    if isinstance(fingerprint, str) and re.fullmatch(r"[a-f0-9]{64}", fingerprint):
        return fingerprint
    secret = (
        os.environ.get("ITUNES_STORE_LICENSE_HASH_SECRET", "")
        or os.environ.get("NEXUS_LICENSE_HASH_SECRET", "")
        or os.environ.get("KEY_HASH_SECRET", "")
    )
    if not secret:
        raise HTTPException(503, "License fingerprint service unavailable.")
    normalized = normalized_text.encode("utf-8")
    return hmac.new(secret.encode("utf-8"), normalized, hashlib.sha256).hexdigest()


@app.middleware("http")
async def limit_untrusted_api_calls(request: Request, call_next):
    if request.url.path.startswith("/api/v1/") or request.url.path == "/api/validate":
        client = request.client.host if request.client is not None else "unknown"
        ip_fingerprint = hashlib.sha256(client.encode("utf-8")).hexdigest()
        # Scope IP throttling per endpoint so one noisy route cannot block all API routes.
        ip_bucket = "ip:" + ip_fingerprint + ":" + request.url.path
        if not _private_request_limiter.allow(ip_bucket, limit=120):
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
    crypto_version: Literal[2]
    key_id: str
    challenge_id: str
    challenge: str
    request_scope: str
    body_sha256: str
    sent_at_ms: int
    client_signature: str
    # Apple App Attest: the server validates this with Apple, so it learns
    # whether the app is the released one from Apple and not from the app.
    appattest_assertion: str | None = None
    appattest_key_id: str | None = None
    appattest_attestation: str | None = None


class LicenseRequest(BaseModel):
    key: str = Field(min_length=1, max_length=256)
    device_id: str = Field(min_length=1, max_length=128)
    app_id: Literal["3105", "3106", "LUCIO"]
    # Digest of the code that is running. The server compares it with the
    # digest published for the released build; a patched app is refused even
    # when the license key is valid.
    app_digest: str | None = Field(default=None, max_length=128)
    attestation: ClientAttestationProof | None = None


class FreeFireLookupRequest(LicenseRequest):
    uid: str = Field(pattern=r"^[0-9]{5,15}$")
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
    crypto_version: Literal[2]
    client_signature: str


async def authorize(
    request: LicenseRequest, http_request: Request = None,
    rate_scope: str | None = None,
) -> dict:
    if os.environ.get("VM_SECURITY_LOCKDOWN") == "1":
        raise HTTPException(503, "Service temporarily suspended.")
    subject = f"{request.app_id}:{request.device_id}:{request.key}"
    fingerprint = hashlib.sha256(subject.encode("utf-8")).hexdigest()
    # A retry storm on one endpoint must not exhaust the license budget for
    # unrelated protected endpoints (catalog, profile, challenge, downloads).
    scope = http_request.url.path if http_request is not None else (rate_scope or "license")
    if not _private_request_limiter.allow("key:" + fingerprint + ":" + scope, limit=45):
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
    # El perfil de Free Fire no exige attestation: ITUNES STORE V2 lo consulta
    # solo con la key, el dispositivo y el app_id, y la key se valida arriba.
    # El catálogo, los parches y los recursos de interfaz siguen exigiéndola.
    if (http_request is not None and (
            http_request.url.path == "/api/v1/catalog"
            or http_request.url.path.startswith("/api/v1/patches/")
            or http_request.url.path.startswith("/api/v1/ui-assets/")
    )):
        proof = request.attestation
        if proof is None or proof.request_scope != http_request.url.path:
            raise HTTPException(403, "Client attestation required.")
        if proof.crypto_version != 2:
            raise HTTPException(403, "Unsupported device encryption version.")
        canonical = {
            "app_id": request.app_id,
            "device_id": request.device_id,
            "key": request.key,
        }
        if request.app_digest:
            canonical["app_digest"] = request.app_digest
        canonical_body = json.dumps(
            canonical, sort_keys=True, separators=(",", ":")
        ).encode("utf-8")
        expected_body_hash = hashlib.sha256(canonical_body).hexdigest()
        if proof.body_sha256 != expected_body_hash:
            raise HTTPException(403, "Client attestation body mismatch.")
        # Apple App Attest: only Apple can tell whether the app is genuine.
        if app_attest.configured() and proof.appattest_attestation:
            # Enrolment: the app proves which key it owns, once.
            try:
                certificate = app_attest.validate_attestation(
                    proof.appattest_attestation, proof.body_sha256, proof.challenge,
                    request.device_id, proof.appattest_key_id or "",
                )
                local_storage.save_app_attest_certificate(
                    request.app_id, request.device_id, certificate
                )
            except Exception as exc:
                logging.warning(
                    "app attest enrolment failed reason=%s", type(exc).__name__
                )
                if app_attest.required():
                    raise HTTPException(403, "App attestation enrolment failed.")
        if app_attest.configured() and proof.appattest_assertion:
            try:
                valid = app_attest.validate_assertion(
                    proof.appattest_assertion, proof.body_sha256, proof.challenge,
                    request.device_id, proof.appattest_key_id or "",
                )
            except Exception as exc:
                logging.warning("app attest validation failed reason=%s", type(exc).__name__)
                valid = False
            if not valid:
                logging.warning(
                    "app attest rejected app_id=%s path=%s", request.app_id,
                    http_request.url.path,
                )
                if app_attest.required():
                    raise HTTPException(403, "App attestation rejected.")
        elif app_attest.required():
            raise HTTPException(403, "App attestation required.")

        # The key alone never unlocks the protected packages: the app that
        # asks for them has to be the released build.
        released = RELEASED_APP_DIGESTS.get(request.app_id)
        if released:
            supplied = (request.app_digest or "").lower()
            if not supplied or not hmac.compare_digest(supplied, str(released).lower()):
                logging.warning(
                    "app build digest mismatch app_id=%s path=%s", request.app_id,
                    http_request.url.path,
                )
                raise HTTPException(403, "App build does not match the released build.")
        elif os.environ.get("VM_SECURITY_AUDIT_ENABLED") == "1":
            logging.warning(
                "released build digest not configured app_id=%s", request.app_id,
            )
        metadata = {
            "license_hash": _license_fingerprint(request.key, claims),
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
                client_attestation_request, request.app_id, "attest_verify", metadata
            )
        except (httpx.HTTPError, ValueError, RuntimeError):
            raise HTTPException(503, "Client attestation service unavailable.")
        if result.get("attested") is not True:
            # Log only a fixed reason code; never log the key, device ID,
            # challenge, signature, or request body.
            logging.warning(
                "client attestation rejected reason=%s app_id=%s path=%s",
                result.get("reason", "unknown"), request.app_id, http_request.url.path,
            )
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
    """Encrypt one authorized response to the requesting device's Secure Enclave ECDH key."""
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
        info = "\n".join([
            "VMSTORE-PATCH-ECDH-HKDF-V2", request.app_id, request.device_id,
            key_id, challenge_id, path, slot
        ]).encode("utf-8")
        key = HKDF(
            algorithm=hashes.SHA256(), length=32, salt=salt, info=info
        ).derive(shared_secret)
        ciphertext = AESGCM(key).encrypt(nonce, payload, info)
        ephemeral_public = ephemeral_private.public_key().public_bytes(
            serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint
        )
        envelope = {
            "v": 2, "app_id": request.app_id, "device_id": request.device_id,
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
async def nexus_ui(app_id: Literal["3105", "3106", "LUCIO"] = "3105") -> Response:
    """Serve the visual shell; protected data/actions remain behind the signed API."""
    return render_nexus_ui(app_id)


@app.head("/")
@app.get("/")
@app.head("/health")
@app.get("/health")
async def health() -> dict:
    # The commit the packages of the catalog are read from. It moves with
    # the deployment, so it tells which build of the service is alive.
    return {"status": "ok", "seed_source": SEED_SOURCE_COMMIT}

@app.get("/api/v1/avatar3d/preview.glb")
async def avatar3d_preview() -> Response:
    """Serve only the explicitly enabled visual preview, never private packages."""
    if os.environ.get("AVATAR3D_PUBLIC_PREVIEW") != "1":
        raise HTTPException(404, "Preview unavailable.")
    model = Path("/var/data/vestuario/personajes_glb/prueba-11807385.glb")
    try:
        if model.is_symlink() or not model.is_file() or not 12 <= model.stat().st_size <= 32 * 1024 * 1024:
            raise HTTPException(404, "Preview unavailable.")
        with model.open("rb") as stream:
            if stream.read(4) != b"glTF":
                raise HTTPException(503, "Invalid preview model.")
    except OSError:
        raise HTTPException(404, "Preview unavailable.")
    return FileResponse(model, media_type="model/gltf-binary", headers={
        "Cache-Control": "public, max-age=300",
        "X-Content-Type-Options": "nosniff",
    })


def _require_private_admin(http_request: Request) -> None:
    configured = os.environ.get("ITUNES_STORE_PRIVATE_ADMIN_TOKEN", "")
    presented = http_request.headers.get("Authorization", "")
    if len(configured) < 48 or not hmac.compare_digest(presented, "Bearer " + configured):
        raise HTTPException(401, "Unauthorized.")


@app.put("/internal/private-storage/{app_id}/catalog")
async def upload_private_catalog(app_id: Literal["3105", "3106", "LUCIO"], http_request: Request) -> dict:
    """Admin-only catalog upload to the Render persistent disk."""
    _require_private_admin(http_request)
    raw = await http_request.body()
    validated = _validate_private_metadata(raw, app_id)
    try:
        local_storage.save_catalog(app_id, validated)
    except (OSError, ValueError, TypeError):
        raise HTTPException(400, "Private catalog could not be saved.")
    return {"ok": True, "app_id": app_id, "catalog": "stored_on_render_disk"}


@app.put("/internal/private-storage/{app_id}/packages/{slot}")
async def upload_private_package(
    app_id: Literal["3105", "3106", "LUCIO"], slot: str, http_request: Request
) -> dict:
    """Admin-only package upload; bytes are written only below /var/data."""
    _require_private_admin(http_request)
    if SLOT_NAME.fullmatch(slot) is None or slot not in SUPPORTED_SLOTS:
        raise HTTPException(404, "Unknown package.")
    try:
        raw_catalog = local_storage.load_catalog(app_id)
        catalog = json.loads(_validate_private_metadata(raw_catalog, app_id))
        entry = catalog["slots"].get(slot)
        if not isinstance(entry, dict):
            raise HTTPException(404, "Slot missing from private catalog.")
        expected = entry.get("sha256")
        supplied = http_request.headers.get("X-Package-SHA256", "")
        if not isinstance(expected, str) or not hmac.compare_digest(expected, supplied):
            raise HTTPException(400, "Package digest does not match catalog.")
        raw = await http_request.body()
        if not raw or len(raw) > MAX_PACKAGE_BYTES:
            raise HTTPException(413, "Invalid package size.")
        # Match the native .3105 envelope identity as well as its catalog digest.
        # A valid SHA alone can still describe a different package UUID.
        validate_package_envelope(raw, entry.get("packageID", ""))
        actual = await asyncio.to_thread(local_storage.save_package, app_id, slot, raw, expected)
    except HTTPException:
        raise
    except FileNotFoundError:
        raise HTTPException(409, "Upload the private catalog before its packages.")
    except (OSError, ValueError, TypeError):
        raise HTTPException(400, "Private package could not be saved.")
    return {"ok": True, "app_id": app_id, "slot": slot, "sha256": actual}


async def _seed_private_storage_from_github_impl() -> dict:
    app_id = "3105"
    # Rebuild the approved manifest atomically when the profile grows; package
    # bytes are revalidated before metadata is published.
    # The pinned commit carries the packages of the catalog, so it is moved
    # forward whenever a package is added to the repository. A package the
    # commit does not carry keeps the copy that was uploaded before.
    source_commit = SEED_SOURCE_COMMIT
    base_url = (
        "https://raw.githubusercontent.com/deymejiamejia-commits/"
        "GREEG-IOS/" + source_commit + "/private_packages_3105/"
    )
    # Use the repository's paired filenames, then validate the authenticated labels.
    # Some antenna packages have no explicit ANTENA marker and classify as unspecified.
    aim_pairs = [
        ("AIM HEAD SIN ANTENA.3105", "AIM HEAD.3105", "head", "head_antena"),
        ("AIM CUELLO SIN ANTENA.3105", "AIM CUELLO.3105", "neck", "neck_antena"),
        ("AIM PECHO SIN ANTENA.3105", "AIM PECHO.3105", "chest", "body_antena"),
        ("AIM DRAG SIN ANTENA.3105", "AIM DRAG.3105", "drag", "drag_antena"),
    ]
    holo_files = {
        "holo_relieve": "HOLO RELIEVE.3105",
        "holo_electrico": "HOLO ELECTRICO.3105",
        "holo_neblusa": "HOLO NEBLUSA.3105",
        "holo_tocino": "HOLO TOCINO.3105",
        "holo_marihuana": "HOLO MARIHUANA.3105",
        "holo_fantasmas": "HOLO FANTASMA.3105",
    }
    if not THREE_HOLOGRAM_PROFILE:
        # The legacy profile still requires the six holograms it always
        # published, so the seed has to fetch them as well.
        holo_files.update({
            "holo_calavera": "HOLO CALAVERA.3105",
            "holo_fuego": "HOLO FUEGO.3105",
            "holo_hallowen": "HOLO HALLOWEN.3105",
            "holo_sangre": "HOLO SANGRE.3105",
            "holo_verde": "HOLO VERDE.3105",
            "holo_plasmatic": "HOLO PLASMATIC.3105",
        })
    timeout = httpx.Timeout(180.0, connect=20.0)
    verified: dict[str, tuple[bytes, str, str]] = {}
    # What the source knows about each package: the file it came from and
    # its size. The catalog publishes it next to the identity.
    source_details: dict[str, dict[str, object]] = {}
    absent: list[str] = []
    # The catalog that is stored on disk is the fallback for the packages the
    # repository does not carry.
    stored_slots: dict = {}
    try:
        previous = json.loads(
            await asyncio.to_thread(local_storage.load_catalog, app_id))
        if isinstance(previous, dict) and isinstance(previous.get("slots"), dict):
            stored_slots = previous["slots"]
    except (OSError, ValueError, RuntimeError, TypeError):
        stored_slots = {}
    try:
        async with httpx.AsyncClient(timeout=timeout, follow_redirects=True) as client:
            for normal_file, antenna_file, normal_slot, antenna_slot in aim_pairs:
                for filename, slot, allowed_variants in (
                    (normal_file, normal_slot, {"normal"}),
                    (antenna_file, antenna_slot, {"antenna", "unspecified"}),
                ):
                    response = await client.get(base_url + filename.replace(" ", "%20"))
                    if response.status_code != 200:
                        raise ValueError(f"GitHub source unavailable for {filename} (HTTP {response.status_code}).")
                    package = response.content
                    if not package or len(package) > MAX_PACKAGE_BYTES:
                        raise ValueError(f"Invalid package size for {filename}.")
                    envelope = plistlib.loads(package[len(b"3105PATCH\x00"):])
                    package_id = str(envelope.get("packageID", ""))
                    package_id = validate_package_envelope(package, package_id)
                    variant = classify_native_package_variant(package, package_id)
                    if variant not in allowed_variants:
                        raise ValueError(f"Incorrect authenticated AIM variant for {slot}: {variant}.")
                    digest = hashlib.sha256(package).hexdigest()
                    verified[slot] = (package, package_id, digest)
                    source_details[slot] = {
                        "source_filename": filename,
                        "size_bytes": len(package),
                    }
            for slot, filename in holo_files.items():
                response = await client.get(base_url + filename.replace(" ", "%20"))
                if response.status_code == 404:
                    # The repository does not carry this package. The one that
                    # was uploaded before is kept, so a source that hosts only
                    # part of the profile does not take the catalog down.
                    absent.append(slot)
                    continue
                if response.status_code != 200:
                    raise ValueError(f"GitHub source unavailable for {slot} (HTTP {response.status_code}).")
                package = response.content
                if not package or len(package) > MAX_PACKAGE_BYTES:
                    raise ValueError(f"Invalid package size for {slot}.")
                envelope = plistlib.loads(package[len(b"3105PATCH\x00"):])
                package_id = str(envelope.get("packageID", ""))
                package_id = validate_package_envelope(package, package_id)
                digest = hashlib.sha256(package).hexdigest()
                verified[slot] = (package, package_id, digest)
                source_details[slot] = {
                    "source_filename": filename,
                    "size_bytes": len(package),
                }
        if set(verified) | set(absent) != set(BASE_REQUIRED_SLOTS) | set(holo_files):
            raise ValueError("Source files do not cover the exact approved catalog slots.")
        # Options that the source does not carry keep the identity and the
        # bytes that were validated when they were uploaded: the repository
        # does not host every package of the profile. The bytes of an uploaded
        # package are checked before the merge, so the event loop is never
        # blocked and an option whose package is gone is dropped instead of
        # being published with an identity nobody can check.
        available_digests: set[str] = set()
        for slot, entry in stored_slots.items():
            identity = valid_slot_entry(entry)
            if identity is None:
                continue
            try:
                await asyncio.to_thread(
                    local_storage.load_package, app_id, slot, identity["sha256"])
            except (OSError, ValueError, RuntimeError):
                continue
            available_digests.add(identity["sha256"])
        published, missing = merge_seed_catalog(
            {slot: {"packageID": package_id, "sha256": digest}
             for slot, (_, package_id, digest) in verified.items()},
            stored_slots,
            CATALOG_REQUIRED_SLOTS,
            lambda slot, digest: digest in available_digests,
            source_details,
        )
        if missing:
            raise ValueError(
                "The catalog does not cover every required slot: %s" % ", ".join(missing))
        catalog = {
            "app_id": app_id,
            "version": 2,
            "remote_assets": {
                "holo_image_borde": {
                    "url": "https://raw.githubusercontent.com/deymejiamejia-commits/GREEG-IOS/836089dbb042f7976ef4d35ca3c7f8ceabc2662b/LUCIO%20BORDE.PNG"
                }
            },
            "slots": published,
        }
        validated_catalog = _validate_private_metadata(
            json.dumps(catalog, separators=(",", ":"), sort_keys=True).encode("utf-8"),
            app_id,
        )
        # All 11 packages are fetched and verified before writing anything.
        for slot, (package, _, digest) in verified.items():
            await asyncio.to_thread(local_storage.save_package, app_id, slot, package, digest)
        await asyncio.to_thread(local_storage.save_catalog, app_id, validated_catalog)
    except HTTPException:
        raise
    except (httpx.HTTPError, OSError, ValueError, KeyError, TypeError) as exc:
        logging.getLogger(__name__).exception("GitHub private package seed failed validation.")
        raise HTTPException(502, "GitHub package seed failed integrity validation.") from exc
    return {
        "ok": True,
        "app_id": app_id,
        "source_commit": source_commit,
        "packages_verified": len(verified),
        "slots": sorted(verified),
    }


_catalog_rebuild_task: asyncio.Task | None = None
_catalog_rebuild_attempted_at = 0.0
CATALOG_REBUILD_COOLDOWN_SECONDS = 900.0


def _catalog_needs_rebuild(stored: object) -> bool:
    """True when the stored catalog does not publish every known option."""
    slots = stored.get("slots") if isinstance(stored, dict) else None
    if not isinstance(slots, dict):
        return True
    return not (CATALOG_REQUIRED_SLOTS | EXTRA_PUBLISHED_SLOTS).issubset(slots)


async def _rebuild_catalog_in_background(app_id: str) -> None:
    """Rebuild the stored catalog from the pinned source commit."""
    global _catalog_rebuild_attempted_at
    _catalog_rebuild_attempted_at = time.monotonic()
    try:
        await _seed_private_storage_from_github_impl()
    except HTTPException:
        logging.getLogger(__name__).warning(
            "Automatic catalog rebuild failed for app_id=%s.", app_id)
    except Exception:  # pragma: no cover - the rebuild is best effort
        logging.getLogger(__name__).exception(
            "Automatic catalog rebuild failed for app_id=%s.", app_id)


def _schedule_catalog_rebuild(app_id: str) -> None:
    """Rebuild a stale catalog once, in the background.

    The catalog is written when the packages are seeded. When the profile
    grows, the stored catalog no longer covers it, and the app would see an
    incomplete catalog until somebody runs the seed by hand. The rebuild is
    started in the background so the request that noticed it already
    succeeds, and it is rate limited so a failing source never turns into a
    loop against GitHub.
    """
    global _catalog_rebuild_task
    now = time.monotonic()
    if now - _catalog_rebuild_attempted_at < CATALOG_REBUILD_COOLDOWN_SECONDS:
        return
    if _catalog_rebuild_task is not None and not _catalog_rebuild_task.done():
        return
    _catalog_rebuild_task = asyncio.create_task(_rebuild_catalog_in_background(app_id))


@app.post("/internal/private-storage/seed-from-github")
async def seed_private_storage_from_github(http_request: Request) -> dict:
    _require_private_admin(http_request)
    return await _seed_private_storage_from_github_impl()


@app.get("/internal/private-storage/{app_id}/export")
async def export_private_storage(app_id: Literal["3105", "3106"], http_request: Request) -> Response:
    """Authenticated migration export; includes only the approved target catalog slots."""
    _require_private_admin(http_request)
    try:
        raw_catalog = await asyncio.to_thread(local_storage.load_catalog, app_id)
        catalog = json.loads(_validate_private_metadata(raw_catalog, app_id))
        slots = catalog.get("slots", {})
        output = io.BytesIO()
        with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_STORED) as archive:
            archive.writestr("catalog.json", json.dumps(catalog, separators=(",", ":"), sort_keys=True))
            for slot, entry in slots.items():
                if not isinstance(entry, dict):
                    continue
                digest = entry.get("sha256")
                if not isinstance(digest, str):
                    raise ValueError("Invalid catalog digest")
                package = await asyncio.to_thread(local_storage.load_package, app_id, slot, digest)
                validate_package_envelope(package, entry.get("packageID", ""))
                archive.writestr("packages/" + slot, package)
        output.seek(0)
        return Response(output.getvalue(), media_type="application/zip", headers={
            "Content-Disposition": f'attachment; filename="itunes-store-{app_id}-migration.zip"',
            "Cache-Control": "no-store",
        })
    except HTTPException:
        raise
    except (OSError, ValueError, KeyError, TypeError, zipfile.BadZipFile):
        raise HTTPException(503, "Private storage export failed integrity validation.")


@app.post("/internal/private-storage/migrate-from-source")
async def migrate_private_storage_from_source(http_request: Request) -> dict:
    """Pull catalogs/packages from the configured legacy service and verify every digest."""
    _require_private_admin(http_request)
    source_url = os.environ.get("ITUNES_STORE_MIGRATION_SOURCE_URL", "").rstrip("/")
    source_token = os.environ.get("ITUNES_STORE_MIGRATION_SOURCE_TOKEN", "")
    if not source_url.startswith("https://") or len(source_token) < 48:
        raise HTTPException(503, "Migration source credentials are not configured.")
    results = {}
    timeout = httpx.Timeout(180.0, connect=15.0)
    try:
        async with httpx.AsyncClient(timeout=timeout, follow_redirects=False) as client:
            for app_id in ("3105", "3106"):
                response = await client.get(
                    source_url + f"/internal/private-storage/{app_id}/export",
                    headers={"Authorization": "Bearer " + source_token, "Accept": "application/zip"},
                )
                if response.status_code != 200:
                    raise HTTPException(502, f"Source export failed for {app_id} (HTTP {response.status_code}).")
                if len(response.content) > 512 * 1024 * 1024:
                    raise HTTPException(413, "Migration archive exceeds the allowed size.")
                with zipfile.ZipFile(io.BytesIO(response.content), "r") as archive:
                    names = set(archive.namelist())
                    if "catalog.json" not in names:
                        raise ValueError("Missing catalog")
                    catalog_raw = archive.read("catalog.json")
                    validated = _validate_private_metadata(catalog_raw, app_id)
                    catalog = json.loads(validated)
                    expected_names = {"packages/" + slot for slot in catalog["slots"]}
                    if not expected_names.issubset(names):
                        raise ValueError("Missing package payload")
                    verified = {}
                    for slot, entry in catalog["slots"].items():
                        package = archive.read("packages/" + slot)
                        digest = entry["sha256"]
                        if hashlib.sha256(package).hexdigest() != digest:
                            raise ValueError("Package digest mismatch")
                        validate_package_envelope(package, entry["packageID"])
                        verified[slot] = (package, digest)
                # Packages are written and verified first; publish catalog last.
                for slot, (package, digest) in verified.items():
                    await asyncio.to_thread(local_storage.save_package, app_id, slot, package, digest)
                await asyncio.to_thread(local_storage.save_catalog, app_id, validated)
                results[app_id] = {"catalog": "imported", "packages_verified": len(verified)}
    except HTTPException:
        raise
    except (httpx.HTTPError, OSError, ValueError, KeyError, TypeError, zipfile.BadZipFile):
        logging.getLogger(__name__).exception("Private storage migration failed integrity validation.")
        raise HTTPException(502, "Migration failed; source data was not modified.")
    return {"ok": True, "source": "legacy_private_service", "apps": results}


@app.get("/internal/private-storage/{app_id}/status")
async def private_storage_status(app_id: Literal["3105", "3106", "LUCIO"], http_request: Request) -> dict:
    """Admin-only inventory status; never returns file paths or package hashes."""
    _require_private_admin(http_request)
    try:
        catalog = json.loads(_validate_private_metadata(local_storage.load_catalog(app_id), app_id))
    except (OSError, ValueError, TypeError, HTTPException):
        return {"ok": True, "app_id": app_id, "catalog_present": False, "stored": 0, "missing": len(SUPPORTED_SLOTS)}
    stored = []
    missing = []
    drifted = []
    for slot, entry in catalog["slots"].items():
        if not local_storage.package_path(app_id, slot).exists():
            missing.append(slot)
            continue
        try:
            package_bytes = local_storage.load_package(app_id, slot, entry["sha256"])
        except ValueError:
            # The file is there but its digest no longer matches the catalog.
            drifted.append(slot)
            continue
        except (OSError, KeyError, TypeError):
            missing.append(slot)
            continue
        try:
            validate_package_envelope(package_bytes, entry["packageID"])
        except (OSError, ValueError, KeyError, TypeError):
            drifted.append(slot)
            continue
        stored.append(slot)
    return {"ok": True, "app_id": app_id, "catalog_present": True,
            "stored": len(stored), "missing": len(missing),
            "drifted": len(drifted),
            "stored_slots": sorted(stored), "missing_slots": sorted(missing),
            "drifted_slots": sorted(drifted)}


@app.post("/api/validate")
async def validate_license(request: LicenseRequest) -> dict:
    """Compatibility endpoint used by the iOS login screen."""
    claims = await authorize(request)
    return {
        "valid": True,
        "state": "active",
        "expires_at": claims.get("expires_at"),
    }


def _validate_private_metadata(raw: bytes, expected_app_id: str) -> bytes:
    """Validate private Storage catalog; never accept client-supplied metadata."""
    try:
        payload = json.loads(raw)
        if (not isinstance(payload, dict) or payload.get("app_id") != expected_app_id
                or payload.get("version") != 2):
            raise ValueError("Unexpected metadata format.")
        slots = payload.get("slots")
        if not isinstance(slots, dict):
            raise ValueError("Incomplete private catalog.")
        # Only current server-approved slots are returned. Old catalog keys
        # are discarded before the manifest is encrypted for the iOS client.
        allowed_slots = CATALOG_REQUIRED_SLOTS | CATALOG_OPTIONAL_SLOTS
        slots = {key: entry for key, entry in slots.items() if key in allowed_slots}
        payload["slots"] = slots
        if THREE_HOLOGRAM_PROFILE:
            remote_assets = payload.get("remote_assets")
            if isinstance(remote_assets, dict):
                allowed_assets = {"holo_image_relieve", "holo_image_neblusa", "holo_image_tocino", "holo_image_borde"}
                payload["remote_assets"] = {
                    key: value for key, value in remote_assets.items()
                    if not key.startswith("holo_image_") or key in allowed_assets
                }
        if not CATALOG_REQUIRED_SLOTS.issubset(slots):
            raise ValueError("Incomplete private catalog.")
        for key, entry in slots.items():
            if not isinstance(entry, dict):
                raise ValueError("Malformed catalog entry.")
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
    claims = await authorize(
        LicenseRequest(key=request.key, device_id=request.device_id, app_id=request.app_id),
        rate_scope="/api/v1/attestation/challenge",
    )
    if request.purpose == "enroll":
        if request.key_id is not None or request.request_scope != "register":
            raise HTTPException(400, "Invalid enrollment challenge.")
    else:
        if not request.key_id or request.request_scope not in {
            "/api/v1/catalog"
        } and not request.request_scope.startswith("/api/v1/patches/") and request.request_scope != "/api/v1/freefire/profile":
            raise HTTPException(400, "Invalid protected request scope.")
    metadata = {
        "purpose": request.purpose,
        "request_scope": request.request_scope,
        "license_hash": _license_fingerprint(request.key, claims),
        "license_signing_hash": hashlib.sha256(request.key.encode("utf-8")).hexdigest(),
        "device_hash": hashlib.sha256(request.device_id.encode("utf-8")).hexdigest(),
        "key_id": request.key_id,
    }
    try:
        return await asyncio.to_thread(
            client_attestation_request, request.app_id, "attest_challenge", metadata
        )
    except httpx.HTTPStatusError as exc:
        # Preserve the 409 response so the iOS client can re-enroll a key
        # that is missing from the current private registry.
        if exc.response.status_code == 409:
            try:
                detail = exc.response.json()
            except (ValueError, json.JSONDecodeError):
                detail = {"error": "client_key_not_registered", "re_enroll": True}
            raise HTTPException(409, detail)
        logging.getLogger(__name__).error(
            "Render attestation challenge failed (HTTP %s): %s",
            exc.response.status_code, str(exc)[:240],
        )
        raise HTTPException(503, "Attestation challenge service unavailable.")
    except (httpx.HTTPError, ValueError, RuntimeError) as exc:
        logging.getLogger(__name__).error(
            "Render attestation challenge failed (%s): %s",
            type(exc).__name__, str(exc)[:240],
        )
        raise HTTPException(503, "Attestation challenge service unavailable.")


@app.post("/api/v1/attestation/register")
async def register_client_attestation_key(
    request: AttestationRegistrationRequest
) -> dict:
    claims = await authorize(
        LicenseRequest(key=request.key, device_id=request.device_id, app_id=request.app_id),
        rate_scope="/api/v1/attestation/register",
    )
    metadata = {
        "license_hash": _license_fingerprint(request.key, claims),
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
            client_attestation_request, request.app_id, "attest_register", metadata
        )
    except httpx.HTTPStatusError as exc:
        if exc.response.status_code in (403, 409):
            try:
                detail = exc.response.json()
            except ValueError:
                detail = {"error": "attestation_rejected"}
            raise HTTPException(exc.response.status_code, detail)
        raise HTTPException(503, "Attestation registration unavailable.")
    except (httpx.HTTPError, ValueError, RuntimeError):
        raise HTTPException(503, "Attestation registration unavailable.")


def render_hologram_links(raw: bytes) -> bytes:
    """Do not expose preview URLs from external object-storage providers."""
    catalog = json.loads(raw)
    for collection in ("slots", "remote_assets"):
        entries = catalog.get(collection)
        if not isinstance(entries, dict):
            continue
        for entry in entries.values():
            if isinstance(entry, dict):
                entry.pop("imageURL", None)
                entry.pop("url", None)
    catalog["backgroundImageURL"] = None
    return json.dumps(catalog, separators=(",", ":")).encode("utf-8")


@app.post("/api/v1/catalog")
async def get_protected_catalog(
    request: LicenseRequest, claims: dict = Depends(authorize)
) -> Response:
    """Authorised metadata only. No public endpoint lists UUIDs or hashes."""
    await require_resource_quota(request, "catalog")
    try:
        raw = await asyncio.to_thread(local_storage.load_catalog, request.app_id)
    except (OSError, ValueError, RuntimeError):
        _schedule_catalog_rebuild(request.app_id)
        raise HTTPException(503, "Private metadata unavailable.")
    try:
        raw = _validate_private_metadata(raw, request.app_id)
    except HTTPException:
        # The stored catalog does not cover the profile any more: rebuild it
        # in the background so the next request already finds every option.
        _schedule_catalog_rebuild(request.app_id)
        raise
    stored = json.loads(raw)
    if _catalog_needs_rebuild(stored):
        _schedule_catalog_rebuild(request.app_id)
    try:
        sources = await asyncio.to_thread(
            resolve_render_slot_sources, request.app_id, stored,
            local_storage.load_package, requested_slot=None,
        )
        logical = logical_render_catalog(stored, sources)
        raw = json.dumps(logical, separators=(",", ":"), sort_keys=True).encode("utf-8")
    except (OSError, ValueError, KeyError, TypeError) as exc:
        logging.getLogger(__name__).error(
            "Render catalog path mapping failed app=%s reason=%s",
            request.app_id, type(exc).__name__,
        )
        raise HTTPException(503, "Private Render option mapping unavailable.")
    raw = render_hologram_links(raw)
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


async def _load_siambhau_career(client: httpx.AsyncClient, uid: str, region: str) -> dict:
    key = os.environ.get("SIAMBHAU_API_KEY", "").strip()
    if not key:
        return {}
    try:
        response = await client.get(
            "https://siambhau69.eu.cc/freefireinfo/stats",
            params={"uid": uid, "region": region.upper(), "gamemode": "br",
                    "matchmode": "CAREER", "key": key},
            timeout=3.0,
        )
        if response.status_code == 200:
            return _siambhau_career_stats(response.json(), uid)
        logging.getLogger(__name__).warning("SiamBhau career stats unavailable (HTTP %s)", response.status_code)
    except (httpx.HTTPError, ValueError):
        logging.getLogger(__name__).warning("SiamBhau career stats unavailable")
    return {}


@app.post("/api/v1/freefire/profile")
async def freefire_profile(request: FreeFireLookupRequest, response: Response, claims: dict = Depends(authorize)) -> dict:
    """Return fresh public profile/rank/career data; provider credentials remain server-side."""
    response.headers["Cache-Control"] = "no-store, no-cache, max-age=0, must-revalidate"
    response.headers["Pragma"] = "no-cache"
    response.headers["Expires"] = "0"
    await require_resource_quota(request, "catalog")
    api_key = (os.environ.get("FREEFIRE_API_KEY", "") or os.environ.get("FREE_FIRE_API_KEY", "")).strip()
    if not api_key:
        raise HTTPException(503, "Free Fire profile service is not configured.")
    params = {"uid": request.uid, "region": request.region}
    headers = {
        "x-api-key": api_key,
        "User-Agent": "ITunesStoreApp/1.0",
        "Accept": "application/json, image/*",
        "Cache-Control": "no-cache, no-store, max-age=0",
        "Pragma": "no-cache",
    }
    timeout = httpx.Timeout(12.0, connect=4.0)
    try:
        async with httpx.AsyncClient(timeout=timeout, follow_redirects=False) as client:
            async def lookup_profile(region):
                return await client.get(
                    "https://developers.freefirecommunity.com/api/v1/info",
                    params={**params, "region": region, "_refresh": str(time.time_ns())}, headers=headers
                )

            lookup_region = request.region
            info_response = await lookup_profile(lookup_region)
            fallback_info = None
            fallback_region = None
            # El proveedor principal agota su cuota (HTTP 429) sin avisar.
            # En ese caso, y cuando no encuentra el ID en Brasil, el perfil se
            # consulta en SiamBhau, que devuelve la misma forma de respuesta.
            primary_exhausted = info_response.status_code == 429
            if primary_exhausted or (info_response.status_code == 404 and lookup_region == "br"):
                key = os.environ.get("SIAMBHAU_API_KEY", "").strip()
                if key:
                    async def lookup_south_america(region):
                        try:
                            response = await client.get(
                                "https://siambhau69.eu.cc/freefireinfo/bhau",
                                params={"uid": request.uid, "region": region, "key": key},
                                timeout=4.0,
                            )
                            if response.status_code != 200:
                                logging.getLogger(__name__).warning(
                                    "SiamBhau profile lookup for %s returned HTTP %s",
                                    region, response.status_code,
                                )
                                return None
                            payload = response.json()
                            if isinstance(payload, dict) and isinstance(payload.get("data"), dict):
                                payload = payload["data"]
                            basic = payload.get("basicInfo") if isinstance(payload, dict) else None
                            if (isinstance(basic, dict) and basic.get("nickname")
                                    and str(basic.get("accountId")) == request.uid):
                                return payload
                        except (httpx.HTTPError, ValueError):
                            logging.getLogger(__name__).warning("SiamBhau profile lookup failed for %s", region)
                        return None

                    regions = ("SAC", "BR")
                    results = await asyncio.gather(*(lookup_south_america(region) for region in regions))
                    for region, result in zip(regions, results):
                        if result is not None:
                            fallback_region, fallback_info = region, result
                            break

            if fallback_info is None and info_response.status_code == 404:
                alternatives = [region for region in ("br", "sg", "ind") if region != lookup_region]
                responses = await asyncio.gather(
                    *(lookup_profile(region) for region in alternatives), return_exceptions=True
                )
                for region, response in zip(alternatives, responses):
                    if isinstance(response, httpx.Response) and response.status_code == 200:
                        lookup_region, info_response = region, response
                        break
                else:
                    if all(isinstance(response, httpx.Response) and response.status_code == 404
                           for response in responses):
                        raise HTTPException(404, "Los proveedores no devolvieron un perfil para ese ID.")
                    raise HTTPException(502, "No se pudo comprobar el ID en todas las regiones. Reintenta.")

            if fallback_info is None and info_response.status_code != 200:
                logging.getLogger(__name__).warning(
                    "Free Fire profile provider returned HTTP %s", info_response.status_code
                )
                if info_response.status_code == 429:
                    raise HTTPException(429, "El proveedor ha limitado las consultas. Reintenta en unos minutos.")
                raise HTTPException(502, "El proveedor de perfiles de Free Fire no pudo completar la consulta.")

            info = fallback_info if fallback_info is not None else info_response.json()
            basic = info.get("basicInfo") if isinstance(info, dict) else None
            profile_info = info.get("profileInfo") if isinstance(info, dict) else None
            if not isinstance(basic, dict) or not basic.get("nickname"):
                raise HTTPException(404, "Free Fire player was not found.")
            if str(basic.get("accountId")) != request.uid:
                raise HTTPException(502, "El proveedor devolvió otro UID.")

            region = str(basic.get("region") or fallback_region or lookup_region)
            stats_params = {**params, "region": lookup_region}

            async def load_stats():
                stats = await _load_siambhau_career(client, request.uid, region)
                if stats:
                    return stats
                try:
                    response = await client.get(
                        "https://developers.freefirecommunity.com/api/v1/stats",
                        params=stats_params, headers=headers, timeout=4.0
                    )
                    if response.status_code == 200:
                        payload = response.json()
                        if isinstance(payload, dict):
                            return payload
                    logging.getLogger(__name__).warning(
                        "Free Fire detailed stats unavailable (HTTP %s)", response.status_code
                    )
                except (httpx.HTTPError, ValueError):
                    logging.getLogger(__name__).warning("Free Fire detailed stats unavailable")
                return {}

            async def load_ban_status():
                try:
                    response = await client.get(
                        "https://developers.freefirecommunity.com/api/v1/bancheck",
                        params={"uid": request.uid}, headers=headers, timeout=3.0
                    )
                    if response.status_code == 200:
                        return response.json()
                except (httpx.HTTPError, ValueError):
                    pass
                return None

            async def load_asset(item_id):
                if item_id in (None, "", 0, "0"):
                    return None
                try:
                    asset_response = await client.get(
                        "https://developers.freefirecommunity.com/api/v1/image",
                        params={"itemID": str(item_id)}, headers=headers, timeout=3.0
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
            stats, ban_data, avatar_image, banner_image = await asyncio.gather(
                load_stats(), load_ban_status(), load_asset(avatar_id), load_asset(banner_id)
            )
            stats_available = bool(stats)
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
        "avatarId": str(profile_info.get("avatarId")) if isinstance(profile_info, dict) and profile_info.get("avatarId") is not None else None,
        "clothes": ([str(item) for item in profile_info["clothes"] if isinstance(item, (str, int))]
                    if isinstance(profile_info, dict) and isinstance(profile_info.get("clothes"), list) else None),
        "nickname": str(basic.get("nickname") or ""),
        "level": basic.get("level"),
        "region": region.lower(),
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
        "statsAvailable": stats_available,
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
    # Package bytes and catalog metadata are stored only on Render's
    # persistent disk. The mobile app never receives a filesystem path.
    try:
        raw_catalog = await asyncio.to_thread(local_storage.load_catalog, request.app_id)
        stored = json.loads(_validate_private_metadata(raw_catalog, request.app_id))
        if _catalog_needs_rebuild(stored):
            _schedule_catalog_rebuild(request.app_id)
        sources = await asyncio.to_thread(
            resolve_render_slot_sources, request.app_id, stored,
            local_storage.load_package, requested_slot=slot,
        )
        catalog = logical_render_catalog(stored, sources)
        entry = catalog["slots"].get(slot)
        if not isinstance(entry, dict):
            raise HTTPException(404, "Unknown package.")
        expected = entry.get("sha256")
        if not isinstance(expected, str):
            raise HTTPException(503, "Private catalog entry invalid.")
        physical_slot = sources.get(slot, slot)
        contents = await asyncio.to_thread(
            local_storage.load_package, request.app_id, physical_slot, expected,
        )
        validate_package_envelope(contents, entry.get("packageID", ""))
        # Validate the logical variant against the normal slot as published
        # in the same Render catalog; never mix old UUIDs or hashes.
        def load_resolved_package(app_id: str, logical_slot: str, digest: str) -> bytes:
            return local_storage.load_package(
                app_id, sources.get(logical_slot, logical_slot), digest,
            )
        validate_antenna_variant(
            request.app_id, slot, contents, catalog, load_resolved_package,
        )
    except HTTPException as exc:
        if exc.status_code == 503:
            _schedule_catalog_rebuild(request.app_id)
        raise
    except FileNotFoundError:
        logging.getLogger(__name__).error(
            "Private package missing on persistent storage (app_id=%s, slot=%s)",
            request.app_id, slot,
        )
        raise HTTPException(503, "Private package file is missing from server storage.")
    except (OSError, ValueError, RuntimeError, KeyError, TypeError) as exc:
        # Log only the exception class and package coordinates; never log
        # package bytes, hashes, keys, device identifiers, or filesystem paths.
        logging.getLogger(__name__).error(
            "Private package rejected during retrieval (app_id=%s, slot=%s, reason=%s, detail=%s)",
            request.app_id, slot, type(exc).__name__, str(exc)[:120],
        )
        raise HTTPException(503, "Private package failed server-side integrity validation.")
    encrypted = encrypt_private_response(contents, request, claims, slot)
    return Response(encrypted, media_type="application/json", headers={
        "Cache-Control": "no-store, private",
        "Pragma": "no-cache",
        "X-Content-Type-Options": "nosniff",
    })

# BOLSA uses its own license bot and separate, scoped read-only API.
# Existing ITUNES STORE endpoints and their own authorization remain unchanged.
from services.greeg_3105_private import bolsa_visual_api

async def _bolsa_artwork_only() -> dict[str, str]:
    try:
        raw = await asyncio.to_thread(local_storage.load_catalog, "3105")
        catalog = json.loads(_validate_private_metadata(raw, "3105"))
    except (OSError, ValueError, RuntimeError, HTTPException):
        raise HTTPException(503, "Miniaturas temporalmente no disponibles.")
    allowed = ("holo_calavera", "holo_fuego", "holo_hallowen", "holo_sangre",
               "holo_relieve", "holo_plasmatic", "holo_verde", "holo_neblusa", "holo_tocino", "holo_borde")
    slots = catalog.get("slots", {})
    assets = catalog.get("remote_assets", {})
    result = {}
    for key in allowed:
        asset = assets.get("holo_image_" + key.removeprefix("holo_"), {}) if isinstance(assets, dict) else {}
        slot = slots.get(key, {}) if isinstance(slots, dict) else {}
        candidates = (asset.get("url") if isinstance(asset, dict) else None,
                      slot.get("imageURL") if isinstance(slot, dict) else None)
        for url in candidates:
            if not isinstance(url, str):
                continue
            if key == "holo_borde" and url == "https://raw.githubusercontent.com/deymejiamejia-commits/GREEG-IOS/836089dbb042f7976ef4d35ca3c7f8ceabc2662b/LUCIO%20BORDE.PNG":
                result[key] = url
                break
            preview_host = os.environ.get("HOLOGRAM_PREVIEW_HOST", "").rstrip("/")
            if preview_host and url.startswith(preview_host + "/api/v1/hologram-preview/"):
                result[key] = url
                break
    return result

bolsa_visual_api.artwork_loader = _bolsa_artwork_only
app.mount("/bolsa", bolsa_visual_api.app)
