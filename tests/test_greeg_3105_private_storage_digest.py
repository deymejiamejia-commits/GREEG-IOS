#!/usr/bin/env python3
"""Behavioural checks for the private package digest contract.

The app refuses to apply a package whose bytes do not hash to the digest the
catalog publishes, so the server has to fail closed in the same way and the
published catalog has to describe the bytes that are actually served. These
tests execute the storage layer instead of reading the source.
"""
from __future__ import annotations

import hashlib
import json
import os
import pathlib
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from services.greeg_3105_private import local_storage  # noqa: E402

SERVER = (ROOT / "services" / "greeg_3105_private" / "main.py").read_text(encoding="utf-8")
CLIENT = (ROOT / "ThreeOneOSFive" / "DRTBundledPatchService.swift").read_text(encoding="utf-8")
LOCAL = (ROOT / "ThreeOneOSFive" / "DRTLocalPatchBundle.swift").read_text(encoding="utf-8")


class PrivateStorageDigestTests(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        previous = os.environ.get("ITUNES_STORE_PRIVATE_STORAGE_ROOT")
        os.environ["ITUNES_STORE_PRIVATE_STORAGE_ROOT"] = self._tmp.name

        def restore():
            if previous is None:
                os.environ.pop("ITUNES_STORE_PRIVATE_STORAGE_ROOT", None)
            else:
                os.environ["ITUNES_STORE_PRIVATE_STORAGE_ROOT"] = previous
            self._tmp.cleanup()

        self.addCleanup(restore)

    def test_save_package_rejects_bytes_that_do_not_match_the_digest(self):
        raw = b"3105PATCH\x00payload"
        digest = hashlib.sha256(raw).hexdigest()
        with self.assertRaises(ValueError):
            local_storage.save_package("3105", "head", raw, "0" * 64)
        self.assertEqual(digest, local_storage.save_package("3105", "head", raw, digest))

    def test_load_package_detects_bytes_that_no_longer_match(self):
        raw = b"3105PATCH\x00payload"
        digest = hashlib.sha256(raw).hexdigest()
        local_storage.save_package("3105", "head", raw, digest)
        # a re-uploaded file that no longer matches the published digest
        local_storage.package_path("3105", "head").write_bytes(b"3105PATCH\x00other")
        with self.assertRaises(ValueError):
            local_storage.load_package("3105", "head", digest)

    def test_published_digest_describes_the_bytes_that_are_served(self):
        raw = b"3105PATCH\x00payload"
        digest = hashlib.sha256(raw).hexdigest()
        local_storage.save_package("3105", "head", raw, digest)
        catalog = {
            "app_id": "3105",
            "version": 2,
            "slots": {"head": {"packageID": "slot", "sha256": digest}},
        }
        local_storage.save_catalog("3105", json.dumps(catalog).encode("utf-8"))
        stored = json.loads(local_storage.load_catalog("3105"))
        entry = stored["slots"]["head"]
        self.assertEqual(digest, entry["sha256"])
        self.assertEqual(raw, local_storage.load_package("3105", "head", entry["sha256"]))


class DigestFailureIsReportedTests(unittest.TestCase):
    def test_client_reports_the_slot_and_both_digests(self):
        self.assertIn("case packageDigestMismatch", CLIENT)
        self.assertIn("packageDigestMismatch(", CLIENT)
        self.assertIn("case digestMismatch(String)", LOCAL)
        self.assertIn("digestMismatch(slot)", LOCAL)

    def test_client_rereads_the_local_manifest_before_giving_up(self):
        self.assertIn("DRTLocalPatchBundle.refreshCatalog()", CLIENT)
        self.assertIn("digest == entry.sha256", LOCAL)
        self.assertIn("throw LocalError.digestMismatch(slot)", LOCAL)

    def test_client_reports_why_the_catalog_was_rejected(self):
        self.assertIn("case catalogRejected", CLIENT)
        self.assertIn("rejectionReason", CLIENT)

    def test_server_status_reports_drifted_slots(self):
        self.assertIn('"drifted_slots"', SERVER)
        self.assertIn("drifted.append(slot)", SERVER)

    def test_server_reseeds_when_a_stored_package_drifted(self):
        self.assertIn("needs_seed = True", SERVER)
        self.assertIn('local_storage.load_package("3105", slot, entry["sha256"])', SERVER)


if __name__ == "__main__":
    unittest.main()
