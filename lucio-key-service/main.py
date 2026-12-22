from __future__ import annotations

import asyncio
import hashlib
import hmac
import os
import secrets
import string
import time
from contextlib import asynccontextmanager

import httpx
import psycopg
from fastapi import FastAPI, Header, HTTPException
from pydantic import BaseModel, Field

APP_ID = "LUCIO"
ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
KEY_PREFIX = "LUCIO CHEATS PROYECTO V2 "
BOT_TOKEN = os.getenv("TELEGRAM_BOT_TOKEN", "").strip()
ADMIN_IDS = {x.strip() for x in os.getenv("TELEGRAM_ADMIN_IDS", "").split(",") if x.strip()}
PENDING_DAYS: set[str] = set()

def database_url() -> str:
    value = os.getenv("DATABASE_URL", "").strip()
    if not value:
        raise RuntimeError("DATABASE_URL is required")
    return value.replace("postgres://", "postgresql://", 1)

def secret_bytes(name: str, minimum: int = 32) -> bytes:
    value = os.getenv(name, "").encode()
    if len(value) < minimum:
        raise RuntimeError(f"{name} must be configured with at least {minimum} bytes")
    return value

def key_digest(key: str) -> str:
    return hmac.new(secret_bytes("LUCIO_LICENSE_HASH_SECRET"), key.encode(), hashlib.sha256).hexdigest()

def normalize_key(key: str) -> str:
    normalized = " ".join(key.strip().upper().split())
    if not normalized.startswith(KEY_PREFIX) or len(normalized) != len(KEY_PREFIX) + 6:
        raise HTTPException(403, "Key does not belong to LUCIO")
    if any(ch not in ALPHABET for ch in normalized[len(KEY_PREFIX):]):
        raise HTTPException(403, "Key does not belong to LUCIO")
    return normalized

def connect():
    return psycopg.connect(database_url(), connect_timeout=8)

def init_db():
    with connect() as db:
        db.execute("""
            CREATE TABLE IF NOT EXISTS lucio_licenses (
              key_hash CHAR(64) PRIMARY KEY,
              app_id TEXT NOT NULL CHECK (app_id = 'LUCIO'),
              expires_at BIGINT NOT NULL,
              device_hash CHAR(64),
              created_at BIGINT NOT NULL,
              revoked_at BIGINT,
              activated_at BIGINT
            )
        """)
        db.execute("CREATE INDEX IF NOT EXISTS lucio_licenses_expiry_idx ON lucio_licenses(expires_at)")

def device_digest(device_id: str) -> str:
    if not device_id or len(device_id) > 128:
        raise HTTPException(400, "Invalid device identifier")
    return hmac.new(secret_bytes("LUCIO_DEVICE_HASH_SECRET"), device_id.encode(), hashlib.sha256).hexdigest()

class KeyRequest(BaseModel):
    key: str = Field(min_length=1, max_length=128)
    device_id: str = Field(min_length=1, max_length=128)
    app_id: str = Field(min_length=1, max_length=32)

def issue_key(days: int) -> str:
    if not 1 <= days <= 3650:
        raise ValueError("La duración debe estar entre 1 y 3650 días")
    for _ in range(5):
        suffix = "".join(secrets.choice(ALPHABET) for _ in range(6))
        key = KEY_PREFIX + suffix
        digest = key_digest(key)
        try:
            with connect() as db:
                db.execute(
                    "INSERT INTO lucio_licenses(key_hash, app_id, expires_at, created_at) VALUES (%s,%s,%s,%s)",
                    (digest, APP_ID, int(time.time()) + days * 86400, int(time.time())),
                )
            return key
        except psycopg.errors.UniqueViolation:
            continue
    raise RuntimeError("Could not allocate a unique key")

def validate_license(payload: KeyRequest, activate: bool) -> dict:
    if payload.app_id != APP_ID:
        raise HTTPException(403, "This key is exclusive to LUCIO")
    key = normalize_key(payload.key)
    digest = key_digest(key)
    device = device_digest(payload.device_id)
    now = int(time.time())
    with connect() as db:
        row = db.execute(
            "SELECT app_id, expires_at, device_hash, revoked_at FROM lucio_licenses WHERE key_hash=%s",
            (digest,),
        ).fetchone()
        if not row or row[0] != APP_ID or row[3] is not None or row[1] <= now:
            return {"valid": False}
        bound_device = row[2]
        if bound_device is None and activate:
            db.execute(
                "UPDATE lucio_licenses SET device_hash=%s, activated_at=%s WHERE key_hash=%s AND device_hash IS NULL",
                (device, now, digest),
            )
            bound_device = device
        if not bound_device or not hmac.compare_digest(bound_device.strip(), device):
            return {"valid": False}
        return {
            "valid": True,
            "state": "active",
            "app_id": APP_ID,
            "expires_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(row[1])),
            "license_hash": digest,
        }

