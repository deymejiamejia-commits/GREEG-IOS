import CryptoKit
import Foundation
import UIKit
import SwiftUI

/// Los parches de un mismo grupo comparten un archivo de destino. Mantener
/// una sola opción activa por grupo protege las copias de restauración.
enum DRTBundledPatchGroup: Equatable { case avatar, hologram, sky }

enum DRTBundledPatchSlot: String, CaseIterable {
    case head = "HEAD"
    case neck = "NECK"
    case chest = "CHEST"
    case magic = "MAGIC"
    case drag = "DRAG"
    case pablo = "PABLO"
    case mencho = "MENCHO"
    case neblusa = "NEBLUSA"
    case cuadros = "CUADROS"
    case tocino = "TOCINO"
    case morado = "MORADO"
    case celeste = "CELESTE"
    case mia = "MIA"
    case scarface = "SCARFACE"
    case cartas = "CARTAS"

    var remoteAssetID: String? {
        switch self {
        case .morado: return "patch_morado"
        case .celeste: return "patch_celeste"
        case .pablo: return "patch_pablo"
        case .neblusa: return "patch_neblusa"
        case .cuadros: return "patch_cuadros"
        case .tocino: return "patch_tocino"
        case .mencho: return "not_enabled_mencho"
        default: return nil
        }
    }
    var previewResourceID: String? {
        switch self {
        case .morado: return "preview_morado"
        case .celeste: return "preview_celeste"
        case .pablo: return "preview_pablo"
        case .neblusa: return "preview_neblusa"
        case .cuadros: return "preview_cuadros"
        case .tocino: return "preview_tocino"
        default: return nil
        }
    }

    var assetName: String {
        switch self {
        case .mia, .scarface, .cartas: return "CieloMod\(rawValue.capitalized)"
        default: return "DRTVault\(rawValue.capitalized)"
        }
    }

    var group: DRTBundledPatchGroup {
        switch self {
        case .head, .neck, .chest, .magic, .drag: return .avatar
        case .pablo, .mencho, .neblusa, .cuadros, .tocino, .morado, .celeste: return .hologram
        case .mia, .scarface, .cartas: return .sky
        }
    }

    var packageID: UUID {
        switch self {
        case .head: return UUID(uuidString: "999A6A8D-CDC9-4261-87BB-8D8BC98B5B8D")!
        case .neck: return UUID(uuidString: "9E4CE8DB-9373-45CA-8943-3D68F6E7CBD5")!
        case .chest: return UUID(uuidString: "98CBA4C2-0F07-4009-ADC4-94A86B8E2F48")!
        case .magic: return UUID(uuidString: "BFEA6C04-015F-4800-B692-74017F8B17D0")!
        case .drag: return UUID(uuidString: "0B96A6A5-407C-4C34-88AC-B21ED9CB22CE")!
        case .pablo: return UUID(uuidString: "19BE4484-7071-4C75-BD13-3E77D2D50006")!
        case .mencho: return UUID(uuidString: "5AC4EC34-F59B-490E-B615-1C885A119F86")!
        case .neblusa: return UUID(uuidString: "A6B7BBFF-7A59-4054-9347-80C411AEEC33")!
        case .cuadros: return UUID(uuidString: "FFFF2ED4-00D8-4C05-8BB2-98DEACEBF0E9")!
        case .tocino: return UUID(uuidString: "D240147A-98C5-4EF7-8277-C7295AA8F709")!
        case .morado: return UUID(uuidString: "5AE30DE0-F476-4D55-9768-9C1013BD56DE")!
        case .celeste: return UUID(uuidString: "A54B9EA1-7196-45A2-8887-23617DEDA05B")!
        case .mia: return UUID(uuidString: "0638D8C4-0A6B-4543-A0C4-375619ABD315")!
        case .scarface: return UUID(uuidString: "7DE3A93C-60A1-4E33-9427-E6A98EF4A2C6")!
        case .cartas: return UUID(uuidString: "4901A4EE-7AF5-40BF-9210-499FE683DF4B")!
        }
    }

