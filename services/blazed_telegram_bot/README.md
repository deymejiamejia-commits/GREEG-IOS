# BLAZED X Telegram Bot

Render service root: `services/blazed_telegram_bot`

Required Render environment variables (add them in the Render Dashboard; never commit them):
- `TELEGRAM_BOT_TOKEN`: token from BotFather.
- `TELEGRAM_WEBHOOK_SECRET`: random 32+ character secret.
- `BOT_ADMIN_SECRET`: separate random 32+ character secret for the internal setup endpoint.
- `TELEGRAM_ADMIN_IDS`: comma-separated Telegram numeric user IDs.
- `LICENSE_ISSUER_API`: `https://blazedx-license-api.onrender.com`.
- `LICENSE_ISSUER_ADMIN_SECRET`: must exactly match `BLAZED_ADMIN_API_TOKEN` on the issuer service.

After secrets are set, call `POST /internal/set-webhook` with header `X-Bot-Admin-Secret: <BOT_ADMIN_SECRET>`.

The bot exposes the owner-only /start panel to generate 1–20 keys per batch, inspect keys, and revoke them. Every generated key is registered by the issuer with issuer identity `blazed_x_telegram_bot`; keys created by legacy bot paths are not accepted by the iOS app. The license clock starts at first activation, not generation.
