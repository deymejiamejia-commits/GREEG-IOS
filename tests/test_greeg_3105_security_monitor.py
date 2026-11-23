"""Private telemetry never records keys and enforces distributed rate decisions."""
import os
import unittest
from unittest.mock import patch, Mock

import httpx

from services.greeg_3105_private import security_monitor as monitor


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

    def test_signed_quota_allows_and_rejects(self):
        with patch.dict(os.environ, {"VM_DISTRIBUTED_QUOTA_ENABLED": "1"}):
            with patch.object(monitor, "signed_request",
                              return_value=Mock(json=lambda: {"allowed": True})) as signed:
                self.assertTrue(monitor._check_quota("key", "a" * 64, 45))
                self.assertEqual(signed.call_args.kwargs["metadata"]["limit"], 45)
            response = httpx.Response(429, request=httpx.Request(
                "POST", "https://private.invalid/"))
            with patch.object(monitor, "_record") as warned:
                with patch.object(monitor, "signed_request",
                                  side_effect=httpx.HTTPStatusError(
                                      "rate limited", request=response.request,
                                      response=response)):
                    self.assertFalse(monitor._check_quota("key", "a" * 64, 45))
                warned.assert_called_once_with(
                    "distributed_quota_exceeded", "a" * 64, "warning")

    def test_monitor_unavailable_keeps_local_limiter(self):
        with patch.dict(os.environ, {"VM_DISTRIBUTED_QUOTA_ENABLED": "1"}):
            with patch.object(monitor, "signed_request",
                              side_effect=httpx.ConnectError("offline")):
                self.assertTrue(monitor._check_quota("ip", "a" * 64, 120))

    def test_device_anomaly_report_is_throttled(self):
        from services.greeg_3105_private.rate_limit import SlidingWindowLimiter
        with patch.dict(os.environ, {"VM_SECURITY_AUDIT_ENABLED": "1"}):
            with patch.object(monitor, "_device_observations",
                              SlidingWindowLimiter(window_seconds=600)):
                with patch.object(monitor, "signed_request") as signed:
                    monitor._observe_device("a" * 64, "b" * 64)
                    monitor._observe_device("a" * 64, "b" * 64)
                    self.assertEqual(signed.call_count, 1)
                    self.assertEqual(signed.call_args.kwargs["metadata"], {
                        "license_hash": "a" * 64, "device_hash": "b" * 64
                    })

    def test_multi_device_anomaly_calls_administrator_alert(self):
        with patch.dict(os.environ, {"VM_SECURITY_AUDIT_ENABLED": "1"}):
            from services.greeg_3105_private.rate_limit import SlidingWindowLimiter
            with patch.object(monitor, "_device_observations",
                              SlidingWindowLimiter(window_seconds=600)):
                with patch.object(monitor, "signed_request",
                                  return_value=Mock(json=lambda: {"anomaly": True})):
                    with patch.object(monitor, "_record") as warned:
                        monitor._observe_device("a" * 64, "b" * 64)
                        warned.assert_called_once_with(
                            "multiple_devices", "a" * 64, "warning")

    def test_reject_unknown_security_event(self):
        with self.assertRaises(ValueError):
            monitor._record("arbitrary_code", "a" * 64, "critical")


if __name__ == "__main__":
    unittest.main()
