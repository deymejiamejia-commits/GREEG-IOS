"""Progressive Free Fire item discovery for the shared NEXUS catalog.

The provider key and Supabase gateway credentials remain server-side. This
module stores item IDs only; it never pretends a 2D thumbnail is a verified
3D garment model.
"""
from __future__ import annotations

import os
import re
import httpx
from fastapi import HTTPException

FREEFIRE_BASE = "https://developers.freefirecommunity.com/api/v1"
USER_AGENT = "NexusCatalog/1.0 (+https://nexus-catalogo-privado.onrender.com)"


def _item_rows(profile: dict) -> list[dict]:
    profile_info = profile.get("profileInfo")
    clothes = profile_info.get("clothes") if isinstance(profile_info, dict) else []
    if not isinstance(clothes, list):
        return []
    found: dict[str, dict] = {}
    for entry in clothes[:64]:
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
    return {
        "ok": True,
        "app_id": app_id,
        "accountId": uid,
        "nickname": str(basic.get("nickname") or "")[:80],
        "region": region,
        "discovered_count": len(items),
        "new_items": int(persisted.get("new_items", 0)),
        "catalog": persisted.get("items", []),
        "geometry_notice": "Los IDs y miniaturas no contienen geometría 3D. Un modelo solo se marcará como verificado cuando exista un recurso 3D completo validado.",
    }
