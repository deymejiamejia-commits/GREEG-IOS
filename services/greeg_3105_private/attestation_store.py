"""Render-disk-backed client attestation registry.

Device keys and challenges are persisted on the Render service disk.
The SQLite database lives on the service's persistent Render disk.
"""
from __future__ import annotations

import base64
import hashlib
import os
import sqlite3
import time
import uuid
from contextlib import contextmanager
from pathlib import Path

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.asymmetric.utils import encode_dss_signature
from cryptography.exceptions import InvalidSignature


def _db_path() -> Path:
    root = Path(os.environ.get("ITUNES_STORE_PRIVATE_STORAGE_ROOT", "/var/data/itunes-store/private")).resolve()
    root.mkdir(parents=True, exist_ok=True)
    return root / "attestation.sqlite3"


def _connect() -> sqlite3.Connection:
    conn = sqlite3.connect(str(_db_path()), timeout=15, isolation_level=None)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA journal_mode=WAL")
    conn.execute("PRAGMA busy_timeout=15000")
    conn.execute("""
        CREATE TABLE IF NOT EXISTS attestation_challenges (
            id TEXT PRIMARY KEY, app_id TEXT NOT NULL, license_hash TEXT NOT NULL,
            device_hash TEXT NOT NULL, purpose TEXT NOT NULL, request_scope TEXT NOT NULL,
            key_id TEXT, challenge_hash TEXT NOT NULL, expires_at INTEGER NOT NULL,
            consumed_at INTEGER
        )
    """)
    conn.execute("""
        CREATE TABLE IF NOT EXISTS client_attestation_keys (
            app_id TEXT NOT NULL, license_hash TEXT NOT NULL, device_hash TEXT NOT NULL,
            key_id TEXT NOT NULL, public_key_b64 TEXT NOT NULL,
            encryption_public_key_b64 TEXT NOT NULL, created_at INTEGER NOT NULL,
            expires_at INTEGER NOT NULL, last_used_at INTEGER,
            revoked_at INTEGER,
            PRIMARY KEY (app_id, license_hash, device_hash, key_id)
        )
    """)
    return conn


@contextmanager
def _database():
    conn = _connect()
    try:
        yield conn
    finally:
        conn.close()


def _decode_b64(value: str) -> bytes:
    return base64.b64decode(value, validate=True)


def _verify_p256(public_key_b64: str, signature_b64: str, message: str) -> bool:
    try:
        public_raw = _decode_b64(public_key_b64)
        signature_raw = _decode_b64(signature_b64)
        if len(public_raw) != 65 or public_raw[0] != 4 or len(signature_raw) != 64:
            return False
        public_key = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), public_raw)
        der_signature = encode_dss_signature(
            int.from_bytes(signature_raw[:32], "big"),
            int.from_bytes(signature_raw[32:], "big"),
        )
        public_key.verify(der_signature, message.encode("utf-8"), ec.ECDSA(hashes.SHA256()))
        return True
    except (ValueError, TypeError, InvalidSignature):
        return False


def _challenge(app_id: str, p: dict) -> dict:
    if p.get("purpose") not in ("enroll", "request"):
        raise ValueError("invalid_challenge_request")
    scope = p.get("request_scope")
    key_id = p.get("key_id")
    if p["purpose"] == "enroll":
        if scope != "register" or key_id is not None:
            raise ValueError("invalid_challenge_scope")
    elif (not isinstance(key_id, str) or not key_id or len(key_id) > 80 or
          not (scope == "/api/v1/catalog" or scope == "/api/v1/freefire/profile"
               or scope.startswith("/api/v1/patches/") or scope.startswith("/api/v1/ui-assets/"))):
        raise ValueError("invalid_challenge_scope")

    now = int(time.time())
    with _database() as db:
        db.execute("DELETE FROM attestation_challenges WHERE expires_at < ?", (now - 3600,))
        if p["purpose"] == "request":
            row = db.execute("""
                SELECT 1 FROM client_attestation_keys
                WHERE app_id=? AND license_hash=? AND device_hash=? AND key_id=?
                  AND revoked_at IS NULL AND expires_at>?
            """, (app_id, p["license_hash"], p["device_hash"], key_id, now)).fetchone()
            if not row:
                raise LookupError("client_key_not_registered")
        challenge_id = str(uuid.uuid4())
        challenge = os.urandom(32).hex()
        db.execute("""
            INSERT INTO attestation_challenges
            (id,app_id,license_hash,device_hash,purpose,request_scope,key_id,challenge_hash,expires_at)
            VALUES(?,?,?,?,?,?,?,?,?)
        """, (challenge_id, app_id, p["license_hash"], p["device_hash"],
              p["purpose"], scope, key_id, hashlib.sha256(challenge.encode()).hexdigest(), now + 60))
    return {"challenge_id": challenge_id, "challenge": challenge}


def _consume(db: sqlite3.Connection, challenge_id: str, now: int) -> bool:
    result = db.execute("""
        UPDATE attestation_challenges SET consumed_at=?
        WHERE id=? AND consumed_at IS NULL AND expires_at>?
    """, (now, challenge_id, now))
    return result.rowcount == 1


