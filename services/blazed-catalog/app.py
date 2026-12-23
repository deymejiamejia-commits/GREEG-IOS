import hashlib
import json
import hmac
import os
import re
import urllib.error
import urllib.parse
import urllib.request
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
LICENSE_VALIDATION_URL = "https://blazedx-license-api.onrender.com/v1/licenses/validate"

# One-time bootstrap of the independent catalog from the existing 3105 package
# assets. This avoids GitHub Actions and does not require an admin token.
SEED_SOURCE_BASE = (
    "https://raw.githubusercontent.com/deymejiamejia-commits/GREEG-IOS/"
    "ca3b8daf5739fa7fe61d5367ed35f4b00dcabb35/private_packages_3105/"
)
SEED_PACKAGE_NAMES = [
    "AIM CUELLO SIN ANTENA.3105", "AIM CUELLO.3105",
    "AIM DRAG SIN ANTENA.3105", "AIM DRAG.3105",
    "AIM HEAD SIN ANTENA.3105", "AIM HEAD.3105",
    "AIM PECHO SIN ANTENA.3105", "AIM PECHO.3105",
    "Aim Cuello FF Max.3105", "Aim Drag FF Max.3105",
    "Aim Head FF Max.3105", "Aim Pecho FF Max.3105",
    "HOLO CALAVERA.3105", "HOLO FUEGO.3105", "HOLO HALLOWEN.3105",
    "HOLO NEBLUSA.3105", "HOLO PLASMATIC.3105", "HOLO RELIEVE.3105",
    "HOLO SANGRE.3105", "HOLO TOCINO.3105", "HOLO VERDE.3105",
]


