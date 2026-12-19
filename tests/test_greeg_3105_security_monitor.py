"""Security monitoring remains local and never contacts an external bridge."""
import asyncio
import os
import unittest
from unittest.mock import patch

from services.greeg_3105_private import security_monitor as monitor
from services.greeg_3105_private.rate_limit import SlidingWindowLimiter


class SecurityMonitorTests(unittest.TestCase):
    def test_fingerprint_hmac_changes_with_secret(self):
        with patch.dict(os.environ, {"VM_SECURITY_HASH_PEPPER": "a" * 64}):
            first = monitor.fingerprint("key:device")
            self.assertEqual(len(first), 64)
            self.assertNotIn("device", first)
        with patch.dict(os.environ, {"VM_SECURITY_HASH_PEPPER": "b" * 64}):
            self.assertNotEqual(first, monitor.fingerprint("key:device"))

    def test_requires_secret(self):
        with patch.dict(os.environ, {"VM_SECURITY_HASH_PEPPER": "weak"}):
            with self.assertRaises(RuntimeError):
                monitor.fingerprint("secret")

    def test_local_quota_validation(self):
        self.assertTrue(asyncio.run(monitor.allow("key", "a" * 64, 45)))
        with self.assertRaises(ValueError):
            asyncio.run(monitor.allow("unknown", "a" * 64, 45))
        with self.assertRaises(ValueError):
            asyncio.run(monitor.allow("key", "bad", 45))

    def test_device_observation_is_local_and_throttled(self):
        with patch.object(monitor, "_device_observations",
                          SlidingWindowLimiter(window_seconds=600)):
            with patch.object(monitor, "_record") as recorded:
                monitor._observe_device("a" * 64, "b" * 64)
                monitor._observe_device("a" * 64, "b" * 64)
                recorded.assert_not_called()

    def test_security_event_validation(self):
        with self.assertRaises(ValueError):
            monitor._record("arbitrary_code", "a" * 64, "critical")
        with self.assertRaises(ValueError):
            monitor._record("license_denied", "bad", "critical")
        with self.assertRaises(ValueError):
            monitor._record("license_denied", "a" * 64, "unknown")


if __name__ == "__main__":
    unittest.main()
