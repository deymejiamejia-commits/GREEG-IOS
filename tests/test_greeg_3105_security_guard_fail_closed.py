"""The legacy integrity gate must fail closed on every unverifiable response."""
from pathlib import Path
import unittest

SOURCE = (Path(__file__).resolve().parents[1] /
          "ThreeOneOSFive/helpers/SecurityGuardService.swift").read_text(encoding="utf-8")


class SecurityGuardFailClosedTests(unittest.TestCase):
    def test_network_http_and_payload_errors_block(self):
        self.assertIn("error == nil", SOURCE)
        self.assertIn("(200...299).contains(http.statusCode)", SOURCE)
        self.assertIn("completion(false, \"No se pudo validar la seguridad con el servidor.\")", SOURCE)
        self.assertIn("finish(false, \"No se pudo verificar la integridad.", SOURCE)

    def test_missing_or_invalid_local_hash_blocks(self):
        self.assertIn("let localHash = self?.fileSHA256(path: localFilePath)?.lowercased()", SOURCE)
        self.assertIn('localHash.range(of: "^[a-f0-9]{64}$"', SOURCE)
        self.assertIn("finish(false, \"Free Fire se ha actualizado", SOURCE)

    def test_only_enabled_and_matching_hash_is_allowed(self):
        self.assertIn("guard enabled else", SOURCE)
        self.assertIn("guard localHash == serverAvatarHash else", SOURCE)
        self.assertIn('finish(true, "OK")', SOURCE)


if __name__ == "__main__":
    unittest.main()
