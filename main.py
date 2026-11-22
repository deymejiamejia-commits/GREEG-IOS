"""Backend de perfiles Free Fire: Render -> Games Kinbo.

La clave se conserva EXCLUSIVAMENTE en GAMESKINBO_API_KEY, nunca en iOS.
Documentación: https://api.gameskinbo.com/documentation
"""

from __future__ import annotations

import asyncio
import json
import logging
import math
import os
import re
import time
from collections import OrderedDict
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
from typing import Any

import httpx
from fastapi import FastAPI, Query
from fastapi.responses import JSONResponse

class UTF8JSONResponse(JSONResponse):
    """Enviar JSON con UTF-8 y sin escapar caracteres Unicode."""
    media_type = "application/json; charset=utf-8"


app = FastAPI(
    title="Free Fire Player API",
    version="1.1.1",
    default_response_class=UTF8JSONResponse,
)
logger = logging.getLogger("gameskinbo.player")

# Constantes requeridas por el endpoint y el normalizador.
GAMESKINBO_ENDPOINT = "https://api.gameskinbo.com/ff-info/get"
SUPPORTED_REGIONS = {
    "AUTO", "LAT", "SAC", "BR", "US", "NA", "IND", "BD",
    "SG", "ID", "TH", "PK",
}
SLOT_NAMES = (
    "head", "mask", "top", "pants", "shoes",
    "backpack", "facepaint", "accessory",
)
SLOT_ALIASES = {
    "head": "head", "hair": "head", "helmet": "head", "hat": "head",
    "mask": "mask", "facemask": "mask",
    "top": "top", "shirt": "top", "body": "top", "upper": "top", "jacket": "top",
    "pants": "pants", "bottom": "pants", "trousers": "pants",
    "shoes": "shoes", "boots": "shoes", "foot": "shoes",
    "backpack": "backpack", "bag": "backpack",
    "facepaint": "facepaint", "makeup": "facepaint",
    "accessory": "accessory", "glasses": "accessory", "eyewear": "accessory",
}

# Los prefijos 211 y 214 no identifican por sí solos una ranura única.
# Se mantienen overrides para los IDs cuya categoría fue verificada.
EXACT_ITEM_SLOTS = {
    211000754: "head",       # Alas Negras (Cabeza)
    211000168: "mask",       # Azul Ártico (Máscara)
    214035012: "facepaint",  # Ojos Ultrasónicos (maquillaje)
}
PREFIX_ITEM_SLOTS = {
    "203": "top",
    "204": "pants",
    "205": "shoes",
    "208": "mask",
    # 211: head o mask, requiere ID exacto / metadatos
    # 214: facepaint o accessory, requiere ID exacto / metadatos
}


# Una sola instancia/worker en Render: caché temporal en memoria, no en disco.
# Ante reinicios se pierde la caché, pero nunca la clave de Games Kinbo.
# Valores conservadores para el plan Free (5 solicitudes por minuto).
CACHE_TTL_SECONDS = 900
CACHE_MAX_ENTRIES = 256
MIN_PROVIDER_INTERVAL_SECONDS = 13.0
RATE_LIMIT_FALLBACK_SECONDS = 180
QUOTA_COOLDOWN_SECONDS = 21_600

_profile_cache: OrderedDict[tuple[str, str], tuple[float, dict[str, Any]]] = OrderedDict()
_inflight: dict[tuple[str, str], asyncio.Task] = {}
_inflight_lock = asyncio.Lock()
_upstream_gate = asyncio.Lock()
_next_provider_request_at = 0.0
_provider_pause_until = 0.0
_provider_pause_reason = "rate"


def retry_after_seconds(header: str | None, fallback: int) -> int:
    """Respetar Retry-After en segundos o fecha HTTP, con límite razonable."""
    if not header:
        return fallback
    try:
        if header.strip().isdigit():
            return min(86_400, max(1, int(header.strip())))
        when = parsedate_to_datetime(header)
        if when.tzinfo is None:
            when = when.replace(tzinfo=timezone.utc)
        delta = (when - datetime.now(timezone.utc)).total_seconds()
        return min(86_400, max(1, math.ceil(delta)))
    except (ValueError, TypeError, OverflowError):
        return fallback