    var bundledSHA256: String {
        switch self {
        case .head: return "00da0c6314c914b94f870ec99731776c6283bebb0beb0c47ec37fddeb4ed7204"
        case .neck: return "e2527dfceb2ac7e5edfdce1d0e27bece7961555d2a7f4d578d10d26caf68087c"
        case .chest: return "649fb189846e4a47e35c52ac96dec12e8c0649a710c9e582c5db936a1530f160"
        case .magic: return "2d2fdde8465ceb483bba14ac1bfcfcbbaaf173eb87611d68546c2a1e24b78cc0"
        case .drag: return "955e32d69131bd727a87412ed2f1521dfd9fffbf18d84e705f509fed2650ad1d"
        case .pablo: return "89ea297e3556fcbf37e170472a0fd839113de19f3a615d2acfeee8efd7ac62ed"
        case .mencho: return "de2a736b58e77b93d9b005d5b164ac38093fde64837f7a43860cacb63528e3cd"
        case .neblusa: return "57c13e4b9335782089aa702c5925292e6ab5750e8d07f713935bb147469a0416"
        case .cuadros: return "b3df8a3c740835fb2b71efa8eea426299d6a6549a38a460221d36fe34a323a6c"
        case .tocino: return "7ebdf3116399f27905193b4ac5f8975b6a7cb9249986d8a54c43767f00f1cad9"
        case .morado, .celeste: return "" // no se empaqueta localmente
        case .mia: return "0e1cab4dd853b0365e9ecee54b70492e3e7edfd6e7d7af410ea41fade4250d56"
        case .scarface: return "cfe32f2242e9f789ad836eaad763b65f31d1b47a517ba548117a0736d9eec938"
        case .cartas: return "33b150daaf7bf7577298a76bad6802f29625ba9928b68bc6127176b8f8a39afe"
        }
    }
}

enum DRTBundledPatchError: Error {
    case missingFile
    case unexpectedContents
    case changedTarget
    case targetMissing
}

enum DRTBundledPatchService {
    private static let freeFireBundleID = "com.dts.freefireth"
    private static let avatarPath =
        "Documents/contentcache/Compulsory/ios/gameassetbundles/avatar/assetindexer.U6Zffc4YIR3DslNj3cXvYGAqz58~3D"
    // No incluir la ruta completa de hologramas en el ejecutable.
    // El paquete autorizado contiene el destino; comparar hash antes de aplicarlo.
    private static let hologramPathSHA256 =
        "38cb0d63890d12a99a45be66dff18f76771dc9b42860fbfe0c7f70d9013c020d"
    private static let skyPath =
        "Documents/contentcache/Optional/ios/optionalmapponyres/gameassetbundles/optionalmap_pony.aDRiwWZdw34CHQQbXGPW1cF1SDk~3D"
    // Capa de protección para que un ZIP de la IPA no contenga archivos .3105
    // visibles. La clave está en el ejecutable: no sustituye un servidor de
    // licencias ni evita la extracción por ingeniería inversa.
    private static let vaultKey = Data(base64Encoded: "LyCj47IHO2GDEtMIhDi2nDBOHzSrD0+bJkUU5KHysYk=")!

    /// Instala copias en la biblioteca de Parches que trae 3105, sin aplicar
    /// ningún reemplazo a Free Fire al iniciar la app.
    static func ensureInstalled(in group: DRTBundledPatchGroup? = nil) throws {
        if group == nil || group == .hologram {
            purgeLegacyHologramCopies()
        }
        let installedIDs = Set(PatchProjectLibrary.load().map(\.id))
        for slot in DRTBundledPatchSlot.allCases where
            (group == nil || slot.group == group) && slot.remoteAssetID == nil && !installedIDs.contains(slot.packageID) {
            let (data, decoded) = try bundledPackage(slot)
            _ = try PatchProjectLibrary.save(
                data: data,
                projectName: decoded.project.name
            )
        }
    }

