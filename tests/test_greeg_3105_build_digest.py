#!/usr/bin/env python3
"""Checks for the canonical build digest.

The digest published by the build has to be exactly the value the app
computes on the device, otherwise the server refuses the released build.
The Mach-O reader of the script is therefore verified here with a synthetic
binary, and the canonical form is pinned.
"""
from __future__ import annotations

import hashlib
import importlib.util
import pathlib
import struct
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]


def load_script():
    spec = importlib.util.spec_from_file_location(
        "app_build_digest", ROOT / "scripts" / "app_build_digest.py")
    module = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(module)
    return module


def synthetic_macho(payload: bytes) -> bytes:
    """A 64 bit Mach-O with a single __TEXT segment holding the payload."""
    header = struct.pack("<IiiIIIII", 0xFEEDFACF, 0x0100000C, 0, 2, 1, 72, 0, 0)
    file_offset = len(header) + 72
    segment = (
        struct.pack("<II", 0x19, 72)
        + b"__TEXT".ljust(16, b"\x00")
        + struct.pack("<QQQQ", 0, len(payload), file_offset, len(payload))
        + struct.pack("<iiII", 7, 5, 0, 0)
    )
    return header + segment + payload


class BuildDigestTests(unittest.TestCase):
    def setUp(self):
        self.script = load_script()

    def test_reader_hashes_the_text_segment(self):
        payload = b"instructions of the app" * 8
        with tempfile.TemporaryDirectory() as tmp:
            binary = pathlib.Path(tmp) / "3105"
            binary.write_bytes(synthetic_macho(payload))
            digest = self.script.text_segment_digest(binary)
        self.assertEqual(digest, hashlib.sha256(payload).hexdigest())

    def test_reader_rejects_a_file_that_is_not_a_macho(self):
        with tempfile.TemporaryDirectory() as tmp:
            binary = pathlib.Path(tmp) / "3105"
            binary.write_bytes(b"not a mach-o file")
            self.assertIsNone(self.script.text_segment_digest(binary))

    def test_canonical_digest_covers_the_executable_and_the_plist(self):
        payload = b"code" * 32
        with tempfile.TemporaryDirectory() as tmp:
            app = pathlib.Path(tmp) / "3105.app"
            app.mkdir()
            (app / "3105").write_bytes(synthetic_macho(payload))
            (app / "Info.plist").write_bytes(b"<plist/>")
            digest = self.script.canonical_digest(app)
            expected = "".join(sorted([
                "3105\n%s\n" % hashlib.sha256(payload).hexdigest(),
                "Info.plist\n%s\n" % hashlib.sha256(b"<plist/>").hexdigest(),
            ]))
        self.assertEqual(digest, hashlib.sha256(expected.encode("utf-8")).hexdigest())

    def test_canonical_digest_ignores_files_that_are_not_code(self):
        with tempfile.TemporaryDirectory() as tmp:
            app = pathlib.Path(tmp) / "3105.app"
            app.mkdir()
            (app / "3105").write_bytes(synthetic_macho(b"code"))
            (app / "Info.plist").write_bytes(b"<plist/>")
            (app / "PkgInfo").write_bytes(b"APPL")
            first = self.script.canonical_digest(app)
            (app / "PkgInfo").write_bytes(b"APPLxxxx")
            second = self.script.canonical_digest(app)
        self.assertEqual(first, second)


if __name__ == "__main__":
    unittest.main()
