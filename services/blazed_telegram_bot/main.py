"""Telegram webhook service for BLAZED X.

Secrets are supplied only through Render environment variables.
This first deployment provides a secure webhook shell and operator identity
checks; key issuance/entitlement mutation is intentionally not exposed until
the existing license issuer's admin contract is configured.
"""
from __future__ import annotations

import hmac
import os
from typing import Any

import httpx
from fastapi import FastAPI, Header, HTTPException, Request
from fastapi.responses import JSONResponse

app = FastAPI(title="BLAZED X Telegram Bot", docs_url=None, redoc_url=None)
TELEGRAM_API = "https://api.telegram.org"


@app.on_event("startup")
async def register_webhook_on_startup() -> None:
    """Register Telegram delivery automatically after each Render deploy."""
    token = os.environ.get("TELEGRAM_BOT_TOKEN", "").strip()
    secret = os.environ.get("TELEGRAM_WEBHOOK_SECRET", "").strip()
    if not token or not secret:
        print("telegram_webhook_registration_skipped: missing_configuration")
        return
    try:
        async with httpx.AsyncClient(timeout=15.0) as client:
            response = await client.post(
                f"{TELEGRAM_API}/bot{token}/setWebhook",
                json={
                    "url": "https://blazed-x-telegram-bot.onrender.com/telegram/webhook",
                    "secret_token": secret,
                    "allowed_updates": ["message"],
                    "drop_pending_updates": False,
                },
            )
            response.raise_for_status()
            result = response.json()
        if result.get("ok"):
            print("telegram_webhook_registration: success")
        else:
            print("telegram_webhook_registration: rejected_by_telegram")
    except Exception as exc:
        print(f"telegram_webhook_registration_failed: {type(exc).__name__}")


def _token() -> str:
    return os.environ.get("TELEGRAM_BOT_TOKEN", "").strip()


def _admins() -> set[str]:
    return {v.strip() for v in os.environ.get("TELEGRAM_ADMIN_IDS", "").split(",") if v.strip()}


async def _issuer_request(method: str, path: str, payload: dict | None = None) -> dict[str, Any]:
    base = os.environ.get("LICENSE_ISSUER_API", "").strip().rstrip("/")
    secret = os.environ.get("LICENSE_ISSUER_ADMIN_SECRET", "").strip()
    if not base.startswith("https://") or len(secret) < 48:
        raise RuntimeError("issuer_admin_not_configured")
    async with httpx.AsyncClient(timeout=15.0) as client:
        response = await client.request(
            method, base + path,
            headers={"Authorization": "Bearer " + secret, "Cache-Control": "no-store"},
            json=payload,
        )
        response.raise_for_status()
        value = response.json()
    if not isinstance(value, dict):
        raise RuntimeError("issuer_invalid_response")
    return value


async def _send(chat_id: int, text: str) -> None:
    token = _token()
    if not token:
        raise RuntimeError("telegram_not_configured")
    async with httpx.AsyncClient(timeout=10.0) as client:
        response = await client.post(
            f"{TELEGRAM_API}/bot{token}/sendMessage",
            json={"chat_id": chat_id, "text": text, "disable_web_page_preview": True},
        )
        response.raise_for_status()
        payload = response.json()
        if not payload.get("ok"):
            raise RuntimeError("telegram_send_failed")


@app.get("/health")
async def health() -> dict[str, Any]:
    return {
        "ok": True,
        "service": "blazed-telegram-bot",
        "telegram_configured": bool(_token()),
        "admin_configured": bool(_admins()),
    }


