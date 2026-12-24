"""Regression tests for normal container validation and useful preflight diagnostics."""
from pathlib import Path
import json
import unittest

ROOT = Path(__file__).resolve().parents[1]
STORE = (ROOT / "ThreeOneOSFive/helpers/ContainerStore.swift").read_text(encoding="utf-8")
SERVICE = (ROOT / "ThreeOneOSFive/DRTBundledPatchService.swift").read_text(encoding="utf-8")
LOCAL = (ROOT / "ThreeOneOSFive/DRTLocalPatchBundle.swift").read_text(encoding="utf-8")
DEVICE = (ROOT / "ThreeOneOSFive/helpers/DevicePatchService.swift").read_text(encoding="utf-8")


class ContainerAccessTests(unittest.TestCase):
    def test_resolver_rejects_noncanonical_bundle_identifiers(self):
        resolver = STORE.split("static func resolveAppContainerPath(bundleID: String)", 1)[1].split(
            "static func resolveAppContainerPathByMetadataScan", 1
        )[0]
        self.assertIn("PatchPathValidator.canonicalBundleIdentifier(bundleID)", resolver)

    def test_launchservices_and_mcm_results_are_validated_as_app_data_paths(self):
        resolver = STORE.split("static func resolveAppContainerPath(bundleID: String)", 1)[1].split(
            "static func resolveAppContainerPathByMetadataScan", 1
        )[0]
        self.assertIn("launchServicesSnapshot()", resolver)
        self.assertIn("isApplicationContainerPath(mapped)", resolver)
        self.assertIn("MCMActivateContainerPath(2, bundleID, false, &lookupError)", resolver)
        self.assertIn("isApplicationContainerPath(path)", resolver)

    def test_preflight_reports_specific_container_and_permission_errors(self):
        self.assertIn("case containerNotResolved(String)", SERVICE)
        self.assertIn("case accessGrantDenied(String)", SERVICE)
        self.assertIn('issues.append("\\(label): " + error.localizedDescription)', SERVICE)

    def test_activation_refreshes_render_catalog_before_checking_option_availability(self):
        coordinator = SERVICE.split("enum DRTCombinedPatchCoordinator", 1)[1]
        refresh = coordinator.index("refreshCatalogNow()")
        availability = coordinator.index("DRTPrivatePatchMetadata.isEnabled")
        self.assertLess(refresh, availability)
        self.assertIn("DRTLocalPatchBundle.refreshCatalog()", SERVICE)

    def test_activation_target_path_is_read_from_the_local_manifest(self):
        preflight = SERVICE.split("fileprivate static func preflightTarget", 1)[1].split(
            "private static func bundledPackage", 1
        )[0]
        package_loader = SERVICE.split("private static func bundledPackage", 1)[1].split(
            "\n}", 1
        )[0]
        self.assertIn("bundledPackage(slot, refreshCatalog: false)", preflight)
        self.assertIn("DRTLocalPatchBundle.package(for: slot)", package_loader)
        self.assertIn("project.rules.first", package_loader)
        # The game route is data, never code: it lives in the local manifest.
        self.assertNotIn("Documents/contentcache/", SERVICE)
        manifest = json.loads(
            (ROOT / "ITUNES273Patches" / "catalog.json").read_text(encoding="utf-8")
        )
        self.assertTrue(manifest["slots"])
        for slot, entry in manifest["slots"].items():
            self.assertTrue(entry["relativePath"])
            self.assertTrue(entry["bundleID"])
            self.assertTrue(entry["file"])

    def test_device_service_releases_root_grants_through_the_selected_access_backend(self):
        self.assertIn("SandboxAccess.release(grant)", DEVICE)
        self.assertNotIn("bad_query_release(grant)", DEVICE)

    def test_modern_container_resolution_and_grant_fail_closed_with_specific_errors(self):
        self.assertIn("DRTContainerAccessError.containerNotResolved(bundleID)", DEVICE)
        self.assertIn("DRTContainerAccessError.accessGrantDenied(bundleID)", DEVICE)
        self.assertIn("case .badQuery, .worseQuery, .hotd0g:", DEVICE)
        self.assertIn("case .unsupported:", DEVICE)

    def test_device_service_keeps_successful_root_grants_for_the_full_transaction(self):
        self.assertIn("var accessGrants: [Int64] = []", DEVICE)
        self.assertIn("defer {", DEVICE)
        self.assertIn("for grant in accessGrants { SandboxAccess.release(grant) }", DEVICE)
        self.assertIn("case .badQuery, .worseQuery, .hotd0g:", DEVICE)
        self.assertIn("guard grant >= 0 else", DEVICE)
        self.assertIn("accessGrants.append(grant)", DEVICE)
        self.assertNotIn("if grant >= 0 { accessGrants.append(grant) }", DEVICE)
        self.assertNotIn("grant < 0", DEVICE)


    def test_activation_preflight_does_not_require_a_preexisting_package_cache(self):
        preflight = SERVICE.split("fileprivate static func preflightTarget", 1)[1].split(
            "private static func bundledPackage", 1
        )[0]
        # The payload travels inside the bundle: the preflight never depends
        # on a cache created in another session.
        self.assertIn("bundledPackage(slot, refreshCatalog: false)", preflight)
        self.assertNotIn("cachedShortcutPackage", preflight)
        self.assertNotIn("cacheOnly", preflight)

    def test_preflight_surfaces_the_real_error_instead_of_claiming_container_failure(self):
        self.assertIn('issues.append("\\(label): " + error.localizedDescription)', SERVICE)
        self.assertIn('log("patch: preflight failed for', SERVICE)

if __name__ == "__main__":
    unittest.main()