    /// Limpia copias antiguas de hologramas en Documents si no están activas.
    /// No elimina copias de restauración ni paquetes con recibo activo.
    static func purgeLegacyHologramCopies() {
        let legacyIDs = Set([
            DRTBundledPatchSlot.pablo, .mencho, .neblusa, .cuadros, .tocino
        ].map(\.packageID))
        for item in PatchProjectLibrary.load() where legacyIDs.contains(item.id) {
            try? PatchProjectLibrary.delete(item)
        }
    }

    static func activeSlot(in group: DRTBundledPatchGroup = .avatar) -> DRTBundledPatchSlot? {
        DRTBundledPatchSlot.allCases.first {
            $0.group == group && DevicePatchService.latestReceipt(projectID: $0.packageID) != nil
        }
    }

    /// Estado confirmado para mostrar en pantalla. Los diarios "prepared"
    /// se conservan para restauración, pero no son una activación exitosa.
    static func confirmedActiveSlot(in group: DRTBundledPatchGroup = .avatar) -> DRTBundledPatchSlot? {
        DRTBundledPatchSlot.allCases.first { slot in
            guard slot.group == group,
                  let receipt = DevicePatchService.confirmedAppliedReceipt(projectID: slot.packageID),
                  let inspection = try? DevicePatchService.inspectRestore(receipt: receipt)
            else { return false }
            return inspection.changedTargets.isEmpty
        }
    }

    /// Devuelve true si quedó aplicado; false si se restauró el original.
    /// La restauración usa la copia de seguridad del motor original 3105.
    static func toggle(_ slot: DRTBundledPatchSlot) throws -> Bool {
        guard slot.remoteAssetID == nil else {
            throw DRTRemoteProtectedResources.ResourceError.notAuthorized
        }
        try ensureInstalled(in: slot.group)
        // No crear un destino nuevo si el recurso original del juego no existe.
        try requireExistingGameTarget(for: slot.group)
        if let previouslyActive = activeSlot(in: slot.group) {
            guard let receipt = DevicePatchService.latestReceipt(projectID: previouslyActive.packageID)
            else { throw DRTBundledPatchError.unexpectedContents }
            let inspection = try DevicePatchService.inspectRestore(receipt: receipt)
            guard inspection.changedTargets.isEmpty else {
                // No sobrescribir cambios posteriores de la app objetivo.
                throw DRTBundledPatchError.changedTarget
            }
            try DevicePatchService.restore(receipt: receipt)
            if previouslyActive == slot { return false }
        }

        let (_, package) = try bundledPackage(slot)
        _ = try DevicePatchService.apply(project: package.project)
        return true
    }

    /// Descarga los paquetes Morado/Celeste bajo licencia. Nunca almacena
    /// sus bytes en la biblioteca local, Documents ni en caches persistentes.
    static func toggleRemote(
        _ slot: DRTBundledPatchSlot, license: String, deviceID: String, appID: String
    ) async throws -> Bool {
        guard let assetID = slot.remoteAssetID, slot.group == .hologram
        else { throw DRTRemoteProtectedResources.ResourceError.notAuthorized }
        // Restaurar puede hacerse sin conexión para no abandonar el juego modificado.
        if activeSlot(in: .hologram) == slot {
            guard let receipt = DevicePatchService.latestReceipt(projectID: slot.packageID)
            else { throw DRTBundledPatchError.unexpectedContents }
            let inspection = try DevicePatchService.inspectRestore(receipt: receipt)
            guard inspection.changedTargets.isEmpty else { throw DRTBundledPatchError.changedTarget }
            try DevicePatchService.restore(receipt: receipt)
            return false
        }
        let bytes = try await DRTRemoteProtectedResources.fetch(
            assetID: assetID, license: license, deviceID: deviceID, appID: appID
        )
        let summary = try PatchPackageCodec.inspect(bytes)
        guard summary.packageID == slot.packageID, !summary.isPasswordProtected
        else { throw DRTBundledPatchError.unexpectedContents }
        let project = try PatchPackageCodec.decode(bytes, password: nil).project
        guard !project.isPrivate, project.id == slot.packageID,
              project.rules.count == 1,
              project.rules[0].bundleID == freeFireBundleID,
              SHA256.hash(data: Data(project.rules[0].relativePath.utf8))
                  .map { String(format: "%02x", $0) }.joined() == hologramPathSHA256,
              project.rules[0].hasReplacement,
              !project.rules[0].replacementData.isEmpty
        else { throw DRTBundledPatchError.unexpectedContents }
        try requireExistingGameTarget(for: .hologram, remoteRelativePath: project.rules[0].relativePath)
        if let previous = activeSlot(in: .hologram) {
            guard let receipt = DevicePatchService.latestReceipt(projectID: previous.packageID)
            else { throw DRTBundledPatchError.unexpectedContents }
            let inspection = try DevicePatchService.inspectRestore(receipt: receipt)
            guard inspection.changedTargets.isEmpty else { throw DRTBundledPatchError.changedTarget }
            try DevicePatchService.restore(receipt: receipt)
        }
        purgeLegacyHologramCopies()
        _ = try DevicePatchService.apply(project: project)
        return true
    }