def quota_exhausted(response: httpx.Response) -> bool:
    """No guardar ni registrar cuerpos de error del proveedor."""
    try:
        body = response.json()
    except (ValueError, UnicodeError):
        return False
    if not isinstance(body, dict):
        return False
    message = str(body.get("error") or body.get("message") or "").lower()
    used, limit = body.get("used"), body.get("limit")
    return ("api limit exceeded" in message
            or "quota" in message
            or "monthly" in message
            or (isinstance(used, int) and not isinstance(used, bool)
                and isinstance(limit, int) and not isinstance(limit, bool)
                and limit > 0 and used >= limit))


def limited_response(uid: str, region: str, wait: int, reason: str):
    detail = ("Cuota de Games Kinbo agotada; espera la renovación de tu plan."
              if reason == "quota" else
              "Pausa preventiva del servidor para proteger la cuota de consultas."
              if reason == "pace" else
              "Games Kinbo limitó las consultas. Conserva las prendas verificadas.")
    return UTF8JSONResponse(
        status_code=429,
        headers={"Retry-After": str(max(1, wait)), "Cache-Control": "no-store"},
        content=empty_result(uid, region, detail),
    )


def cached_profile(cache_key: tuple[str, str]) -> dict[str, Any] | None:
    entry = _profile_cache.get(cache_key)
    if entry is None:
        return None
    stored_at, profile = entry
    age = time.monotonic() - stored_at
    if age >= CACHE_TTL_SECONDS:
        _profile_cache.pop(cache_key, None)
        return None
    _profile_cache.move_to_end(cache_key)
    return {**profile, "cached": True, "cacheAgeSeconds": max(0, int(age))}


def remember_profile(cache_key: tuple[str, str], profile: dict[str, Any]):
    if not profile.get("success") or not profile.get("clothes"):
        return  # Nunca se sobreescriben perfiles verificados con errores.
    _profile_cache[cache_key] = (time.monotonic(), profile.copy())
    _profile_cache.move_to_end(cache_key)
    while len(_profile_cache) > CACHE_MAX_ENTRIES:
        _profile_cache.popitem(last=False)


def verified_item_slot(item: int) -> str | None:
    """Mapeo no ambiguo: primero ID exacto, luego prefijos confirmados."""
    if isinstance(item, bool) or not isinstance(item, int):
        return None
    return EXACT_ITEM_SLOTS.get(item) or PREFIX_ITEM_SLOTS.get(str(item)[:3])


def repair_mojibake(value: str) -> str:
    """Intenta recuperar UTF-8 solo si la conversión es reversible."""
    if not isinstance(value, str):
        return ""
    if not any(token in value for token in ("Ã", "Â", "â", "à", "á")):
        return value
    for codec in ("latin-1", "cp1252"):
        try:
            repaired = value.encode(codec).decode("utf-8", errors="strict")
        except (UnicodeError, LookupError):
            continue
        if repaired and repaired != value:
            return repaired
    return value


def safe_error_detail(exc: Exception) -> str:
    """Diagnóstico sin exponer API keys, headers ni respuestas del proveedor."""
    name = type(exc).__name__
    if isinstance(exc, (KeyError, NameError, TypeError, AttributeError, ValueError)):
        detail = str(exc).replace("\n", " ")[:160]
        if "key" in detail.lower() and "api" in detail.lower():
            detail = "dato de configuración o respuesta inválido"
        return f"Error interno ({name}): {detail}"
    return f"Error interno ({name}). Revisa los registros de Render."


def empty_result(uid: str, region: str, error: str) -> dict[str, Any]:
    return {
        "success": False,
        "uid": uid,
        "nickname": "",
        "region": region,
        "clothes": [],
        "slots": {name: None for name in SLOT_NAMES},
        "error": error,
    }


def item_id(value: Any) -> int | None:
    """Acepta IDs numéricos, nunca URLs, booleanos ni textos de imágenes."""
    if isinstance(value, bool):
        return None
    if isinstance(value, int):
        raw = str(value)
    elif isinstance(value, str):
        raw = value.strip()
    else:
        return None
    if not (5 <= len(raw) <= 15 and raw.isascii() and raw.isdecimal()):
        return None
    return int(raw)


def normalize_slot(value: Any) -> str | None:
    if not isinstance(value, str):
        return None
    canonical = re.sub(r"[\s_-]", "", value.lower())
    return SLOT_ALIASES.get(canonical)


