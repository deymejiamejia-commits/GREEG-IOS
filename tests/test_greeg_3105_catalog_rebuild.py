#!/usr/bin/env python3
"""Checks for the private catalog rebuild.

The service rebuilds its catalog when the stored one no longer covers the
profile. The rebuild reads the packages from a pinned commit of the
repository and keeps the packages the commit does not carry, so a source
that hosts only part of the profile never takes the catalog down.

The rebuild also has to keep the metadata of the catalog: the client only
lists an option when the catalog carries its name and its category.
"""
from __future__ import annotations

import pathlib
import re
import subprocess
import unittest

from services.greeg_3105_private.catalog_merge import (
    merge_seed_catalog, slot_metadata, valid_slot_entry,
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
        self.assertEqual(published["head"]["packageID"], PACKAGE_ID)
        self.assertEqual(published["head"]["sha256"], DIGEST)
        self.assertEqual(missing, [])

    def test_an_uploaded_package_the_source_does_not_carry_is_preserved(self):
        published, missing = merge_seed_catalog(
            {"head": entry()},
            {"holo_marihuana": entry(OTHER_PACKAGE_ID, OTHER_DIGEST)},
            {"head"},
            lambda slot, digest: digest == OTHER_DIGEST)
        self.assertIn("holo_marihuana", published)
        self.assertEqual(published["holo_marihuana"]["packageID"], OTHER_PACKAGE_ID)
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
        self.assertEqual(published["head"]["packageID"], PACKAGE_ID)
        self.assertEqual(published["head"]["sha256"], DIGEST)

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

    def test_the_metadata_of_the_stored_catalog_is_kept(self):
        # The client only lists an option when the catalog carries its name
        # and its category, so a rebuild cannot drop them.
        published, _ = merge_seed_catalog(
            {"holo_electrico": entry()},
            {"holo_electrico": dict(entry(), displayName="HOLO ELECTRICO",
                                   category="hologram", generation=3)},
            {"holo_electrico"},
            lambda slot, digest: False)
        self.assertEqual(published["holo_electrico"]["displayName"], "HOLO ELECTRICO")
        self.assertEqual(published["holo_electrico"]["category"], "hologram")
        self.assertEqual(published["holo_electrico"]["generation"], 3)

    def test_an_option_without_metadata_gets_the_name_of_the_server(self):
        published, _ = merge_seed_catalog(
            {"holo_electrico": entry()}, {}, {"holo_electrico"},
            lambda slot, digest: False)
        self.assertEqual(published["holo_electrico"]["displayName"], "HOLO ELECTRICO")
        self.assertEqual(published["holo_electrico"]["category"], "hologram")

    def test_every_published_option_is_listable_by_the_client(self):
        published, _ = merge_seed_catalog(
            {"head": entry(), "holo_electrico": entry()}, {}, set(),
            lambda slot, digest: False)
        for slot, value in published.items():
            with self.subTest(slot=slot):
                self.assertIn(value.get("category"), ("control", "hologram"))
                self.assertTrue(value.get("displayName"))

    def test_the_source_publishes_the_file_it_came_from(self):
        published, _ = merge_seed_catalog(
            {"holo_electrico": entry()}, {}, set(),
            lambda slot, digest: False,
            {"holo_electrico": {"source_filename": "HOLO ELECTRICO.3105",
                                "size_bytes": 1652410}})
        self.assertEqual(published["holo_electrico"]["source_filename"],
                         "HOLO ELECTRICO.3105")
        self.assertEqual(published["holo_electrico"]["size_bytes"], 1652410)

    def test_the_metadata_of_a_slot_never_carries_the_identity(self):
        metadata = slot_metadata("head", {"head": dict(entry(), displayName="AIM CABEZA")})
        self.assertNotIn("packageID", metadata)
        self.assertNotIn("sha256", metadata)
        self.assertEqual(metadata["displayName"], "AIM CABEZA")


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
        seeded = sorted(list(PACKAGES.glob("HOLO*.3105")) + list(PACKAGES.glob("AIM *.3105")))
        for path in seeded:
            with self.subTest(package=path.name):
                self.assertIn(path.name, requested)

    def test_every_package_the_seed_requests_is_in_the_repository(self):
        # A file that the seed asks for and the repository does not have is
        # a 404: the option would fall back to the copy on the disk.
        for name in seed_filenames():
            with self.subTest(package=name):
                self.assertTrue((PACKAGES / name).is_file(),
                                "%s is not in the repository" % name)

    def test_every_hologram_of_the_profile_is_in_the_repository(self):
        # The seed publishes the profile from the repository. A hologram that
        # is not committed has to be uploaded to the service by hand.
        for name in ("HOLO RELIEVE.3105", "HOLO NEBLUSA.3105", "HOLO TOCINO.3105",
                     "HOLO MARIHUANA.3105", "HOLO FANTASMA.3105",
                     "HOLO ELECTRICO.3105"):
            with self.subTest(package=name):
                self.assertTrue((PACKAGES / name).is_file(),
                                "%s is not in the repository" % name)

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

    def test_the_pinned_commit_carries_every_package(self):
        # The seed reads the packages from one commit. A package that the
        # commit does not carry is a 404 in the middle of the rebuild.
        match = re.search(r'SEED_SOURCE_COMMIT = "([0-9a-f]{40})"', SERVER)
        self.assertIsNotNone(match, "the seed does not pin a source commit")
        commit = match.group(1)
        names = seed_filenames()
        probe = subprocess.run(
            ["git", "cat-file", "-e", f"{commit}:private_packages_3105"],
            cwd=ROOT, capture_output=True)
        if probe.returncode != 0:
            self.skipTest("the pinned commit is not in this checkout")
        for name in names:
            with self.subTest(package=name):
                result = subprocess.run(
                    ["git", "cat-file", "-e",
                     f"{commit}:private_packages_3105/{name}"],
                    cwd=ROOT, capture_output=True)
                self.assertEqual(result.returncode, 0,
                                 "%s is not in the pinned commit" % name)

    def test_the_upload_goes_to_the_service_the_app_reads(self):
        script = (ROOT / "scripts" / "upload_itunes_private_packages.py").read_text(
            encoding="utf-8")
        self.assertIn("https://catalgo-de-itunes.onrender.com", script)
        self.assertNotIn("https://itunes-store-private-api.onrender.com", script)


if __name__ == "__main__":
    unittest.main()
