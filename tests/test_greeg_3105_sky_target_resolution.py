"""Regression checks for protected Free Fire sky-mod target discovery."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
SERVICE = (ROOT / "ThreeOneOSFive/DRTBundledPatchService.swift").read_text(encoding="utf-8")


class SkyTargetResolutionTests(unittest.TestCase):
    def test_sky_target_is_discovered_under_contentcache_not_one_hardcoded_path(self):
        resolver = SERVICE.split("private static func packageWithResolvedSkyTarget", 1)[1].split(
            "private static func encryptedVaultData", 1
        )[0]
        self.assertIn('relativePath: "Documents/contentcache"', resolver)
        self.assertIn('caseInsensitiveCompare("optionalmapponyres")', resolver)
        self.assertNotIn('joined(separator: "/")', resolver)

    def test_only_regular_non_symlink_sky_files_are_accepted(self):
        resolver = SERVICE.split("private static func packageWithResolvedSkyTarget", 1)[1].split(
            "private static func encryptedVaultData", 1
        )[0]
        self.assertIn(".isRegularFileKey", resolver)
        self.assertIn(".isSymbolicLinkKey", resolver)
        self.assertIn("values?.isSymbolicLink == true", resolver)
        self.assertIn("values?.isRegularFile == true", resolver)
        self.assertIn('let expectedSkyFilename = "optionalmap_pony.aDRiwWZdw34CHQQbXGPW1cF1SDk~3D"', resolver)
        self.assertIn("candidate.lastPathComponent == expectedSkyFilename", resolver)
        self.assertNotIn("filenamePrefix", resolver)

    def test_target_must_be_unique_or_match_packaged_filename_and_stay_contained(self):
        resolver = SERVICE.split("private static func packageWithResolvedSkyTarget", 1)[1].split(
            "private static func encryptedVaultData", 1
        )[0]
        self.assertIn("regularCandidates.count == 1", resolver)
        self.assertIn("No usar el nombre empaquetado", resolver)
        self.assertIn("canonicalRelativePath(relativePath)", resolver)
        self.assertIn("resolveContainedTargetURL(", resolver)

    def test_scan_is_bounded_and_fails_closed(self):
        resolver = SERVICE.split("private static func packageWithResolvedSkyTarget", 1)[1].split(
            "private static func encryptedVaultData", 1
        )[0]
        self.assertIn("inspected <= 20_000", resolver)
        self.assertIn("guard !scanLimitExceeded", resolver)


if __name__ == "__main__":
    unittest.main()
