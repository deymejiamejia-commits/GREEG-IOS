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
MAX_KDF_ITERATIONS = 1_000_000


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


def inspect_unprotected_replacement(raw: bytes, expected_package_id: str) -> tuple[str, str, str]:
    """Read one authenticated rule without exposing any package bytes or paths to callers.

    Native 3105 packages carry a public 32-byte content key only when they
    are unprotected. The encrypted property-list payload is authenticated by
    AES-GCM and binds to the package UUID and format version. Protected
    packages are intentionally not supported by this private server audit.
    """
    import hashlib
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM

    validate_package_envelope(raw, expected_package_id)
    try:
        envelope = plistlib.loads(raw[len(MAGIC):])
        if envelope["isPasswordProtected"]:
            raise PackageEnvelopeError("Password-protected package cannot be audited")
        key = envelope["publicContentKey"]
        if hashlib.sha256(key).digest() != envelope["keyFingerprint"]:
            raise PackageEnvelopeError("Package key fingerprint mismatch")
        package_id = str(uuid.UUID(expected_package_id)).upper()
        version = envelope["schemaVersion"]
        aad = f"3105PATCH/v{version}/payload/{package_id}".encode("utf-8")
        sealed = envelope["encryptedPayload"]
        decoded = AESGCM(key).decrypt(sealed[:12], sealed[12:], aad)
        payload = plistlib.loads(decoded)
        project = payload["project"]
        if str(uuid.UUID(str(project["id"]))) != str(uuid.UUID(expected_package_id)):
            raise PackageEnvelopeError("Project identity mismatch")
        rules = project["rules"]
        if not isinstance(rules, list) or len(rules) != 1:
            raise PackageEnvelopeError("Expected exactly one package rule")
        rule = rules[0]
        target_bundle = rule["bundleID"]
        target_relative = rule["relativePath"]
        replacement = rule["replacementData"]
        if (not isinstance(target_bundle, str) or not target_bundle
                or not isinstance(target_relative, str) or not target_relative
                or not isinstance(replacement, bytes)):
            raise PackageEnvelopeError("Malformed replacement rule")
        digest = hashlib.sha256(replacement).hexdigest()
        return target_bundle, target_relative, digest
    except PackageEnvelopeError:
        raise
    except (KeyError, ValueError, TypeError, OverflowError, plistlib.InvalidFileException) as exc:
        raise PackageEnvelopeError("Unable to audit package rule") from exc
    except Exception as exc:
        raise PackageEnvelopeError("Package authentication failed") from exc



def classify_native_package_variant(raw: bytes, expected_package_id: str) -> str:
    """Classify the authenticated project label, not the upload filename.

    The original files label standard variants as "SIN ANTENA", while
    antenna variants use the original AIM name without that suffix.
    Return "unknown" for unlabeled files; never guess a label.
    """
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    import hashlib
    import unicodedata

    validate_package_envelope(raw, expected_package_id)
    envelope = plistlib.loads(raw[len(MAGIC):])
    if envelope["isPasswordProtected"]:
        return "unknown"
    key = envelope["publicContentKey"]
    if hashlib.sha256(key).digest() != envelope["keyFingerprint"]:
        raise PackageEnvelopeError("Package key fingerprint mismatch")
    package_id = str(uuid.UUID(expected_package_id)).upper()
    aad = f"3105PATCH/v{envelope['schemaVersion']}/payload/{package_id}".encode("utf-8")
    sealed = envelope["encryptedPayload"]
    try:
        plaintext = AESGCM(key).decrypt(sealed[:12], sealed[12:], aad)
        project = plistlib.loads(plaintext)["project"]
    except Exception as exc:
        raise PackageEnvelopeError("Package authentication failed") from exc
    label = project.get("name")
    if not isinstance(label, str):
        return "unknown"
    normalized = unicodedata.normalize("NFKC", label).upper()
    normalized = " ".join(normalized.replace("_", " ").replace("-", " ").split())
    if "SIN ANTENA" in normalized:
        return "normal"
    if "ANTENA" in normalized:
        return "antenna"
    return "unspecified"


