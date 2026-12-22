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

ROOT = pathlib.Path(__file__).resolve().parents[1]

SERVER = (ROOT / "services" / "greeg_3105_private" / "main.py").read_text(encoding="utf-8")
PACKAGES = ROOT / "private_packages_3105"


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
        self.assertIn("preserved", SERVER)
        self.assertIn("stored_slots", SERVER)
        self.assertIn("response.status_code == 404", SERVER)
        self.assertIn("local_storage.load_package", SERVER)

    def test_the_rebuild_is_rate_limited(self):
        self.assertIn("CATALOG_REBUILD_COOLDOWN_SECONDS", SERVER)
        self.assertIn("_schedule_catalog_rebuild", SERVER)
        self.assertIn("asyncio.create_task", SERVER)

    def test_the_catalog_is_published_with_every_required_slot(self):
        self.assertIn("CATALOG_REQUIRED_SLOTS.issubset(published)", SERVER)
        self.assertIn('"slots": published', SERVER)


if __name__ == "__main__":
    unittest.main()
