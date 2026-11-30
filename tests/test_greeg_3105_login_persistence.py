"""Regression checks for the key-persistence path in the compiled 3105 UI.

These static checks do not replace an Xcode build or a physical iPhone test.
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


class LoginPersistenceRegression(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.ui = (ROOT / "ThreeOneOSFive" / "DRTExternalUI.swift").read_text(encoding="utf-8")

    def test_initial_state_reads_keychain_before_first_render(self):
        self.assertIn("_authorizedKey = State(initialValue: AccessKeyStore.hasExpired() ? nil : cached)", self.ui)
        # La vista usa una comprobación de presencia; no depende de un
        # optional binding que Swift no necesita.
        root = self.ui.index("struct DRTExternalRootView")
        main_branch = self.ui.index("            if authorizedKey != nil {", root)
        loading_branch = self.ui.index("            } else if restoring {", main_branch)
        login_branch = self.ui.index("                DRTExternalLogin(onAccepted:", loading_branch)
        self.assertLess(main_branch, loading_branch)
        self.assertLess(loading_branch, login_branch)

    def test_server_expiration_is_persisted_and_used_on_relaunch(self):
        self.assertIn("private static let expirationKey", self.ui)
        self.assertIn("static func hasExpired() -> Bool", self.ui)
        self.assertIn("AccessKeyStore.save(key, expiresAt: expiresAt)", self.ui)
        self.assertIn("AccessKeyStore.markValidated(expiresAt: response.expires_at)", self.ui)
        self.assertIn("case \"expired\", \"revoked\"", self.ui)

    def test_network_failure_does_not_clear_saved_key(self):
        revalidation = self.ui.split("@MainActor private func revalidate() async {", 1)[1].split("@MainActor private func logout() {", 1)[0]
        self.assertIn("} catch {", revalidation)
        self.assertNotIn("logout()", revalidation.split("} catch {", 1)[1])


if __name__ == "__main__":
    unittest.main()
