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
HOTD0G_FACADES = [
    ROOT / "FFHotd0g.m",
    ROOT / "ThreeOneOSFive" / "exploit" / "FFHotd0g.m",
]
HOTD0G_SHIMS = [
    ROOT / "vendor" / "hotd0g" / "Hotd0gShim.m",
    ROOT / "ThreeOneOSFive" / "Hotd0gShim.m",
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
        self.assertIn("ContainerStore.readContainerMetadata(containerPath: dir)", scan)

    def test_the_traversal_grant_is_released_after_the_scan(self):
        helper = function_body(
            STORE,
            "static func withContainerTraversalGrant<T>(path: String, _ body: () -> T) -> T",
        )
        self.assertIn("defer { SandboxAccess.release(handle) }", helper)

    def test_the_individual_container_grants_are_bounded(self):
        scan = function_body(
            STORE, "static func resolveAppContainerPathByMetadataScan(bundleID: String)"
        )
        self.assertIn("ContainerStore.readContainerMetadata(containerPath: dir)", scan)
        self.assertIn("individualGrants < maxIndividualContainerGrants", scan)
        self.assertIn("withContainerTraversalGrant(path: dir)", scan)
        self.assertIn("static let maxIndividualContainerGrants = 2", STORE)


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


class Hotd0gResilienceTests(unittest.TestCase):
    def test_the_bookmark_resolve_is_retried_on_a_cold_daemon(self):
        """The provider daemon misses the first window when it is cold."""
        for source in HOTD0G_SHIMS:
            body = source.read_text(encoding="utf-8")
            self.assertIn("for (int attempt = 1; attempt <= 2 && !replied; attempt++)", body)
            self.assertIn("attempt %d of 2", body)
            self.assertIn("NO REPLY after 2 attempts", body)

    def test_the_shim_copies_stay_identical(self):
        bodies = [source.read_text(encoding="utf-8") for source in HOTD0G_SHIMS]
        self.assertEqual(1, len(set(bodies)))

    def test_every_failed_route_is_reported(self):
        """The direct route times out first and hides the other two."""
        for source in HOTD0G_FACADES:
            body = source.read_text(encoding="utf-8")
            self.assertIn("direct: %@", body)
            self.assertIn("photos: %@", body)
            self.assertIn("inode: %@", body)
            self.assertIn("componentsJoinedByString", body)

    def test_a_dead_daemon_drops_the_proxy_instead_of_reusing_it(self):
        """A daemon that restarts leaves a dead proxy: every ask times out."""
        for source in HOTD0G_SHIMS:
            body = source.read_text(encoding="utf-8")
            self.assertIn("if (gConn == conn) { gProxy = nil; gConn = nil; }", body)
            self.assertIn("setInterruptionHandler", body)
            self.assertIn("setInvalidationHandler", body)

    def test_a_timeout_drops_the_proxy_so_the_retry_connects_again(self):
        for source in HOTD0G_SHIMS:
            body = source.read_text(encoding="utf-8")
            self.assertIn("NSTimeInterval window = attempt == 1 ? 8.0 : 15.0;", body)
            self.assertIn("if (gConn == conn) { gProxy = nil; gConn = nil; }", body)
            self.assertIn("NSDictionary *c = hd_connect();", body)

    def test_the_carrier_is_built_from_the_bookmark_before_the_parent_grant(self):
        """The path of the iCloud folder can be visible without any grant."""
        for source in HOTD0G_SHIMS:
            body = source.read_text(encoding="utf-8")
            carrier = body.split("static BOOL FPCarrier(NSData **outBM, NSString **outBlob, NSString **outDomain) {", 1)[1]
            carrier = carrier.split(chr(10) + "}", 1)[0]
            self.assertLess(carrier.index("BookmarkFor("), carrier.index("hd_grant("))
            self.assertIn("granting the parent first", carrier)

    def test_a_folder_the_user_picked_can_be_the_carrier(self):
        """Its bookmark already carries the FileProvider identifier."""
        for source in HOTD0G_SHIMS:
            body = source.read_text(encoding="utf-8")
            self.assertIn("void hd_set_carrier(NSData *bookmark)", body)
            self.assertIn("BOOL hd_has_carrier(void)", body)
            self.assertIn("using the folder the user picked", body)
            carrier = body.split("static BOOL FPCarrier(NSData **outBM, NSString **outBlob, NSString **outDomain) {", 1)[1]
            carrier = carrier.split(chr(10) + "}", 1)[0]
            self.assertIn("gCarrier.length", carrier)

    def test_the_carrier_state_is_reported_to_the_facade(self):
        for source in HOTD0G_SHIMS:
            self.assertIn("NSDictionary *hd_carrier(void)", source.read_text(encoding="utf-8"))
        for source in HOTD0G_FACADES:
            body = source.read_text(encoding="utf-8")
            self.assertIn("hd_carrier()", body)
            self.assertIn("the iCloud Drive carrier is not available", body)

    def test_a_failed_carrier_is_not_cached_for_the_whole_process(self):
        """A cold daemon at startup used to kill the route for good."""
        for source in HOTD0G_SHIMS:
            body = source.read_text(encoding="utf-8")
            carrier = body.split("static BOOL FPCarrier(NSData **outBM, NSString **outBlob, NSString **outDomain) {", 1)[1].split(chr(10) + "}", 1)[0]
            self.assertNotIn("dispatch_once(&once", carrier)
            self.assertIn("now - lastAttempt > 5.0", carrier)
            self.assertIn("CarrierLock()", carrier)

    def test_a_silent_daemon_closes_the_route_instead_of_timeout_again(self):
        """Every grant paid the same timeout: the wait grew by minutes."""
        for source in HOTD0G_SHIMS:
            body = source.read_text(encoding="utf-8")
            self.assertIn("gDirectRouteDownUntil", body)
            self.assertIn("HDDirectRouteCooldown = 20.0", body)
            self.assertIn("the provider daemon is not answering", body)

    def test_the_breaker_is_checked_before_the_connection(self):
        """A silent daemon also fails the control call of a fresh connection."""
        for source in HOTD0G_SHIMS:
            body = source.read_text(encoding="utf-8")
            grant = body.split("NSDictionary *hd_grant(NSString *path)", 1)[1]
            grant = grant.split("NSDictionary *hd_status", 1)[0]
            self.assertLess(grant.index("gDirectRouteDownUntil"),
                            grant.index("hd_connect()"))

    def test_the_inode_route_gives_up_before_the_inode_sweep(self):
        """The sweep costs minutes and the grant needs the carrier anyway."""
        for source in HOTD0G_SHIMS:
            body = source.read_text(encoding="utf-8")
            route = body.split("NSDictionary *hd_fid_grant(", 1)[1].split(chr(10) + "}", 1)[0]
            self.assertIn("FPCarrier(NULL, NULL, NULL)", route)
            self.assertLess(route.index("FPCarrier(NULL"), route.index("BuildInoMap()"))

    def test_the_gated_control_call_is_never_made(self):
        """The control call takes the route down with it.

        getVoiceShortcutsWithCompletion: is gated by com.apple.developer.siri
        and by Apple's own signing, so a sideloaded build is answered with
        4097 and the XPC connection is interrupted, which then breaks
        resolveBookmarkData, the method the grant actually uses. The control
        call must not be made at all.
        """
        for source in HOTD0G_SHIMS:
            body = source.read_text(encoding="utf-8")
            connect = body.split("NSDictionary *hd_connect(void)", 1)[1]
            connect = connect.split("NSDictionary *hd_grant(", 1)[0]
            self.assertNotIn("[gProxy getVoiceShortcuts", connect)
            self.assertNotIn("harness control did not reply", connect)
            self.assertIn("the gated control call is skipped on purpose", connect)

    def test_a_proxy_error_drops_the_connection(self):
        for source in HOTD0G_SHIMS:
            body = source.read_text(encoding="utf-8")
            self.assertIn("the next call has to reconnect instead of reusing it", body)

    def test_the_inode_route_reason_is_reported(self):
        for source in HOTD0G_FACADES:
            body = source.read_text(encoding="utf-8")
            self.assertIn('byInode[@"error"] ?: byInode[@"detail"]', body)

    def test_the_hotd0g_facade_copies_stay_identical(self):
        def normalise(text):
            return chr(10).join(
                line for line in text.splitlines() if not line.startswith("#import")
            )

        bodies = [normalise(source.read_text(encoding="utf-8")) for source in HOTD0G_FACADES]
        self.assertEqual(1, len(set(bodies)))


class PatchProgressTests(unittest.TestCase):
    """A long wait has to say what it is doing instead of looking frozen."""

    def test_the_interface_shows_the_phase_of_the_operation(self):
        ui = (ROOT / "ThreeOneOSFive" / "DRTExternalUI.swift").read_text(encoding="utf-8")
        service = (ROOT / "ThreeOneOSFive" / "DRTBundledPatchService.swift").read_text(encoding="utf-8")
        device = (ROOT / "ThreeOneOSFive" / "helpers" / "DevicePatchService.swift").read_text(encoding="utf-8")
        utils = (ROOT / "ThreeOneOSFive" / "helpers" / "Utils.swift").read_text(encoding="utf-8")
        self.assertIn("final class PatchProgress: ObservableObject", utils)
        self.assertIn("progress.phase", ui)
        self.assertIn("PatchProgress.shared.update(", service)
        self.assertIn("PatchProgress.shared.update(", device)
        self.assertIn("PatchProgress.shared.clear()", ui)


if __name__ == "__main__":
    unittest.main()