    /// El archivo se debe encontrar en el contenedor real antes de empezar.
    /// De lo contrario un paquete podría escribirse en una carpeta vacía
    /// y dar la impresión de haber activado un efecto que el juego no utiliza.
    private static func requireExistingGameTarget(
        for group: DRTBundledPatchGroup, remoteRelativePath: String? = nil
    ) throws {
        guard let containerPath = ContainerStore.resolveAppContainerPath(bundleID: freeFireBundleID),
              ContainerStore.isApplicationContainerPath(containerPath)
        else {
            throw PatchPackageError.targetAppUnavailable(freeFireBundleID)
        }
        let relativePath: String
        switch group {
        case .avatar: relativePath = avatarPath
        case .hologram:
            guard let supplied = remoteRelativePath else {
                throw DRTBundledPatchError.unexpectedContents
            }
            relativePath = supplied
        case .sky: relativePath = skyPath
        }
        let root = URL(fileURLWithPath: containerPath, isDirectory: true)
        let target = try PatchPathValidator.resolveContainedTargetURL(
            relativePath: relativePath, containerRoot: root
        )
        guard FileManager.default.fileExists(atPath: target.path) else {
            throw DRTBundledPatchError.targetMissing
        }
    }

    private static func encryptedVaultData(for slot: DRTBundledPatchSlot) throws -> Data {
        switch slot {
        case .neblusa, .cuadros, .tocino:
            var result = Data()
            for index in 1...7 {
                let name = "DRTVault\(slot.rawValue.capitalized)Part\(index)"
                guard let part = NSDataAsset(name: name)?.data else {
                    throw DRTBundledPatchError.missingFile
                }
                result.append(part)
            }
            return result
        default:
            guard let data = NSDataAsset(name: slot.assetName)?.data else {
                throw DRTBundledPatchError.missingFile
            }
            return data
        }
    }

    private static func bundledPackage(
        _ slot: DRTBundledPatchSlot
    ) throws -> (Data, DecodedPatchPackage) {
        let vault = try encryptedVaultData(for: slot)
        let data: Data
        do {
            let sealed = try AES.GCM.SealedBox(combined: vault)
            data = try AES.GCM.open(
                sealed,
                using: SymmetricKey(data: vaultKey),
                authenticating: Data((slot.group == .sky
                    ? "DRTAssetSky/\(slot.rawValue)"
                    : "DRTAssetVault/\(slot.rawValue)").utf8)
            )
        } catch {
            throw DRTBundledPatchError.unexpectedContents
        }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest == slot.bundledSHA256 else {
            throw DRTBundledPatchError.unexpectedContents
        }
        let summary = try PatchPackageCodec.inspect(data)
        guard summary.packageID == slot.packageID, !summary.isPasswordProtected else {
            throw DRTBundledPatchError.unexpectedContents
        }
        let package = try PatchPackageCodec.decode(data, password: nil)
        let project = package.project
        let expectedPath: String
        switch slot.group {
        case .avatar: expectedPath = avatarPath
        case .hologram:
            throw DRTBundledPatchError.unexpectedContents
        case .sky: expectedPath = skyPath
        }
        guard !project.isPrivate,
              project.rules.count == 1,
              project.rules[0].bundleID == freeFireBundleID,
              project.rules[0].relativePath == expectedPath else {
            throw DRTBundledPatchError.unexpectedContents
        }
        return (data, package)
    }
}