@app.post("/telegram/webhook")
async def telegram_webhook(
    request: Request,
    x_telegram_bot_api_secret_token: str | None = Header(default=None),
) -> JSONResponse:
    expected = os.environ.get("TELEGRAM_WEBHOOK_SECRET", "").strip()
    if not expected or not x_telegram_bot_api_secret_token or not hmac.compare_digest(
        expected, x_telegram_bot_api_secret_token
    ):
        raise HTTPException(status_code=403, detail="Webhook authentication failed")

    update = await request.json()
    message = update.get("message") or update.get("edited_message") or {}
    chat = message.get("chat") or {}
    sender = message.get("from") or {}
    chat_id = chat.get("id")
    sender_id = str(sender.get("id", ""))
    text = str(message.get("text", "")).strip()
    if not isinstance(chat_id, int) or not text.startswith("/"):
        return JSONResponse({"ok": True})

    command = text.split(maxsplit=1)[0].split("@", 1)[0].lower()
    if command in {"/start", "/help"}:
        await _send(
            chat_id,
            "BLAZED X · Bot de administración\n"
            "Comandos disponibles:\n"
            "/id — mostrar tu identificador de Telegram\n"
            "/status — comprobar configuración del servicio\n"
            "/key <días> [cantidad] [3105|3106|both] — generar keys (solo admin)\n"
            "/ban <key> — revocar una key (solo admin)\n"
            "/keyinfo <key> — consultar estado y app autorizada (solo admin)",
        )
    elif command == "/id":
        await _send(chat_id, f"Tu Telegram ID: {sender_id}")
    elif command == "/status":
        role = "administrador" if sender_id in _admins() else "usuario"
        issuer_state = "pendiente"
        base = os.environ.get("LICENSE_ISSUER_API", "").strip().rstrip("/")
        if base.startswith("https://"):
            try:
                async with httpx.AsyncClient(timeout=8.0) as client:
                    response = await client.get(base + "/health")
                    response.raise_for_status()
                issuer_state = "conectado"
            except httpx.HTTPError:
                issuer_state = "sin respuesta"
        await _send(chat_id, f"Servicio: activo\nRol: {role}\nEmisor ITUNES STORE: {issuer_state}")
    elif command in {"/key", "/ban", "/revoke", "/keyinfo"}:
        if sender_id not in _admins():
            await _send(chat_id, "Acceso no autorizado.")
            return JSONResponse({"ok": True})
        parts = text.split(maxsplit=3)
        try:
            if command == "/key":
                if len(parts) < 2:
                    await _send(chat_id, "Uso: /key <7|15|31|40|90> [cantidad 1-20] [3105|3106|both]")
                    return JSONResponse({"ok": True})
                days = int(parts[1])
                count = int(parts[2]) if len(parts) >= 3 else 1
                scope = parts[3].strip().lower() if len(parts) >= 4 else "both"
                app_id = None if scope in {"both", "ambos"} else scope
                if days not in {7, 15, 31, 40, 90} or not 1 <= count <= 20 or app_id not in {None, "3105", "3106"}:
                    raise ValueError("Parámetros inválidos")
                result = await _issuer_request("POST", "/internal/admin/keys", {"days": days, "count": count, "app_id": app_id})
                keys = result.get("keys", [])
                await _send(chat_id, "KEYS GENERADAS\nApp autorizada: " + (app_id or "3105 y 3106") + "\nDuración: " + str(days) + " días\n\n" + "\n".join(keys))
            else:
                if len(parts) < 2:
                    await _send(chat_id, "Uso: /ban <key completa>")
                    return JSONResponse({"ok": True})
                key_value = text.split(maxsplit=1)[1].strip()
                if command in {"/ban", "/revoke"}:
                    await _issuer_request("POST", "/internal/admin/keys/revoke", {"key": key_value})
                    await _send(chat_id, "KEY REVOCADA\nLa licencia ya no podrá activarse ni validarse.")
                else:
                    result = await _issuer_request("POST", "/internal/admin/keys/status", {"key": key_value})
                    await _send(chat_id, "ESTADO DE KEY\nEstado: " + str(result.get("status")) + "\nApp autorizada: " + str(result.get("allowed_app_id") or "3105 y 3106") + "\nApp vinculada: " + str(result.get("bound_app_id") or "sin activar") + "\nVence: " + str(result.get("expires_at") or "aún no activada"))
        except (ValueError, httpx.HTTPError, RuntimeError) as exc:
            detail = "Parámetros o key no válidos." if isinstance(exc, ValueError) else "No se pudo completar la operación con el emisor. Revisa su estado y configuración."
            await _send(chat_id, detail)
    else:
        await _send(chat_id, "Comando no reconocido. Usa /help.")
    return JSONResponse({"ok": True})


@app.post("/internal/set-webhook")
async def set_webhook(
    request: Request,
    x_bot_admin_secret: str | None = Header(default=None),
) -> dict[str, Any]:
    admin_secret = os.environ.get("BOT_ADMIN_SECRET", "").strip()
    if not admin_secret or not x_bot_admin_secret or not hmac.compare_digest(
        admin_secret, x_bot_admin_secret
    ):
        raise HTTPException(status_code=403, detail="Admin authentication failed")
    token = _token()
    webhook_secret = os.environ.get("TELEGRAM_WEBHOOK_SECRET", "").strip()
    if not token or not webhook_secret:
        raise HTTPException(status_code=503, detail="Telegram secrets are not configured")
    base = str(request.base_url).rstrip("/")
    async with httpx.AsyncClient(timeout=15.0) as client:
        response = await client.post(
            f"{TELEGRAM_API}/bot{token}/setWebhook",
            json={
                "url": f"{base}/telegram/webhook",
                "secret_token": webhook_secret,
                "allowed_updates": ["message"],
                "drop_pending_updates": False,
            },
        )
        response.raise_for_status()
        result = response.json()
    if not result.get("ok"):
        raise HTTPException(status_code=502, detail="Telegram rejected webhook configuration")
    return {"ok": True, "webhook": f"{base}/telegram/webhook"}
