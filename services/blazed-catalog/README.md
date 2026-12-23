# BLAZED X — Independent Catalog API

This service is intentionally isolated from the existing 3105 patch catalog and its delivery/activation code.

## Scope
- Independent PostgreSQL table and API namespace.
- Metadata listing and package detail endpoints protected by the existing 3105 license validation service and per-installation device ID.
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
- `GET /v1/catalog` (requires `X-License-Key` and `X-Device-ID`)
- `GET /v1/catalog?category=...` (requires `X-License-Key` and `X-Device-ID`)
- `GET /v1/packages/{package_id}` (requires `X-License-Key` and `X-Device-ID`)
- `GET /v1/packages/{package_id}/download` (requires `X-License-Key` and `X-Device-ID`)
- `POST /v1/admin/packages` (multipart form; admin header required)
- `DELETE /v1/admin/packages/{package_id}` (admin header required)

Package upload fields: `name`, `package_id`, `version`, optional `category`, `description`, `enabled`, and `file`.

Allowed file extensions: 3105, zip, ipa, glb, png, jpg, jpeg, webp, json.

## Import the existing 3105 packages
The repository's `private_packages_3105/` directory contains the source package files. The manual GitHub Actions workflow `Seed BLAZED X independent catalog` uploads every `.3105` file without deleting or rewriting the source files.

Before running that workflow, configure these repository Actions secrets:
- `BLAZED_CATALOG_URL`: the deployed Render service URL, without a trailing slash.
- `BLAZED_CATALOG_ADMIN_TOKEN`: the same long random value configured as Render's `CATALOG_ADMIN_TOKEN`.

Then open Actions, select `Seed BLAZED X independent catalog`, and choose Run workflow.

**Access note:** read and download routes validate the 3105 key and device ID against the existing license service. Administrative upload and deletion remain protected by `CATALOG_ADMIN_TOKEN`.
