import hashlib
import hmac
import os
import re
from datetime import datetime, timezone
from typing import Optional

import psycopg
from fastapi import FastAPI, File, Form, Header, HTTPException, UploadFile
from fastapi.responses import Response
from psycopg.rows import dict_row

app = FastAPI(title="BLAZED X Independent Catalog", version="1.0.0")
DATABASE_URL = os.environ.get("DATABASE_URL", "")
ADMIN_TOKEN = os.environ.get("CATALOG_ADMIN_TOKEN", "")
MAX_UPLOAD_BYTES = 50 * 1024 * 1024
ALLOWED_EXTENSIONS = {".3105", ".zip", ".ipa", ".glb", ".png", ".jpg", ".jpeg", ".webp", ".json"}
ID_PATTERN = re.compile(r"^[a-zA-Z0-9][a-zA-Z0-9._-]{0,79}$")


def db():
    if not DATABASE_URL:
        raise HTTPException(status_code=503, detail="Catalog database is not configured")
    return psycopg.connect(DATABASE_URL, row_factory=dict_row, connect_timeout=8)


def require_admin(token: Optional[str]):
    if not ADMIN_TOKEN:
        raise HTTPException(status_code=503, detail="Catalog administration is not configured")
    if not token or not hmac.compare_digest(token, ADMIN_TOKEN):
        raise HTTPException(status_code=401, detail="Unauthorized")


@app.on_event("startup")
def initialize():
    if not DATABASE_URL:
        return
    with db() as conn:
        conn.execute("""
            CREATE TABLE IF NOT EXISTS blazed_catalog_packages (
                package_id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                version TEXT NOT NULL,
                category TEXT NOT NULL DEFAULT 'General',
                description TEXT NOT NULL DEFAULT '',
                filename TEXT NOT NULL,
                media_type TEXT NOT NULL,
                size_bytes BIGINT NOT NULL,
                sha256 TEXT NOT NULL,
                payload BYTEA NOT NULL,
                enabled BOOLEAN NOT NULL DEFAULT TRUE,
                created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
                updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
            )
        """)
        conn.execute("CREATE INDEX IF NOT EXISTS blazed_catalog_enabled_idx ON blazed_catalog_packages(enabled, category)")


@app.get("/healthz")
def health():
    if not DATABASE_URL:
        return {"ok": False, "service": "blazed-x-independent-catalog", "database": "not_configured"}
    try:
        with db() as conn:
            conn.execute("SELECT 1")
        return {"ok": True, "service": "blazed-x-independent-catalog", "database": "connected"}
    except Exception:
        raise HTTPException(status_code=503, detail="Database unavailable")


@app.get("/v1/catalog")
def list_catalog(category: Optional[str] = None):
    with db() as conn:
        if category:
            rows = conn.execute("""
                SELECT package_id, name, version, category, description, filename,
                       media_type, size_bytes, sha256, enabled, created_at, updated_at
                FROM blazed_catalog_packages
                WHERE enabled = TRUE AND category = %s
                ORDER BY category, name
            """, (category,)).fetchall()
        else:
            rows = conn.execute("""
                SELECT package_id, name, version, category, description, filename,
                       media_type, size_bytes, sha256, enabled, created_at, updated_at
                FROM blazed_catalog_packages
                WHERE enabled = TRUE
                ORDER BY category, name
            """).fetchall()
    return {"schema_version": 1, "catalog": "blazed-x-independent", "packages": rows}


@app.get("/v1/packages/{package_id}")
def package_detail(package_id: str):
    with db() as conn:
        row = conn.execute("""
            SELECT package_id, name, version, category, description, filename,
                   media_type, size_bytes, sha256, created_at, updated_at
            FROM blazed_catalog_packages WHERE package_id = %s AND enabled = TRUE
        """, (package_id,)).fetchone()
    if not row:
        raise HTTPException(status_code=404, detail="Package not found")
    return row


@app.get("/v1/packages/{package_id}/download")
def download_package(package_id: str):
    with db() as conn:
        row = conn.execute("""
            SELECT filename, media_type, payload, sha256
            FROM blazed_catalog_packages WHERE package_id = %s AND enabled = TRUE
        """, (package_id,)).fetchone()
    if not row:
        raise HTTPException(status_code=404, detail="Package not found")
    payload = bytes(row["payload"])
    if hashlib.sha256(payload).hexdigest() != row["sha256"]:
        raise HTTPException(status_code=500, detail="Stored package integrity check failed")
    safe_name = re.sub(r"[^a-zA-Z0-9._-]", "_", row["filename"])
    return Response(
        content=payload,
        media_type=row["media_type"] or "application/octet-stream",
        headers={
            "Content-Disposition": f'attachment; filename="{safe_name}"',
            "Cache-Control": "private, no-store",
            "X-Content-SHA256": row["sha256"],
        },
    )


@app.post("/v1/admin/packages", status_code=201)
async def upload_package(
    name: str = Form(...),
    package_id: str = Form(...),
    version: str = Form(...),
    category: str = Form("General"),
    description: str = Form(""),
    enabled: bool = Form(True),
    file: UploadFile = File(...),
    x_catalog_admin: Optional[str] = Header(default=None),
):
    require_admin(x_catalog_admin)
    if not ID_PATTERN.fullmatch(package_id):
        raise HTTPException(status_code=422, detail="Invalid package_id")
    filename = os.path.basename(file.filename or "package.bin")
    extension = os.path.splitext(filename)[1].lower()
    if extension not in ALLOWED_EXTENSIONS:
        raise HTTPException(status_code=415, detail="File type is not allowed")
    payload = await file.read(MAX_UPLOAD_BYTES + 1)
    if not payload or len(payload) > MAX_UPLOAD_BYTES:
        raise HTTPException(status_code=413, detail="Package must be between 1 byte and 50 MB")
    digest = hashlib.sha256(payload).hexdigest()
    media_type = file.content_type or "application/octet-stream"
    with db() as conn:
        conn.execute("""
            INSERT INTO blazed_catalog_packages
                (package_id, name, version, category, description, filename,
                 media_type, size_bytes, sha256, payload, enabled, updated_at)
            VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,NOW())
            ON CONFLICT(package_id) DO UPDATE SET
                name=EXCLUDED.name, version=EXCLUDED.version, category=EXCLUDED.category,
                description=EXCLUDED.description, filename=EXCLUDED.filename,
                media_type=EXCLUDED.media_type, size_bytes=EXCLUDED.size_bytes,
                sha256=EXCLUDED.sha256, payload=EXCLUDED.payload,
                enabled=EXCLUDED.enabled, updated_at=NOW()
        """, (package_id, name, version, category, description, filename,
              media_type, len(payload), digest, payload, enabled))
    return {"ok": True, "package_id": package_id, "size_bytes": len(payload), "sha256": digest}


@app.delete("/v1/admin/packages/{package_id}")
def delete_package(package_id: str, x_catalog_admin: Optional[str] = Header(default=None)):
    require_admin(x_catalog_admin)
    with db() as conn:
        result = conn.execute(
            "DELETE FROM blazed_catalog_packages WHERE package_id = %s",
            (package_id,),
        )
        if result.rowcount == 0:
            raise HTTPException(status_code=404, detail="Package not found")
    return {"ok": True, "deleted": package_id}
