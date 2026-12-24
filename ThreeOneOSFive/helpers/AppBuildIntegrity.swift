import Foundation
import CryptoKit

/// Digest of the code that is actually running.
///
/// The server compares this value with the one published for the released
/// build. A patched or repackaged app produces a different digest, so the
/// protected packages are not delivered even when the license key is valid:
/// the key alone never unlocks anything on its own.
///
/// Only the __TEXT segment is hashed. A legitimate re-sign rewrites the code
/// signature, never the instructions, so the digest survives signing.
enum AppBuildIntegrity {

    /// SHA-256 of the __TEXT segment of a Mach-O file, or nil when the file
    /// is not a 64 bit Mach-O.
    static func textSegmentDigest(of url: URL) -> String? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            return nil
        }
        return textSegmentDigest(of: data)
    }

    static func textSegmentDigest(of data: Data) -> String? {
        let bytes = [UInt8](data)
        guard bytes.count > 32 else { return nil }

        func u32(_ offset: Int) -> UInt32? {
            guard offset >= 0, offset + 4 <= bytes.count else { return nil }
            return UInt32(bytes[offset])
                | (UInt32(bytes[offset + 1]) << 8)
                | (UInt32(bytes[offset + 2]) << 16)
                | (UInt32(bytes[offset + 3]) << 24)
        }

        func u64(_ offset: Int) -> UInt64? {
            guard offset >= 0, offset + 8 <= bytes.count else { return nil }
            var value: UInt64 = 0
            for index in 0..<8 {
                value |= UInt64(bytes[offset + index]) << UInt64(index * 8)
            }
            return value
        }

        guard let magic = u32(0), magic == 0xFEEDFACF else { return nil }
        guard let commandCount = u32(16), commandCount > 0, commandCount < 4096 else {
            return nil
        }

        var cursor = 32
        for _ in 0..<commandCount {
            guard let command = u32(cursor), let size = u32(cursor + 4), size >= 8 else {
                return nil
            }
            if command == 0x19 {
                // LC_SEGMENT_64: segname at +8, fileoff at +40, filesize at +48.
                if let fileOffset = u64(cursor + 40), let fileSize = u64(cursor + 48),
                   fileSize > 0 {
                    let name = data.subdata(in: (cursor + 8)..<(cursor + 24))
                    let segment = String(decoding: name, as: UTF8.self)
                        .trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
                    if segment == "__TEXT" {
                        let start = Int(fileOffset)
                        let end = start + Int(fileSize)
                        guard start >= 0, end <= bytes.count, start < end else { return nil }
                        let content = data.subdata(in: start..<end)
                        return SHA256.hash(data: content)
                            .map { String(format: "%02x", $0) }.joined()
                    }
                }
            }
            cursor += Int(size)
        }
        return nil
    }

    /// Canonical digest of the app's own code: the main executable, every
    /// embedded framework, dylib and app extension, and the Info.plist.
    ///
    /// The canonical form is a sorted list of "relative path\n<digest>\n"
    /// entries, hashed as UTF-8. scripts/app_build_digest.py computes the same
    /// value from the built bundle, so the server can compare both.
    static func canonicalDigest() -> String? {
        guard let bundleURL = Bundle.main.bundleURL as URL?,
              let executableURL = Bundle.main.executableURL as URL? else {
            return nil
        }

        var entries: [String] = []
        entries.append(entry(for: executableURL, in: bundleURL))

        // iOS bundles are flat; macOS keeps the same folders under Contents.
        // The rule is the same on both sides of the digest, so the published
        // value and the runtime value always describe the same files.
        for root in [bundleURL, bundleURL.appendingPathComponent("Contents")] {
            for directory in ["Frameworks", "PlugIns"] {
                let base = root.appendingPathComponent(directory)
                guard let contents = try? FileManager.default.contentsOfDirectory(
                    at: base, includingPropertiesForKeys: nil
                ) else { continue }
                for item in contents.sorted(by: { $0.path < $1.path }) {
                    var isDirectory: ObjCBool = false
                    guard FileManager.default.fileExists(
                        atPath: item.path, isDirectory: &isDirectory
                    ) else { continue }
                    if isDirectory.boolValue {
                        let binary = item.appendingPathComponent(item.lastPathComponent)
                        if FileManager.default.fileExists(atPath: binary.path) {
                            entries.append(entry(for: binary, in: bundleURL))
                        } else if let nested = try? FileManager.default.contentsOfDirectory(
                            at: item, includingPropertiesForKeys: nil
                        ) {
                            for child in nested.sorted(by: { $0.path < $1.path }) {
                                entries.append(entry(for: child, in: bundleURL))
                            }
                        }
                    } else {
                        entries.append(entry(for: item, in: bundleURL))
                    }
                }
            }
        }

        if let infoURL = bundleURL.appendingPathComponent("Info.plist") as URL?,
           let infoData = try? Data(contentsOf: infoURL) {
            let digest = SHA256.hash(data: infoData)
                .map { String(format: "%02x", $0) }.joined()
            entries.append("Info.plist\n" + digest + "\n")
        }

        let canonical = entries.sorted().joined()
        return SHA256.hash(data: Data(canonical.utf8))
            .map { String(format: "%02x", $0) }.joined()
    }

    private static func entry(for url: URL, in bundleURL: URL) -> String {
        // Relative to the bundle, without a leading slash, so the CI script
        // computes the same canonical form.
        let relative = url.path.hasPrefix(bundleURL.path)
            ? String(url.path.dropFirst(bundleURL.path.count + 1))
            : url.lastPathComponent
        let digest = textSegmentDigest(of: url) ?? "none"
        return relative + "\n" + digest + "\n"
    }
}
