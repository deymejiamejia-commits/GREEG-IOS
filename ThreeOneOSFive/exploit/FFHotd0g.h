#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// hotd0g access facade.
///
/// hotd0g (lostfnm) is the route where worse_query no longer works: Apple
/// patched it in iOS 27.3 beta 2 (build 24C5049d). It is also the only route
/// on iOS 16 and on iOS 18.7.2+, where the kernel offset table stops.
///
/// The version gate comes from FFHotd0gPolicy.h, which is generated from
/// version-matrix.json. The primitive itself lives in Hotd0gShim.h.

/// YES when this build may use the hotd0g route.
BOOL FFHotd0gSupported(void);

/// YES when this build needs a carrier bookmark for the FileProvider routes
/// (iOS 18 and iOS 27). The carrier is not a component of this app: the shim
/// takes it from the device's iCloud Drive domain.
///
/// The matrix-level rule lives in FFHotd0gPolicy.h as
/// FFHotd0gRequiresCarrier(major, minor, patch); this is the device-level
/// query and must keep a different name.
BOOL FFHotd0gNeedsCarrier(void);

/// YES when a carrier bookmark can actually be obtained. It needs the device
/// to have an iCloud Drive folder (com~apple~CloudDocs), which is the
/// prerequisite the FileProvider routes have on iOS 18 and iOS 27.
BOOL FFHotd0gCarrierReady(void);

/// YES when a hotd0g grant is currently held.
BOOL FFHotd0gHasSandboxAccess(void);

/// Grants access to path and returns a sandbox-extension handle (>= 0).
/// Returns -1 when the grant failed; FFHotd0gFailureReason() explains why.
int64_t FFHotd0gGrantPath(NSString *path, BOOL allowMissing);

/// Releases a handle obtained from FFHotd0gGrantPath.
void FFHotd0gRelease(int64_t handle);

/// Short UI label, for example "HOTD0G READY".
NSString *FFHotd0gStatusText(void);

/// Last failure reason, or nil when the last grant succeeded.
NSString * _Nullable FFHotd0gFailureReason(void);
// Cached, non blocking variants for the interface.
BOOL FFHotd0gCarrierCached(void);
NSString *FFHotd0gStatusTextCached(void);

NS_ASSUME_NONNULL_END
