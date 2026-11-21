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
        case .head: return "patch_head"
        case .neck: return "patch_neck"
        case .chest: return "patch_chest"
        case .magic: return "patch_magic"
        case .drag: return "patch_drag"
        case .mia: return "patch_mia"
        case .scarface: return "patch_scarface"
        case .cartas: return "patch_cartas"
        case .mencho: return nil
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
        case .mia: return "preview_sky_mia"
        case .scarface: return "preview_sky_scarface"
        case .cartas: return "preview_sky_cartas"
        default: return nil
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


}

enum DRTBundledPatchError: Error {
    case missingFile
    case unexpectedContents
    case changedTarget
    case targetMissing
}

enum DRTBundledPatchService {
    private static let freeFireBundleID = "com.dts.freefireth"

    // Solo hashes de destinos esperados: los nombres originales no están en la IPA.
    private static let destinationHashes: [String] = [
        "8a0657044130f6eab06845ba3ae3013571285bc54826c2560f31fb274ee9573f",
        "38cb0d63890d12a99a45be66dff18f76771dc9b42860fbfe0c7f70d9013c020d",
        "73de97992ff8abe7a60e9c0ef9935898fd390f2f4c0e103d2563b515663ecb92"
    ]
    private static func groupIndex(_ group: DRTBundledPatchGroup) -> Int {
        switch group {
        case .avatar: return 0
        case .hologram: return 1
        case .sky: return 2
        }
    }

    /// No se incluye ningún .3105 ni ninguna clave AES en la IPA nueva.
    /// Se eliminan de Documents las copias previas que no estén activas.
    static func ensureInstalled(in group: DRTBundledPatchGroup? = nil) throws {
        purgeLegacyCopies(in: group)
    }

    static func purgeLegacyCopies(in group: DRTBundledPatchGroup? = nil) {
        let protectedIDs = Set(DRTBundledPatchSlot.allCases
            .filter { group == nil || $0.group == group }
            .map(\.packageID))
        for item in PatchProjectLibrary.load() where protectedIDs.contains(item.id) {
            // La biblioteca prohíbe borrar un paquete con restauración pendiente.
            try? PatchProjectLibrary.delete(item)
        }
    }

    static func activeSlot(in group: DRTBundledPatchGroup = .avatar) -> DRTBundledPatchSlot? {
        DRTBundledPatchSlot.allCases.first {
            $0.group == group && DevicePatchService.latestReceipt(projectID: $0.packageID) != nil
        }
    }

    static func confirmedActiveSlot(in group: DRTBundledPatchGroup = .avatar) -> DRTBundledPatchSlot? {
        DRTBundledPatchSlot.allCases.first { slot in
            guard slot.group == group,
                  let receipt = DevicePatchService.confirmedAppliedReceipt(projectID: slot.packageID),
                  let inspection = try? DevicePatchService.inspectRestore(receipt: receipt)
            else { return false }
            return inspection.changedTargets.isEmpty
        }
    }

    /// Compatibilidad con pantallas legadas: no permite eludir la licencia.
    static func toggle(_ slot: DRTBundledPatchSlot) throws -> Bool {
        throw DRTRemoteProtectedResources.ResourceError.notAuthorized
    }