def _register(app_id: str, p: dict) -> dict:
    required = ("license_hash", "license_signing_hash", "device_hash", "key_id",
                "challenge_id", "challenge", "public_key_b64",
                "encryption_public_key_b64", "client_signature")
    if any(not isinstance(p.get(k), str) for k in required):
        raise ValueError("invalid_registration")
    if len(p["key_id"]) > 80:
        raise ValueError("invalid_registration")
    encryption_public = _decode_b64(p["encryption_public_key_b64"])
    if len(encryption_public) != 65 or encryption_public[0] != 4:
        raise ValueError("invalid_encryption_public_key")
    now = int(time.time())
    with _connect() as db:
        db.execute("BEGIN IMMEDIATE")
        challenge = db.execute("""
            SELECT * FROM attestation_challenges WHERE id=? AND app_id=? AND license_hash=?
              AND device_hash=? AND purpose='enroll' AND request_scope='register'
              AND consumed_at IS NULL AND expires_at>?
        """, (p["challenge_id"], app_id, p["license_hash"], p["device_hash"], now)).fetchone()
        expected_hash = hashlib.sha256(p["challenge"].encode()).hexdigest()
        if not challenge or challenge["challenge_hash"] != expected_hash:
            db.rollback()
            raise PermissionError("challenge_invalid")
        message = "\n".join([
            "VMSTORE-CLIENT-KEY-ENROLL-V1", app_id, p["license_signing_hash"],
            p["device_hash"], p["challenge_id"], p["challenge"], p["key_id"],
            p["public_key_b64"], p["encryption_public_key_b64"]
        ])
        if not _verify_p256(p["public_key_b64"], p["client_signature"], message):
            db.rollback()
            raise PermissionError("client_signature_invalid")
        if not _consume(db, p["challenge_id"], now):
            db.rollback()
            raise LookupError("challenge_replayed")
        try:
            db.execute("""
                INSERT INTO client_attestation_keys
                (app_id,license_hash,device_hash,key_id,public_key_b64,
                 encryption_public_key_b64,created_at,expires_at)
                VALUES(?,?,?,?,?,?,?,?)
            """, (app_id, p["license_hash"], p["device_hash"], p["key_id"],
                  p["public_key_b64"], p["encryption_public_key_b64"], now, now + 10*365*86400))
        except sqlite3.IntegrityError:
            db.rollback()
            raise LookupError("client_key_registration_failed")
        db.commit()
    return {"registered": True}


def _verify(app_id: str, p: dict) -> dict:
    required = ("license_hash", "license_signing_hash", "device_hash", "key_id",
                "challenge_id", "challenge", "request_scope", "method", "path",
                "body_sha256", "sent_at_ms", "client_signature")
    if any(k not in p for k in required):
        return {"attested": False, "reason": "missing_fields"}
    now = int(time.time())
    if (p["method"] != "POST" or p["path"] != p["request_scope"] or
        not isinstance(p["sent_at_ms"], int) or abs(int(time.time()*1000)-p["sent_at_ms"]) > 60_000):
        return {"attested": False, "reason": "request_metadata_mismatch"}
    with _connect() as db:
        db.execute("BEGIN IMMEDIATE")
        challenge = db.execute("""
            SELECT * FROM attestation_challenges WHERE id=? AND app_id=? AND license_hash=?
              AND device_hash=? AND purpose='request' AND request_scope=? AND key_id=?
              AND consumed_at IS NULL AND expires_at>?
        """, (p["challenge_id"], app_id, p["license_hash"], p["device_hash"],
              p["request_scope"], p["key_id"], now)).fetchone()
        if not challenge or challenge["challenge_hash"] != hashlib.sha256(p["challenge"].encode()).hexdigest():
            db.rollback()
            return {"attested": False, "reason": "challenge_mismatch_or_replay"}
        client_key = db.execute("""
            SELECT * FROM client_attestation_keys WHERE app_id=? AND license_hash=?
              AND device_hash=? AND key_id=? AND revoked_at IS NULL AND expires_at>?
        """, (app_id, p["license_hash"], p["device_hash"], p["key_id"], now)).fetchone()
        if not client_key:
            db.rollback()
            return {"attested": False, "reason": "device_key_not_registered"}
        message = "\n".join([
            "VMSTORE-CLIENT-REQUEST-V1", app_id, p["license_signing_hash"],
            p["device_hash"], p["challenge_id"], p["challenge"], p["request_scope"],
            p["method"], p["path"], p["body_sha256"], str(p["sent_at_ms"])
        ])
        if not _verify_p256(client_key["public_key_b64"], p["client_signature"], message):
            db.rollback()
            return {"attested": False, "reason": "signature_invalid"}
        if not _consume(db, p["challenge_id"], now):
            db.rollback()
            return {"attested": False, "reason": "challenge_replayed"}
        db.execute("""
            UPDATE client_attestation_keys SET last_used_at=?
            WHERE app_id=? AND license_hash=? AND device_hash=? AND key_id=?
        """, (now, app_id, p["license_hash"], p["device_hash"], p["key_id"]))
        db.commit()
        return {"attested": True, "encryption_public_key_b64": client_key["encryption_public_key_b64"]}


def client_attestation_request(app_id: str, operation: str, metadata: dict) -> dict:
    if app_id not in ("3105", "3106", "LUCIO"):
        raise ValueError("Unsupported app.")
    if operation == "attest_challenge":
        return _challenge(app_id, metadata)
    if operation == "attest_register":
        return _register(app_id, metadata)
    if operation == "attest_verify":
        return _verify(app_id, metadata)
    raise ValueError("Unsupported attestation operation.")
