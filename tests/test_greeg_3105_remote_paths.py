"""Static regression tests for protected Shortcuts path/restore integration.
These checks do not replace compilation or actual iPhone sandbox tests.
"""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
PATCH = (ROOT / "ThreeOneOSFive/DRTBundledPatchService.swift").read_text(encoding="utf-8")
DEVICE = (ROOT / "ThreeOneOSFive/helpers/DevicePatchService.swift").read_text(encoding="utf-8")

class ProtectedShortcutPathTests(unittest.TestCase):
    def test_remote_preflight_uses_package_path_and_reuses_download(self):
        self.assertIn("preloadedPackage: DecodedPatchPackage? = nil", PATCH)
        self.assertIn("prepared[slot] = verified", PATCH)
        self.assertIn("preloadedPackage: prepared[slot]", PATCH)
        self.assertIn("relativePathOverride: rule.relativePath", PATCH)
        self.assertIn("PatchPathValidator.canonicalRelativePath(", PATCH)
        self.assertIn("bundleIDOverride: rule.bundleID", PATCH)
        self.assertNotIn("com.dts.freefireth", PATCH)
        self.assertIn("digest == slot.bundledSHA256", PATCH)

    def test_protected_sky_uses_the_real_optionalmap_target(self):
        resolver = PATCH.split("private static func packageWithResolvedSkyTarget", 1)[1].split(
            "private static func encryptedVaultData", 1
        )[0]
        self.assertIn('let expectedSkyFilename = "optionalmap_pony.aDRiwWZdw34CHQQbXGPW1cF1SDk~3D"', resolver)
        self.assertIn('["Documents", "contentcache", "Optional", "ios", "optionalmapponyres"].joined(separator: "/")', resolver)
        self.assertIn("PatchPathValidator.resolveContainedTargetURL(", resolver)
        self.assertIn("appendingPathComponent(expectedSkyFilename, isDirectory: false)", resolver)
        self.assertIn("values?.isRegularFile == true", resolver)
        self.assertIn("values?.isSymbolicLink == false", resolver)
        self.assertIn("canonicalRelativePath(relativePath)", resolver)
        self.assertIn("standardizedCandidate.hasPrefix(standardizedRoot + \"/\")", resolver)
        self.assertIn("throw DRTBundledPatchError.targetMissing", resolver)
        self.assertNotIn("filenamePrefix", resolver)
        self.assertNotIn("regularCandidates", resolver)

    def test_restore_uses_receipt_and_avoids_download(self):
        self.assertIn("let alreadyActive = activeSlot(in: slot.group) == slot", PATCH)
        self.assertIn("!alreadyActive", PATCH)
        self.assertIn("DevicePatchService.restore(receipt: receipt)", PATCH)
        self.assertIn("if previouslyActive == slot && !forceReapply { return false }", PATCH)

    def test_grant_is_retained_while_accessing_target(self):
        self.assertIn("accessGrants.append(grant)", DEVICE)
        self.assertIn("for grant in accessGrants { bad_query_release(grant) }", DEVICE)
        self.assertIn("let grant = ContainerStore.grantContainerAccess(containerPath)", PATCH)
        self.assertIn("if grant >= 0 { bad_query_release(grant) }", PATCH)

    def test_shortcuts_remain_background_and_diagnostic_is_available(self):
        self.assertIn("static var openAppWhenRun: Bool = false", PATCH)
        self.assertIn("supportedModes: IntentModes { .background }", PATCH)
        self.assertIn("intent: DRTBackgroundProbeIntent()", PATCH)
        self.assertIn("try await Task.detached(priority: .userInitiated)", PATCH)

if __name__ == "__main__":
    unittest.main()
