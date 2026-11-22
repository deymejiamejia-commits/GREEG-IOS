"""Backend de perfiles Free Fire: Render -> Games Kinbo.

La clave se conserva EXCLUSIVAMENTE en GAMESKINBO_API_KEY, nunca en iOS.
Documentación: https://api.gameskinbo.com/documentation
"""

from __future__ import annotations

import asyncio
import json
import os
import re
from datetime import datetime, timezone
from typing import Any

import httpx
from fastapi import FastAPI, Query
from fastapi.responses import JSONResponse

class UTF8JSONResponse(JSONResponse):
    """Enviar JSON con UTF-8 y sin escapar caracteres Unicode."""
    media_type = "application/json; charset=utf-8"


app = FastAPI(
    title="Free Fire Player API",
    version="1.0.1",
    default_response_class=UTF8JSONResponse,
)

# Diagnóstico TEMPORAL: limitado a un UID hasta el 25 de noviembre UTC.
DEBUG_UID = "2033719139"
DEBUG_EXPIRES_UTC = datetime(2026, 11, 25, tzinfo=timezone.utc)


GAMESKINBO_ENDPOINT = "https://api.gameskinbo.com/ff-info/get"
# Games Kinbo ya hace detección regional interna cuando no enviamos region.
# Evitar 4 solicitudes paralelas por UID (consume innecesariamente la cuota).
SUPPORTED_REGIONS = {"AUTO", "LAT", "SAC", "BR", "US", "NA", "IND", "BD", "SG", "ID", "TH", "PK"}
SLOT_NAMES = ("head", "mask", "top", "pants", "shoes", "backpack", "facepaint", "accessory")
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


def repair_mojibake(value: str) -> str:
    """Convertir únicamente tramos UTF-8 doblemente codificados válidos."""
    if not any(token in value for token in ("Ã", "Â", "â", "à", "á")):
        return value
    for codec in ("latin-1", "cp1252"):
        try:
            decoded = value.encode(codec).decode("utf-8", errors="strict")
            if decoded and decoded != value:
                return decoded
        except UnicodeError:
            pass

    # Secuencias UTF-8 mal leídas como latin-1, sin reparar bytes incompletos.
    pattern = re.compile(
        r"(?:[\u00c2-\u00df][\u0080-\u00bf]|"
        r"[\u00e0-\u00ef][\u0080-\u00bf]{2}|"
        r"[\u00f0-\u00f4][\u0080-\u00bf]{3})+"
    )

    def restore(match: re.Match[str]) -> str:
        try:
            return match.group(0).encode("latin-1").decode("utf-8")
        except UnicodeError:
            return match.group(0)

    return pattern.sub(restore, value)


def json_key_paths(value: Any, limit: int = 1500) -> list[str]:
    """Listar las rutas exactas de claves anidadas (incluidos arrays)."""
    found: list[str] = []

    def walk(node: Any, prefix: str, depth: int) -> None:
        if depth > 16 or len(found) >= limit:
            return
        if isinstance(node, dict):
            for key, item in node.items():
                label = f"{prefix}.{key}" if prefix else str(key)
                found.append(label)
                walk(item, label, depth + 1)
                if len(found) >= limit:
                    break
        elif isinstance(node, list):
            for index, item in enumerate(node[:30]):
                walk(item, f"{prefix}[{index}]", depth + 1)
                if len(found) >= limit:
                    break

    walk(value, "", 0)
    return found


def with_debug(result: dict[str, Any], raw: dict[str, Any], enabled: bool) -> dict[str, Any]:
    if enabled:
        paths = json_key_paths(raw)
        result["raw_response"] = raw
        result["found_keys"] = paths
        result["possible_wardrobe_paths"] = [
            key for key in paths
            if any(word in key.lower() for word in (
                "cloth", "outfit", "equip", "avatar", "skin",
                "dress", "costume", "wear", "wardrobe"
            ))
        ]
    return result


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
    """No deduce ranuras según la posición del array ni el prefijo del ID."""
    data = raw
    # Hasta tres envolturas comunes sin perder las secciones originales.
    for _ in range(3):
        nested = first_dict(data, "data", "result", "response", "player")
        if not nested:
            break
        data = nested

    basic = first_dict(data, "basicInfo", "basicinfo", "basic_info", "AccountInfo", "accountBasicInfo")
    profile = first_dict(data, "profileInfo", "profileinfo", "profile_info", "AccountProfileInfo")
    inventory = first_dict(data, "inventory", "Inventory")

    # Una identidad explícita de otra cuenta invalida toda la respuesta.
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

    def add(value: Any, slot: str | None = None) -> None:
        number = item_id(value)
        if number is None:
            return
        if number not in seen:
            seen.add(number)
            clothes.append(number)
        if slot and slots[slot] is None:
            slots[slot] = number

    def walk(value: Any, depth: int = 0, slot: str | None = None) -> None:
        if depth > 6:
            return
        if isinstance(value, list):
            for entry in value:
                walk(entry, depth + 1, slot)
        elif isinstance(value, dict):
            explicit = normalize_slot(value.get("slot") or value.get("category") or value.get("part") or value.get("type"))
            identifier = next((value[key] for key in ("itemId", "item_id", "itemID", "id") if key in value), None)
            if identifier is not None:
                add(identifier, explicit or slot)
            for key, item in value.items():
                mapped_slot = normalize_slot(key)
                if mapped_slot:
                    walk(item, depth + 1, mapped_slot)
                elif key.lower() in {"ids", "items", "equipped", "clothes", "outfit", "equippedoutfit", "equipeditems", "equippeditems", "equipment", "slots", "wardrobe"}:
                    walk(item, depth + 1, slot)
        else:
            add(value, slot)

    # Recorrer EXCLUSIVAMENTE campos de prendas, ignorando skills, mascotas,
    # emblemas, avatarId y datos de cuentas ajenas.
    sections = (profile, inventory, data)
    garment_fields = {
        "clothes", "equipeditems", "equippeditems", "outfit",
        "equippedoutfit", "equipedoutfit", "outfititems",
        "equippedclothes", "equipedclothes", "slots", "equipment", "wardrobe",
    }
    outfit_field_seen = False
    for section in sections:
        for field, value in section.items():
            lower = field.lower()
            slot = normalize_slot(field)
            if lower in garment_fields:
                outfit_field_seen = True
                walk(value)
            elif slot:
                outfit_field_seen = True
                walk(value, slot=slot)

    profile_found = bool(basic or profile)
    if clothes:
        error = None
    elif outfit_field_seen:
        error = "Games Kinbo devolvió campos de ropa, pero sin IDs numéricos válidos"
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


