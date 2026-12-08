from __future__ import annotations
import asyncio, base64, os, time
from typing import Any
import httpx
from fastapi import FastAPI, Header, HTTPException

SOURCE_URL = os.environ["SOURCE_CATALOG_URL"].rstrip("/")
SOURCE_KEY = os.environ["SOURCE_CATALOG_API_KEY"]
SOURCE_ADMIN = os.environ["SOURCE_ADMIN_TOKEN"]
TARGET_URL = os.environ["TARGET_CATALOG_URL"].rstrip("/")
TARGET_KEY = os.environ["TARGET_CATALOG_API_KEY"]
TARGET_ADMIN = os.environ["TARGET_ADMIN_TOKEN"]
TRIGGER = os.environ["MIGRATION_TRIGGER_TOKEN"]

app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)
state: dict[str, Any] = {"status": "idle", "total": 0, "copied": 0, "failed": [], "started_at": None, "finished_at": None}
lock = asyncio.Lock()

def headers(key: str, admin: str) -> dict[str, str]:
    return {"apikey": key, "X-Nexus-Admin-Token": admin, "Content-Type": "application/json", "Cache-Control": "no-store"}

async def migrate():
    state.update(status="running", copied=0, failed=[], started_at=time.time(), finished_at=None)
    timeout = httpx.Timeout(90.0, connect=15.0)
    async with httpx.AsyncClient(timeout=timeout, follow_redirects=False) as client:
        r = await client.post(SOURCE_URL, headers=headers(SOURCE_KEY, SOURCE_ADMIN), json={"action":"admin_list"})
        r.raise_for_status()
        assets = r.json().get("assets", [])
        state["total"] = len(assets)
        seen: set[str] = set()
        for row in assets:
            key = row.get("asset_key")
            path = row.get("object_path")
            if not isinstance(key, str) or not isinstance(path, str) or path in seen:
                continue
            seen.add(path)
            try:
                src = await client.post(
                    SOURCE_URL,
                    headers={"apikey": SOURCE_KEY, "X-Nexus-Admin-Token": SOURCE_ADMIN, "Cache-Control":"no-store"},
                    json={"action":"admin_download", "asset_key":key},
                )
                src.raise_for_status()
                raw = src.content
                if not raw or len(raw) > 32 * 1024 * 1024:
                    raise ValueError("invalid_source_size")
                upload_headers = {
                    "apikey": TARGET_KEY,
                    "X-Nexus-Admin-Action": "admin_upload_raw",
                    "X-Nexus-Admin-Token": TARGET_ADMIN,
                    "X-Object-Path": path,
                    "X-Asset-Content-Type": row.get("content_type") or "application/octet-stream",
                    "Cache-Control": "no-store",
                }
                dst = await client.post(TARGET_URL, headers=upload_headers, content=raw)
                dst.raise_for_status()
                receipt = dst.json()
                if receipt.get("ok") is not True or receipt.get("bytes") != len(raw):
                    raise ValueError("target_upload_receipt_mismatch")
                state["copied"] += 1
                print(f"MIGRATED {key} {len(raw)} bytes", flush=True)
            except Exception as exc:
                state["failed"].append({"asset_key":key, "path":path, "error":type(exc).__name__})
                print(f"MIGRATION_FAILED {key} {type(exc).__name__}: {str(exc)[:160]}", flush=True)
        state["status"] = "completed" if not state["failed"] else "completed_with_errors"
        state["finished_at"] = time.time()

@app.get("/health")
async def health():
    return {"ok": True, "service": "nexus-hack-asset-migrator"}

@app.get("/migrate")
async def start_migration(token: str):
    if not __import__("hmac").compare_digest(token, TRIGGER):
        raise HTTPException(404, "not_found")
    async with lock:
        if state["status"] == "running":
            return {"status":"running", "copied":state["copied"], "total":state["total"]}
        asyncio.create_task(migrate())
    return {"status":"started"}

@app.get("/status")
async def migration_status():
    return state

@app.on_event("startup")
async def auto_migrate_on_startup():
    if os.environ.get("AUTO_MIGRATE") == "1":
        asyncio.create_task(migrate())
