#import "FFHotd0g.h"
#import "FFWorseQuery.h"
#import "FFHotd0gPolicy.h"
#import "vendor/hotd0g/Hotd0gShim.h"
#import <sys/sysctl.h>

// The hotd0g primitive returns sandbox-extension tokens. They are consumed
// inside the shim and released with sandbox_extension_release, exactly like
// the worse_query handles.
extern int sandbox_extension_release(int64_t handle);

static NSString *FFH0GFailure;
static int64_t FFH0GLastHandle = -1;

static void FFH0GReadBuild(char *buffer, size_t size) {
    if (!buffer || size == 0) return;
    buffer[0] = 0;
    sysctlbyname("kern.osversion", buffer, &size, NULL, 0);
    buffer[size - 1] = 0;
}

BOOL FFHotd0gSupported(void) {
    NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
    char build[128] = {0};
    FFH0GReadBuild(build, sizeof(build));
    return FFHotd0gVersionSupportedWithPolicy(v.majorVersion, v.minorVersion,
                                              v.patchVersion, build,
                                              FFWorseQueryAllowUnverifiedVersions());
}

BOOL FFHotd0gNeedsCarrier(void) {
    NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
    return FFHotd0gRequiresCarrier(v.majorVersion, v.minorVersion, v.patchVersion);
}

BOOL FFHotd0gCarrierReady(void) {
    // The carrier is the iCloud Drive domain of the device. It is asked of
    // the shim, which builds the bookmark of that domain: the photos and the
    // inode routes need it, and it can exist without the provider daemon.
    // The reason is recorded, because a missing carrier is the reason why
    // those routes cannot run and the message has to say it.
    NSDictionary *carrier = hd_carrier();
    if (![carrier[@"ok"] boolValue]) {
        FFH0GFailure = carrier[@"detail"] ?: @"the iCloud Drive carrier is not available";
    }
    return [carrier[@"ok"] boolValue];
}

BOOL FFHotd0gHasSandboxAccess(void) {
    return FFH0GLastHandle >= 0;
}

static int64_t FFH0GHandle(NSDictionary *result) {
    int64_t handle = [result[@"handle"] longLongValue];
    if (handle < 0) {
        FFH0GFailure = result[@"error"] ?: @"hotd0g returned no sandbox extension handle";
        return -1;
    }
    FFH0GLastHandle = handle;
    FFH0GFailure = nil;
    return handle;
}

int64_t FFHotd0gGrantPath(NSString *path, BOOL allowMissing) {
    if (path.length == 0) return -1;
    if (!FFHotd0gSupported()) {
        FFH0GFailure = @"hotd0g is not enabled for this iOS build";
        return -1;
    }

    NSString *clean = path;
    if ([clean hasSuffix:@"/"] && clean.length > 1) {
        clean = [clean substringToIndex:clean.length - 1];
    }

    // Route 1: direct bookmark resolution through siriactionsd. It needs no
    // carrier, so it is the primary route and the only one that works on
    // iOS 15, 16 and 17.
    NSDictionary *direct = hd_grant(clean);
    if ([direct[@"ok"] boolValue]) {
        return FFH0GHandle(direct);
    }

    // Route 2: PhotosFileProvider traversal, for containers and media. It
    // needs a carrier bookmark, so it only helps where the direct route is
    // blocked (iOS 18 and iOS 27).
    NSDictionary *photos = hd_photos_grant(clean);
    if ([photos[@"ok"] boolValue]) {
        return FFH0GHandle(photos);
    }

    // Route 3: LocalStorage by inode, for Library paths.
    NSDictionary *byInode = hd_fid_grant(clean);
    if ([byInode[@"ok"] boolValue]) {
        return FFH0GHandle(byInode);
    }

    // Every route's reason, not just the first one. The direct route is the
    // one that usually times out, so on its own it hides what the other two
    // had to say about the same grant.
    NSMutableArray *failures = [NSMutableArray array];
    if ([direct[@"error"] length]) {
        [failures addObject:[NSString stringWithFormat:@"direct: %@", direct[@"error"]]];
    }
    if ([photos[@"error"] length]) {
        [failures addObject:[NSString stringWithFormat:@"photos: %@", photos[@"error"]]];
    }
    // The inode route reports its reason in "detail", not in "error".
    NSString *inodeReason = byInode[@"error"] ?: byInode[@"detail"];
    if ([inodeReason length]) {
        [failures addObject:[NSString stringWithFormat:@"inode: %@", inodeReason]];
    }
    NSString *reason = failures.count ? [failures componentsJoinedByString:@"; "] : nil;
    FFH0GFailure = reason.length ? reason : @"hotd0g could not obtain a sandbox extension";
    if (FFH0GFailure.length > 320) {
        FFH0GFailure = [[FFH0GFailure substringToIndex:320] stringByAppendingString:@"..."];
    }
    if ([FFH0GFailure containsString:@"harness control did not reply"] ||
        [FFH0GFailure containsString:@"the provider daemon is not answering"]) {
        FFH0GFailure = [FFH0GFailure stringByAppendingString:
            @" (the daemon did not answer: reopen the app and activate again)"];
    }
    if ([FFH0GFailure containsString:@"carrier"]) {
        FFH0GFailure = [FFH0GFailure stringByAppendingString:
            @" (the carrier needs iCloud Drive enabled with one file synced, and the direct route has to answer first)"];
    }
    return -1;
}

void FFHotd0gRelease(int64_t handle) {
    if (handle < 0) return;
    if (handle == FFH0GLastHandle) FFH0GLastHandle = -1;
    sandbox_extension_release(handle);
}

NSString *FFHotd0gStatusText(void) {
    if (!FFHotd0gSupported()) return @"HOTD0G UNSUPPORTED IOS/BUILD";
    if (FFHotd0gNeedsCarrier() && !FFHotd0gCarrierReady()) {
        return @"HOTD0G NEEDS ICLOUD DRIVE CARRIER";
    }
    if (FFH0GFailure.length) return @"HOTD0G FAILED";
    return FFH0GLastHandle >= 0 ? @"HOTD0G GRANTS ACTIVE" : @"HOTD0G READY TO QUERY";
}

/// The state of the carrier as the last attempt left it. Safe to call from
/// the interface: FFHotd0gCarrierReady can block on the provider daemon.
BOOL FFHotd0gCarrierCached(void) {
    return hd_carrier_cached();
}

/// The status text built from what is already known, without probing.
NSString *FFHotd0gStatusTextCached(void) {
    if (FFHotd0gNeedsCarrier() && !FFHotd0gCarrierCached()) {
        return @"HOTD0G NEEDS ICLOUD DRIVE CARRIER";
    }
    if (FFH0GFailure.length) return @"HOTD0G FAILED";
    return FFH0GLastHandle >= 0 ? @"HOTD0G GRANTS ACTIVE" : @"HOTD0G READY TO QUERY";
}

NSString * _Nullable FFHotd0gFailureReason(void) {
    return FFH0GFailure;
}
