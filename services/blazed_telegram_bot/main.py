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
                    "allowed_updates": ["message", "callback_query"],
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


async def _telegram(method: str, payload: dict[str, Any]) -> dict[str, Any]:
    token = _token()
    if not token:
        raise RuntimeError("telegram_not_configured")
    async with httpx.AsyncClient(timeout=12.0) as client:
        response = await client.post(f"{TELEGRAM_API}/bot{token}/{method}", json=payload)
        response.raise_for_status()
        result = response.json()
    if not result.get("ok"):
        raise RuntimeError("telegram_request_failed")
    return result


def _panel_keyboard() -> dict[str, Any]:
    return {"inline_keyboard": [
        [{"text": "🔑 GENERAR KEYS", "callback_data": "panel:generate"},
         {"text": "🗂 GESTIONAR KEYS", "callback_data": "panel:manage"}],
        [{"text": "📊 ESTADO DEL SISTEMA", "callback_data": "panel:status"},
         {"text": "ℹ️ AYUDA", "callback_data": "panel:help"}]
    ]}


def _duration_keyboard() -> dict[str, Any]:
    return {"inline_keyboard": [
        [{"text": "7 días", "callback_data": "duration:7"},
         {"text": "15 días", "callback_data": "duration:15"},
         {"text": "30 días", "callback_data": "duration:30"}],
        [{"text": "60 días", "callback_data": "duration:60"},
         {"text": "90 días", "callback_data": "duration:90"},
         {"text": "180 días", "callback_data": "duration:180"}],
        [{"text": "365 días", "callback_data": "duration:365"}],
        [{"text": "⬅️ Volver al panel", "callback_data": "panel:home"}]
    ]}


def _count_keyboard(days: int) -> dict[str, Any]:
    return {"inline_keyboard": [
        [{"text": "1 key", "callback_data": f"create:{days}:1"},
         {"text": "5 keys", "callback_data": f"create:{days}:5"}],
        [{"text": "10 keys", "callback_data": f"create:{days}:10"},
         {"text": "20 keys", "callback_data": f"create:{days}:20"}],
        [{"text": "⬅️ Cambiar duración", "callback_data": "panel:generate"}]
    ]}


def _manage_keyboard() -> dict[str, Any]:
    return {"inline_keyboard": [
        [{"text": "🔎 Consultar una key", "callback_data": "manage:info"}],
        [{"text": "⛔ Revocar una key", "callback_data": "manage:revoke"}],
        [{"text": "⬅️ Volver al panel", "callback_data": "panel:home"}]
    ]}


async def _send(chat_id: int, text: str, reply_markup: dict[str, Any] | None = None) -> None:
    payload: dict[str, Any] = {"chat_id": chat_id, "text": text, "disable_web_page_preview": True}
    if reply_markup:
        payload["reply_markup"] = reply_markup
    await _telegram("sendMessage", payload)


async def _edit(chat_id: int, message_id: int, text: str, reply_markup: dict[str, Any] | None = None) -> None:
    payload: dict[str, Any] = {"chat_id": chat_id, "message_id": message_id, "text": text, "disable_web_page_preview": True}
    if reply_markup:
        payload["reply_markup"] = reply_markup
    try:
        await _telegram("editMessageText", payload)
    except httpx.HTTPStatusError as exc:
        if exc.response.status_code != 400:
            raise
        # Telegram can reject edits to old, inaccessible, or unchanged messages.
        # Keep the bot usable by sending the requested screen as a fresh message.
        try:
            detail = exc.response.json().get("description", "bad_request")
        except Exception:
            detail = "bad_request"
        print("telegram_edit_fallback: " + str(detail)[:160])
        await _send(chat_id, text, reply_markup)