ANTENNA_NORMAL_PAIRS = {
    "head_antena": "head",
    "neck_antena": "neck",
    "body_antena": "chest",
    "drag_antena": "drag",
}


def validate_antenna_variant(
    app_id: str, slot: str, candidate: bytes, catalog: dict,
    load_normal_package,
) -> None:
    """Fail closed if Render has assigned the NORMAL replacement to ANTENA."""
    normal = ANTENNA_NORMAL_PAIRS.get(slot)
    if normal is None:
        return
    entries = catalog.get("slots", {})
    antenna_entry = entries.get(slot)
    normal_entry = entries.get(normal)
    if not isinstance(antenna_entry, dict) or not isinstance(normal_entry, dict):
        raise PackageEnvelopeError("Antenna catalog pair unavailable")
    if (antenna_entry.get("packageID") == normal_entry.get("packageID")
            or antenna_entry.get("sha256") == normal_entry.get("sha256")):
        raise PackageEnvelopeError("Antenna catalog shares normal package identity")
    normal_bytes = load_normal_package(app_id, normal, normal_entry["sha256"])
    antenna_rule = inspect_unprotected_replacement(candidate, antenna_entry["packageID"])
    normal_rule = inspect_unprotected_replacement(normal_bytes, normal_entry["packageID"])
    if antenna_rule == normal_rule:
        raise PackageEnvelopeError("Antenna replacement matches normal replacement")


def resolve_render_slot_sources(
    app_id: str, catalog: dict, load_package, requested_slot: str | None = None,
) -> dict[str, str]:
    """Resolve mislabeled Render disk paths without moving or rewriting originals.

    The December 2026 disk audit verified that files stored at *_antena have
    authenticated project labels "SIN ANTENA", while the regular filenames
    contain the antenna variants. Return a logical->physical slot mapping
    so both the encrypted catalog and package delivery can use one identity.
    Re-evaluate against the actual disk files: do not blindly swap corrected
    packages or rely on Supabase.
    """
    mapping: dict[str, str] = {}
    entries = catalog.get("slots", {})
    for antenna, normal in ANTENNA_NORMAL_PAIRS.items():
        # Package delivery validates only the requested pair. A damaged
        # antenna pair must not block unrelated holograms, textures, or aims.
        if requested_slot is not None and requested_slot not in {antenna, normal}:
            continue
        a_entry, n_entry = entries.get(antenna), entries.get(normal)
        if not isinstance(a_entry, dict) or not isinstance(n_entry, dict):
            raise PackageEnvelopeError("Required Render option missing")
        a = load_package(app_id, antenna, a_entry["sha256"])
        n = load_package(app_id, normal, n_entry["sha256"])
        a_kind = classify_native_package_variant(a, a_entry["packageID"])
        n_kind = classify_native_package_variant(n, n_entry["packageID"])
        if a_kind == "normal" and n_kind in {"unspecified", "antenna"}:
            mapping[antenna] = normal
            mapping[normal] = antenna
        elif n_kind == "normal" and a_kind in {"unspecified", "antenna"}:
            # The disk already uses the expected slot names.
            continue
        else:
            # Neither identity is reliably proved. Never guess the slot.
            raise PackageEnvelopeError("Ambiguous Render variant naming")
    return mapping


def logical_render_catalog(catalog: dict, source_mapping: dict[str, str]) -> dict:
    """Publish catalog metadata matching the physical package bytes delivered."""
    projected = dict(catalog)
    source_slots = catalog["slots"]
    projected_slots = dict(source_slots)
    for logical_slot, source_slot in source_mapping.items():
        projected_slots[logical_slot] = source_slots[source_slot]
    projected["slots"] = projected_slots
    return projected
