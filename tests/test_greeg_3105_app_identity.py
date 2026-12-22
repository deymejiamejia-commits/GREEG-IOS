#!/usr/bin/env python3
"""The name of the app in the pipeline is the name of the app in the project.

The pipeline checks the display name and the bundle name of the built app
before it packages it. When the app is renamed, the check has to follow,
otherwise the build stops with an error that says nothing.
"""
from __future__ import annotations

import pathlib
import plistlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]

WORKFLOW = (ROOT / ".github" / "workflows" / "build-3105-ipa.yml").read_text(encoding="utf-8")
INFO_PLIST = plistlib.loads((ROOT / "ThreeOneOSFive" / "Info.plist").read_bytes())

DISPLAY_NAME = re.compile(r'test "\$DISPLAY_NAME" = "([^"]+)"')
BUNDLE_NAME = re.compile(r'case "\$BUNDLE_NAME" in ([^)]*)\)')


class AppIdentityTests(unittest.TestCase):
    def test_the_pipeline_requires_the_display_name_of_the_project(self):
        match = DISPLAY_NAME.search(WORKFLOW)
        self.assertIsNotNone(match, "the pipeline does not check the display name")
        self.assertEqual(match.group(1), INFO_PLIST["CFBundleDisplayName"])

    def test_the_pipeline_accepts_the_bundle_name_of_the_project(self):
        match = BUNDLE_NAME.search(WORKFLOW)
        self.assertIsNotNone(match, "the pipeline does not check the bundle name")
        accepted = set(re.findall(r'"([^"]+)"|(\w+)', match.group(1)))
        names = {value for pair in accepted for value in pair if value}
        self.assertIn(INFO_PLIST["CFBundleName"], names)


if __name__ == "__main__":
    unittest.main()
