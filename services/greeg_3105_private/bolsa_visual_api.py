"""Independent BOLSA public-profile API. Does not serve or modify game files."""
import asyncio
import base64
import binascii
import hashlib
import hmac
import json
import logging
import os
import re
import secrets
import time
import uuid
from collections import deque
from dataclasses import dataclass
from typing import Literal

import httpx
from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import ec, utils
from fastapi import FastAPI, HTTPException, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field

app = FastAPI(title="BOLSA Statistics", docs_url=None, redoc_url=None, openapi_url=None)
LICENSE_URL = "https://x-terminio-gregg-bot-new.onrender.com/v1/keys/validate"
PROFILE_SCOPE = "/bolsa/api/v1/freefire/profile"
ARTWORK_SCOPE = "/bolsa/api/v1/hologram-artwork"
artwork_loader = None
KEY_PATTERN = re.compile(r"^BOLSA EXTERNAL STORE GREGG [ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{10}$")
CHALLENGE_TTL = 120
REGISTRATION_TTL = 48 * 60 * 60
MAX_CHALLENGES = 2048
MAX_REGISTRATIONS = 5000
MAX_RATE_BUCKETS = 6000

@app.exception_handler(RequestValidationError)
async def validation_error(request: Request, exc: RequestValidationError):
    # Never reflect a license, device identifier or signature in error responses.
    return JSONResponse(status_code=422, content={"detail": "Solicitud inválida."})

@app.middleware("http")
async def cache_control(request: Request, call_next):
    response = await call_next(request)
    response.headers["Cache-Control"] = "no-store, private"
    response.headers["X-Content-Type-Options"] = "nosniff"
    return response

@app.get("/")
@app.get("/health")
async def health():
    return {"status": "ok", "service": "bolsa-stats", "profile_provider_configured": bool(provider_key())}

def provider_key() -> str:
    return (os.environ.get("FREEFIRE_API_KEY", "") or os.environ.get("FREE_FIRE_API_KEY", "")).strip()

class LicenseRequest(BaseModel):
    key: str = Field(min_length=1, max_length=160)
    device_id: str = Field(min_length=8, max_length=128)
    app_id: Literal["3105"]

class ChallengeRequest(LicenseRequest):
    purpose: Literal["enroll", "request"]
    request_scope: Literal["register", "/bolsa/api/v1/freefire/profile", "/bolsa/api/v1/hologram-artwork"]
    key_id: str | None = Field(default=None, max_length=64)

class RegisterRequest(LicenseRequest):
    challenge_id: str = Field(max_length=64)
    challenge: str = Field(pattern=r"^[0-9a-f]{64}$")
    key_id: str = Field(min_length=1, max_length=64)
    public_key_b64: str = Field(max_length=100)
    encryption_public_key_b64: str = Field(max_length=100)
    crypto_version: Literal[2]
    client_signature: str = Field(max_length=100)

class Proof(BaseModel):
    crypto_version: Literal[2]
    key_id: str = Field(max_length=64)
    challenge_id: str = Field(max_length=64)
    challenge: str = Field(pattern=r"^[0-9a-f]{64}$")
    request_scope: Literal["/bolsa/api/v1/freefire/profile", "/bolsa/api/v1/hologram-artwork"]
    body_sha256: str = Field(pattern=r"^[0-9a-f]{64}$")
    sent_at_ms: int
    client_signature: str = Field(max_length=100)

class AttestedRequest(LicenseRequest):
    attestation: Proof

class FreeFireLookupRequest(AttestedRequest):
    uid: str = Field(pattern=r"^[0-9]{5,15}$")
    region: Literal["sg", "ind", "br"] = "br"

@dataclass
class Challenge:
    subject: str
    token: str
    purpose: str
    scope: str
    key_id: str | None
    expires: float

@dataclass
class Registration:
    signing_key: ec.EllipticCurvePublicKey
    expires: float

# Single worker, process-local state. A restart forces re-enrollment (409), never
# accepts an old proof. Challenges are one-use, with no await between lookup/pop.
challenges: dict[str, Challenge] = {}
registrations: dict[tuple[str, str], Registration] = {}
rate_buckets: dict[str, deque[float]] = {}

def digest(value: str) -> str:
    return hashlib.sha256(value.encode("utf-8")).hexdigest()

def prune(now: float):
    for key, item in list(challenges.items()):
        if item.expires <= now:
            challenges.pop(key, None)
    for key, item in list(registrations.items()):
        if item.expires <= now:
            registrations.pop(key, None)
    for key, bucket in list(rate_buckets.items()):
        if not bucket or bucket[-1] <= now - 60:
            rate_buckets.pop(key, None)

