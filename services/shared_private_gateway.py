"""Shared Render gateway. Dispatches requests by explicit app_id in JSON."""
from __future__ import annotations
import asyncio
import json
from services.greeg_3105_private.main import (
    app as app_3105,
    private_asset_api_request as catalog_3105,
    download_private,
    CATALOG_REQUIRED_SLOTS as CATALOG_SLOTS_3105,
)
from services.vm_store_3106_private.main import (
    vmstore_app as app_3106,
    private_asset_api_request as catalog_3106,
    CATALOG_REQUIRED_SLOTS as CATALOG_SLOTS_3106,
)
from services.external_worker_3d import verify_worker_bridge

class AppIdDispatcher:
    def __init__(self, app_3105, app_3106):
        self.app_3105, self.app_3106 = app_3105, app_3106
        self.catalog_warmup_started = False

    async def warm_catalogs(self):
        for app_id, loader in (("3105", catalog_3105), ("3106", catalog_3106)):
            try:
                raw = await asyncio.to_thread(loader, "/internal/catalog", app_id)
                manifest = json.loads(raw)
                slots = manifest.get("slots", {})
                required_slots = CATALOG_SLOTS_3105 if app_id == "3105" else CATALOG_SLOTS_3106
                if not isinstance(slots, dict) or not required_slots.issubset(slots):
                    raise RuntimeError("catalog_required_slots_missing")
                # Warm-up diagnostics must reflect only the current client catalog.
                slots = {key: slots[key] for key in required_slots}
                count = len(slots)
                previews = sum(1 for item in slots.values()
                               if isinstance(item, dict) and isinstance(item.get("imageURL"), str))
                if count != 25 or previews < 9:
                    raise RuntimeError("catalog_slot_or_preview_count_mismatch")
                print(f"Private catalog ready: {app_id} ({count} slots, {previews} signed previews)", flush=True)
                model = await asyncio.to_thread(download_private, app_id, "golden_sakura_model")
                if len(model) < 1024 or not model.startswith(b"glTF"):
                    raise RuntimeError("private_golden_sakura_glb_invalid")
                print(f"Private 3D base model ready: {app_id} ({len(model)} bytes)", flush=True)
                control_slots = (
                    "head", "neck", "chest", "drag",
                    "head_antena", "neck_antena", "body_antena", "drag_antena",
                )
                failures = []
                for slot in control_slots:
                    try:
                        package = await asyncio.to_thread(
                            loader, "/internal/download", app_id, slot
                        )
                        if not package or len(package) < 1024:
                            raise RuntimeError("private_control_package_empty")
                        # private_asset_api_request verifies the returned SHA-256.
                        print(
                            f"Private control package ready: {app_id} {slot} ({len(package)} bytes)",
                            flush=True,
                        )
                    except Exception as exc:
                        failures.append(slot)
                        status = getattr(getattr(exc, "response", None), "status_code", "")
                        print(
                            f"Private control package failed: {app_id} {slot} "
                            f"{type(exc).__name__} {status}",
                            flush=True,
                        )
                if failures:
                    print(
                        f"Private control package warm-up incomplete: {app_id} {','.join(failures)}",
                        flush=True,
                    )
            except Exception as exc:
                status = getattr(getattr(exc, "response", None), "status_code", "")
                print(f"Private catalog warm-up failed: {app_id} {type(exc).__name__} {status}", flush=True)

    async def check_worker_bridge(self):
        try:
            if await verify_worker_bridge():
                print("External 3D worker bridge authentication: ok", flush=True)
            else:
                print("External 3D worker bridge authentication: rejected", flush=True)
        except Exception as exc:
            print(f"External 3D worker bridge check unavailable: {type(exc).__name__}", flush=True)

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            await self.app_3105(scope, receive, send); return
        path, method = scope.get("path", "/"), scope.get("method", "GET").upper()
        if path in ("/", "/health") and not self.catalog_warmup_started:
            self.catalog_warmup_started = True
            asyncio.create_task(self.warm_catalogs())
            asyncio.create_task(self.check_worker_bridge())
        if path in ("/", "/health", "/nexus-ui", "/internal/nexus-license-sync"):
            await self.app_3105(scope, receive, send); return
        if method != "POST" or not (path == "/api/validate" or path.startswith("/api/v1/")):
            await self.app_3105(scope, receive, send); return
        chunks, size, more = [], 0, True
        while more:
            message = await receive()
            if message["type"] == "http.disconnect": return
            chunk = message.get("body", b""); size += len(chunk)
            if size > 3_000_000:
                await send({"type":"http.response.start","status":413,"headers":[(b"content-type",b"application/json"),(b"cache-control",b"no-store")]})
                await send({"type":"http.response.body","body":b'{"error":"payload_too_large"}'}); return
            chunks.append(chunk); more = message.get("more_body", False)
        raw = b"".join(chunks)
        try:
            value = json.loads(raw or b"{}")
            app_id = value.get("app_id") if isinstance(value, dict) else None
        except (ValueError, UnicodeDecodeError): app_id = None
        selected = self.app_3105 if app_id == "3105" else self.app_3106 if app_id == "3106" else None
        if selected is None:
            await send({"type":"http.response.start","status":400,"headers":[(b"content-type",b"application/json"),(b"cache-control",b"no-store")]})
            await send({"type":"http.response.body","body":b'{"error":"invalid_app_id"}'}); return
        delivered = False
        async def replay_receive():
            nonlocal delivered
            if not delivered:
                delivered = True
                return {"type":"http.request","body":raw,"more_body":False}
            return {"type":"http.disconnect"}
        await selected(scope, replay_receive, send)

app = AppIdDispatcher(app_3105, app_3106)
