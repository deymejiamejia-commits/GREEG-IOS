"""Regression checks ensuring the removed Sky Mod resolver stays absent."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
SERVICE = (ROOT / "ThreeOneOSFive/DRTBundledPatchService.swift").read_text(encoding="utf-8")


class RemovedSkyTargetResolutionTests(unittest.TestCase):
    def test_sky_target_resolution_was_removed_from_the_private_patch_service(self):
        self.assertNotIn("packageWithResolvedSkyTarget", SERVICE)
        self.assertNotIn("resolveSkyTarget", SERVICE)
        self.assertNotIn("skySlot", SERVICE)
        self.assertNotIn("sky_nexus", SERVICE)
        self.assertNotIn("SKY_MIA", SERVICE)
        self.assertNotIn("SKY_SCARFACE", SERVICE)
        self.assertNotIn("SKY_NEXUS", SERVICE)


if __name__ == "__main__":
    unittest.main()
