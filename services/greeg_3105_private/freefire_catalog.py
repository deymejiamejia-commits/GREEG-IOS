"""Progressive Free Fire item discovery for the shared NEXUS catalog.

The provider key and Supabase gateway credentials remain server-side. This
module stores item IDs only; it never pretends a 2D thumbnail is a verified
3D garment model.
"""
from __future__ import annotations

import os
import re
import base64
import asyncio
import tempfile
from pathlib import Path
import httpx
from services.greeg_3105_private.garment_generator import build_glb_from_bytes
from fastapi import HTTPException

FREEFIRE_BASE = "https://developers.freefirecommunity.com/api/v1"
USER_AGENT = "NexusCatalog/1.0 (+https://nexus-catalogo-privado.onrender.com)"


def _item_rows(profile: dict) -> list[dict]:
    profile_info = profile.get("profileInfo")
    clothes = profile_info.get("clothes") if isinstance(profile_info, dict) else []
    if not isinstance(clothes, list):
        return []
    found: dict[str, dict] = {}
    for entry in clothes[:32]:
        raw_id = entry.get("id", entry.get("itemID", entry.get("itemId"))) if isinstance(entry, dict) else entry
        item_id = str(raw_id) if raw_id is not None else ""
        if not re.fullmatch(r"[0-9]{1,16}", item_id):
            continue
        name = entry.get("name") if isinstance(entry, dict) else None
        item_type = entry.get("type", entry.get("itemType")) if isinstance(entry, dict) else None
        found[item_id] = {
            "item_id": item_id,
            "item_name": name[:120] if isinstance(name, str) else None,
            "item_type": item_type[:60] if isinstance(item_type, str) else None,
            "source_metadata": {"source": "profileInfo.clothes"},
        }
    return list(found.values())


async def _cache_thumbnail(item_id: str, client: httpx.AsyncClient, api_key: str,
                           gateway_url: str, gateway_token: str, supabase_key: str, app_id: str) -> bool:
    try:
        response = await client.get(
            FREEFIRE_BASE + "/image", params={"itemID": item_id},
            headers={"x-api-key": api_key, "User-Agent": USER_AGENT, "Accept": "image/*"},
        )
        content_type = response.headers.get("content-type", "").split(";")[0].lower()
        if response.status_code != 200 or content_type not in ("image/png", "image/jpeg", "image/webp"):
            return False
        if not response.content or len(response.content) > 1_500_000:
            return False
        saved = await client.post(
            gateway_url,
            json={"action": "store_thumbnail", "app_id": app_id, "item_id": item_id,
                  "image_base64": base64.b64encode(response.content).decode("ascii"),
                  "content_type": content_type},
            headers={"X-Asset-Gateway-Token": gateway_token, "apikey": supabase_key,
                     "Content-Type": "application/json", "Cache-Control": "no-store"},
        )
        # The edge function accepts either app id after checking the shared gateway token.
        if saved.status_code != 200:
            return False
        return saved.json().get("thumbnail_status") == "stored"
    except (httpx.HTTPError, ValueError):
        return False


async def _cache_pending_thumbnails(items: list[dict], api_key: str,
                                    gateway_url: str, gateway_token: str,
                                    supabase_key: str, app_id: str) -> int:
    pending = [str(item.get("item_id")) for item in items
               if item.get("thumbnail_status") != "stored" and
               re.fullmatch(r"[0-9]{1,16}", str(item.get("item_id", "")))]
    # Work in small batches so a single UID lookup does not exhaust provider quota.
    pending = pending[:8]
    if not pending:
        return 0
    semaphore = asyncio.Semaphore(3)
    async with httpx.AsyncClient(timeout=httpx.Timeout(12.0, connect=5.0),
                                 follow_redirects=False) as client:
        async def run(item_id: str) -> bool:
            async with semaphore:
                return await _cache_thumbnail(item_id, client, api_key, gateway_url,
                                               gateway_token, supabase_key, app_id)
        results = await asyncio.gather(*(run(item_id) for item_id in pending))
    return sum(1 for result in results if result)