    /// Todas las familias obtienen sus paquetes desde Render/Supabase.
    /// La desactivación permite restaurar sin conexión.
    static func toggleRemote(
        _ slot: DRTBundledPatchSlot,
        license: String,
        deviceID: String,
        appID: String
    ) async throws -> Bool {
        guard appID == "3105",
              slot != .mencho,
              let assetID = slot.remoteAssetID,
              !license.isEmpty, !deviceID.isEmpty
        else { throw DRTRemoteProtectedResources.ResourceError.notAuthorized }

        if activeSlot(in: slot.group) == slot {
            guard let receipt = DevicePatchService.latestReceipt(projectID: slot.packageID)
            else { throw DRTBundledPatchError.unexpectedContents }
            let inspection = try DevicePatchService.inspectRestore(receipt: receipt)
            guard inspection.changedTargets.isEmpty else { throw DRTBundledPatchError.changedTarget }
            try DevicePatchService.restore(receipt: receipt)
            purgeLegacyCopies(in: slot.group)
            return false
        }

        // Descargar primero. Si falla autorización, integridad o red,
        // no se altera el archivo de destino ni se restaura el parche previo.
        let data = try await DRTRemoteProtectedResources.fetch(
            assetID: assetID,
            license: license, deviceID: deviceID, appID: appID
        )
        let summary = try PatchPackageCodec.inspect(data)
        guard !summary.isPasswordProtected, summary.packageID == slot.packageID
        else { throw DRTBundledPatchError.unexpectedContents }
        let project = try PatchPackageCodec.decode(data, password: nil).project
        guard !project.isPrivate,
              project.id == slot.packageID,
              project.rules.count == 1,
              project.rules[0].bundleID == freeFireBundleID,
              project.rules[0].hasReplacement,
              !project.rules[0].replacementData.isEmpty
        else { throw DRTBundledPatchError.unexpectedContents }

        let targetPath = project.rules[0].relativePath
        let pathDigest = SHA256.hash(data: Data(targetPath.utf8))
            .map { String(format: "%02x", $0) }.joined()
        guard pathDigest == destinationHashes[groupIndex(slot.group)]
        else { throw DRTBundledPatchError.unexpectedContents }
        try requireExistingGameTarget(relativePath: targetPath)

        // Mismo destino por grupo: restaurar antes de aplicar otro recurso.
        if let previous = activeSlot(in: slot.group) {
            guard let receipt = DevicePatchService.latestReceipt(projectID: previous.packageID)
            else { throw DRTBundledPatchError.unexpectedContents }
            let inspection = try DevicePatchService.inspectRestore(receipt: receipt)
            guard inspection.changedTargets.isEmpty else { throw DRTBundledPatchError.changedTarget }
            try DevicePatchService.restore(receipt: receipt)
        }

        purgeLegacyCopies(in: slot.group)
        _ = try DevicePatchService.apply(project: project)
        return true
    }

    private static func requireExistingGameTarget(relativePath: String) throws {
        guard let containerPath = ContainerStore.resolveAppContainerPath(bundleID: freeFireBundleID),
              ContainerStore.isApplicationContainerPath(containerPath)
        else { throw PatchPackageError.targetAppUnavailable(freeFireBundleID) }
        let root = URL(fileURLWithPath: containerPath, isDirectory: true)
        let target = try PatchPathValidator.resolveContainedTargetURL(
            relativePath: relativePath, containerRoot: root
        )
        guard FileManager.default.fileExists(atPath: target.path)
        else { throw DRTBundledPatchError.targetMissing }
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
        // Los paquetes protegidos no pueden exportarse ni reconstruirse offline.
        throw DRTRemoteProtectedResources.ResourceError.notAuthorized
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
        case resourceMissing, rateLimited, serverUnavailable

        var errorDescription: String? {
            switch self {
            case .notConfigured: return "Servidor de recursos privados no configurado."
            case .invalidResponse: return "Respuesta del servidor de recursos incorrecta."
            case .notAuthorized: return "La API de recursos rechazo la licencia o el dispositivo (HTTP 403). Verifica la validacion de la key en Render."
            case .resourceMissing: return "Recurso no disponible en el catalogo privado (HTTP 404)."
            case .rateLimited: return "Demasiadas solicitudes al servidor. Espera un momento antes de reintentar (HTTP 429)."
            case .serverUnavailable: return "Servidor de recursos o servicio de licencias temporalmente no disponible (HTTP 5xx)."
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
            switch http.statusCode {
            case 401, 403: throw ResourceError.notAuthorized
            case 404: throw ResourceError.resourceMissing
            case 429: throw ResourceError.rateLimited
            case 500...599: throw ResourceError.serverUnavailable
            default: throw ResourceError.invalidResponse
            }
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