class IssueRequest(BaseModel):
    days: int = Field(ge=1, le=3650)
    count: int = Field(default=1, ge=1, le=20)

def admin_auth(authorization: str | None):
    expected = os.getenv("LUCIO_BOT_ADMIN_SECRET", "")
    if len(expected) < 48 or not authorization or not hmac.compare_digest(authorization, "Bearer " + expected):
        raise HTTPException(401, "Unauthorized")

async def telegram_send(client: httpx.AsyncClient, chat_id: str, text: str):
    await client.post(f"https://api.telegram.org/bot{BOT_TOKEN}/sendMessage",
                      json={"chat_id": chat_id, "text": text})

HELP_TEXT = (
    "LUCIO KEYS\n"
    "• Botón «Generar key» o /key <dias> [cantidad]\n"
    "• /revoke <key> — banea la key (también /ban)\n"
    "• /unban <key> — levanta el baneo (también /restore)\n"
    "• /id — te dice tu ID de Telegram\n"
    "La key puede ir completa (LUCIO CHEATS PROYECTO V2 ABC123) o solo el sufijo (ABC123)."
)
REVOKE_USAGE = (
    "Falta la key. Uso: /revoke LUCIO CHEATS PROYECTO V2 ABC123\n"
    "También vale solo el sufijo: /revoke ABC123"
)
UNBAN_USAGE = (
    "Falta la key. Uso: /unban LUCIO CHEATS PROYECTO V2 ABC123\n"
    "También vale solo el sufijo: /unban ABC123"
)


def parse_command(raw_text: str) -> tuple[str, list[str]]:
    """Devuelve (comando, argumentos) aceptando /comando@nombre_del_bot."""
    parts = raw_text.split()
    if not parts:
        return "", []
    head = parts[0].lower()
    if head.startswith("/") and "@" in head:
        head = head.split("@", 1)[0]
    return head, parts[1:]


def resolve_key_argument(text: str) -> str:
    """Acepta la key completa o solo el sufijo de 6 caracteres."""
    normalized = " ".join(text.strip().upper().split())
    if not normalized.startswith(KEY_PREFIX):
        normalized = KEY_PREFIX + normalized
    return normalize_key(normalized)


