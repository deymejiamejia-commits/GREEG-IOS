import Foundation

/// In-memory directory-size cache invalidated by directory modification time.
enum CleanerMeasureCache {
    struct Usage {
        let cacheBytes: Int64
        let temporaryBytes: Int64
        let removableItemCount: Int
    }

    private struct Entry {
        let bytes: Int64
        let files: Int
        let directoryMTime: Date
    }

    private final class Storage: @unchecked Sendable {
        let lock = NSLock()
        var entries: [String: Entry] = [:]
    }

    private static let storage = Storage()

    static func directoryMTime(atPath path: String) -> Date? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              let date = attributes[.modificationDate] as? Date else { return nil }
        return date
    }

    static func cachedUsage(containerPath: String, relativePath: String) -> Usage? {
        let target = URL(fileURLWithPath: containerPath)
            .appendingPathComponent(relativePath, isDirectory: true)
        guard let mtime = directoryMTime(atPath: target.path) else { return nil }
        let key = cacheKey(containerPath: containerPath, relativePath: relativePath)
        storage.lock.lock()
        defer { storage.lock.unlock() }
        guard let entry = storage.entries[key], entry.directoryMTime == mtime else {
            storage.entries[key] = nil
            return nil
        }
        return Usage(
            cacheBytes: relativePath == "Library/Caches" ? entry.bytes : 0,
            temporaryBytes: relativePath == "tmp" ? entry.bytes : 0,
            removableItemCount: entry.files
        )
    }

    static func store(
        containerPath: String,
        relativePath: String,
        bytes: Int64,
        files: Int,
        directoryMTime: Date
    ) {
        let key = cacheKey(containerPath: containerPath, relativePath: relativePath)
        storage.lock.lock()
        storage.entries[key] = Entry(
            bytes: max(0, bytes),
            files: max(0, files),
            directoryMTime: directoryMTime
        )
        storage.lock.unlock()
    }

    private static func cacheKey(containerPath: String, relativePath: String) -> String {
        URL(fileURLWithPath: containerPath).standardizedFileURL.path + "|" + relativePath
    }
}

/// Safety boundary: this cleaner may only inspect or remove this app's own
/// disposable directories. It does not authorize access to other app containers.
enum CleanerSafetyPolicy {
    struct PlannedTarget {
        let containerRoot: String
        let relativePath: String
        let absolutePath: String

        static func build(containerRoot: String, relativePath: String) -> PlannedTarget? {
            let root = URL(fileURLWithPath: containerRoot).resolvingSymlinksInPath().standardizedFileURL.path
            guard CleanerSafetyPolicy.isOwnApplicationContainer(root),
                  ["Library/Caches", "tmp"].contains(relativePath) else { return nil }
            let target = URL(fileURLWithPath: root)
                .appendingPathComponent(relativePath, isDirectory: true)
                .standardizedFileURL.path
            guard target.hasPrefix(root + "/") else { return nil }
            return PlannedTarget(
                containerRoot: root,
                relativePath: relativePath,
                absolutePath: target
            )
        }
    }

    enum Decision {
        case allowed
        case rejected(String)
    }

    static func isOwnApplicationContainer(_ path: String) -> Bool {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
            == URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().standardizedFileURL.path
    }

    static func checkTarget(_ target: PlannedTarget, snapshot: Any?) -> Decision {
        _ = snapshot
        guard isOwnApplicationContainer(target.containerRoot),
              ["Library/Caches", "tmp"].contains(target.relativePath),
              target.absolutePath.hasPrefix(target.containerRoot + "/") else {
            return .rejected("outside the app's own disposable directories")
        }
        return .allowed
    }
}
