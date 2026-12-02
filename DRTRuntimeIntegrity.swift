import CryptoKit
import Darwin
import Foundation
import MachO

/// Release-only runtime checks for sensitive patch operations.
/// This is a risk signal, not proof that a device is compromised.
enum DRTRuntimeIntegrity {
    static let indicators = ["frida", "fridagadget", "cycript", "lldb", "flexloader"]

    static func loadedImagePaths() -> [String] {
        (0..<_dyld_image_count()).compactMap { index in
            guard let name = _dyld_get_image_name(index) else { return nil }
            return String(cString: name).lowercased()
        }
    }

    static func isBeingTraced() -> Bool {
        var processInfo = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, u_int(mib.count), &processInfo, &size, nil, 0) == 0 else {
            return false
        }
        return (processInfo.kp_proc.p_flag & P_TRACED) != 0
    }

    static func detectedIndicators(imagePaths: [String]? = nil) -> [String] {
        let paths = imagePaths ?? loadedImagePaths()
        return indicators.filter { indicator in paths.contains { $0.contains(indicator) } }
    }

    /// Debug builds remain usable under Xcode. Release builds deny the
    /// sensitive operation rather than forcibly terminating the application.
    static var isAcceptableForSensitiveOperation: Bool {
        #if DEBUG
        return true
        #else
        return !isBeingTraced() && detectedIndicators().isEmpty
        #endif
    }
}

enum DRTRuntimeIntegrityError: Error {
    case instrumentationDetected
}

/// P-256 software signing key stored in the app-private Application Support directory.
/// This implementation uses only an app-private software key file.
enum DRTSoftwareDeviceKey {
    // Opaque filename only; the private key is generated locally and never bundled.
    private static let keyFileName = "a.bin"

    static func storageURL(fileName: String) throws -> URL {
        let root = try FileManager.default.url(for: .applicationSupportDirectory,
            in: .userDomainMask, appropriateFor: nil, create: true)
        let directory = root.appendingPathComponent("DRTAttestation", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: directory.path)
        var directoryValues = URLResourceValues()
        directoryValues.isExcludedFromBackup = true
        try? directory.setResourceValues(directoryValues)
        return directory.appendingPathComponent(fileName, isDirectory: false)
    }

    static func hasUsablePrivateKey() throws -> Bool {
        let url = try storageURL(fileName: keyFileName)
        guard let data = try? Data(contentsOf: url) else { return false }
        return (try? P256.Signing.PrivateKey(rawRepresentation: data)) != nil
    }

    private static func privateKey() throws -> P256.Signing.PrivateKey {
        let url = try storageURL(fileName: keyFileName)
        if let data = try? Data(contentsOf: url),
           let key = try? P256.Signing.PrivateKey(rawRepresentation: data) {
            return key
        }
        let key = P256.Signing.PrivateKey()
        do {
            try key.rawRepresentation.write(to: url, options: [.atomic])
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: url.path)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
        } catch {
            throw KeyError.persistence(error.localizedDescription)
        }
        return key
    }

    static func publicKeyData(reason: String) throws -> Data {
        try privateKey().publicKey.x963Representation
    }

    static func sign(_ challenge: Data, reason: String) throws -> Data {
        try privateKey().signature(for: challenge).rawRepresentation
    }

    static func rotate() throws {
        let url = try storageURL(fileName: keyFileName)
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as NSError where error.code == NSFileNoSuchFileError {
            return
        } catch {
            throw KeyError.persistence(error.localizedDescription)
        }
    }

    enum KeyError: Error {
        case persistence(String)
    }
}

extension DRTSoftwareDeviceKey.KeyError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case let .persistence(message):
            return "No se pudo guardar la clave local de atestación: " + message
        }
    }
}