// MARK: - Modo Archivos (iOS 16+): trabajo local con documentos elegidos por el usuario

struct DRTOfflinePreparedFiles {
    let slot: DRTBundledPatchSlot
    let originalURL: URL
    let modifiedURL: URL
    let originalSHA256: String
    let modifiedSHA256: String
    let originalSize: Int64
}

enum DRTOfflinePreparationError: LocalizedError {
    case unexpectedFilename(String)
    case invalidSource
    case sourceTooLarge
    case emptyReplacement
    case documentsUnavailable

    var errorDescription: String? {
        switch self {
        case .unexpectedFilename(let prefix):
            return "Elige el archivo original cuyo nombre comience por \(prefix). No selecciones un paquete .3105."
        case .invalidSource:
            return "El archivo seleccionado no es un documento normal y legible."
        case .sourceTooLarge:
            return "El archivo supera el limite de 256 MB del modo Archivos."
        case .emptyReplacement:
            return "El paquete no contiene un archivo de reemplazo valido."
        case .documentsUnavailable:
            return "No se pudo crear la carpeta local de exportacion."
        }
    }
}

extension DRTBundledPatchService {
    /// No busca ni escribe en contenedores ajenos. El resultado queda en Documents
    /// y solo sale de la app cuando el usuario lo exporta mediante el selector iOS.
    static func prepareOfflineExport(
        for slot: DRTBundledPatchSlot,
        importing source: URL
    ) throws -> DRTOfflinePreparedFiles {
        // Los hologramas solo se sirven desde Storage privado con licencia.
        guard slot.group != .hologram else {
            throw DRTRemoteProtectedResources.ResourceError.notAuthorized
        }
        let expectedPrefix: String
        switch slot.group {
        case .avatar: expectedPrefix = "assetindexer."
        case .hologram: expectedPrefix = "shaders."
        case .sky: expectedPrefix = "optionalmap_pony."
        }

        let name = source.lastPathComponent
        guard name.hasPrefix(expectedPrefix),
              name.utf8.count <= 255,
              !name.contains("/") else {
            throw DRTOfflinePreparationError.unexpectedFilename(expectedPrefix)
        }

        // Se valida y descifra el mismo recurso .3105 que utiliza el modo normal.
        let (_, decoded) = try bundledPackage(slot)
        guard let rule = decoded.project.rules.first,
              rule.hasReplacement,
              !rule.replacementData.isEmpty else {
            throw DRTOfflinePreparationError.emptyReplacement
        }

        guard let documents = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask
        ).first else {
            throw DRTOfflinePreparationError.documentsUnavailable
        }