def require_license(license_key: Optional[str], device_id: Optional[str]):
    key = (license_key or "").strip().upper()
    device = (device_id or "").strip()
    if not key or not device or len(device) > 128:
        raise HTTPException(status_code=401, detail="A valid app license session is required")
    payload = json.dumps({"key": key, "device_id": device, "app_id": "3105"}).encode("utf-8")
    request = urllib.request.Request(
        LICENSE_VALIDATION_URL,
        data=payload,
        headers={"Content-Type": "application/json", "Accept": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=8) as response:
            result = json.loads(response.read(64_000).decode("utf-8"))
    except urllib.error.HTTPError as error:
        if error.code in (401, 403):
            raise HTTPException(status_code=401, detail="License rejected")
        raise HTTPException(status_code=503, detail="License service unavailable")
    except Exception:
        raise HTTPException(status_code=503, detail="License service unavailable")
    if not isinstance(result, dict) or result.get("valid") is not True:
        raise HTTPException(status_code=401, detail="License rejected")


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

        # Insert only missing package IDs; never overwrite catalog entries.
        for filename in SEED_PACKAGE_NAMES:
            stem = filename.rsplit(".", 1)[0]
            package_id = re.sub(r"[^a-z0-9._-]+", "-", stem.lower()).strip("-")
            exists = conn.execute(
                "SELECT 1 FROM blazed_catalog_packages WHERE package_id = %s",
                (package_id,),
            ).fetchone()
            if exists:
                continue
            try:
                url = SEED_SOURCE_BASE + urllib.parse.quote(filename)
                request = urllib.request.Request(url, headers={"User-Agent": "BLAZED-X-Catalog/1.0"})
                with urllib.request.urlopen(request, timeout=45) as response:
                    payload = response.read(MAX_UPLOAD_BYTES + 1)
                if not payload or len(payload) > MAX_UPLOAD_BYTES:
                    print(f"CATALOG_SEED_SKIPPED {filename}: invalid size")
                    continue
                if "FF MAX" in stem.upper():
                    category = "Free Fire MAX"
                else:
                    category = "AIM" if stem.upper().startswith("AIM ") else "Hologramas"
                digest = hashlib.sha256(payload).hexdigest()
                conn.execute("""
                    INSERT INTO blazed_catalog_packages
                        (package_id, name, version, category, description, filename,
                         media_type, size_bytes, sha256, payload, enabled, updated_at)
                    VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,TRUE,NOW())
                    ON CONFLICT(package_id) DO NOTHING
                """, (package_id, stem, "3105", category,
                      f"Paquete BLAZED X 3105 · {category}", filename,
                      "application/octet-stream", len(payload), digest, payload))
                print(f"CATALOG_SEED_OK {filename} {len(payload)} bytes {digest}")
            except Exception as error:
                print(f"CATALOG_SEED_FAILED {filename}: {error}")

        # Repair rows uploaded by older seed scripts that stored FF Max assets
        # under General. These exact IDs are the four MAX options in the iOS UI.
        max_packages = [
            ("aim-cuello-ff-max", "Aim Cuello FF Max", "Aim Cuello FF Max.3105"),
            ("aim-drag-ff-max", "Aim Drag FF Max", "Aim Drag FF Max.3105"),
            ("aim-head-ff-max", "Aim Head FF Max", "Aim Head FF Max.3105"),
            ("aim-pecho-ff-max", "Aim Pecho FF Max", "Aim Pecho FF Max.3105"),
        ]
        for package_id, name, filename in max_packages:
            conn.execute("""
                UPDATE blazed_catalog_packages
                SET name = %s, category = 'Free Fire MAX',
                    description = 'Paquete BLAZED X 3105 · Free Fire MAX',
                    filename = %s, updated_at = NOW()
                WHERE package_id = %s
            """, (name, filename, package_id))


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
def list_catalog(
    category: Optional[str] = None,
    x_license_key: Optional[str] = Header(default=None),
    x_device_id: Optional[str] = Header(default=None),
):
    require_license(x_license_key, x_device_id)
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
    for row in rows:
        row["preview_url"] = f"/v1/packages/{row['package_id']}/preview"
    return {"schema_version": 1, "catalog": "blazed-x-independent", "packages": rows}


@app.get("/v1/packages/{package_id}")
def package_detail(
    package_id: str,
    x_license_key: Optional[str] = Header(default=None),
    x_device_id: Optional[str] = Header(default=None),
):
    require_license(x_license_key, x_device_id)
    with db() as conn:
        row = conn.execute("""
            SELECT package_id, name, version, category, description, filename,
                   media_type, size_bytes, sha256, created_at, updated_at
            FROM blazed_catalog_packages WHERE package_id = %s AND enabled = TRUE
        """, (package_id,)).fetchone()
    if not row:
        raise HTTPException(status_code=404, detail="Package not found")
    row["preview_url"] = f"/v1/packages/{package_id}/preview"
    return row


@app.get("/v1/packages/{package_id}/preview")
def preview_package(
    package_id: str,
    x_license_key: Optional[str] = Header(default=None),
    x_device_id: Optional[str] = Header(default=None),
):
    """Return authenticated preview metadata without exposing or altering the package."""
    require_license(x_license_key, x_device_id)
    with db() as conn:
        row = conn.execute("""
            SELECT package_id, name, version, category, description, filename,
                   media_type, size_bytes, sha256, payload
            FROM blazed_catalog_packages WHERE package_id = %s AND enabled = TRUE
        """, (package_id,)).fetchone()
    if not row:
        raise HTTPException(status_code=404, detail="Package not found")
    payload = bytes(row["payload"])
    digest = hashlib.sha256(payload).hexdigest()
    if digest != row["sha256"]:
        raise HTTPException(status_code=500, detail="Stored package integrity check failed")
    return {
        "ok": True,
        "preview_available": True,
        "package": {
            "package_id": row["package_id"],
            "name": row["name"],
            "version": row["version"],
            "category": row["category"],
            "description": row["description"],
            "filename": row["filename"],
            "media_type": row["media_type"],
            "size_bytes": row["size_bytes"],
            "sha256": digest,
            "download_url": f"/v1/packages/{package_id}/download",
        },
    }


@app.get("/v1/packages/{package_id}/download")
def download_package(
    package_id: str,
    x_license_key: Optional[str] = Header(default=None),
    x_device_id: Optional[str] = Header(default=None),
):
    require_license(x_license_key, x_device_id)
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