def limit(key: str, maximum: int):
    now = time.monotonic()
    if key not in rate_buckets and len(rate_buckets) >= MAX_RATE_BUCKETS:
        prune(now)
        if len(rate_buckets) >= MAX_RATE_BUCKETS:
            raise HTTPException(429, "Demasiadas solicitudes.", headers={"Retry-After": "60"})
    bucket = rate_buckets.setdefault(key, deque())
    while bucket and bucket[0] <= now - 60:
        bucket.popleft()
    if len(bucket) >= maximum:
        raise HTTPException(429, "Demasiadas solicitudes.", headers={"Retry-After": "60"})
    bucket.append(now)

async def authorize(request: LicenseRequest, incoming: Request) -> str:
    if os.environ.get("VM_SECURITY_LOCKDOWN") == "1":
        raise HTTPException(503, "Servicio temporalmente en mantenimiento.")
    if not KEY_PATTERN.fullmatch(request.key):
        raise HTTPException(403, "La key no corresponde a BOLSA.")
    subject = digest(json.dumps([request.app_id, request.device_id, request.key], separators=(",", ":")))
    limit("global", 600)
    limit("subject:" + subject, 45)
    payload = {"app_id": request.app_id, "device_id": request.device_id, "key": request.key}
    try:
        async with httpx.AsyncClient(timeout=httpx.Timeout(12.0, connect=4.0), follow_redirects=False) as client:
            response = await client.post(LICENSE_URL, json=payload)
        if response.status_code in (401, 403, 404):
            raise HTTPException(403, "Licencia BOLSA no válida.")
        if response.status_code == 429:
            raise HTTPException(429, "Validación de licencia temporalmente limitada.")
        if response.status_code != 200:
            raise HTTPException(503, "Servicio de licencias BOLSA no disponible.")
        result = response.json()
    except (httpx.HTTPError, ValueError):
        raise HTTPException(503, "Servicio de licencias BOLSA no disponible.")
    if not isinstance(result, dict) or result.get("valid") is not True:
        raise HTTPException(403, "Licencia BOLSA no válida.")
    return subject

def parse_p256(encoded: str) -> ec.EllipticCurvePublicKey:
    try:
        raw = base64.b64decode(encoded, validate=True)
        if len(raw) != 65 or raw[0] != 4:
            raise ValueError("Invalid point")
        return ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), raw)
    except (ValueError, binascii.Error):
        raise HTTPException(403, "Clave criptográfica inválida.")

def verify_signature(key: ec.EllipticCurvePublicKey, message: list[str], signature: str):
    try:
        raw = base64.b64decode(signature, validate=True)
        if len(raw) != 64:
            raise ValueError("Invalid signature")
        der = utils.encode_dss_signature(int.from_bytes(raw[:32], "big"), int.from_bytes(raw[32:], "big"))
        key.verify(der, "\n".join(message).encode("utf-8"), ec.ECDSA(hashes.SHA256()))
    except (InvalidSignature, ValueError, binascii.Error):
        raise HTTPException(403, "Atestación rechazada.")

def consume(subject: str, challenge_id: str, token: str, purpose: str, scope: str, key_id: str | None):
    challenge = challenges.get(challenge_id)
    if (challenge is None or challenge.expires <= time.monotonic() or
            challenge.subject != subject or challenge.purpose != purpose or
            challenge.scope != scope or challenge.key_id != key_id or
            not hmac.compare_digest(challenge.token, token)):
        raise HTTPException(403, "Desafío de atestación inválido o vencido.")
    challenges.pop(challenge_id, None)

@app.post("/api/v1/attestation/challenge")
async def create_challenge(request: ChallengeRequest, incoming: Request):
    subject = await authorize(request, incoming)
    now = time.monotonic()
    prune(now)
    if request.purpose == "enroll":
        if request.request_scope != "register" or request.key_id is not None:
            raise HTTPException(400, "Solicitud de registro inválida.")
        limit("enroll:" + subject, 8)
    else:
        if request.request_scope not in (PROFILE_SCOPE, ARTWORK_SCOPE) or not request.key_id:
            raise HTTPException(400, "Alcance inválido.")
        if (subject, request.key_id) not in registrations:
            raise HTTPException(409, "Registro de dispositivo requerido.")
    if len(challenges) >= MAX_CHALLENGES:
        raise HTTPException(503, "Servicio ocupado. Reintenta.")
    id_ = str(uuid.uuid4())
    token = secrets.token_hex(32)
    challenges[id_] = Challenge(subject, token, request.purpose, request.request_scope, request.key_id, now + CHALLENGE_TTL)
    return {"challenge_id": id_, "challenge": token}

