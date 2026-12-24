# LUCIO exclusive key service

Independent license issuer for the LUCIO iOS app. It does not share keys, database tables, bot tokens, or issuer secrets with BOLSA, iTunes Store, or other applications.

## Render settings
- Runtime: Python
- Root directory: `lucio-key-service`
- Build: `pip install -r requirements.txt`
- Start: `uvicorn main:app --host 0.0.0.0 --port $PORT`
- Attach a dedicated PostgreSQL database and set `DATABASE_URL`.

Required private environment variables:
- `LUCIO_LICENSE_HASH_SECRET` (at least 32 random bytes)
- `LUCIO_DEVICE_HASH_SECRET` (at least 32 random bytes)
- `LUCIO_BOT_ADMIN_SECRET` (at least 48 random bytes)
- `TELEGRAM_BOT_TOKEN` (new rotated BotFather token; never commit it)
- `TELEGRAM_ADMIN_IDS` (comma-separated Telegram numeric IDs)

The Telegram bot only accepts commands from `TELEGRAM_ADMIN_IDS`. Keys are stored as HMAC fingerprints, bound to the first activating device, and can expire or be revoked. All endpoints require `app_id=LUCIO`; other app identities are rejected.
