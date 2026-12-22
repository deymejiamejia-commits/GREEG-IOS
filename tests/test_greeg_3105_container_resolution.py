#!/usr/bin/env python3
"""The container lookup has to work on every backend, not only on worse_query.

The LaunchServices lookup that maps a bundle identifier to its data container
does not use worse_query at all. It used to sit behind FFWorseQueryPrepare(),
which only succeeds on the builds where worse_query runs, so every hotd0g
build (iOS 16, 18.7.2+, 27.3 beta 2 and later, 27.4) skipped it and ended up
with no container to patch. The gate is caught here instead of in a device
that reports "No se pudo identificar el contenedor autorizado".
"""
from __future__ import annotations

import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]

BACKSLASH = chr(92)
BROKEN_INTERPOLATION = BACKSLASH + BACKSLASH + "("
NEWLINE = chr(10)

# The two copies the build actually compiles: the standalone access backend
# and the Xcode target. The stale ThreeOneOSFive/FFWorseQuery.m is not one of
# them.
FACADE_HEADERS = [
    ROOT / "FFWorseQuery.h",
    ROOT / "ThreeOneOSFive" / "exploit" / "FFWorseQuery.h",
]
FACADE_SOURCES = [
    ROOT / "FFWorseQuery.m",
    ROOT / "ThreeOneOSFive" / "exploit" / "FFWorseQuery.m",
]

STORE = (ROOT / "ThreeOneOSFive" / "helpers" / "ContainerStore.swift").read_text(encoding="utf-8")
SERVICE = (ROOT / "ThreeOneOSFive" / "DRTBundledPatchService.swift").read_text(encoding="utf-8")

SCAN_ROOTS = ["ThreeOneOSFive", "kexploit", "vendor"]


def source_files():
    files = []
    for name in SCAN_ROOTS:
        base = ROOT / name
        if not base.exists():
            continue
        for path in base.rglob("*"):
            if path.suffix not in (".swift", ".m", ".h", ".mm", ".c"):
                continue
            if "build" in path.parts or "DerivedData" in path.parts:
                continue
            files.append(path)
    return files


def function_body(text, signature):
    """The source of one function, up to its closing brace."""
    start = text.find(signature)
    if start < 0:
        raise AssertionError("the source does not define " + signature)
    end = text.find(NEWLINE + "}" + NEWLINE, start)
    if end < 0:
        raise AssertionError("the source does not close " + signature)
    return text[start:end]


class ContainerCandidateTests(unittest.TestCase):
    def test_both_facade_copies_expose_the_candidate(self):
        for header in FACADE_HEADERS:
            self.assertIn("FFAppContainerCandidate", header.read_text(encoding="utf-8"))
        for source in FACADE_SOURCES:
            body = source.read_text(encoding="utf-8")
            self.assertIn("NSString *FFAppContainerCandidate(NSString *identifier)", body)

    def test_the_candidate_is_not_gated_behind_worse_query(self):
        """This is the regression: the gate is what broke the hotd0g builds."""
        for source in FACADE_SOURCES:
            body = source.read_text(encoding="utf-8")
            candidate = function_body(
                body, "NSString *FFAppContainerCandidate(NSString *identifier)"
            )
            self.assertNotIn(
                "FFWorseQueryPrepare()",
                candidate,
                "%s gates the LaunchServices lookup behind worse_query" % source.name,
            )

    def test_the_candidate_still_validates_the_container_shape(self):
        for source in FACADE_SOURCES:
            body = source.read_text(encoding="utf-8")
            candidate = function_body(
                body, "NSString *FFAppContainerCandidate(NSString *identifier)"
            )
            self.assertIn("/private/var/mobile/Containers/Data/Application", candidate)
            self.assertIn("initWithUUIDString:path.lastPathComponent", candidate)

    def test_the_worse_query_entry_point_keeps_its_own_gate(self):
        for source in FACADE_SOURCES:
            body = source.read_text(encoding="utf-8")
            gated = function_body(
                body, "NSString *FFWorseQueryDataContainerCandidate(NSString *identifier)"
            )
            self.assertIn("FFWorseQueryPrepare()", gated)
            self.assertIn("FFAppContainerCandidate(identifier)", gated)

    def test_the_resolver_uses_the_backend_independent_candidate(self):
        resolver = function_body(
            STORE, "static func resolveAppContainerPath(bundleID: String)"
        )
        self.assertIn("FFAppContainerCandidate(bundleID)", resolver)
        self.assertNotIn("FFWorseQueryDataContainerCandidate", resolver)


class MetadataScanTests(unittest.TestCase):
    def test_the_scan_holds_a_grant_while_it_reads(self):
        scan = function_body(
            STORE, "static func resolveAppContainerPathByMetadataScan(bundleID: String)"
        )
        self.assertIn("withContainerTraversalGrant(path: appDataRoot)", scan)
        self.assertIn("readContainerMetadataWithGrant(containerPath: dir)", scan)

    def test_the_traversal_grant_is_released_after_the_scan(self):
        helper = function_body(
            STORE,
            "static func withContainerTraversalGrant<T>(path: String, _ body: () -> T) -> T",
        )
        self.assertIn("defer { SandboxAccess.release(handle) }", helper)

    def test_the_scan_reads_the_metadata_with_its_own_grant_as_a_fallback(self):
        helper = function_body(
            STORE,
            "private static func readContainerMetadataWithGrant(containerPath: String) -> ContainerMetadata?",
        )
        self.assertIn("ContainerStore.readContainerMetadata(containerPath: containerPath)", helper)
        self.assertIn("withContainerTraversalGrant(path: containerPath)", helper)


class ErrorMessageTests(unittest.TestCase):
    def test_the_container_errors_interpolate_the_bundle_identifier(self):
        errors = function_body(SERVICE, "enum DRTContainerAccessError: LocalizedError")
        self.assertNotIn(BROKEN_INTERPOLATION, errors)
        self.assertIn("(" + BACKSLASH + "(bundleID))", errors)

    def test_the_container_errors_name_the_backend_that_failed(self):
        errors = function_body(SERVICE, "enum DRTContainerAccessError: LocalizedError")
        self.assertIn("SandboxAccess.backend", errors)
        self.assertIn("FFHotd0gFailureReason()", errors)

    def test_the_digest_message_is_readable(self):
        self.assertNotIn("cambio.ron archivos", SERVICE)
        self.assertIn("El catálogo cambió o el paquete se re-sembró", SERVICE)

    def test_no_source_keeps_a_broken_interpolation(self):
        offenders = []
        for path in source_files():
            text = path.read_text(encoding="utf-8", errors="replace")
            if BROKEN_INTERPOLATION in text:
                offenders.append(str(path.relative_to(ROOT)))
        self.assertEqual([], offenders)


if __name__ == "__main__":
    unittest.main()
