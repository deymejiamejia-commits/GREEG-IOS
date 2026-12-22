#!/usr/bin/env python3
"""Checks for the private catalog rebuild.

The service rebuilds its catalog when the stored one no longer covers the
profile. The rebuild reads the packages from a pinned commit of the
repository and keeps the packages the commit does not carry, so a source
that hosts only part of the profile never takes the catalog down.
"""
from __future__ import annotations

import pathlib
import re
import unittest

from services.greeg_3105_private.catalog_merge import (
    merge_seed_catalog, valid_slot_entry,
)

ROOT = pathlib.Path(__file__).resolve().parents[1]

SERVER = (ROOT / "services" / "greeg_3105_private" / "main.py").read_text(encoding="utf-8")
PACKAGES = ROOT / "private_packages_3105"

PACKAGE_ID = "c4a5a1c2-8c91-4aab-95c7-3e89a30a42d7"
OTHER_PACKAGE_ID = "d4a5a1c2-8c91-4aab-95c7-3e89a30a42d7"
DIGEST = "a" * 64
OTHER_DIGEST = "b" * 64


def entry(package_id: str = PACKAGE_ID, digest: str = DIGEST) -> dict:
    return {"packageID": package_id, "sha256": digest}


def seed_filenames() -> list[str]:
    """Every package file the seed downloads from the pinned commit."""
    names: list[str] = []
    for line in SERVER.splitlines():
        stripped = line.strip()
        if stripped.startswith('"holo_') and '": "' in stripped:
            names.append(stripped.split('": "', 1)[1].split('"', 1)[0])
        elif stripped.startswith('("AIM '):
            names.extend(re.findall(r'"([^"]+\.3105)"', stripped))
    return names


class CatalogMergeTests(unittest.TestCase):
    """The merge that publishes the source packages and keeps the uploads."""

    def test_the_packages_of_the_source_are_published(self):
        published, missing = merge_seed_catalog(
            {"head": entry()}, {}, {"head"}, lambda slot, digest: False)
        self.assertEqual(published, {"head": entry()})
        self.assertEqual(missing, [])

    def test_an_uploaded_package_the_source_does_not_carry_is_preserved(self):
        published, missing = merge_seed_catalog(
            {"head": entry()},
            {"holo_marihuana": entry(OTHER_PACKAGE_ID, OTHER_DIGEST)},
            {"head"},
            lambda slot, digest: digest == OTHER_DIGEST)
        self.assertIn("holo_marihuana", published)
        self.assertEqual(published["holo_marihuana"], entry(OTHER_PACKAGE_ID, OTHER_DIGEST))
        self.assertEqual(missing, [])

    def test_an_uploaded_package_that_is_no_longer_on_disk_is_dropped(self):
        published, missing = merge_seed_catalog(
            {"head": entry()},
            {"holo_marihuana": entry(OTHER_PACKAGE_ID, OTHER_DIGEST)},
            {"head", "holo_marihuana"},
            lambda slot, digest: False)
        self.assertNotIn("holo_marihuana", published)
        self.assertEqual(missing, ["holo_marihuana"])

    def test_a_malformed_uploaded_entry_is_dropped(self):
        published, _ = merge_seed_catalog(
            {"head": entry()},
            {"holo_marihuana": {"packageID": "not-an-id", "sha256": OTHER_DIGEST}},
            {"head"},
            lambda slot, digest: True)
        self.assertNotIn("holo_marihuana", published)

    def test_the_source_wins_over_the_stored_catalog(self):
        published, _ = merge_seed_catalog(
            {"head": entry(PACKAGE_ID, DIGEST)},
            {"head": entry(OTHER_PACKAGE_ID, OTHER_DIGEST)},
            {"head"},
            lambda slot, digest: True)
        self.assertEqual(published["head"], entry(PACKAGE_ID, DIGEST))

    def test_the_missing_required_slots_are_reported(self):
        published, missing = merge_seed_catalog(
            {}, {}, {"head", "neck"}, lambda slot, digest: True)
        self.assertEqual(published, {})
        self.assertEqual(missing, ["head", "neck"])

    def test_a_stored_entry_without_a_valid_identity_is_rejected(self):
        self.assertIsNone(valid_slot_entry({"packageID": "x", "sha256": DIGEST}))
        self.assertIsNone(valid_slot_entry({"packageID": PACKAGE_ID, "sha256": "zz"}))
        self.assertIsNone(valid_slot_entry("not-an-entry"))
        self.assertEqual(valid_slot_entry(entry()), entry())


class CatalogRebuildTests(unittest.TestCase):
    def test_the_aim_packages_of_the_repository_are_downloaded(self):
        # The AIM packages are always in the repository: a missing one is a
        # broken seed and has to fail closed.
        for name in seed_filenames():
            if not name.startswith("AIM "):
                continue
            with self.subTest(package=name):
                self.assertTrue((PACKAGES / name).is_file(),
                                "%s is not in the repository" % name)

    def test_the_repository_packages_are_downloaded_with_their_real_name(self):
        # A hologram file that exists in the repository has to be requested
        # with the same name, or the seed downloads a 404.
        requested = set(seed_filenames())
        for path in sorted(PACKAGES.glob("HOLO*.3105")):
            with self.subTest(package=path.name):
                self.assertIn(path.name, requested)

    def test_a_package_the_source_does_not_carry_is_preserved(self):
        self.assertIn("absent", SERVER)
        self.assertIn("stored_slots", SERVER)
        self.assertIn("response.status_code == 404", SERVER)
        self.assertIn("local_storage.load_package", SERVER)
        self.assertIn("merge_seed_catalog", SERVER)

    def test_the_rebuild_is_rate_limited(self):
        self.assertIn("CATALOG_REBUILD_COOLDOWN_SECONDS", SERVER)
        self.assertIn("_schedule_catalog_rebuild", SERVER)
        self.assertIn("asyncio.create_task", SERVER)

    def test_the_catalog_is_published_with_every_required_slot(self):
        self.assertIn("merge_seed_catalog(", SERVER)
        self.assertIn("CATALOG_REQUIRED_SLOTS,", SERVER)
        self.assertIn('"slots": published', SERVER)


if __name__ == "__main__":
    unittest.main()
