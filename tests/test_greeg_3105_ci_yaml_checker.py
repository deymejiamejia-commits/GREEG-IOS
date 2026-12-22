#!/usr/bin/env python3
"""Checks for the CI pipeline validator.

The pipelines build the app on macOS, where the system Python of Codemagic
and the interpreter installed by GitHub Actions have no YAML package. The
validator therefore reads the YAML with the strict reader of the repository.
That reader has to agree with a real YAML parser and has to reject the
documents that break a pipeline before the runner does.

The validator also checks that every test the pipeline asks for exists: a
pipeline that runs a test that was deleted stops the runner with an empty
test run and no explanation.
"""
from __future__ import annotations

import os
import pathlib
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

from ci_yaml_reader import YamlSubsetError, load_yaml  # noqa: E402
import check_ci_yaml  # noqa: E402

CHECKER = ROOT / "tools" / "check_ci_yaml.py"
PIPELINES = ["codemagic.yaml", ".github/workflows/build-3105-ipa.yml"]


class CiYamlCheckerTests(unittest.TestCase):
    def test_pipelines_are_valid(self):
        result = subprocess.run(
            [sys.executable, str(CHECKER)], capture_output=True, text=True, cwd=str(ROOT))
        self.assertEqual(result.returncode, 0,
                         (result.stdout + result.stderr)[-800:])
        self.assertIn("both CI pipelines are valid", result.stdout)

    def test_checker_does_not_need_a_yaml_package(self):
        # The macOS runners have no PyYAML: the checker must work without it.
        with tempfile.TemporaryDirectory() as tmp:
            (pathlib.Path(tmp) / "yaml.py").write_text(
                "raise ImportError('No module named yaml')\n", encoding="utf-8")
            env = dict(os.environ)
            env["PYTHONPATH"] = tmp + os.pathsep + env.get("PYTHONPATH", "")
            result = subprocess.run(
                [sys.executable, str(CHECKER)], capture_output=True, text=True,
                cwd=str(ROOT), env=env)
        self.assertEqual(result.returncode, 0,
                         (result.stdout + result.stderr)[-800:])
        self.assertNotIn("No module named yaml", result.stderr)

    def test_reader_matches_pyyaml_when_it_is_available(self):
        try:
            import yaml
        except ImportError:  # pragma: no cover - depends on the machine
            self.skipTest("PyYAML is not installed on this machine")
        for rel in PIPELINES:
            text = (ROOT / rel).read_text(encoding="utf-8")
            mine = check_ci_yaml.script_blocks(load_yaml(text))
            theirs = check_ci_yaml.script_blocks(yaml.safe_load(text))
            self.assertTrue(mine, "%s must expose shell blocks" % rel)
            self.assertEqual(mine, theirs, "%s differs from the YAML parser" % rel)

    def test_reader_rejects_broken_documents(self):
        broken = {
            "tab indentation": "a:\n\tb: 1\n",
            "duplicate key": "a: 1\na: 2\n",
            "unexpected indentation": "a:\n  b: 1\n   c: 2\n",
            "unterminated quote": 'a: "sin cerrar\n',
            "unterminated flow sequence": "a: [1, 2\n",
            "flow mapping": "a: {b: 1}\n",
        }
        for name, text in broken.items():
            with self.subTest(case=name):
                with self.assertRaises(YamlSubsetError):
                    load_yaml(text)

    def test_reader_accepts_the_supported_subset(self):
        valid = {
            "mapping": "a: 1\nb: dos\n",
            "sequence": "a:\n  - 1\n  - 2\n",
            "literal block": "a: |\n  x\n  y\nb: 2\n",
            "flow sequence": 'a: ["x", "y"]\n',
            "nested": "a:\n  b:\n    - x\n    - y\n",
            "sequence of mappings": "a:\n  - name: x\n    run: |\n      echo ok\n",
        }
        for name, text in valid.items():
            with self.subTest(case=name):
                load_yaml(text)

    def test_broken_shell_block_is_reported(self):
        pipeline = (
            "workflows:\n  build:\n    steps:\n      - name: broken\n"
            "        script: |\n"
            "          if [ 1 = 1 ]\n"
            "          echo unterminated\n"
        )
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "broken.yaml"
            path.write_text(pipeline, encoding="utf-8")
            result = subprocess.run(
                [sys.executable, str(CHECKER), str(path)],
                capture_output=True, text=True, cwd=str(ROOT))
        self.assertEqual(result.returncode, 1)
        self.assertIn("FAIL", result.stdout)

    def test_broken_pipeline_is_reported(self):
        pipeline = "workflows:\n  build:\n    steps:\n      - name: broken\n        script: |\n          echo ok\n       bad_indent: 1\n"
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "broken.yaml"
            path.write_text(pipeline, encoding="utf-8")
            result = subprocess.run(
                [sys.executable, str(CHECKER), str(path)],
                capture_output=True, text=True, cwd=str(ROOT))
        self.assertEqual(result.returncode, 1)
        self.assertIn("invalid YAML", result.stdout)

    def test_a_test_that_the_pipeline_asks_for_has_to_exist(self):
        block = ("python3 -m unittest discover -s tests -p '%s'"
                 % "test_greeg_3105_ci_yaml_checker.py")
        self.assertEqual(check_ci_yaml.missing_tests([block]), [])
        missing = "python3 -m unittest discover -s tests -p '%s'" % "test_that_does_not_exist.py"
        self.assertEqual(check_ci_yaml.missing_tests([missing]),
                         ["test_that_does_not_exist.py"])


if __name__ == "__main__":
    unittest.main()
