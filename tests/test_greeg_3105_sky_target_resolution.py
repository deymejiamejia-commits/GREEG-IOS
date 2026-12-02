"""Regression checks for protected Free Fire sky-mod target discovery."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
SERVICE = (ROOT / "ThreeOneOSFive/DRTBundledPatchService.swift").read_text(encoding="utf-8")


class SkyTargetResolutionTests(unittest.TestCase):
    def test_sky_target_uses_the_confirmed_exact_directory_without_embedding_a_path_marker(self):
        resolver = SERVICE.split("private static func packageWithResolvedSkyTarget", 1)[1].split(
            "private static func encryptedVaultData", 1
        )[0]
        self.assertIn('["Documents", "contentcache", "Optional", "ios", "optionalmapponyres"]', resolver)
        self.assertIn('joined(separator: "/")', resolver)
        self.assertIn("resolveContainedTargetURL(", resolver)

    def test_only_regular_non_symlink_sky_files_are_accepted(self):
        resolver = SERVICE.split("private static func packageWithResolvedSkyTarget", 1)[1].split(
            "private static func encryptedVaultData", 1
        )[0]
        self.assertIn(".isRegularFileKey", resolver)
        self.assertIn(".isSymbolicLinkKey", resolver)
        self.assertIn("values?.isSymbolicLink == true", resolver)
        self.assertIn("values?.isRegularFile == true", resolver)
        self.assertIn('let expectedSkyFilename = "optionalmap_pony.aDRiwWZdw34CHQQbXGPW1cF1SDk~3D"', resolver)
        self.assertIn("appendingPathComponent(expectedSkyFilename, isDirectory: false)", resolver)
        self.assertIn("values?.isRegularFile == true", resolver)
        self.assertNotIn("filenamePrefix", resolver)

    def test_target_must_be_unique_or_match_packaged_filename_and_stay_contained(self):
        resolver = SERVICE.split("private static func packageWithResolvedSkyTarget", 1)[1].split(
            "private static func encryptedVaultData", 1
        )[0]
        self.assertIn("canonicalRelativePath(relativePath)", resolver)
        self.assertIn("standardizedCandidate.hasPrefix(standardizedRoot + \"/\")", resolver)
        self.assertIn("resolveContainedTargetURL(", resolver)

    def test_missing_exact_sky_file_fails_closed(self):
        resolver = SERVICE.split("private static func packageWithResolvedSkyTarget", 1)[1].split(
            "private static func encryptedVaultData", 1
        )[0]
        self.assertIn("guard values?.isRegularFile == true", resolver)
        self.assertIn("values?.isSymbolicLink != true", resolver)
        self.assertIn("throw DRTBundledPatchError.targetMissing", resolver)


if __name__ == "__main__":
    unittest.main()