async def discover_freefire_catalog(uid: str, region: str, app_id: str) -> dict:
    api_key = os.environ.get("FREEFIRE_API_KEY", "").strip()
    if len(api_key) < 12:
        raise HTTPException(503, "Free Fire API no está configurada en el servidor.")
    headers = {"x-api-key": api_key, "User-Agent": USER_AGENT, "Accept": "application/json"}
    try:
        async with httpx.AsyncClient(timeout=httpx.Timeout(18.0, connect=6.0),
                                     follow_redirects=False) as client:
            response = await client.get(
                FREEFIRE_BASE + "/info",
                params={"region": region, "uid": uid},
                headers=headers,
            )
    except httpx.HTTPError:
        raise HTTPException(502, "Free Fire API no está disponible.")
    if response.status_code == 429:
        retry = response.headers.get("Retry-After", "60")
        raise HTTPException(429, "Free Fire API limitó la consulta; intenta de nuevo más tarde.",
                            headers={"Retry-After": retry})
    if response.status_code in (401, 403):
        raise HTTPException(503, "La clave privada de Free Fire API no fue aceptada.")
    if response.status_code == 404:
        raise HTTPException(404, "No se encontró ese perfil de Free Fire.")
    if response.status_code != 200:
        raise HTTPException(502, "Free Fire API respondió con un error.")
    try:
        profile = response.json()
    except ValueError:
        raise HTTPException(502, "Free Fire API devolvió una respuesta inválida.")
    if not isinstance(profile, dict):
        raise HTTPException(502, "Free Fire API devolvió un perfil inválido.")
    basic = profile.get("basicInfo")
    if not isinstance(basic, dict) or str(basic.get("accountId", "")) != uid:
        raise HTTPException(404, "El UID no coincide con el perfil consultado.")
    items = _item_rows(profile)
    persisted = {"ok": True, "discovered": 0, "new_items": 0, "items": []}
    if items:
        base = os.environ.get("PRIVATE_ASSET_API_URL", "").strip().rstrip("/")
        token = os.environ.get("PRIVATE_ASSET_API_TOKEN", "").strip()
        api_key_supabase = os.environ.get("PRIVATE_ASSET_API_KEY", "").strip()
        if not base.startswith("https://") or len(token) < 48 or not api_key_supabase:
            raise HTTPException(503, "El catálogo progresivo privado no está configurado.")
        try:
            async with httpx.AsyncClient(timeout=httpx.Timeout(35.0, connect=6.0),
                                         follow_redirects=False) as client:
                saved = await client.post(
                    base,
                    json={"action": "discover_items", "app_id": app_id,
                          "region": region, "items": items},
                    headers={
                        "X-Asset-Gateway-Token": token,
                        "apikey": api_key_supabase,
                        "Content-Type": "application/json",
                        "Cache-Control": "no-store",
                    },
                )
                saved.raise_for_status()
                persisted = saved.json()
        except (httpx.HTTPError, ValueError):
            raise HTTPException(503, "No se pudo guardar el descubrimiento en el catálogo privado.")
    catalog_rows = persisted.get("items", [])
    thumbnail_updates = 0
    if isinstance(catalog_rows, list) and catalog_rows:
        thumbnail_updates = await _cache_pending_thumbnails(
            catalog_rows, api_key, base, token, api_key_supabase, app_id
        )
        refreshed = await get_freefire_catalog_items(
            region, app_id, [str(item["item_id"]) for item in items]
        )
        if isinstance(refreshed.get("items"), list):
            catalog_rows = refreshed["items"]
        generated_models_now = await _generate_pending_models(
            catalog_rows, base, token, api_key_supabase, app_id
        )
        if generated_models_now:
            refreshed = await get_freefire_catalog_items(
                region, app_id, [str(item["item_id"]) for item in items]
            )
            if isinstance(refreshed.get("items"), list):
                catalog_rows = refreshed["items"]
    else:
        generated_models_now = 0
    return {
        "ok": True,
        "app_id": app_id,
        "accountId": uid,
        "nickname": str(basic.get("nickname") or "")[:80],
        "region": region,
        "discovered_count": len(items),
        "new_items": int(persisted.get("new_items", 0)),
        "thumbnails_stored_now": thumbnail_updates,
        "approximate_models_generated_now": generated_models_now,
        "catalog": catalog_rows,
        "geometry_notice": "Los modelos generados desde miniaturas son aproximaciones estáticas sin rigging. No son prendas verificadas ni están ajustadas al personaje Golden Sakura.",
    }