async def _answer_callback(callback_id: str, text: str = "") -> None:
    try:
        await _telegram("answerCallbackQuery", {"callback_query_id": callback_id, "text": text})
    except httpx.HTTPStatusError as exc:
        # An expired callback must not turn a recoverable UI issue into HTTP 500.
        if exc.response.status_code != 400:
            raise
        print("telegram_callback_ack_expired")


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
    callback = update.get("callback_query")
    if callback:
        sender = callback.get("from") or {}
        sender_id = str(sender.get("id", ""))
        message = callback.get("message") or {}
        chat = message.get("chat") or {}
        chat_id, message_id = chat.get("id"), message.get("message_id")
        data = str(callback.get("data", ""))
        if sender_id not in _admins():
            await _answer_callback(callback.get("id", ""), "Acceso no autorizado")
            return JSONResponse({"ok": True})
        if not isinstance(chat_id, int) or not isinstance(message_id, int):
            await _answer_callback(callback.get("id", ""))
            return JSONResponse({"ok": True})
        await _answer_callback(callback.get("id", ""))
        try:
            if data == "panel:home":
                await _edit(chat_id, message_id, "🟦 BLAZED X · PANEL DE ADMINISTRACIÓN\n\nSelecciona una sección:", _panel_keyboard())
            elif data == "panel:generate":
                await _edit(chat_id, message_id, "🔑 GENERAR LICENCIAS\n\nSelecciona la duración de la key:", _duration_keyboard())
            elif data.startswith("duration:"):
                days = int(data.split(":")[1])
                if not 1 <= days <= 365:
                    raise ValueError("duration")
                await _edit(chat_id, message_id, f"🔑 NUEVA GENERACIÓN\n\nDuración seleccionada: {days} días\n¿Cuántas keys deseas crear?", _count_keyboard(days))
            elif data.startswith("create:"):
                _, days_text, count_text = data.split(":")
                days, count = int(days_text), int(count_text)
                result = await _issuer_request("POST", "/internal/admin/keys", {"days": days, "count": count})
                keys = result.get("keys", [])
                body = "✅ BLAZED X · KEYS GENERADAS\n\nDuración: " + str(days) + " días\nCantidad: " + str(len(keys)) + "\n\n" + "\n".join(keys)
                await _edit(chat_id, message_id, body, {"inline_keyboard": [[{"text": "🔑 Generar más", "callback_data": "panel:generate"}], [{"text": "🏠 Panel principal", "callback_data": "panel:home"}]]})
                return JSONResponse({"ok": True})
            elif data == "panel:manage":
                await _edit(chat_id, message_id, "🗂 GESTIÓN DE LICENCIAS\n\nElige la operación:", _manage_keyboard())
            elif data == "manage:info":
                await _edit(chat_id, message_id, "🔎 CONSULTAR KEY\n\nEnvía el comando:\n/keyinfo BLAZED-INYECTOR-PREMIUN-XXXXX-XXXXX-XXXXX", {"inline_keyboard": [[{"text": "⬅️ Volver", "callback_data": "panel:manage"}]]})
            elif data == "manage:revoke":
                await _edit(chat_id, message_id, "⛔ REVOCAR KEY\n\nEnvía el comando:\n/ban BLAZED-INYECTOR-PREMIUN-XXXXX-XXXXX-XXXXX", {"inline_keyboard": [[{"text": "⬅️ Volver", "callback_data": "panel:manage"}]]})
            elif data == "panel:status":
                base = os.environ.get("LICENSE_ISSUER_API", "").strip().rstrip("/")
                issuer_state = "sin configurar"
                try:
                    async with httpx.AsyncClient(timeout=8.0) as client:
                        response = await client.get(base + "/health")
                        response.raise_for_status()
                    issuer_state = "🟢 Conectado"
                except Exception:
                    issuer_state = "🔴 Sin respuesta"
                await _edit(chat_id, message_id, "📊 ESTADO DE BLAZED X\n\nBot: 🟢 Activo\nEmisor de licencias: " + issuer_state, {"inline_keyboard": [[{"text": "🔄 Actualizar", "callback_data": "panel:status"}], [{"text": "🏠 Panel principal", "callback_data": "panel:home"}]]})
            elif data == "panel:help":
                await _edit(chat_id, message_id, "ℹ️ AYUDA · BLAZED X\n\nGenera keys desde el panel, consulta licencias y revoca accesos. Todas las operaciones usan exclusivamente el emisor y la base de datos de BLAZED X.", {"inline_keyboard": [[{"text": "🏠 Panel principal", "callback_data": "panel:home"}]]})
            else:
                await _answer_callback(callback.get("id", ""), "Opción no reconocida")
                return JSONResponse({"ok": True})
        except (ValueError, httpx.HTTPError, RuntimeError) as exc:
            print("telegram_callback_operation_failed: " + type(exc).__name__)
            await _send(chat_id, "No se pudo completar la operación. Comprueba la conexión del emisor BLAZED X.")
        return JSONResponse({"ok": True})

    message = update.get("message") or update.get("edited_message") or {}
    chat = message.get("chat") or {}
    sender = message.get("from") or {}
    chat_id = chat.get("id")
    sender_id = str(sender.get("id", ""))
    text = str(message.get("text", "")).strip()
    if not isinstance(chat_id, int):
        return JSONResponse({"ok": True})

    command = text.split(maxsplit=1)[0].split("@", 1)[0].lower() if text.startswith("/") else ""
    if command in {"/start", "/help", ""}:
        if sender_id not in _admins():
            await _send(chat_id, "BLAZED X · Acceso restringido.\nTu ID de Telegram: " + sender_id)
            return JSONResponse({"ok": True})
        await _send(chat_id, "🟦 BLAZED X · PANEL DE ADMINISTRACIÓN\n\nBienvenido. Selecciona una sección:", _panel_keyboard())
    elif command == "/id":
        await _send(chat_id, f"Tu Telegram ID: {sender_id}")
    elif command in {"/key", "/ban", "/revoke", "/keyinfo"}:
        if sender_id not in _admins():
            await _send(chat_id, "Acceso no autorizado.")
            return JSONResponse({"ok": True})
        parts = text.split(maxsplit=2)
        try:
            if command == "/key":
                await _send(chat_id, "Usa el panel principal para generar keys.", _panel_keyboard())
            elif len(parts) < 2:
                await _send(chat_id, "Falta la key. Ejemplo: /" + command.lstrip("/") + " BLAZED-INYECTOR-PREMIUN-XXXXX-XXXXX-XXXXX")
            elif command in {"/ban", "/revoke"}:
                await _issuer_request("POST", "/internal/admin/keys/revoke", {"key": parts[1]})
                await _send(chat_id, "✅ KEY REVOCADA\nLa licencia ya no podrá activarse ni validarse.", _panel_keyboard())
            else:
                result = await _issuer_request("POST", "/internal/admin/keys/status", {"key": parts[1]})
                await _send(chat_id, "🔎 ESTADO DE KEY BLAZED X\nEstado: " + str(result.get("status")) + "\nDispositivo vinculado: " + ("sí" if result.get("bound_device") else "no") + "\nVence: " + str(result.get("expires_at") or "—"), _panel_keyboard())
        except (ValueError, httpx.HTTPError, RuntimeError):
            await _send(chat_id, "No se pudo completar la operación. Comprueba la key y el emisor.")
    elif command == "/status":
        await _send(chat_id, "Abre el panel para consultar el estado del sistema.", _panel_keyboard())
    else:
        await _send(chat_id, "Usa /start para abrir el panel de BLAZED X.", _panel_keyboard())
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
