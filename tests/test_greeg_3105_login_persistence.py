"""Regression checks for 3105 license persistence and expiry.

These source-level checks complement, but do not replace, an Xcode build
or an end-to-end test against the license API.
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


class LoginPersistenceRegression(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.ui = (ROOT / "ThreeOneOSFive" / "DRTExternalUI.swift").read_text(encoding="utf-8")

    def test_native_shell_opens_on_transient_server_failure_but_backend_remains_gated(self):
        self.assertIn("_authorizedKey = State(initialValue: nil)", self.ui)
        root = self.ui.index("struct DRTExternalRootView")
        self.assertIn("let response = try await AccessAPI.validate(key)", self.ui[root:])
        restore = self.ui.split("@MainActor private func restore() async {", 1)[1].split(
            "@MainActor private func revalidate() async {", 1
        )[0]
        self.assertIn("authorizedKey = key", restore)
        self.assertIn("notifyAuthorized()", restore)
        self.assertIn("Mostrar siempre el shell nativo", restore)
        self.assertIn("DRTBundledPatchService.refreshRemoteCatalogNow()", self.ui)

    def test_server_expiration_is_persisted_and_used_on_relaunch(self):
        self.assertIn("private static let expirationKey", self.ui)
        self.assertIn("static func hasExpired() -> Bool", self.ui)
        self.assertIn("AccessKeyStore.save(key, expiresAt: expiresAt, packageKey: packageKey)", self.ui)
        self.assertIn("markValidated(expiresAt: expiresAt)", self.ui)
        self.assertNotIn("guard savePackageKey(packageKey) else", self.ui)
        self.assertIn("AccessKeyStore.markValidated(expiresAt: response.expires_at)", self.ui)
        self.assertIn('case "expired":', self.ui)
        self.assertIn('case "revoked":', self.ui)
        self.assertIn("if AccessKeyStore.hasExpired()", self.ui)

    def test_restore_transient_failure_preserves_key_and_opens_native_shell(self):
        restore = self.ui.split("@MainActor private func restore() async {", 1)[1].split(
            "@MainActor private func revalidate() async {", 1
        )[0]
        catch = restore.split("} catch {", 1)[1]
        self.assertNotIn("logout()", catch)
        self.assertIn("authorizedKey = key", catch)
        self.assertIn("notifyAuthorized()", catch)
        self.assertNotIn("AccessKeyStore.remove()", catch)

    def test_revalidation_transient_failure_keeps_current_session(self):
        revalidate = self.ui.split("@MainActor private func revalidate() async {", 1)[1].split(
            "@MainActor private func logout() {", 1
        )[0]
        catch = revalidate.split("} catch {", 1)[1]
        self.assertNotIn("logout()", catch)
        self.assertNotIn("authorizedKey = nil", catch)
        self.assertNotIn("AccessKeyStore.remove()", catch)

    def test_explicit_server_denial_removes_key(self):
        self.assertIn("if http.statusCode == 401 || http.statusCode == 403", self.ui)
        self.assertIn("catch is AccessAPI.ValidationError", self.ui)
        self.assertIn("AccessKeyStore.remove()", self.ui)

    def test_active_session_is_revalidated_periodically(self):
        self.assertIn("Task.sleep(nanoseconds: 300_000_000_000)", self.ui)
        self.assertIn("await revalidate()", self.ui)


if __name__ == "__main__":
    unittest.main()
