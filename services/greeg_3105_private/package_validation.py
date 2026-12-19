"""Structural validation for the native 3105PATCH package envelope.

The payload is encrypted by the iOS package codec, so the server can validate
its authenticated-envelope shape and package UUID, while the client remains
responsible for decrypting and validating the project payload.
"""
from __future__ import annotations

import plistlib
import re
import uuid

MAGIC = b"3105PATCH\x00"
MIN_SCHEMA_VERSION = 1
MAX_SCHEMA_VERSION = 3
MIN_KDF_ITERATIONS = 100_000
MAX_KDF_ITERATIONS = 2_000_000


class PackageEnvelopeError(ValueError):
    """Package bytes are not a valid native package for the catalog entry."""


def validate_package_envelope(raw: bytes, expected_package_id: str) -> str:
    if not isinstance(raw, bytes) or len(raw) <= len(MAGIC) or not raw.startswith(MAGIC):
        raise PackageEnvelopeError("Unsupported package format")
    try:
        expected_id = str(uuid.UUID(expected_package_id))
        envelope = plistlib.loads(raw[len(MAGIC):])
    except (ValueError, TypeError, plistlib.InvalidFileException, OverflowError) as exc:
        raise PackageEnvelopeError("Malformed package envelope") from exc
    if not isinstance(envelope, dict):
        raise PackageEnvelopeError("Malformed package envelope")
    try:
        actual_id = str(uuid.UUID(str(envelope.get("packageID", ""))))
    except (ValueError, TypeError, AttributeError) as exc:
        raise PackageEnvelopeError("Invalid package identity") from exc
    if actual_id != expected_id:
        raise PackageEnvelopeError("Package identity does not match catalog")
    schema = envelope.get("schemaVersion")
    if type(schema) is not int or not MIN_SCHEMA_VERSION <= schema <= MAX_SCHEMA_VERSION:
        raise PackageEnvelopeError("Unsupported package schema")
    protected = envelope.get("isPasswordProtected")
    fingerprint = envelope.get("keyFingerprint")
    ciphertext = envelope.get("encryptedPayload")
    if type(protected) is not bool or not isinstance(fingerprint, bytes) or len(fingerprint) != 32:
        raise PackageEnvelopeError("Invalid package key metadata")
    if not isinstance(ciphertext, bytes) or len(ciphertext) < 28:
        raise PackageEnvelopeError("Invalid encrypted package payload")
    if protected:
        salt = envelope.get("kdfSalt")
        iterations = envelope.get("kdfIterations")
        wrapped = envelope.get("wrappedContentKey")
        aad_version = envelope.get("keyAADVersion", schema)
        if (not isinstance(salt, bytes) or len(salt) != 16
                or type(iterations) is not int
                or not MIN_KDF_ITERATIONS <= iterations <= MAX_KDF_ITERATIONS
                or not isinstance(wrapped, bytes) or len(wrapped) < 28
                or type(aad_version) is not int
                or not MIN_SCHEMA_VERSION <= aad_version <= MAX_SCHEMA_VERSION
                or envelope.get("publicContentKey") is not None):
            raise PackageEnvelopeError("Invalid password-protected package envelope")
    else:
        public_key = envelope.get("publicContentKey")
        if (not isinstance(public_key, bytes) or len(public_key) != 32
                or envelope.get("kdfSalt") is not None
                or envelope.get("kdfIterations") is not None
                or envelope.get("wrappedContentKey") is not None):
            raise PackageEnvelopeError("Invalid unprotected package envelope")
    return actual_id