def as_dict(value: Any) -> dict[str, Any]:
    return value if isinstance(value, dict) else {}


def first_dict(obj: dict[str, Any], *names: str) -> dict[str, Any]:
    for name in names:
        val = obj.get(name)
        if isinstance(val, dict):
            return val
    return {}


def extract_wardrobe(raw: dict[str, Any], requested_uid: str, attempted_region: str) -> dict[str, Any]:
    """Extrae prendas reales, priorizando EquippedItemsInfo.EquippedOutfit.

    Nunca interpreta EquippedSkills, avatarId, skins de armas ni el orden
    de un array como datos de ropa.
    """
    data = raw
    for _ in range(3):
        nested = first_dict(data, "data", "result", "response", "player")
        if not nested:
            break
        data = nested

    basic = first_dict(data, "basicInfo", "basicinfo", "basic_info", "AccountInfo", "accountBasicInfo")
    profile = first_dict(data, "profileInfo", "profileinfo", "profile_info", "AccountProfileInfo")

    returned = None
    for obj in (basic, data, raw):
        for key in ("accountId", "accountid", "account_id", "AccountID", "AccountId", "AccountUID", "uid", "UID"):
            if key in obj and obj[key] is not None:
                returned = str(obj[key]).strip()
                break
        if returned is not None:
            break
    if returned is not None and returned != requested_uid:
        raise ValueError("Games Kinbo devolvió un UID diferente del consultado")

    nickname = repair_mojibake(str(basic.get("nickname") or basic.get("AccountName") or basic.get("accountName") or ""))
    region = str(basic.get("region") or basic.get("AccountRegion") or data.get("region") or attempted_region).upper()
    slots: dict[str, int | None] = {name: None for name in SLOT_NAMES}
    clothes: list[int] = []
    seen: set[int] = set()

    def add(value: Any, explicit_slot: str | None = None) -> None:
        number = item_id(value)
        if number is None:
            return
        if number not in seen:
            seen.add(number)
            clothes.append(number)
        if explicit_slot in slots and slots[explicit_slot] is None:
            slots[explicit_slot] = number

    def parse_outfit(value: Any, depth: int = 0, explicit_slot: str | None = None) -> None:
        if depth > 12:
            return
        if isinstance(value, list):
            for element in value[:200]:
                parse_outfit(element, depth + 1, explicit_slot)
        elif isinstance(value, dict):
            named_slot = normalize_slot(
                value.get("slot") or value.get("category") or value.get("part") or value.get("type")
            )
            for id_key in ("itemId", "item_id", "itemID", "id"):
                if id_key in value:
                    add(value[id_key], named_slot or explicit_slot)
                    break
            for field, child in value.items():
                field_slot = normalize_slot(field)
                if field_slot:
                    parse_outfit(child, depth + 1, field_slot)
                elif field.lower() in {
                    "ids", "items", "equipped", "clothes", "outfit",
                    "equippedoutfit", "equipedoutfit", "equipeditems",
                    "equippeditems", "equippedclothes", "slots", "equipment",
                    "wardrobe", "outfititems",
                }:
                    parse_outfit(child, depth + 1, named_slot or explicit_slot)
        else:
            add(value, explicit_slot)

    # Ruta exacta observada en Games Kinbo. Evitar AttributeError con null/list.
    parent = raw.get("EquippedItemsInfo") if isinstance(raw, dict) else None
    primary = parent.get("EquippedOutfit") if isinstance(parent, dict) else None
    outfit_field_seen = primary is not None
    if primary is not None:
        parse_outfit(primary)

    # Respaldo recursivo: bloques EquipedItemsInfo bajo data/result/player
    # o campos clothes/EquippedOutfit en cualquier objeto anidado.
    if not clothes:
        candidates: list[dict[str, Any]] = []
        stack: list[tuple[Any, int]] = [(raw, 0)]
        count = 0
        while stack and count < 2500:
            node, depth = stack.pop()
            count += 1
            if depth > 14:
                continue
            if isinstance(node, list):
                stack.extend((item, depth + 1) for item in reversed(node[:100]))
                continue
            if not isinstance(node, dict):
                continue
            candidates.append(node)
            for child in reversed(list(node.values())):
                if isinstance(child, (dict, list)):
                    stack.append((child, depth + 1))

        # Primero buscar el mismo bloque con envolturas diferentes.
        for node in candidates:
            nested_items = node.get("EquippedItemsInfo")
            if isinstance(nested_items, dict) and "EquippedOutfit" in nested_items:
                outfit_field_seen = True
                parse_outfit(nested_items["EquippedOutfit"])
                if clothes:
                    break

        # Solo si no se encontró la ruta principal.
        if not clothes:
            fallback_fields = {
                "equippedoutfit", "equipedoutfit", "clothes", "outfit",
                "equipeditems", "equippeditems", "equippedclothes",
                "wardrobe", "outfititems",
            }
            for node in candidates:
                for field, value in node.items():
                    if field.lower() in fallback_fields:
                        outfit_field_seen = True
                        parse_outfit(value)
                if clothes:
                    break

    # Primero respetar ranuras explícitas presentes en objetos de atuendo.
    # Después usar IDs documentados o prefijos sin ambigüedad. No se pierden
    # IDs del arreglo clothes aunque su ranura no se pueda determinar.
    for number in clothes:
        slot = verified_item_slot(number)
        if slot and slots[slot] is None:
            slots[slot] = number

    profile_found = bool(basic or profile)
    if clothes:
        error = None
    elif outfit_field_seen:
        error = "Games Kinbo incluyó campos de ropa, pero sin IDs numéricos válidos"
    elif profile_found:
        error = "Perfil encontrado; Games Kinbo no incluyó clothes ni EquippedOutfit"
    else:
        error = "Games Kinbo no devolvió datos de AccountInfo ni AccountProfileInfo"

    return {
        "success": bool(clothes),
        "uid": requested_uid,
        "nickname": nickname,
        "region": region,
        "clothes": clothes,
        "slots": slots,
        "profile_found": profile_found,
        "error": error,
    }