@app.post("/api/v1/attestation/register")
async def register(request: RegisterRequest, incoming: Request):
    subject = await authorize(request, incoming)
    now = time.monotonic()
    prune(now)
    consume(subject, request.challenge_id, request.challenge, "enroll", "register", None)
    public_key = parse_p256(request.public_key_b64)
    parse_p256(request.encryption_public_key_b64)
    verify_signature(public_key, [
        "VMSTORE-CLIENT-KEY-ENROLL-V1", request.app_id, digest(request.key), digest(request.device_id),
        request.challenge_id, request.challenge, request.key_id, request.public_key_b64,
        request.encryption_public_key_b64,
    ], request.client_signature)
    existing = [key for key in registrations if key[0] == subject]
    if not existing and len(registrations) >= MAX_REGISTRATIONS:
        raise HTTPException(503, "Registro de dispositivos ocupado.")
    for key in existing:
        registrations.pop(key, None)
    registrations[(subject, request.key_id)] = Registration(public_key, now + REGISTRATION_TTL)
    return {"ok": True}

def verify_request(subject: str, request: AttestedRequest, scope: str):
    proof = request.attestation
    if proof.request_scope != scope:
        raise HTTPException(403, "Alcance de atestación incorrecto.")
    entry = registrations.get((subject, proof.key_id))
    if entry is None or entry.expires <= time.monotonic():
        raise HTTPException(409, "Registro de dispositivo requerido.")
    if abs(int(time.time() * 1000) - proof.sent_at_ms) > 120000:
        raise HTTPException(403, "Atestación vencida.")
    canonical = json.dumps({"app_id": request.app_id, "device_id": request.device_id, "key": request.key},
                           sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
    if not hmac.compare_digest(proof.body_sha256, hashlib.sha256(canonical).hexdigest()):
        raise HTTPException(403, "Contenido de atestación incorrecto.")
    consume(subject, proof.challenge_id, proof.challenge, "request", scope, proof.key_id)
    verify_signature(entry.signing_key, [
        "VMSTORE-CLIENT-REQUEST-V1", request.app_id, digest(request.key), digest(request.device_id),
        proof.challenge_id, proof.challenge, scope, "POST", scope,
        proof.body_sha256, str(proof.sent_at_ms),
    ], proof.client_signature)
    limit("read:" + subject, 15)

def _siambhau_career_stats(payload: object, uid: str) -> dict:
    if not isinstance(payload, dict) or payload.get("success") is not True:
        return {}
    if payload.get("uid") is not None and str(payload.get("uid")) != uid:
        return {}
    if payload.get("gamemode") not in (None, "br") or payload.get("matchmode") not in (None, "CAREER"):
        return {}

    def normalized_key(value):
        return re.sub(r"[^a-z0-9]", "", str(value).lower())

    def read_field(source, *names):
        if not isinstance(source, dict):
            return None
        wanted = {normalized_key(name) for name in names}
        for key, value in source.items():
            if normalized_key(key) in wanted and value is not None:
                return value
        return None

    source = payload.get("stats")
    if not isinstance(source, dict):
        source = payload

    result = {}
    for source_names, target_mode in (
        (("solostats", "soloStats", "brCareer_solo"), "brCareer_solo"),
        (("duostats", "duoStats", "brCareer_duo"), "brCareer_duo"),
        (("quadstats", "squadStats", "brCareer_squad"), "brCareer_squad"),
    ):
        mode = read_field(source, *source_names)
        if not isinstance(mode, dict):
            continue
        account_id = read_field(mode, "accountid", "accountId", "uid")
        if account_id is not None and str(account_id) != uid:
            continue
        details = read_field(mode, "detailedstats", "detailedStats")
        details = details if isinstance(details, dict) else {}

        games = read_field(mode, "gamesplayed", "gamesPlayed", "matches")
        wins = read_field(mode, "wins", "victories")
        kills = read_field(mode, "kills", "eliminations")
        deaths = read_field(details, "deaths") or read_field(mode, "deaths")
        headshot_kills = read_field(details, "headshotkills", "headshotKills")
        if headshot_kills is None:
            headshot_kills = read_field(details, "headshots", "headshotCount")
        damage = read_field(details, "damage", "totalDamage")
        if damage is None:
            damage = read_field(mode, "damage", "totalDamage")

        counters = {
            "Partidas": games,
            "Victorias": wins,
            "Eliminaciones": kills,
            "Muertes": deaths,
            "Eliminaciones de cabeza": headshot_kills,
            "Daño total": damage,
        }
        metrics = {
            label: value for label, value in counters.items()
            if type(value) is int and value >= 0
        }

        # Survival is returned as a provider metric (commonly survivalTime).
        # Keep its original value and label its meaning; never invent a value.
        survival_aliases = (
            "survival", "survivalrate", "survivaltime", "survivability",
            "averagesurvival", "averagesurvivaltime", "survivalduration",
            "survivaltimeavg", "survivaltimeaverage",
        )
        for candidate in (details, mode):
            survival = read_field(candidate, *survival_aliases)
            if isinstance(survival, (int, float)) and not isinstance(survival, bool) and survival >= 0:
                survival_key = next(
                    (key for key, value in candidate.items()
                     if value == survival and normalized_key(key) in survival_aliases),
                    "survivaltime",
                )
                label = "Supervivencia" if "rate" in normalized_key(survival_key) else "Tiempo de supervivencia"
                metrics[label] = survival
                break
            if isinstance(survival, str) and survival.strip():
                metrics["Tiempo de supervivencia"] = survival.strip()
                break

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
async def freefire_profile(request: FreeFireLookupRequest, incoming: Request) -> dict:
    """Return public profile/rank/career data; provider credentials remain server-side."""
    subject = await authorize(request, incoming)
    verify_request(subject, request, PROFILE_SCOPE)
    api_key = provider_key()
    if not api_key:
        raise HTTPException(503, "Free Fire profile service is not configured.")
    params = {"uid": request.uid, "region": request.region}
    headers = {
        "x-api-key": api_key,
        "User-Agent": "BolsaStats/1.0",
        "Accept": "application/json, image/*",
    }
    timeout = httpx.Timeout(12.0, connect=4.0)
    try:
        async with httpx.AsyncClient(timeout=timeout, follow_redirects=False) as client:
            async def lookup_profile(region):
                return await client.get(
                    "https://developers.freefirecommunity.com/api/v1/info",
                    params={**params, "region": region}, headers=headers
                )

            lookup_region = request.region
            info_response = await lookup_profile(lookup_region)
            fallback_info = None
            fallback_region = None
            if info_response.status_code == 404 and lookup_region == "br":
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

            region = str(basic.get("region") or fallback_region or lookup_region)
            stats_params = {**params, "region": lookup_region}

            async def load_stats():
                # Combine both independent public-stat providers so a partial
                # SiamBhau response cannot hide survival/accuracy/damage fields
                # available from Free Fire Community.
                siam_stats = await _load_siambhau_career(client, request.uid, region)
                community_stats = {}
                try:
                    response = await client.get(
                        "https://developers.freefirecommunity.com/api/v1/stats",
                        params=stats_params, headers=headers, timeout=4.0
                    )
                    if response.status_code == 200:
                        payload = response.json()
                        if isinstance(payload, dict):
                            community_stats = payload
                    else:
                        logging.getLogger(__name__).warning(
                            "Free Fire detailed stats unavailable (HTTP %s)", response.status_code
                        )
                except (httpx.HTTPError, ValueError):
                    logging.getLogger(__name__).warning("Free Fire detailed stats unavailable")

                def merge_missing(primary, secondary):
                    if not isinstance(primary, dict):
                        return secondary if secondary not in (None, {}) else primary
                    merged = dict(primary)
                    if isinstance(secondary, dict):
                        for key, value in secondary.items():
                            if key not in merged or merged[key] in (None, "", {}):
                                merged[key] = value
                            elif isinstance(merged[key], dict) and isinstance(value, dict):
                                merged[key] = merge_missing(merged[key], value)
                    return merged

                return merge_missing(siam_stats, community_stats)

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
                    if (asset_response.status_code == 200 and content_type.startswith("image/")
                            and len(asset_response.content) <= 2_000_000):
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

@app.post("/api/v1/hologram-artwork")
async def hologram_artwork(request: AttestedRequest, incoming: Request):
    """Return only authorized preview image URLs, never private package data."""
    subject = await authorize(request, incoming)
    verify_request(subject, request, ARTWORK_SCOPE)
    if artwork_loader is None:
        raise HTTPException(503, "Miniaturas no configuradas.")
    return {"images": await artwork_loader()}
