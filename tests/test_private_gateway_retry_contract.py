from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCES = {
    "3105": (ROOT / "services/greeg_3105_private/main.py").read_text(encoding="utf-8"),
    "3106": (ROOT / "services/vm_store_3106_private/main.py").read_text(encoding="utf-8"),
}
LICENSE = (ROOT / "services/greeg_3105_private/bridge.py").read_text(encoding="utf-8")


class PrivateGatewayRetryContractTests(unittest.TestCase):
    def test_both_apps_retry_transient_private_storage_failures(self):
        for app_id, source in SOURCES.items():
            with self.subTest(app_id=app_id):
                self.assertIn("for attempt in range(3)", source)
                self.assertIn("httpx.TransportError", source)
                self.assertIn("(500, 502, 503, 504)", source)
                self.assertIn("time.sleep", source)
                self.assertIn("candidate.raise_for_status()", source)

    def test_new_license_service_retries_transient_failures_only(self):
        self.assertIn("x-terminio-gregg-bot-new.onrender.com/v1/keys/validate", LICENSE)
        self.assertIn("for attempt in range(3)", LICENSE)
        self.assertIn("(500, 502, 503, 504)", LICENSE)
        self.assertIn("if response.status_code in (401, 403)", LICENSE)


if __name__ == "__main__":
    unittest.main()