def regions_for(query: str) -> list[str]:
    # AUTO se remite una sola vez SIN región a Games Kinbo, que ya
    # prueba las regiones necesarias en su propia API.
    if query == "AUTO":
        return ["AUTO"]
    return ["SAC" if query == "LAT" else query]


async def fetch_region(client: httpx.AsyncClient, uid: str, region: str, key: str
                       ) -> tuple[dict[str, Any] | None, str, int, int, str]:
    """Retorna perfil, mensaje seguro, HTTP de salida, cooldown y motivo."""
    try:
        response = await client.get(
            GAMESKINBO_ENDPOINT,
            params={"uid": uid} if region == "AUTO" else {"uid": uid, "region": region},
            headers={"x-api-key": key, "Accept": "application/json"},
        )
        if response.status_code == 429:
            quota = quota_exhausted(response)
            reason = "quota" if quota else "rate"
            fallback = QUOTA_COOLDOWN_SECONDS if quota else RATE_LIMIT_FALLBACK_SECONDS
            wait = retry_after_seconds(response.headers.get("Retry-After"), fallback)
            if quota:
                wait = max(wait, QUOTA_COOLDOWN_SECONDS)
            return None, "Games Kinbo HTTP 429", 429, wait, reason
        if response.status_code in (401, 403):
            return None, f"Games Kinbo HTTP {response.status_code}: revisa la clave o sus permisos", 502, 0, "key"
        if response.status_code != 200:
            return None, f"Games Kinbo HTTP {response.status_code}", 502, 0, "provider"
        try:
            data = json.loads(response.content.decode("utf-8", errors="strict"))
        except (UnicodeError, json.JSONDecodeError):
            return None, "Games Kinbo devolvió JSON/UTF-8 inválido", 502, 0, "provider"
        if not isinstance(data, dict):
            return None, "Respuesta JSON inesperada de Games Kinbo", 502, 0, "provider"
        if data.get("success") is False:
            # Un error de contenido no equivale a una consulta verificada.
            return None, "Games Kinbo no devolvió un perfil válido", 502, 0, "provider"
        try:
            profile = extract_wardrobe(data, uid, region)
        except ValueError:
            return None, "Games Kinbo devolvió un UID diferente", 502, 0, "provider"
        return profile, str(profile.get("error") or ""), 200, 0, "ok"
    except httpx.TimeoutException:
        return None, "Timeout consultando Games Kinbo", 502, 0, "timeout"
    except httpx.HTTPError:
        return None, "No se pudo conectar con Games Kinbo", 502, 0, "network"
    except (KeyError, TypeError, AttributeError, NameError) as exc:
        logger.exception("Error normalizando respuesta de Games Kinbo")
        return None, safe_error_detail(exc), 502, 0, "internal"