        let root = documents
            .appendingPathComponent("XTerminioOffline", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let originalDirectory = root.appendingPathComponent("Original", isDirectory: true)
        let modifiedDirectory = root.appendingPathComponent("Modificado", isDirectory: true)
        let originalURL = originalDirectory.appendingPathComponent(name, isDirectory: false)
        let modifiedURL = modifiedDirectory.appendingPathComponent(name, isDirectory: false)
        let manager = FileManager.default

        let hasScopedAccess = source.startAccessingSecurityScopedResource()
        defer {
            if hasScopedAccess { source.stopAccessingSecurityScopedResource() }
        }

        do {
            try manager.createDirectory(
                at: originalDirectory, withIntermediateDirectories: true
            )
            try manager.createDirectory(
                at: modifiedDirectory, withIntermediateDirectories: true
            )

            // La coordinacion permite copiar desde proveedores del selector Archivos,
            // como iCloud Drive, sin usar rutas privadas de otras aplicaciones.
            var coordinationError: NSError?
            var copyError: Error?
            let coordinator = NSFileCoordinator(filePresenter: nil)
            coordinator.coordinate(
                readingItemAt: source, options: .withoutChanges, error: &coordinationError
            ) { readableURL in
                do { try manager.copyItem(at: readableURL, to: originalURL) }
                catch { copyError = error }
            }
            if let coordinationError { throw coordinationError }
            if let copyError { throw copyError }

            let attributes = try originalURL.resourceValues(
                forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
            )
            guard attributes.isRegularFile == true,
                  attributes.isSymbolicLink != true else {
                throw DRTOfflinePreparationError.invalidSource
            }
            let byteCount = Int64(attributes.fileSize ?? 0)
            guard byteCount > 0 else {
                throw DRTOfflinePreparationError.invalidSource
            }
            guard byteCount <= 256 * 1_024 * 1_024 else {
                throw DRTOfflinePreparationError.sourceTooLarge
            }

            // Es una copia completa, nunca una escritura en el contenedor del juego.
            try rule.replacementData.write(to: modifiedURL, options: .atomic)
            return DRTOfflinePreparedFiles(
                slot: slot,
                originalURL: originalURL,
                modifiedURL: modifiedURL,
                originalSHA256: try offlineSHA256(of: originalURL),
                modifiedSHA256: SHA256.hash(data: rule.replacementData)
                    .map { String(format: "%02x", $0) }.joined(),
                originalSize: byteCount
            )
        } catch {
            try? manager.removeItem(at: root)
            throw error
        }
    }

    private static func offlineSHA256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var digest = SHA256()
        while let chunk = try handle.read(upToCount: 1_024 * 1_024), !chunk.isEmpty {
            digest.update(data: chunk)
        }
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }
}


// MARK: - Entrega privada de recursos (protocolo v1)
// Esta capa no contiene claves maestras. El backend usa una licencia activa
// para entregar manifests Ed25519 y enlaces breves de Supabase Storage.
// Fail-closed: nunca cargar un recurso sin firma y SHA-256 validos.
// IMPORTANTE: no garantiza App Attest y no convierte datos ejecutados
// en el iPhone en secretos imposibles de extraer.
enum DRTRemoteProtectedResources {
    enum ResourceError: LocalizedError {
        case notConfigured, invalidResponse, notAuthorized, invalidSignature
        case invalidManifest, insecureURL, integrityMismatch

        var errorDescription: String? {
            switch self {
            case .notConfigured: return "Servidor de recursos privados no configurado."
            case .invalidResponse: return "Respuesta del servidor de recursos incorrecta."
            case .notAuthorized: return "El servidor no autorizo la descarga."
            case .invalidSignature: return "Firma del recurso no valida."
            case .invalidManifest: return "El manifiesto del recurso no coincide."
            case .insecureURL: return "Direccion de descarga no autorizada."
            case .integrityMismatch: return "El recurso no supera la verificacion SHA-256."
            }
        }
    }

    private struct Ticket: Decodable {
        let session: String
        let expires_at: Int
    }

    private struct Envelope: Decodable {
        let payload: String
        let signature: String
    }

    private struct Manifest: Decodable {
        let app_id: String
        let asset_id: String
        let sha256: String
        let url: String
        let expires_at: Int
    }

    private static func configuration() throws -> (URL, String, Curve25519.Signing.PublicKey) {
        guard let base = Bundle.main.object(
            forInfoDictionaryKey: "BRUJULA_SECURE_ASSETS_BASE_URL"
        ) as? String,
            let url = URL(string: base),
            url.scheme == "https",
            url.host != nil,
            url.user == nil,
            url.password == nil,
            let trustedHost = Bundle.main.object(
                forInfoDictionaryKey: "BRUJULA_SECURE_ASSETS_HOST"
            ) as? String,
            !trustedHost.isEmpty,
            let publicKeyString = Bundle.main.object(
                forInfoDictionaryKey: "BRUJULA_SECURE_ASSETS_PUBLIC_KEY_B64"
            ) as? String,
            let publicKeyData = Data(base64Encoded: publicKeyString),
            let publicKey = try? Curve25519.Signing.PublicKey(
                rawRepresentation: publicKeyData
            ) else {
            throw ResourceError.notConfigured
        }
        return (url, trustedHost.lowercased(), publicKey)
    }

