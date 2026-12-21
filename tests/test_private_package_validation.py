import plistlib
import unittest

from services.greeg_3105_private.package_validation import (
    MAGIC, PackageEnvelopeError, validate_package_envelope,
)


def package(package_id: str) -> bytes:
    envelope = {
        "schemaVersion": 3,
        "packageID": package_id,
        "isPasswordProtected": False,
        "keyFingerprint": b"k" * 32,
        "encryptedPayload": b"c" * 28,
        "publicContentKey": b"p" * 32,
        "kdfSalt": None,
        "kdfIterations": None,
        "wrappedContentKey": None,
    }
    return MAGIC + plistlib.dumps(envelope, fmt=plistlib.FMT_BINARY)


class NativePackageValidationTests(unittest.TestCase):
    def test_accepts_matching_native_package_identity(self):
        package_id = "c4a5a1c2-8c91-4aab-95c7-3e89a30a42d7"
        self.assertEqual(validate_package_envelope(package(package_id), package_id), package_id)

    def test_rejects_package_id_mismatch_even_when_envelope_is_valid(self):
        valid_id = "c4a5a1c2-8c91-4aab-95c7-3e89a30a42d7"
        other_id = "d4a5a1c2-8c91-4aab-95c7-3e89a30a42d7"
        with self.assertRaises(PackageEnvelopeError):
            validate_package_envelope(package(other_id), valid_id)

    def test_rejects_non_native_package(self):
        with self.assertRaises(PackageEnvelopeError):
            validate_package_envelope(b"not-a-native-package", "c4a5a1c2-8c91-4aab-95c7-3e89a30a42d7")


if __name__ == "__main__":
    unittest.main()
