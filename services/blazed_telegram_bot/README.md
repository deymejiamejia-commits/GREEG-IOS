# BLAZED X Telegram Bot

Render service root: `services/blazed_telegram_bot`

Required Render environment variables (add them in the Render Dashboard; never commit them):
- `TELEGRAM_BOT_TOKEN`: token from BotFather.
- `TELEGRAM_WEBHOOK_SECRET`: random 32+ character secret.
- `BOT_ADMIN_SECRET`: separate random 32+ character secret for the internal setup endpoint.
- `TELEGRAM_ADMIN_IDS`: comma-separated Telegram numeric user IDs.
- `LICENSE_ISSUER_API`: base HTTPS URL of the key issuer's documented admin/validation API.

After secrets are set, call `POST /internal/set-webhook` with header `X-Bot-Admin-Secret: <BOT_ADMIN_SECRET>`.

The initial deployment supports /start, /help, /id and /status. It deliberately does not mint keys or alter package entitlements until the issuer API contract is verified and connected. This avoids creating keys that the app cannot validate or granting package access without issuer-side authorization.
