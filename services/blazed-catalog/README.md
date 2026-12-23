# BLAZED X — Independent Catalog API

This service is intentionally isolated from the existing 3105 patch catalog and its delivery/activation code.

## Scope
- Independent PostgreSQL table and API namespace.
- Metadata listing and package detail endpoints.
- Upload/download of catalog assets and application packages (50 MB maximum).
- SHA-256 integrity verification before downloads.
- Admin-only upload and deletion via the `X-Catalog-Admin` header.
- No game process access, game-file paths, patching, injection, or activation endpoints.

The service only stores and serves files. It never installs or executes them.

## Environment
- `DATABASE_URL`: Render PostgreSQL internal connection string.
- `CATALOG_ADMIN_TOKEN`: long random secret used for administrative uploads/deletes.

## API
- `GET /healthz`
- `GET /v1/catalog`
- `GET /v1/catalog?category=...`
- `GET /v1/packages/{package_id}`
- `GET /v1/packages/{package_id}/download`
- `POST /v1/admin/packages` (multipart form; admin header required)
- `DELETE /v1/admin/packages/{package_id}` (admin header required)

Package upload fields: `name`, `package_id`, `version`, optional `category`, `description`, `enabled`, and `file`.

Allowed file extensions: zip, ipa, glb, png, jpg, jpeg, webp, json.
