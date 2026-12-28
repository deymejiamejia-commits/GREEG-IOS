"""Regression tests for resolving an accessible game container on supported iOS versions."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
STORE = (ROOT / "ThreeOneOSFive/helpers/ContainerStore.swift").read_text(encoding="utf-8")


class ContainerAccessTests(unittest.TestCase):
    def test_accessible_launchservices_container_is_tried_before_mcm(self):
        resolver = STORE.split("static func resolveAppContainerPath(bundleID: String)", 1)[1].split(
            "static func resolveAppContainerPathByMetadataScan", 1
        )[0]
        catalog_lookup = resolver.index("launchServicesSnapshot()?.containerPath(forBundleID: bundleID)")
        mcm_lookup = resolver.index("MCMActivateContainerPath(2, bundleID, false, &lookupError)")
        self.assertLess(catalog_lookup, mcm_lookup)
        self.assertIn("isApplicationContainerPath(path)", resolver)
        self.assertIn("FileManager.default.fileExists(atPath: path)", resolver)

    def test_mcm_fallback_requires_a_valid_accessible_container(self):
        resolver = STORE.split("static func resolveAppContainerPath(bundleID: String)", 1)[1].split(
            "static func resolveAppContainerPathByMetadataScan", 1
        )[0]
        mcm = resolver.split("MCMActivateContainerPath(2, bundleID, false, &lookupError)", 1)[1]
        self.assertIn("isApplicationContainerPath(path)", mcm)
        self.assertIn("FileManager.default.fileExists(atPath: path)", mcm)

    def test_ios26_traversal_fallback_remains_guarded(self):
        resolver = STORE.split("static func resolveAppContainerPath(bundleID: String)", 1)[1].split(
            "static func resolveAppContainerPathByMetadataScan", 1
        )[0]
        self.assertIn("FFWorseQueryDataContainerCandidate", resolver)
        self.assertIn("isApplicationContainerPath(path)", resolver)
        self.assertIn("FileManager.default.fileExists(atPath: path)", resolver)

    def test_mcm_never_returns_a_container_without_successful_sandbox_activation(self):
        bridge = (ROOT / "ThreeOneOSFive/exploit/mcm_bridge.m").read_text(encoding="utf-8")
        activation = bridge.split("NSString *MCMActivateContainerPath", 1)[1].split(
            "int64_t MCMActivateContainer", 1
        )[0]
        self.assertIn("if (![lease activate:&detail])", activation)
        self.assertLess(
            activation.index("if (![lease activate:&detail])"),
            activation.index("int descriptor = open(")
        )


if __name__ == "__main__":
    unittest.main()
