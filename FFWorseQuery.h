#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

BOOL FFWorseQuerySupported(void);
// Opt-in switch for versions upstream has not verified. Off by default.
BOOL FFWorseQueryAllowUnverifiedVersions(void);
// Resolves a real, provisioned App Group. This is not proof of target access.
BOOL FFWorseQueryPrepare(void);
// Handles are owned by this module and retained for the lifetime of the process.
int64_t FFWorseQueryGrantPath(NSString *path, BOOL allowMissing);
BOOL FFWorseQueryHasSandboxAccess(void);
NSString *FFWorseQueryStatusText(void);
NSString *FFWorseQueryFailureReason(void);
// Backend-independent container lookup: it maps a bundle identifier to its
// data container through LaunchServices, without needing worse_query. It works
// on every backend, including the hotd0g builds where worse_query is patched
// out. Callers must verify the container's identity.
NSString * _Nullable FFAppContainerCandidate(NSString *identifier);
// LaunchServices candidate only; callers must verify the container's identity.
NSString * _Nullable FFWorseQueryDataContainerCandidate(NSString *identifier);

NS_ASSUME_NONNULL_END
