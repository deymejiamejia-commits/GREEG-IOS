# LUCIO Holograms API

Standalone API for the four new LUCIO holograms. Existing CABEZA, CUELLO, PECHO and DRAG options are not stored here.

## Environment
- `DATABASE_URL`: Render Postgres internal connection string.
- `LUCIO_API_TOKEN`: bearer token used by the iOS app for catalog/package reads.
- `LUCIO_ADMIN_TOKEN`: separate bearer token for catalog and package administration.

## Endpoints
- `GET /healthz`: health and database check.
- `GET /v1/catalog`: list enabled holograms (app token).
- `GET /v1/packages/:slug`: download a package (app token).
- `PUT /admin/v1/catalog/:slug`: create/update metadata (admin token; JSON).
- `PUT /admin/v1/packages/:slug`: upload binary package (admin token; raw body).
- `DELETE /admin/v1/packages/:slug`: remove package bytes without deleting catalog metadata.

## Package slugs
- `holo-neblusa`
- `holo-tocino`
- `celeste`
- `morado`

Upload example:
```bash
curl -X PUT "$BASE_URL/admin/v1/packages/holo-neblusa" \
  -H "Authorization: Bearer $LUCIO_ADMIN_TOKEN" \
  -H "Content-Type: application/octet-stream" \
  --data-binary "@HOLO-NEBLUSA.bin"
```

Package bytes are stored in Postgres BYTEA, not in the ephemeral service filesystem. Downloads include `X-Content-SHA256` for integrity verification. The app must not treat an image URL as an activation package.