    private static func post<T: Decodable>(
        _ route: String, to base: URL, json: [String: String],
        using session: URLSession
    ) async throws -> T {
        let endpoint = base.appendingPathComponent(route)
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 18
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.httpBody = try JSONSerialization.data(withJSONObject: json)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse,
              http.url?.scheme == "https",
              http.url?.host == base.host else {
            throw ResourceError.insecureURL
        }
        guard http.statusCode == 200 else {
            throw ResourceError.notAuthorized
        }
        guard data.count < 32768,
              let decoded = try? JSONDecoder().decode(T.self, from: data)
        else {
            throw ResourceError.invalidResponse
        }
        return decoded
    }

    /// Descarga y verifica un recurso autorizado. No guarda URLs ni tokens.
    /// Se debe invocar con la MISMA identidad usada en el login.
    static func fetch(
        assetID: String,
        license: String,
        deviceID: String,
        appID: String
    ) async throws -> Data {
        let (base, expectedHost, publicKey) = try configuration()
        guard appID == "3105" || appID == "3106",
              !license.isEmpty,
              !deviceID.isEmpty else {
            throw ResourceError.notAuthorized
        }

        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        let ticket: Ticket = try await post(
            "v1/session", to: base,
            json: ["app_id": appID, "key": license, "device_id": deviceID],
            using: session
        )
        guard ticket.expires_at > Int(Date().timeIntervalSince1970) else {
            throw ResourceError.notAuthorized
        }

        let envelope: Envelope = try await post(
            "v1/assets", to: base,
            json: ["session": ticket.session, "asset_id": assetID],
            using: session
        )
        guard let payload = Data(base64Encoded: envelope.payload),
              let signature = Data(base64Encoded: envelope.signature),
              publicKey.isValidSignature(signature, for: payload)
        else {
            throw ResourceError.invalidSignature
        }
        guard let manifest = try? JSONDecoder().decode(
            Manifest.self, from: payload
        ),
              manifest.app_id == appID,
              manifest.asset_id == assetID,
              manifest.expires_at > Int(Date().timeIntervalSince1970),
              manifest.expires_at <= ticket.expires_at,
              let resourceURL = URL(string: manifest.url),
              resourceURL.scheme == "https",
              resourceURL.host?.lowercased() == expectedHost,
              resourceURL.user == nil,
              resourceURL.password == nil else {
            throw ResourceError.invalidManifest
        }

        let (data, response) = try await session.data(from: resourceURL)
        guard let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              http.url?.scheme == "https",
              http.url?.host?.lowercased() == expectedHost,
              data.count <= 256 * 1024 * 1024 else {
            throw ResourceError.insecureURL
        }
        let actualHash = SHA256.hash(data: data)
            .map { String(format: "%02x", $0) }.joined()
        guard actualHash == manifest.sha256.lowercased() else {
            throw ResourceError.integrityMismatch
        }
        return data
    }
}


// Vistas previas obtenidas desde Storage privado, nunca desde Assets.car.
// Solo aparecen después de comprobar firma Ed25519 y hash SHA-256.
struct DRTProtectedHologramPreview: View {
    let assetID: String
    let license: String
    let deviceID: String
    let appID: String
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().interpolation(.high).scaledToFit()
            } else {
                ZStack {
                    Color.black
                    VStack(spacing: 4) {
                        Image(systemName: failed ? "lock.shield.fill" : "arrow.down.shield.fill")
                        Text(failed ? "VISTA PROTEGIDA" : "CARGANDO...")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundColor(.gray)
                }
            }
        }
        .task(id: appID + "/" + assetID + "/" + license) {
            image = nil
            failed = false
            guard !license.isEmpty, !deviceID.isEmpty else { failed = true; return }
            do {
                let data = try await DRTRemoteProtectedResources.fetch(
                    assetID: assetID, license: license, deviceID: deviceID, appID: appID
                )
                guard !Task.isCancelled else { return }
                guard let picture = UIImage(data: data) else { failed = true; return }
                image = picture
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}
