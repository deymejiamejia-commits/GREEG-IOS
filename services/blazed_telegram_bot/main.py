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
            "La gestión de keys y permisos se habilitará al conectar el emisor de licencias.",
        )
    elif command == "/id":
        await _send(chat_id, f"Tu Telegram ID: {sender_id}")
    elif command == "/status":
        role = "administrador" if sender_id in _admins() else "usuario"
        await _send(
            chat_id,
            f"Servicio: activo\nRol: {role}\n"
            f"Emisor de licencias: {'configurado' if os.environ.get('LICENSE_ISSUER_API') else 'pendiente'}",
        )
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