@app.get("/health")
async def health() -> dict[str, str]:
    return {"status": "ok"}


async def _query_provider_once(uid: str, region: str, cache_key: tuple[str, str],
                               key: str):
    global _next_provider_request_at, _provider_pause_until, _provider_pause_reason
    # La separación global impide consumir 5 solicitudes/minuto en una ráfaga.
    # Si hay otra consulta reciente, no esperamos ocupando el timeout de iOS.
    async with _upstream_gate:
        now = time.monotonic()
        if now < _provider_pause_until:
            return limited_response(
                uid, region, math.ceil(_provider_pause_until - now),
                _provider_pause_reason)
        if now < _next_provider_request_at:
            return limited_response(
                uid, region, math.ceil(_next_provider_request_at - now),
                "pace")
        _next_provider_request_at = now + MIN_PROVIDER_INTERVAL_SECONDS

    timeout = httpx.Timeout(8.0, connect=3.0)
    async with httpx.AsyncClient(timeout=timeout, follow_redirects=False) as client:
        try:
            profile, detail, status, cooldown, reason = await asyncio.wait_for(
                fetch_region(client, uid, region, key), timeout=9.0)
        except TimeoutError:
            return UTF8JSONResponse(
                status_code=502,
                content=empty_result(uid, region, "Tiempo máximo agotado consultando Games Kinbo"),
            )

    if status == 429:
        async with _upstream_gate:
            _provider_pause_until = max(
                _provider_pause_until, time.monotonic() + cooldown)
            _provider_pause_reason = reason
        logger.warning("Proveedor respondió HTTP 429; pausa global aplicada (tipo: %s)", reason)
        return limited_response(uid, region, cooldown, reason)
    if profile is not None:
        if profile.get("success"):
            remember_profile(cache_key, profile)
        return profile  # Perfil sin ropa: no se guarda en caché.
    return UTF8JSONResponse(
        status_code=status,
        content=empty_result(uid, region, detail or "Games Kinbo no devolvió datos"),
    )


async def _player_impl(uid: str, region: str):
    region = region.strip().upper()
    if not re.fullmatch(r"[0-9]{8,12}", uid):
        return UTF8JSONResponse(
            status_code=400,
            content=empty_result(uid, region, "El UID debe tener entre 8 y 12 dígitos numéricos"))
    if region not in SUPPORTED_REGIONS:
        return UTF8JSONResponse(
            status_code=400, content=empty_result(uid, region, "Región no admitida"))

    key = os.getenv("GAMESKINBO_API_KEY", "").strip()
    if not key:
        return UTF8JSONResponse(
            status_code=503,
            content=empty_result(uid, region, "Configura GAMESKINBO_API_KEY en Render"))

    normalized_region = regions_for(region)[0]
    cache_key = (uid, normalized_region)
    cached = cached_profile(cache_key)
    if cached is not None:
        return cached

    # "single-flight": dos dispositivos con el mismo UID comparten
    # una única llamada ascendente; otras UIDs usan el límite global.
    async with _inflight_lock:
        cached = cached_profile(cache_key)
        if cached is not None:
            return cached
        task = _inflight.get(cache_key)
        if task is None:
            task = asyncio.create_task(
                _query_provider_once(uid, normalized_region, cache_key, key))
            _inflight[cache_key] = task

            def release(done: asyncio.Task, lookup=cache_key):
                if _inflight.get(lookup) is done:
                    _inflight.pop(lookup, None)
            task.add_done_callback(release)

    return await asyncio.shield(task)


@app.get("/api/player")
async def player(uid: str = Query(...), region: str = Query("AUTO")):
    """Ruta pública: toda excepción inesperada se convierte en JSON UTF-8."""
    try:
        return await _player_impl(uid, region)
    except Exception as exc:
        logger.exception("Error interno consultando /api/player")
        safe_uid = uid if isinstance(uid, str) else ""
        safe_region = region if isinstance(region, str) else "AUTO"
        return UTF8JSONResponse(
            status_code=500,
            content=empty_result(safe_uid, safe_region, safe_error_detail(exc)),
        )
