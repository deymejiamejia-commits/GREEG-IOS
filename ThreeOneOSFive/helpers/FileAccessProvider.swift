import Foundation
import Darwin

/// Diagnóstico de versión: nunca concede permisos de acceso.
struct IOSBuildInfo {
    let version: OperatingSystemVersion
    let build: String

    static func current() -> IOSBuildInfo {
        var size = 0
        let status = sysctlbyname("kern.osversion", nil, &size, nil, 0)
        var build = "unknown"
        if status == 0 && size > 0 && size < 256 {
            var bytes = [CChar](repeating: 0, count: size)
            if sysctlbyname("kern.osversion", &bytes, &size, nil, 0) == 0 {
                build = String(cString: bytes)
            }
        }
        return IOSBuildInfo(version: ProcessInfo.processInfo.operatingSystemVersion, build: build)
    }

    var description: String {
        let versionString = "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        let label: String
        switch build {
        case "24B156": label = "27.2.1 (referencia de diagnóstico)"
        case "24C5037i": label = "27.3 beta (referencia de diagnóstico)"
        default: label = "compilación no catalogada"
        }
        return "iOS \(versionString), build \(build): \(label)"
    }
}

enum FileAccessLocation {
    case documents(String)
    case applicationSupport(String)
    case caches(String)
    case appGroup(identifier: String, relativePath: String)
    case bundled(name: String, extensionName: String)
}

enum FileAccessError: Error, LocalizedError {
    case unavailableContainer
    case invalidRelativePath
    case resourceMissing
    case readDenied
    case writeDenied
    case readFailure(String)
    case writeFailure(String)

    var errorDescription: String? {
        switch self {
        case .unavailableContainer: return "No existe un contenedor propio o App Group autorizado."
        case .invalidRelativePath: return "Ruta relativa inválida o fuera del contenedor permitido."
        case .resourceMissing: return "No se encontró el recurso."
        case .readDenied: return "Sin permisos de lectura."
        case .writeDenied: return "Sin permisos de escritura."
        case .readFailure(let detail): return "Falló la lectura: \(detail)"
        case .writeFailure(let detail): return "Falló la escritura: \(detail)"
        }
    }
}

struct FileAccessInspection {
    let canRead: Bool
    let canWrite: Bool
    let exists: Bool
}

protocol FileAccessProvider {
    func resolve(_ location: FileAccessLocation) throws -> URL
    func inspect(_ location: FileAccessLocation) throws -> FileAccessInspection
    func read(_ location: FileAccessLocation) throws -> Data
    func write(_ data: Data, to location: FileAccessLocation) throws
}

/// Limita todas las operaciones a recursos del bundle, contenedor de esta app
/// y App Groups que iOS realmente conceda a la firma instalada.
struct LocalSandboxFileAccessProvider: FileAccessProvider {
    private let files = FileManager.default

    private func within(_ relativePath: String, root: URL) throws -> URL {
        let pieces = relativePath.split(separator: "/", omittingEmptySubsequences: false)
        guard !relativePath.hasPrefix("/"),
              !pieces.contains(where: { $0 == ".." || $0 == "." || $0.isEmpty }) else {
            throw FileAccessError.invalidRelativePath
        }
        let base = root.standardizedFileURL.resolvingSymlinksInPath()
        let proposed = base.appendingPathComponent(relativePath).standardizedFileURL
        let resolved = proposed.resolvingSymlinksInPath()
        guard resolved.path.hasPrefix(base.path + "/") else {
            throw FileAccessError.invalidRelativePath
        }
        return proposed
    }

    func resolve(_ location: FileAccessLocation) throws -> URL {
        switch location {
        case .documents(let path):
            return try within(path, root: files.urls(for: .documentDirectory, in: .userDomainMask)[0])
        case .applicationSupport(let path):
            return try within(path, root: files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
        case .caches(let path):
            return try within(path, root: files.urls(for: .cachesDirectory, in: .userDomainMask)[0])
        case .appGroup(let identifier, let path):
            guard identifier.hasPrefix("group."),
                  let root = files.containerURL(forSecurityApplicationGroupIdentifier: identifier)
            else { throw FileAccessError.unavailableContainer }
            return try within(path, root: root)
        case .bundled(let name, let ext):
            guard let url = Bundle.main.url(forResource: name, withExtension: ext) else {
                throw FileAccessError.resourceMissing
            }
            return url
        }
    }

    func inspect(_ location: FileAccessLocation) throws -> FileAccessInspection {
        let url = try resolve(location)
        let exists = files.fileExists(atPath: url.path)
        return FileAccessInspection(
            canRead: exists && files.isReadableFile(atPath: url.path),
            canWrite: !(location.isBundleResource) && (exists
                ? files.isWritableFile(atPath: url.path)
                : files.isWritableFile(atPath: url.deletingLastPathComponent().path)),
            exists: exists
        )
    }

    func read(_ location: FileAccessLocation) throws -> Data {
        let url = try resolve(location)
        guard files.fileExists(atPath: url.path) else { throw FileAccessError.resourceMissing }
        guard files.isReadableFile(atPath: url.path) else { throw FileAccessError.readDenied }
        do { return try Data(contentsOf: url) }
        catch { throw FileAccessError.readFailure(error.localizedDescription) }
    }

    func write(_ data: Data, to location: FileAccessLocation) throws {
        guard !location.isBundleResource else { throw FileAccessError.writeDenied }
        let url = try resolve(location)
        let parent = url.deletingLastPathComponent()
        do {
            try files.createDirectory(at: parent, withIntermediateDirectories: true)
            // Revalidar después de crear directorios, por posibles enlaces simbólicos.
            let checked = try resolve(location)
            guard files.isWritableFile(atPath: parent.path) else { throw FileAccessError.writeDenied }
            try data.write(to: checked, options: .atomic)
        } catch let error as FileAccessError { throw error }
        catch { throw FileAccessError.writeFailure(error.localizedDescription) }
    }
}

private extension FileAccessLocation {
    var isBundleResource: Bool {
        if case .bundled = self { return true }
        return false
    }
}

/// Punto de inyección para mocks o resolvers autorizados. No se usa para
/// localizar ni modificar contenedores de aplicaciones ajenas.
final class FileAccessController {
    private(set) var provider: any FileAccessProvider

    init(provider: any FileAccessProvider = LocalSandboxFileAccessProvider()) {
        self.provider = provider
    }

    func configure(provider: any FileAccessProvider) {
        self.provider = provider
    }

    func diagnostic(for location: FileAccessLocation) -> String {
        if let legacy = provider as? LegacyQueryAdapter {
            return legacy.diagnostic(for: location)
        }
        let build = IOSBuildInfo.current().description
        do {
            let url = try provider.resolve(location)
            let inspection = try provider.inspect(location)
            return "\(build) | RESOLVE OK | \(url.lastPathComponent) | read=\(inspection.canRead) write=\(inspection.canWrite) exists=\(inspection.exists)"
        } catch let error as FileAccessError {
            return "\(build) | FILE ACCESS ERROR | \(error.localizedDescription)"
        } catch {
            return "\(build) | UNEXPECTED ERROR | \(error.localizedDescription)"
        }
    }

    /// Placeholder: un cliente puede inyectar un FileAccessProvider para
    /// contenedores propios, App Groups autorizados o pruebas unitarias.
    /// No ampliar esta interfaz para acceder a otras apps sin autorización.
}