async def fetch_region(client: httpx.AsyncClient, uid: str, region: str, key: str, debug: bool = False) -> tuple[dict[str, Any] | None, str, bool]:
    """Retorna (perfil, diagnóstico, error definitivo de autenticación/cuota)."""
    try:
        response = await client.get(
            GAMESKINBO_ENDPOINT,
            params={"uid": uid} if region == "AUTO" else {"uid": uid, "region": region},
            headers={"x-api-key": key, "Accept": "application/json"},
        )
        if response.status_code in (401, 403, 429):
            return None, f"Games Kinbo HTTP {response.status_code}: clave o cuota/rate limit", True
        if response.status_code != 200:
            return None, f"{region}: Games Kinbo HTTP {response.status_code}", False
        try:
            # El cuerpo HTTP se decodifica explícitamente como UTF-8.
            data = json.loads(response.content.decode("utf-8", errors="strict"))
        except (UnicodeError, json.JSONDecodeError):
            return None, f"{region}: Games Kinbo devolvió JSON/UTF-8 inválido", False
        if not isinstance(data, dict):
            return None, f"{region}: respuesta JSON inesperada", False
        if data.get("success") is False:
            message = str(data.get("message") or data.get("error") or "sin perfil disponible")[:150]
            failed = empty_result(uid, region, f"{region}: {message}")
            return with_debug(failed, data, debug) if debug else None, f"{region}: {message}", False
        try:
            profile = extract_wardrobe(data, uid, region)
        except ValueError as exc:
            return None, f"{region}: {exc}", False
        profile = with_debug(profile, data, debug)
        if profile["success"]:
            return profile, "", False
        # Conservar el perfil real y la respuesta cruda cuando no hay ropa.
        return profile, str(profile["error"]), False
    except httpx.TimeoutException:
        return None, f"{region}: timeout de Games Kinbo", False
    except httpx.HTTPError:
        return None, f"{region}: no se pudo conectar con Games Kinbo", False


@app.get("/health")
async def health() -> dict[str, str]:
    return {"status": "ok"}


@app.get("/api/player")
async def player(uid: str = Query(...), region: str = Query("AUTO"), debug: int = Query(0, ge=0, le=1)):
    region = region.strip().upper()
    if not re.fullmatch(r"[0-9]{8,12}", uid):
        return UTF8JSONResponse(status_code=400, content=empty_result(uid, region, "El UID debe tener entre 8 y 12 dígitos numéricos"))
    if region not in SUPPORTED_REGIONS:
        return UTF8JSONResponse(status_code=400, content=empty_result(uid, region, "Región no admitida"))
    if debug == 1 and (
        uid != DEBUG_UID or datetime.now(timezone.utc) >= DEBUG_EXPIRES_UTC
    ):
        return UTF8JSONResponse(
            status_code=403,
            content=empty_result(uid, region, "El modo debug temporal está deshabilitado para este UID"),
        )

    key = os.getenv("GAMESKINBO_API_KEY", "").strip()
    if not key:
        return UTF8JSONResponse(status_code=503, content=empty_result(uid, region, "Configura GAMESKINBO_API_KEY en Render"))

    # AUTO hace una sola llamada sin region; Games Kinbo ya busca otras.
    # Evita agotar la cuota con solicitudes redundantes del mismo UID.
    regions = regions_for(region)
    errors: list[str] = []
    timeout = httpx.Timeout(8.0, connect=3.0)
    async with httpx.AsyncClient(timeout=timeout, follow_redirects=False) as client:
        tasks = [asyncio.create_task(fetch_region(client, uid, item, key, debug=(debug == 1))) for item in regions]
        try:
            async with asyncio.timeout(9.0):
                for future in asyncio.as_completed(tasks):
                    found, detail, fatal = await future
                    if found is not None:
                        return found
                    errors.append(detail)
                    if fatal:
                        return UTF8JSONResponse(status_code=502, content=empty_result(uid, region, detail))
        except TimeoutError:
            errors.append("La consulta superó el tiempo máximo del backend")
        finally:
            for task in tasks:
                task.cancel()
            await asyncio.gather(*tasks, return_exceptions=True)

    message = "; ".join(errors[:5]) if errors else "Games Kinbo no devolvió datos"
    return UTF8JSONResponse(status_code=502, content=empty_result(uid, region, message))