async def handle_update(client: httpx.AsyncClient, update: dict) -> None:
    callback = update.get("callback_query")
    if callback:
        message = callback.get("message", {})
        chat_id = str(message.get("chat", {}).get("id", ""))
        sender = str(callback.get("from", {}).get("id", ""))
        await client.post(
            f"https://api.telegram.org/bot{BOT_TOKEN}/answerCallbackQuery",
            json={"callback_query_id": callback.get("id", "")},
        )
        if sender in ADMIN_IDS and chat_id and callback.get("data") == "generate_key":
            PENDING_DAYS.add(chat_id)
            await telegram_send(client, chat_id, "¿Cuántos días quieres que dure la key? Escribe un número del 1 al 3650.")
        return

    message = update.get("message", {})
    chat_id = str(message.get("chat", {}).get("id", ""))
    sender = str(message.get("from", {}).get("id", ""))
    raw_text = (message.get("text") or "").strip()
    if not chat_id or not raw_text:
        return
    head, args = parse_command(raw_text)

    if head == "/id":
        await telegram_send(client, chat_id, f"Tu ID de Telegram es: {sender}")
        return
    if sender not in ADMIN_IDS:
        return

    if head in ("/start", "/help"):
        await client.post(
            f"https://api.telegram.org/bot{BOT_TOKEN}/sendMessage",
            json={
                "chat_id": chat_id,
                "text": HELP_TEXT,
                "reply_markup": {
                    "inline_keyboard": [[{"text": "Generar key", "callback_data": "generate_key"}]]
                },
            },
        )
    elif chat_id in PENDING_DAYS and not head.startswith("/"):
        try:
            days = int(raw_text)
            if not 1 <= days <= 3650:
                raise ValueError()
            key = issue_key(days)
            PENDING_DAYS.discard(chat_id)
            await telegram_send(client, chat_id, f"KEY GENERADA\n{key}\nDuración: {days} días.")
        except ValueError:
            await telegram_send(client, chat_id, "Escribe un número válido de días, entre 1 y 3650.")
    elif head == "/key":
        try:
            days = int(args[0]) if args else 7
            count = min(20, max(1, int(args[1]))) if len(args) > 1 else 1
            if not 1 <= days <= 3650:
                raise ValueError()
            keys = [issue_key(days) for _ in range(count)]
            await telegram_send(client, chat_id, "\n".join(keys))
        except ValueError:
            await telegram_send(client, chat_id, "Uso: /key <dias entre 1 y 3650> [cantidad entre 1 y 20]")
    elif head in ("/revoke", "/ban", "/baneo"):
        if not args:
            await telegram_send(client, chat_id, REVOKE_USAGE)
            return
        try:
            key = resolve_key_argument(" ".join(args))
        except HTTPException:
            await telegram_send(client, chat_id, REVOKE_USAGE)
            return
        digest = key_digest(key)
        with connect() as db:
            result = db.execute(
                "UPDATE lucio_licenses SET revoked_at=%s WHERE key_hash=%s AND revoked_at IS NULL",
                (int(time.time()), digest),
            )
        await telegram_send(
            client, chat_id,
            f"Key baneada: {key}" if result.rowcount else "Key no encontrada o ya baneada.",
        )
    elif head in ("/unban", "/restore", "/unrevoke"):
        if not args:
            await telegram_send(client, chat_id, UNBAN_USAGE)
            return
        try:
            key = resolve_key_argument(" ".join(args))
        except HTTPException:
            await telegram_send(client, chat_id, UNBAN_USAGE)
            return
        digest = key_digest(key)
        with connect() as db:
            result = db.execute(
                "UPDATE lucio_licenses SET revoked_at=NULL WHERE key_hash=%s AND revoked_at IS NOT NULL",
                (digest,),
            )
        await telegram_send(
            client, chat_id,
            f"Baneo levantado: {key}" if result.rowcount else "Key no encontrada o no estaba baneada.",
        )
    elif head.startswith("/"):
        # Antes, un comando no reconocido se quedaba sin respuesta y parecía
        # que el bot no funcionaba.
        await telegram_send(client, chat_id, HELP_TEXT)


async def telegram_loop():
    if not BOT_TOKEN:
        return
    offset = 0
    async with httpx.AsyncClient(timeout=35) as client:
        while True:
            try:
                response = await client.get(
                    f"https://api.telegram.org/bot{BOT_TOKEN}/getUpdates",
                    params={"offset": offset, "timeout": 25, "allowed_updates": '["message","callback_query"]'},
                )
                response.raise_for_status()
                for update in response.json().get("result", []):
                    offset = max(offset, int(update["update_id"]) + 1)
                    try:
                        await handle_update(client, update)
                    except asyncio.CancelledError:
                        raise
                    except Exception:
                        # Un update mal formado no puede silenciar el bot: se
                        # responde al chat y se sigue con el siguiente.
                        chat_id = str((update.get("message") or {}).get("chat", {}).get("id", ""))
                        if chat_id:
                            try:
                                await telegram_send(
                                    client, chat_id,
                                    "No se pudo completar la operación. Revisa el formato de la key.",
                                )
                            except Exception:
                                pass
            except asyncio.CancelledError:
                raise
            except Exception:
                await asyncio.sleep(4)

@asynccontextmanager
async def lifespan(app: FastAPI):
    init_db()
    task = asyncio.create_task(telegram_loop())
    yield
    task.cancel()
    try:
        await task
    except asyncio.CancelledError:
        pass

app = FastAPI(title="LUCIO Exclusive License API", docs_url=None, redoc_url=None, lifespan=lifespan)

@app.get("/health")
def health():
    return {"status": "ok", "app_id": APP_ID}

@app.post("/v1/keys/activate")
def activate(payload: KeyRequest):
    return validate_license(payload, True)

@app.post("/v1/keys/validate")
def validate(payload: KeyRequest):
    return validate_license(payload, False)

@app.post("/v1/admin/keys")
def admin_issue(payload: IssueRequest, authorization: str | None = Header(default=None)):
    admin_auth(authorization)
    try:
        return {"app_id": APP_ID, "keys": [issue_key(payload.days) for _ in range(payload.count)]}
    except ValueError as exc:
        raise HTTPException(400, str(exc))
