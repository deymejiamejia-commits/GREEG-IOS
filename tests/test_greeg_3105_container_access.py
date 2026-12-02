"""Regression tests for activating the target app sandbox before using its path."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
STORE = (ROOT / "ThreeOneOSFive/helpers/ContainerStore.swift").read_text(encoding="utf-8")


class ContainerAccessTests(unittest.TestCase):
    def test_mcm_sandbox_lease_is_activated_before_launchservices_fallback(self):
        resolver = STORE.split("static func resolveAppContainerPath(bundleID: String)", 1)[1].split(
            "static func resolveAppContainerPathByMetadataScan", 1
        )[0]
        self.assertLess(
            resolver.index("MCMActivateContainerPath(2, bundleID, false, &lookupError)"),
            resolver.index("installedAppInfo()")
        )
        self.assertIn("path del catálogo de LaunchServices NO concede acceso", resolver)

    def test_launchservices_path_is_only_a_fallback_on_ios26_with_later_grant(self):
        resolver = STORE.split("static func resolveAppContainerPath(bundleID: String)", 1)[1].split(
            "static func resolveAppContainerPathByMetadataScan", 1
        )[0]
        fallback = resolver.split("if shouldUseBadQuery", 1)[1]
        self.assertIn('catalog[bundleID]?["container"]', fallback)
        self.assertIn("isApplicationContainerPath(path)", fallback)
        self.assertIn("FileManager.default.fileExists(atPath: path)", fallback)


    def test_mcm_never_returns_a_container_without_a_successful_sandbox_activation(self):
        bridge = (ROOT / "ThreeOneOSFive/exploit/mcm_bridge.m").read_text(encoding="utf-8")
        activation = bridge.split("NSString *MCMActivateContainerPath", 1)[1].split(
            "int64_t MCMActivateContainer", 1
        )[0]
        self.assertIn("if (![lease activate:&detail])", activation)
        self.assertLess(
            activation.index("if (![lease activate:&detail])"),
            activation.index("int descriptor = open(")
        )

    def test_failed_mcm_lookup_does_not_return_ungranted_catalog_path_on_older_ios(self):
        resolver = STORE.split("static func resolveAppContainerPath(bundleID: String)", 1)[1].split(
            "static func resolveAppContainerPathByMetadataScan", 1
        )[0]
        self.assertIn("if shouldUseBadQuery", resolver)
        self.assertIn("return nil", resolver)


if __name__ == "__main__":
    unittest.main()
