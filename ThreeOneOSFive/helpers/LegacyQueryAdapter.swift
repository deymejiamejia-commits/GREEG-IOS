import Foundation
import Darwin

/// Estado de una comprobación LOCAL. No representa acceso a otras aplicaciones.
enum NativeAccessStatus: CustomStringConvertible {
    case ready
    case permissionDenied(code: Int32)
    case pathUnavailable(code: Int32)
    case operationFailed(code: Int32)
    case unverified

    var description: String {
        switch self {
        case .ready: return "LOCAL ACCESS VERIFIED"
        case .permissionDenied(let code): return "PERMISSION DENIED (errno \(code))"
        case .pathUnavailable(let code): return "PATH UNAVAILABLE (errno \(code))"
        case .operationFailed(let code): return "FILE OPERATION FAILED (errno \(code))"
        case .unverified: return "LOCAL ACCESS UNVERIFIED"
        }
    }

    static func fromPOSIX(_ code: Int32) -> NativeAccessStatus {
        switch code {
        case EACCES, EPERM: return .permissionDenied(code: code)
        case ENOENT, ENOTDIR: return .pathUnavailable(code: code)
        case 0: return .ready
        default: return .operationFailed(code: code)
        }
    }
}

/// Adaptador para pruebas y compatibilidad de archivos PROPIOS.
/// No llama a bad_query, sandbox_escape ni a APIs privadas del sistema.
final class LegacyQueryAdapter: FileAccessProvider {
    private let backing: any FileAccessProvider

    init(backing: any FileAccessProvider = LocalSandboxFileAccessProvider()) {
        self.backing = backing
    }

    func resolve(_ location: FileAccessLocation) throws -> URL {
        try backing.resolve(location)
    }

    func inspect(_ location: FileAccessLocation) throws -> FileAccessInspection {
        try backing.inspect(location)
    }

    func read(_ location: FileAccessLocation) throws -> Data {
        try backing.read(location)
    }

    func write(_ data: Data, to location: FileAccessLocation) throws {
        try backing.write(data, to: location)
    }

    /// Captura errno INMEDIATAMENTE después de access(2); no reutiliza errno
    /// de una operación anterior. La ruta ya fue validada por el proveedor.
    func status(for location: FileAccessLocation, requireWrite: Bool = false) -> NativeAccessStatus {
        let url: URL
        do {
            url = try resolve(location)
        } catch let error as FileAccessError {
            switch error {
            case .invalidRelativePath: return .operationFailed(code: EINVAL)
            case .unavailableContainer: return .permissionDenied(code: EACCES)
            case .resourceMissing: return .pathUnavailable(code: ENOENT)
            default: return .unverified
            }
        } catch {
            return .unverified
        }

        let mode: Int32 = requireWrite ? W_OK : R_OK
        if access(url.path, mode) == 0 { return .ready }
        let failureCode = errno
        return NativeAccessStatus.fromPOSIX(failureCode)
    }

    func diagnostic(for location: FileAccessLocation, requireWrite: Bool = false) -> String {
        let operation = requireWrite ? "write" : "read"
        return "\(IOSBuildInfo.current().description) | local \(operation): \(status(for: location, requireWrite: requireWrite))"
    }
}