async def get_freefire_catalog_items(region: str, app_id: str, item_ids: list[str] | None = None) -> dict:
    base = os.environ.get("PRIVATE_ASSET_API_URL", "").strip().rstrip("/")
    token = os.environ.get("PRIVATE_ASSET_API_TOKEN", "").strip()
    supabase_key = os.environ.get("PRIVATE_ASSET_API_KEY", "").strip()
    if not base.startswith("https://") or len(token) < 48 or not supabase_key:
        raise HTTPException(503, "El catálogo progresivo privado no está configurado.")
    try:
        async with httpx.AsyncClient(timeout=httpx.Timeout(18.0, connect=6.0),
                                     follow_redirects=False) as client:
            response = await client.post(
                base, json={"action": "catalog_items", "app_id": app_id, "region": region, "item_ids": (item_ids or [])},
                headers={"X-Asset-Gateway-Token": token, "apikey": supabase_key,
                         "Content-Type": "application/json", "Cache-Control": "no-store"},
            )
            response.raise_for_status()
            payload = response.json()
    except (httpx.HTTPError, ValueError):
        raise HTTPException(503, "No se pudo consultar el catálogo progresivo privado.")
    if not isinstance(payload, dict) or payload.get("ok") is not True:
        raise HTTPException(503, "Respuesta inválida del catálogo progresivo.")
    return payload

 
async def _generate_pending_models(items: list[dict], gateway_url: str, gateway_token: str,
                                   supabase_key: str, app_id: str) -> int:
    """Generate at most two clearly-labelled approximate GLBs per UID lookup."""
    pending = [
        row for row in items
        if isinstance(row, dict)
        and row.get("thumbnail_status") == "stored"
        and row.get("model_status") in ("pending", "error")
        and isinstance(row.get("thumbnail_url"), str)
        and row["thumbnail_url"].startswith("https://")
        and re.fullmatch(r"[0-9]{1,16}", str(row.get("item_id", "")))
    ][:2]
    if not pending:
        return 0
    stored = 0
    async with httpx.AsyncClient(timeout=httpx.Timeout(24.0, connect=6.0),
                                 follow_redirects=False) as client:
        for row in pending:
            try:
                image_response = await client.get(row["thumbnail_url"])
                image_response.raise_for_status()
                if image_response.headers.get("content-type", "").split(";")[0].lower() not in (
                    "image/png", "image/jpeg", "image/webp"
                ):
                    continue
                with tempfile.TemporaryDirectory(prefix="nexus-garment-") as directory:
                    output = Path(directory) / (str(row["item_id"]) + ".glb")
                    await asyncio.to_thread(
                        build_glb_from_bytes, image_response.content, output,
                        str(row.get("item_type") or "upper")
                    )
                    model_bytes = output.read_bytes()
                if not model_bytes.startswith(b"glTF") or len(model_bytes) > 8_000_000:
                    continue
                saved = await client.post(
                    gateway_url,
                    json={
                        "action": "store_model", "app_id": app_id,
                        "item_id": str(row["item_id"]),
                        "model_base64": base64.b64encode(model_bytes).decode("ascii"),
                        "content_type": "model/gltf-binary", "model_status": "approximate",
                    },
                    headers={"X-Asset-Gateway-Token": gateway_token, "apikey": supabase_key,
                             "Content-Type": "application/json", "Cache-Control": "no-store"},
                )
                if saved.status_code == 200 and saved.json().get("model_status") == "approximate":
                    stored += 1
            except (httpx.HTTPError, ValueError, OSError, RuntimeError):
                continue
    return stored
