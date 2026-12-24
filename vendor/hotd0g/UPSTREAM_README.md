# hotd0g

Upstream: https://github.com/lostfnm/hotd0g (commit in UPSTREAM_COMMIT).

hotd0g is a sandbox escape for iOS 15.0 - 27.3 (RC) by Simon Munch (lostfnm),
GPL-3.0-or-later. The sources are bundled unmodified.

This copy exists for the client build, which compiles the access backends
from the repository root. The Xcode app target uses
ThreeOneOSFive/Hotd0gShim.m instead.

The version gate lives in FFHotd0gPolicy.h, generated from version-matrix.json.
