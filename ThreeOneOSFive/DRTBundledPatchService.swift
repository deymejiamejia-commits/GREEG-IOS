import CryptoKit
import AppIntents
import Security
import Foundation
import UIKit
import SwiftUI


// MARK: - Identidades remotas 3105 (el binario no integra UUID/SHA de parches)
//
// La app mantiene una copia en Keychain únicamente después de recibirla del
// servidor con una key autorizada. Los bytes NO se incorporan a la IPA.
// Declarative configuration delivered by the authenticated remote control plane.
// These models contain data only; the app never downloads or executes Swift/HTML/JS.
struct DRTRemoteCatalogOption: Decodable, Identifiable, Sendable {
    let id: String
    let title: String
    let operation: String
    let group: String
    let paths: [String]
    let enabled: Bool
    let subtitle: String?
    let icon: String?
    let resourceID: String?
    let sha256: String?
    let fps: Int?
    let bundleID: String?
    let contentBase64: String?
    let assetURL: URL?
    let content: String?
}

struct DRTRemoteCatalog: Decodable, Sendable {
    let schemaVersion: Int
    let options: [DRTRemoteCatalogOption]
}

struct DRTRemoteUIScreen: Decodable, Sendable {
    let title: String?
    let subtitle: String?
    let logoURL: URL?
    let backgroundURL: URL?
    let backgroundColor: String?
    let accentColor: String?
    let textColor: String?
    let buttonTitle: String?
    let fields: [String]?
    let showBranding: Bool?
    let backgroundMode: String?
    let cardOpacity: Double?
}

struct DRTRemoteUI: Decodable, Sendable {
    let schemaVersion: Int
    let screens: [String: DRTRemoteUIScreen]
}

struct DRTRemotePublicUI: Decodable, Sendable {
    let appID: String
    let version: Int
    let ui: DRTRemoteUI
    let publishedAt: String?
}

struct DRTRemoteAppConfiguration: Decodable, Sendable {
    let appID: String
    let version: Int
    let catalog: DRTRemoteCatalog
    let ui: DRTRemoteUI
    let publishedAt: String?
}

private enum DRTPrivatePatchMetadata {
    struct Entry: Decodable {
        let packageID: UUID
        let sha256: String
        let legacyID: UUID?
    }

    private struct Catalog: Decodable {
        let version: Int
        let app_id: String
        let slots: [String: Entry]
    }

    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var current: Catalog?
        private var refreshedAt: Date?

        private let service = "com.vmstore.private-patch-metadata.3105"
        private let account = "authorized-catalog"

        func get(_ name: String) -> Entry? {
            lock.lock()
            defer { lock.unlock() }
            if current == nil {
                let query: [String: Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: service,
                    kSecAttrAccount as String: account,
                    kSecMatchLimit as String: kSecMatchLimitOne,
                    kSecReturnData as String: true
                ]
                var item: CFTypeRef?
                if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
                   let raw = item as? Data,
                   let parsed = try? JSONDecoder().decode(Catalog.self, from: raw),
                   isValid(parsed) {
                    current = parsed
                }
            }
            return current?.slots[name.lowercased()]
        }

        func fresh(maxAge: TimeInterval) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard current != nil, let refreshedAt else { return false }
            return Date().timeIntervalSince(refreshedAt) < maxAge
        }

        private func isValid(_ manifest: Catalog) -> Bool {
            // Debe coincidir con CATALOG_REQUIRED_SLOTS y
            // CATALOG_OPTIONAL_SLOTS del servicio privado 3105.
            // El catálogo canónico incluye los alias de Storage y fps144.
            let requiredSlots: Set<String> = [
                "head", "neck", "chest", "drag", "magic",
                "neck_antena", "body_antena", "drag_antena", "pablo",
                "morty", "bicho_verde", "neblusa", "cuadros",
                "gregg_personalizado", "morado", "celeste", "mia",
                "scarface", "cartas", "mencho", "tocino"
            ]
            let allowedSlots = requiredSlots.union(["fps144"])
            guard manifest.version == 2,
                  manifest.app_id == "3105",
                  requiredSlots.isSubset(of: Set(manifest.slots.keys)),
                  Set(manifest.slots.keys).isSubset(of: allowedSlots) else {
                return false
            }
            for (_, item) in manifest.slots {
                guard item.sha256.utf8.count == 64,
                      item.sha256.utf8.allSatisfy({
                        ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102)
                      }) else { return false }
            }
            return true
        }

        func update(_ raw: Data) throws {
            guard let parsed = try? JSONDecoder().decode(Catalog.self, from: raw),
                  isValid(parsed) else { throw DRTBundledPatchError.unexpectedContents }

            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account
            ]
            let attrs = [kSecValueData as String: raw]
            var status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
            if status == errSecItemNotFound {
                var insert = query
                insert[kSecValueData as String] = raw
                insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
                status = SecItemAdd(insert as CFDictionary, nil)
            }
            guard status == errSecSuccess else {
                throw DRTBundledPatchError.unexpectedContents
            }
            lock.lock()
            current = parsed
            refreshedAt = Date()
            lock.unlock()
        }
    }

    private static let shared = Cache()

    static func entry(for name: String) -> Entry? { shared.get(name) }
    static func recentlyUpdated() -> Bool { shared.fresh(maxAge: 30) }
    static func update(_ raw: Data) throws { try shared.update(raw) }
}

// MARK: - 3105: distribución privada de paquetes (optativa)
//
// El modo protegido solo se activa cuando Codemagic inserta el endpoint HTTPS.
// No altera el motor KERNAL ni guarda los paquetes descargados en Documents.
private enum GREEGProtectedPatchDelivery {
    enum DeliveryError: LocalizedError {
        case invalidConfiguration, missingLicense, missingDeviceID
        case mainThreadRequest, requestTimedOut, transportFailure
        case forbidden, invalidPayload
        case httpStatus(Int)

        var errorDescription: String? {
            switch self {
            case .invalidConfiguration: return "La API privada de 3105 no tiene una URL HTTPS válida."
            case .missingLicense: return "Debes iniciar sesión con una key válida para obtener este paquete."
            case .missingDeviceID: return "No fue posible identificar este dispositivo."
            case .mainThreadRequest: return "La descarga protegida debe realizarse fuera del hilo principal."
            case .requestTimedOut: return "El servidor privado tardó demasiado en responder."
            case .transportFailure: return "No se pudo contactar al servidor privado de 3105."
            case .forbidden: return "La key no está autorizada para descargar este paquete."
            case .invalidPayload: return "El servidor devolvió datos de paquete vacíos o demasiado grandes."
            case .httpStatus(let status): return "El servidor privado devolvió HTTP \(status)."
            }
        }
    }

    private final class DownloadResult: @unchecked Sendable {
        private let lock = NSLock()
        private var value: (Data?, URLResponse?, Error?) = (nil, nil, nil)
        func set(_ data: Data?, _ response: URLResponse?, _ error: Error?) {
            lock.lock()
            value = (data, response, error)
            lock.unlock()
        }
        func get() -> (Data?, URLResponse?, Error?) {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
    }

    static var isEnabled: Bool {
        #if DEBUG
        guard let value = Bundle.main.object(forInfoDictionaryKey: "GREEG_3105_PATCH_API_URL") as? String else {
            return false
        }
        return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        #else
        guard let url = URL(string: DRTObfuscatedEndpoints.$patchAPIURL) else { return false }
        return url.scheme?.lowercased() == "https" && url.host != nil
        #endif
    }

    private static func url(for slot: DRTBundledPatchSlot) throws -> URL {
        #if DEBUG
        let configured = Bundle.main.object(forInfoDictionaryKey: "GREEG_3105_PATCH_API_URL") as? String
        let candidate = URL(string: configured ?? "")
        #else
        let candidate = URL(string: DRTObfuscatedEndpoints.$patchAPIURL)
        #endif
        guard let base = candidate,
              base.scheme?.lowercased() == "https",
              base.host != nil, base.user == nil, base.password == nil,
              base.query == nil, base.fragment == nil
        else { throw DeliveryError.invalidConfiguration }
        return base.appendingPathComponent("api/v1/patches", isDirectory: true)
            .appendingPathComponent(slot.rawValue.lowercased())
    }

    static func refreshCatalog() throws {
        guard isEnabled, !DRTPrivatePatchMetadata.recentlyUpdated() else { return }
        // Two levels are checked: the key server authorises the request, and
        // private Storage holds the metadata and original package content.
        let url = try url(for: .head)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("catalog")
        let raw = try post(to: url, maximumBytes: 256 * 1024)
        try DRTPrivatePatchMetadata.update(raw)
    }

    private static func publicUIURL() throws -> URL {
        #if DEBUG
        let configured = Bundle.main.object(forInfoDictionaryKey: "GREEG_3105_PATCH_API_URL") as? String
        let candidate = URL(string: configured ?? "")
        #else
        let candidate = URL(string: DRTObfuscatedEndpoints.$patchAPIURL)
        #endif
        guard let base = candidate,
              base.scheme?.lowercased() == "https",
              base.host != nil, base.user == nil, base.password == nil,
              base.query == nil, base.fragment == nil
        else { throw DeliveryError.invalidConfiguration }
        return base.appendingPathComponent("api/v1/public-ui")
    }

    static func fetchRemoteConfiguration() throws -> DRTRemoteAppConfiguration {
        try GREEGProtectedPatchDelivery.fetchRemoteConfiguration()
    }

    static func fetchPublicUI() throws -> DRTRemotePublicUI {
        let raw = try get(to: publicUIURL(), maximumBytes: 128 * 1024)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let result = try decoder.decode(DRTRemotePublicUI.self, from: raw)
        guard result.appID == "3105", result.version >= 0,
              result.ui.schemaVersion == 1 else {
            throw DeliveryError.invalidPayload
        }
        return result
    }

    private static func get(to endpoint: URL, maximumBytes: Int) throws -> Data {
        guard !Thread.isMainThread else { throw DeliveryError.mainThreadRequest }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        request.timeoutInterval = 25
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        let session: URLSession
        guard let expectedHost = endpoint.host, !expectedHost.isEmpty else {
            throw DeliveryError.invalidConfiguration
        }
        let pinningDelegate = DRTServerTrustPinningDelegate(expectedHost: expectedHost)
        session = URLSession(configuration: configuration, delegate: pinningDelegate, delegateQueue: nil)
        let box = DownloadResult()
        let semaphore = DispatchSemaphore(value: 0)
        let task = session.dataTask(with: request) { data, response, error in
            box.set(data, response, error)
            semaphore.signal()
        }
        task.resume()
        guard semaphore.wait(timeout: .now() + 30) == .success else {
            task.cancel()
            session.invalidateAndCancel()
            throw DeliveryError.requestTimedOut
        }
        session.finishTasksAndInvalidate()
        let (data, response, error) = box.get()
        if error != nil { throw DeliveryError.transportFailure }
        guard let response = response as? HTTPURLResponse else {
            throw DeliveryError.transportFailure
        }
        guard response.statusCode == 200 else {
            throw DeliveryError.httpStatus(response.statusCode)
        }
        guard let data, !data.isEmpty, data.count <= maximumBytes else {
            throw DeliveryError.invalidPayload
        }
        return data
    }

    private static func remoteConfigurationURL() throws -> URL {
        #if DEBUG
        let configured = Bundle.main.object(forInfoDictionaryKey: "GREEG_3105_PATCH_API_URL") as? String
        let candidate = URL(string: configured ?? "")
        #else
        let candidate = URL(string: DRTObfuscatedEndpoints.$patchAPIURL)
        #endif
        guard let base = candidate,
              base.scheme?.lowercased() == "https",
              base.host != nil, base.user == nil, base.password == nil,
              base.query == nil, base.fragment == nil
        else { throw DeliveryError.invalidConfiguration }
        return base.appendingPathComponent("api/v1/remote-config")
    }

    static func fetchRemoteConfiguration() throws -> DRTRemoteAppConfiguration {
        let raw = try post(to: remoteConfigurationURL(), maximumBytes: 512 * 1024)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let configuration = try decoder.decode(DRTRemoteAppConfiguration.self, from: raw)
        guard configuration.appID == "3105",
              configuration.version >= 0,
              configuration.catalog.schemaVersion == 1,
              configuration.ui.schemaVersion == 1,
              configuration.catalog.options.count <= 100 else {
            throw DeliveryError.invalidPayload
        }
        var identifiers = Set<String>()
        for option in configuration.catalog.options {
            let validID = !option.id.isEmpty && option.id.count <= 40
                && option.id.range(of: "^[a-z][a-z0-9_]{1,39}$", options: .regularExpression) != nil
            let validPaths = option.paths.count <= 8 && option.paths.allSatisfy { path in
                !path.isEmpty && path.count <= 512 && !path.hasPrefix("/")
                    && !path.hasPrefix("~") && !path.contains("\\")
                    && !path.split(separator: "/", omittingEmptySubsequences: false)
                        .contains(where: { $0 == "." || $0 == ".." })
            }
            guard validID, identifiers.insert(option.id).inserted,
                  !option.title.isEmpty, option.title.count <= 48,
                  ["replace_resource", "fps_profile", "toggle_flag"].contains(option.operation),
                  ["avatar", "hologram", "texture", "general"].contains(option.group),
                  validPaths else { throw DeliveryError.invalidPayload }
            if let assetURL = option.assetURL, assetURL.scheme?.lowercased() != "https" {
                throw DeliveryError.invalidPayload
            }
            if !option.paths.isEmpty {
                guard let bundleID = option.bundleID,
                      bundleID.range(of: "^[A-Za-z0-9-]+(?:\\\\.[A-Za-z0-9-]+)+$",
                                     options: .regularExpression) != nil,
                      let content = option.content, !content.isEmpty,
                      content.utf8.count <= 100_000 else {
                    throw DeliveryError.invalidPayload
                }
            }
            if let sha256 = option.sha256,
               sha256.range(of: "^[a-f0-9]{64}$", options: .regularExpression) == nil {
                throw DeliveryError.invalidPayload
            }
        }
        return configuration
    }

    static func download(_ slot: DRTBundledPatchSlot) throws -> Data {
        try refreshCatalog()
        return try post(to: url(for: slot), maximumBytes: 32 * 1024 * 1024)
    }

    private static func post(to endpoint: URL, maximumBytes: Int) throws -> Data {
        guard !Thread.isMainThread else { throw DeliveryError.mainThreadRequest }
        guard let key = AccessKeyStore.load(), !key.isEmpty else {
            throw DeliveryError.missingLicense
        }
        let deviceID = DeviceIdentityStore.identifier()
        guard !deviceID.isEmpty else { throw DeliveryError.missingDeviceID }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 100
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        guard let expectedHost = endpoint.host, !expectedHost.isEmpty else {
            throw DeliveryError.invalidConfiguration
        }
        let pinningDelegate = DRTServerTrustPinningDelegate(expectedHost: expectedHost)
        let session = URLSession(
            configuration: config,
            delegate: pinningDelegate,
            delegateQueue: nil
        )
        request.httpBody = try JSONSerialization.data(
            withJSONObject: DRTClientAttestation.attestedPayload(
                endpoint: endpoint, appID: "3105", license: key,
                deviceID: deviceID, session: session
            ),
            options: [.sortedKeys]
        )
        let box = DownloadResult()
        let semaphore = DispatchSemaphore(value: 0)
        let task = session.dataTask(with: request) { data, response, error in
            box.set(data, response, error)
            semaphore.signal()
        }
        task.resume()
        guard semaphore.wait(timeout: .now() + 110) == .success else {
            task.cancel()
            session.invalidateAndCancel()
            throw DeliveryError.requestTimedOut
        }
        session.finishTasksAndInvalidate()
        let (data, response, error) = box.get()
        if error != nil { throw DeliveryError.transportFailure }
        guard let response = response as? HTTPURLResponse else {
            throw DeliveryError.transportFailure
        }
        if response.statusCode == 401 || response.statusCode == 403 {
            throw DeliveryError.forbidden
        }
        guard response.statusCode == 200 else {
            throw DeliveryError.httpStatus(response.statusCode)
        }
        guard let data = data, !data.isEmpty, data.count <= maximumBytes else {
            throw DeliveryError.invalidPayload
        }
        return data
    }
}

/// Los parches de un mismo grupo comparten un archivo de destino. Mantener
/// una sola opción activa por grupo protege las copias de restauración.
enum DRTBundledPatchGroup: Equatable { case avatar, hologram, sky }

enum DRTBundledPatchSlot: String, CaseIterable {
    case head = "HEAD"
    case neck = "NECK"
    case chest = "CHEST"
    case magic = "MAGIC"
    case drag = "DRAG"
    case neckAntenna = "NECK_ANTENA"
    case chestAntenna = "BODY_ANTENA"
    case dragAntenna = "DRAG_ANTENA"
    case pablo = "PABLO"
    case mencho = "MENCHO"
    case neblusa = "NEBLUSA"
    case cuadros = "CUADROS"
    case tocino = "TOCINO"
    case morado = "MORADO"
    case celeste = "CELESTE" // Solo recibos antiguos; no se ofrece en el menú.
    case greggPersonalizado = "GREGG_PERSONALIZADO"
    case mia = "MIA"
    case scarface = "SCARFACE"
    case cartas = "CARTAS"

    /// Los paquetes nuevos se integran como recursos de datos en Assets.xcassets.
    /// Hasta que estén presentes se conserva el comportamiento local anterior.
    var updatedAssetName: String? {
        switch self {
        case .head: return "DRTUpdatedHead"
        case .neck: return "DRTUpdatedNeck"
        case .chest: return "DRTUpdatedBody"
        case .drag: return "DRTUpdatedDrag"
        default: return nil
        }
    }

    var hasUpdatedPackage: Bool {
        guard let updatedAssetName else { return false }
        return GREEGProtectedPatchDelivery.isEnabled || NSDataAsset(name: updatedAssetName) != nil
    }

    // ID de recibo antiguo autorizado, entregado por el servidor privado.
    var legacyPackageID: UUID? {
        DRTPrivatePatchMetadata.entry(for: rawValue)?.legacyID
    }

    var assetName: String {
        if hasUpdatedPackage, let updatedAssetName { return updatedAssetName }
        switch self {
        case .neckAntenna: return "DRTAntennaNeck"
        case .chestAntenna: return "DRTAntennaBody"
        case .dragAntenna: return "DRTAntennaDrag"
        case .mia, .scarface, .cartas: return "CieloMod\(rawValue.capitalized)"
        case .morado, .celeste: return "DRTLocal\(rawValue.capitalized)"
        case .greggPersonalizado: return "DRTGreggPersonalizado"
        default: return "DRTVault\(rawValue.capitalized)"
        }
    }

    // La versión anterior de 3105 empaquetaba los tres Cielos como archivos
    // .3105 en Resources. Conservar ese formato como respaldo compatible.
    private var legacySkyResourceName: String? {
        switch self {
        case .mia: return "Cielo Mod Mia Khalifa"
        case .scarface: return "Cielo Mod Scarface"
        case .cartas: return "CIELO MOD CARTAS"
        default: return nil
        }
    }

    var legacySkyResourceURL: URL? {
        guard let name = legacySkyResourceName else { return nil }
        return Bundle.main.url(forResource: name, withExtension: "3105")
    }

    // Verificar también los paquetes divididos en siete recursos. Una opción
    // sin datos reales nunca se anuncia como disponible.
    var hasBundledAsset: Bool {
        // El servidor es la autoridad de disponibilidad en modo protegido.
        if GREEGProtectedPatchDelivery.isEnabled { return true }
        switch self {
        case .neblusa, .cuadros, .tocino:
            return (1...7).allSatisfy { index in
                NSDataAsset(name: "DRTVault\(rawValue.capitalized)Part\(index)") != nil
            }
        case .mia, .scarface, .cartas:
            return NSDataAsset(name: assetName) != nil
                || legacySkyResourceURL != nil
        default:
            return NSDataAsset(name: assetName) != nil
        }
    }

    var group: DRTBundledPatchGroup {
        switch self {
        case .head, .neck, .chest, .magic, .drag, .neckAntenna, .chestAntenna, .dragAntenna: return .avatar
        case .pablo, .mencho, .neblusa, .cuadros, .tocino, .morado, .celeste, .greggPersonalizado: return .hologram
        case .mia, .scarface, .cartas: return .sky
        }
    }

    // Los UUID y SHA concretos no forman parte del binario iOS.
    // Sin una respuesta previamente autorizada, se falla de forma segura.
    var packageID: UUID {
        DRTPrivatePatchMetadata.entry(for: rawValue)?.packageID ?? UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
    }

    var bundledSHA256: String {
        DRTPrivatePatchMetadata.entry(for: rawValue)?.sha256 ?? ""
    }

}

enum DRTBundledPatchError: LocalizedError {
    case missingFile
    case unexpectedContents
    case changedTarget
    case targetMissing

    var errorDescription: String? {
        switch self {
        case .missingFile:
            return "La IPA no contiene el paquete de esta opción. No se aplicó ningún cambio."
        case .unexpectedContents:
            return "El paquete no coincide con su firma o contenido esperado. No se aplicó ningún cambio."
        case .changedTarget:
            return "El archivo del juego cambió desde la última activación. Se detuvo la operación para proteger el respaldo."
        case .targetMissing:
            return "No se encontró el archivo original del juego en la ruta configurada, o iOS no permite acceder a él. Comprueba la versión del juego y los permisos; no se aplicó ningún cambio."
        }
    }
}

enum DRTBundledPatchService {
    static func fetchPublicUI() throws -> DRTRemotePublicUI {
        try GREEGProtectedPatchDelivery.fetchPublicUI()
    }

    static func ensureRemoteCatalog() throws {
        if GREEGProtectedPatchDelivery.isEnabled {
            try GREEGProtectedPatchDelivery.refreshCatalog()
        }
    }

    private static let avatarPath = ""
    private static let hologramPath = ""
    private static let skyPath = ""
    // Capa de protección para que un ZIP de la IPA no contenga archivos .3105
    // visibles. La clave está en el ejecutable: no sustituye un servidor de
    // licencias ni evita la extracción por ingeniería inversa.
    private static let vaultKey = Data(repeating: 0, count: 32)

    /// Instala copias en la biblioteca de Parches que trae 3105, sin aplicar
    /// ningún reemplazo a Free Fire al iniciar la app.
    static func ensureInstalled(in group: DRTBundledPatchGroup? = nil) throws {
        // Evitar copiar los bytes de una descarga privada a la biblioteca exportable.
        if GREEGProtectedPatchDelivery.isEnabled { return }
        let installedIDs = Set(PatchProjectLibrary.load().map(\.id))
        for slot in DRTBundledPatchSlot.allCases where
            (group == nil || slot.group == group) && !installedIDs.contains(slot.packageID) {
            // No intentar abrir paquetes que no están integrados en Assets.
            // La selección guiada informará cuáles faltan.
            guard slot.hasBundledAsset else { continue }
            let (data, decoded) = try bundledPackage(slot)
            _ = try PatchProjectLibrary.save(
                data: data,
                projectName: decoded.project.name
            )
        }
    }

    static func activeSlot(in group: DRTBundledPatchGroup = .avatar) -> DRTBundledPatchSlot? {
        DRTBundledPatchSlot.allCases.first { slot in
            slot.group == group && confirmedReceipt(for: slot) != nil
        }
    }

    /// Recover interrupted "prepared" journals before a new activation or
    /// deactivation. PatchTransaction.restore validates each current target
    /// against its original/replacement digest and refuses unknown contents.
    static func recoverInterruptedTransactions(in groups: [DRTBundledPatchGroup]) throws {
        for slot in DRTBundledPatchSlot.allCases where groups.contains(slot.group) {
            guard let receipt = latestReceipt(for: slot) else { continue }
            if confirmedReceipt(for: slot)?.id == receipt.id { continue }

            try DevicePatchService.restore(receipt: receipt)

            // A recovered journal must no longer be reported as the latest
            // pending/applied transaction. Fail closed if it remains present.
            guard latestReceipt(for: slot)?.id != receipt.id else {
                throw DRTBundledPatchError.unexpectedContents
            }
        }
    }

    /// Estado confirmado para mostrar en pantalla. Los diarios "prepared"
    /// se conservan para restauración, pero no son una activación exitosa.
    static func confirmedActiveSlot(in group: DRTBundledPatchGroup = .avatar) -> DRTBundledPatchSlot? {
        DRTBundledPatchSlot.allCases.first { slot in
            guard slot.group == group,
                  let receipt = confirmedReceipt(for: slot),
                  let inspection = try? DevicePatchService.inspectRestore(receipt: receipt)
            else { return false }
            return inspection.changedTargets.isEmpty
        }
    }

    /// Identificar registros de la versión anterior permite restaurarlos con
    /// sus respaldos verificados al instalar una actualización del paquete.
    private static func latestReceipt(for slot: DRTBundledPatchSlot) -> PatchTransactionReceipt? {
        if let current = DevicePatchService.latestReceipt(projectID: slot.packageID) {
            return current
        }
        if let oldID = slot.legacyPackageID {
            return DevicePatchService.latestReceipt(projectID: oldID)
        }
        return nil
    }

    private static func confirmedReceipt(for slot: DRTBundledPatchSlot) -> PatchTransactionReceipt? {
        if let current = DevicePatchService.confirmedAppliedReceipt(projectID: slot.packageID) {
            return current
        }
        if let oldID = slot.legacyPackageID {
            return DevicePatchService.confirmedAppliedReceipt(projectID: oldID)
        }
        return nil
    }

    /// Devuelve true si quedó aplicado; false si se restauró el original.
    /// La restauración usa la copia de seguridad del motor original 3105.
    static func toggle(
        _ slot: DRTBundledPatchSlot,
        preloadedPackage: DecodedPatchPackage? = nil
    ) throws -> Bool {
        try recoverInterruptedTransactions(in: [slot.group])
        let alreadyActive = activeSlot(in: slot.group) == slot
        // La desactivación es una operación local basada en el recibo y el
        // backup verificado. No debe depender de que el catálogo remoto responda.
        if !alreadyActive {
            try ensureRemoteCatalog()
        }
        // Para restaurar, usar solo el recibo original; no volver a descargar
        // un parche ni comprobar su path antes de inspeccionar el respaldo.
        let remotePackage: DecodedPatchPackage?
        if GREEGProtectedPatchDelivery.isEnabled && !alreadyActive {
            if let preloadedPackage {
                remotePackage = preloadedPackage
            } else {
                remotePackage = try bundledPackage(slot).1
            }
        } else {
            remotePackage = nil
        }
        if !alreadyActive {
            // La instalación/importación de paquetes solo es necesaria para
            // activar. Restaurar un recibo no debe depender de Assets ni del catálogo.
            try ensureInstalled(in: slot.group)
            if let remotePackage, let rule = remotePackage.project.rules.first {
                try requireExistingGameTarget(for: slot.group,
                                              relativePathOverride: rule.relativePath,
                                              bundleIDOverride: rule.bundleID)
            } else if !GREEGProtectedPatchDelivery.isEnabled {
                try requireExistingGameTarget(for: slot.group)
            } else {
                throw DRTBundledPatchError.unexpectedContents
            }
        }
        if let previouslyActive = activeSlot(in: slot.group) {
            guard let receipt = latestReceipt(for: previouslyActive)
            else { throw DRTBundledPatchError.unexpectedContents }
            // Dejar que el motor transaccional decida por cada archivo:
            // - replacement SHA-256: restaurar desde el backup verificado;
            // - original SHA-256: dejar intacto, ya está restaurado;
            // - ausente: recuperar solo si existe un original verificado;
            // - cualquier otro contenido: bloquear sin sobrescribirlo.
            // No usar inspectRestore como veto previo: su lista de cambios
            // también incluye originales ya restaurados y estados mixtos válidos.
            try DevicePatchService.restore(receipt: receipt)
            if previouslyActive == slot { return false }
        }

        let package: DecodedPatchPackage
        if let remotePackage {
            package = remotePackage
        } else {
            package = try bundledPackage(slot).1
        }
        _ = try DevicePatchService.apply(project: package.project)
        return true
    }


    /// Restaura TODOS los grupos que tengan un comprobante pendiente,
    /// aunque la selección visual haya cambiado o se haya reiniciado la app.
    /// Usa los respaldos originales; no necesita que el paquete modificado
    /// continúe disponible en Assets ni fuerza restauraciones incompatibles.
    static func deactivateAll() throws -> Int {
        // Restaurar recibos locales no requiere consultar el catálogo remoto.
        let groups: [(group: DRTBundledPatchGroup, name: String)] = [
            (.hologram, "Holograma"),
            (.avatar, "Aim"),
            (.sky, "Cielos Mod")
        ]
        var restored = 0
        var failures: [String] = []

        // Se continúa con los otros grupos aunque uno falle. Nunca declarar
        // éxito total si queda una opción activa o una restauración pendiente.
        for entry in groups {
            guard let slot = activeSlot(in: entry.group) else { continue }
            do {
                guard let receipt = latestReceipt(for: slot) else {
                    throw DRTBundledPatchError.unexpectedContents
                }
                // La restauración transaccional admite estados mixtos seguros:
                // originales ya restaurados, reemplazos aún aplicados y destinos
                // ausentes con respaldo. Los contenidos desconocidos siguen bloqueados.
                try DevicePatchService.restore(receipt: receipt)
                guard activeSlot(in: entry.group) == nil else {
                    throw DRTBundledPatchError.unexpectedContents
                }
                restored += 1
            } catch {
                failures.append(entry.name + ": " + error.localizedDescription)
            }
        }
        if !failures.isEmpty {
            throw DRTCombinedSelectionError.deactivationFailed(
                failures.joined(separator: "\n")
            )
        }
        return restored
    }

    /// El archivo se debe encontrar en el contenedor real antes de empezar.
    /// De lo contrario un paquete podría escribirse en una carpeta vacía
    /// y dar la impresión de haber activado un efecto que el juego no utiliza.
    /// El preflight de combinaciones utiliza la misma ruta validada del
    /// paquete privado que el botón individual. No depende de rutas locales
    /// eliminadas durante la compilación protegida.
    fileprivate static func preflightTarget(for slot: DRTBundledPatchSlot) throws -> DecodedPatchPackage? {
        if GREEGProtectedPatchDelivery.isEnabled {
            // Una sola descarga durante el preflight: el motor reutiliza
            // exactamente los bytes y el path ya verificados.
            let (_, package) = try bundledPackage(slot)
            guard let rule = package.project.rules.first else {
                throw DRTBundledPatchError.unexpectedContents
            }
            try requireExistingGameTarget(for: slot.group,
                                          relativePathOverride: rule.relativePath,
                                          bundleIDOverride: rule.bundleID)
            return package
        }
        try requireExistingGameTarget(for: slot.group)
        return nil
    }

    fileprivate static func requireExistingGameTarget(
        for group: DRTBundledPatchGroup,
        relativePathOverride: String? = nil,
        bundleIDOverride: String? = nil
    ) throws {
        guard let bundleID = bundleIDOverride, !bundleID.isEmpty else {
            throw DRTBundledPatchError.unexpectedContents
        }
        guard let containerPath = ContainerStore.resolveAppContainerPath(bundleID: bundleID),
              ContainerStore.isApplicationContainerPath(containerPath)
        else {
            throw PatchPackageError.targetAppUnavailable(bundleID)
        }
        let relativePath: String
        if let relativePathOverride {
            relativePath = relativePathOverride
        } else {
            switch group {
            case .avatar: relativePath = avatarPath
            case .hologram: relativePath = hologramPath
            case .sky: relativePath = skyPath
            }
        }
        // La verificación de rutas utiliza el mismo permiso temporal que
        // DevicePatchService.apply y restore. No asume acceso al otro sandbox.
        let grant = ContainerStore.grantContainerAccess(containerPath)
        defer { if grant >= 0 { bad_query_release(grant) } }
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
            if let data = NSDataAsset(name: slot.assetName)?.data {
                return data
            }
            // Los originales de Cielos Mod se guardaban directamente como
            // .3105. Su SHA-256 y packageID se validan antes de usarlos.
            if let url = slot.legacySkyResourceURL {
                return try Data(contentsOf: url, options: .mappedIfSafe)
            }
            throw DRTBundledPatchError.missingFile
        }
    }

    private static func bundledPackage(
        _ slot: DRTBundledPatchSlot
    ) throws -> (Data, DecodedPatchPackage) {
        let data: Data
        if GREEGProtectedPatchDelivery.isEnabled {
            // El servidor entrega el .3105 original. No se incluye clave AES.
            data = try GREEGProtectedPatchDelivery.download(slot)
        } else {
            let vault = try encryptedVaultData(for: slot)
            if slot == .greggPersonalizado || slot == .mencho || slot == .pablo || slot == .morado || slot == .celeste || slot.hasUpdatedPackage
                || slot == .neckAntenna || slot == .chestAntenna
                || slot == .dragAntenna
                || (slot.group == .sky && NSDataAsset(name: slot.assetName) == nil) {
                // Ambos archivos .3105 originales se incluyen en NSDataAsset
                // y tienen su propio SHA-256 y packageID. No usan el vault AES.
                data = vault
            } else {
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
            }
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
        if GREEGProtectedPatchDelivery.isEnabled {
            // Los paths solo llegan en paquetes autorizados con hash fijo.
            // Validar además su raíz y rechazar rutas absolutas o externas.
            guard let rule = project.rules.first,
                  (try? PatchPathValidator.canonicalRelativePath(rule.relativePath)) == rule.relativePath,
                  !rule.relativePath.contains(".."),
                  !rule.relativePath.contains("\\"),
                  !rule.relativePath.hasPrefix("/")
            else { throw DRTBundledPatchError.unexpectedContents }
            expectedPath = rule.relativePath
        } else {
            switch slot.group {
            case .avatar: expectedPath = avatarPath
            case .hologram: expectedPath = hologramPath
            case .sky: expectedPath = skyPath
            }
        }
        guard !project.isPrivate,
              project.rules.count == 1,
              (try? PatchPathValidator.canonicalBundleIdentifier(project.rules[0].bundleID))
                  == project.rules[0].bundleID,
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
    /// No busca ni escribe en contenedores ajenos. Las copias se preparan
    /// en el directorio temporal privado, no en Documents ni en Archivos.
    /// Solo se exportan cuando el usuario pulsa Guardar de forma explícita.
    static func prepareOfflineExport(
        for slot: DRTBundledPatchSlot,
        importing source: URL
    ) throws -> DRTOfflinePreparedFiles {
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

        // El sistema puede limpiar estas copias temporales. No usar Documents:
        // eso provoca que los archivos del juego aparezcan en la app Archivos.
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("DRTOfflineExport", isDirectory: true)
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



// MARK: - Configuración local de Holograma + AIM para Atajos de iOS
// GUARDAR solo persiste preferencias. No aplica parches.
struct DRTSavedPatchProfile: Codable {
    // 3105 usa su propio registro. El anterior solo se lee para recuperar
    // selecciones existentes al actualizar, nunca para sobrescribir una nueva.
    private static let legacyStorageKey = "vm.saved-combination.v1"
    private static let storageKey = "greeg.3105.saved-combination.v2"
    private static let filename = "greeg-3105-current-combination.json"

    let hologramID: String
    let aimID: String
    let savedAt: Date

    var hologramSlot: DRTBundledPatchSlot? {
        DRTBundledPatchSlot(rawValue: hologramID)
    }

    var aimSlot: DRTBundledPatchSlot? {
        DRTBundledPatchSlot(rawValue: aimID)
    }

    private static let validHolograms: Set<DRTBundledPatchSlot> = [
        .greggPersonalizado, .cuadros, .neblusa, .tocino, .mencho, .pablo
    ]
    private static let validAims: Set<DRTBundledPatchSlot> = [
        .head, .neck, .neckAntenna, .chest, .chestAntenna,
        .drag, .dragAntenna, .magic
    ]

    private var valid: Bool {
        guard let h = hologramSlot, let a = aimSlot else { return false }
        return Self.validHolograms.contains(h) && Self.validAims.contains(a)
    }

    private static func profileURL() -> URL? {
        guard let root = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first else { return nil }
        return root.appendingPathComponent(filename, isDirectory: false)
    }

    /// Siempre lee la selección actual desde disco. No utiliza un perfil
    /// capturado al crear el atajo ni una copia de la sesión de SwiftUI.
    static func load() -> DRTSavedPatchProfile? {
        if let url = profileURL(), FileManager.default.fileExists(atPath: url.path) {
            // Si el registro nuevo está corrupto, fallar de forma explícita:
            // volver al registro legado reactivaría una selección antigua.
            guard let data = try? Data(contentsOf: url),
                  let item = try? JSONDecoder().decode(Self.self, from: data),
                  item.valid else { return nil }
            return item
        }
        for key in [storageKey, legacyStorageKey] {
            if let data = UserDefaults.standard.data(forKey: key),
               let item = try? JSONDecoder().decode(Self.self, from: data),
               item.valid { return item }
        }
        return nil
    }

    @discardableResult
    static func save(hologram: DRTBundledPatchSlot,
                     aim: DRTBundledPatchSlot) -> Bool {
        guard validHolograms.contains(hologram),
              validAims.contains(aim),
              let url = profileURL() else { return false }
        let item = Self(hologramID: hologram.rawValue,
                        aimID: aim.rawValue, savedAt: Date())
        guard let data = try? JSONEncoder().encode(item) else { return false }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            // Escritura atómica: el atajo ve la selección anterior completa
            // o la nueva completa, nunca media combinación.
            try data.write(to: url, options: .atomic)
            guard let reloaded = load(),
                  reloaded.hologramID == item.hologramID,
                  reloaded.aimID == item.aimID,
                  reloaded.savedAt == item.savedAt else { return false }
            UserDefaults.standard.set(data, forKey: storageKey)
            return true
        } catch {
            return false
        }
    }
}

private enum DRTRemotePatchSelectionStore {
    static func loadIDs(appID: String) -> [String] {
        UserDefaults.standard.stringArray(forKey: "drt.\(appID).remote-option-ids") ?? []
    }

    static func saveIDs(_ ids: [String], appID: String) {
        UserDefaults.standard.set(Array(Set(ids)).sorted(),
                                  forKey: "drt.\(appID).remote-option-ids")
    }

    private static func activeKey(_ appID: String) -> String {
        "drt.\(appID).remote-project-active"
    }

    private static func projectIDKey(_ appID: String) -> String {
        "drt.\(appID).remote-project-id"
    }

    static func activate(configuration: DRTRemoteAppConfiguration) throws -> Bool {
        let selectedIDs = loadIDs(appID: configuration.appID)
        guard !selectedIDs.isEmpty else { return false }
        guard configuration.version > 0 else {
            throw DRTBundledPatchError.unexpectedContents
        }
        let selected = configuration.catalog.options.filter {
            selectedIDs.contains($0.id) && $0.enabled
        }
        guard selected.count == selectedIDs.count else {
            throw DRTBundledPatchError.unexpectedContents
        }
        guard !UserDefaults.standard.bool(forKey: activeKey(configuration.appID)) else {
            throw DRTBundledPatchError.changedTarget
        }

        var rules: [PatchRule] = []
        var bundleIDs = Set<String>()
        var targets = Set<String>()
        for option in selected {
            guard let suppliedBundleID = option.bundleID,
                  let content = option.content,
                  !content.isEmpty, content.utf8.count <= 100_000,
                  !option.paths.isEmpty else {
                throw DRTBundledPatchError.unexpectedContents
            }
            let bundleID = try PatchPathValidator.canonicalBundleIdentifier(suppliedBundleID)
            bundleIDs.insert(bundleID)
            let replacement = Data(content.utf8)
            for suppliedPath in option.paths {
                let relativePath = try PatchPathValidator.canonicalRelativePath(suppliedPath)
                let target = bundleID + "/" + relativePath
                guard targets.insert(target).inserted else {
                    throw DRTBundledPatchError.changedTarget
                }
                rules.append(PatchRule(
                    bundleID: bundleID,
                    relativePath: relativePath,
                    replacementFilename: "remote-\(option.id).dat",
                    replacementData: replacement
                ))
            }
        }
        guard !rules.isEmpty, !bundleIDs.isEmpty else {
            throw DRTBundledPatchError.unexpectedContents
        }

        let defaults = UserDefaults.standard
        let idKey = projectIDKey(configuration.appID)
        let projectID = defaults.string(forKey: idKey).flatMap(UUID.init(uuidString:)) ?? UUID()
        defaults.set(projectID.uuidString, forKey: idKey)
        defaults.set(true, forKey: activeKey(configuration.appID))
        let project = PatchProject(
            id: projectID,
            name: "Remote configuration \(configuration.appID)",
            author: "VM STORE",
            isPrivate: true,
            bundleIdentifiers: bundleIDs.sorted(),
            rules: rules
        )
        do {
            _ = try DevicePatchService.apply(project: project)
            return true
        } catch {
            defaults.set(false, forKey: activeKey(configuration.appID))
            throw error
        }
    }

    static func deactivate(appID: String) throws -> Bool {
        let defaults = UserDefaults.standard
        let active = activeKey(appID)
        guard defaults.bool(forKey: active) else { return false }
        guard let rawID = defaults.string(forKey: projectIDKey(appID)),
              let projectID = UUID(uuidString: rawID),
              let receipt = DevicePatchService.latestReceipt(projectID: projectID) else {
            defaults.set(false, forKey: active)
            defaults.removeObject(forKey: projectIDKey(appID))
            return false
        }
        try DevicePatchService.restore(receipt: receipt)
        defaults.set(false, forKey: active)
        defaults.removeObject(forKey: projectIDKey(appID))
        return true
    }
}

private enum DRTSavedPatchShortcutError: LocalizedError {
    case noSelection
    case notAuthorized
    case unchanged

    var errorDescription: String? {
        switch self {
        case .noSelection:
            return "Primero guarda un holograma y un AIM en X TERMINIO."
        case .notAuthorized:
            return "Abre la app e inicia sesión con una key vigente antes de usar ACTIVAR."
        case .unchanged:
            return "No se pudo confirmar la restauración. Revisa el estado en la app."
        }
    }
}

// El actor evita dos escrituras simultáneas si se ejecutan atajos repetidos.
// No inventa permisos de acceso a los datos de otras aplicaciones.
private actor DRTSavedPatchShortcutCoordinator {
    static let shared = DRTSavedPatchShortcutCoordinator()

    func activate() throws {
        guard DRTShortcutLicenseGuard.canActivate() else {
            throw DRTSavedPatchShortcutError.notAuthorized
        }
        let remoteIDs = DRTRemotePatchSelectionStore.loadIDs(appID: "3105")
        let selection = DRTSavedPatchProfile.load()
        let staticSlots: [DRTBundledPatchSlot]?
        if let selection, let hologram = selection.hologramSlot, let aim = selection.aimSlot {
            staticSlots = [hologram, aim]
        } else {
            staticSlots = nil
        }
        guard staticSlots != nil || !remoteIDs.isEmpty else {
            throw DRTSavedPatchShortcutError.noSelection
        }
        let remoteConfiguration = remoteIDs.isEmpty
            ? nil : try DRTBundledPatchService.fetchRemoteConfiguration()
        if let staticSlots {
            try DRTCombinedPatchCoordinator.apply(staticSlots)
        }
        if let remoteConfiguration {
            do {
                _ = try DRTRemotePatchSelectionStore.activate(configuration: remoteConfiguration)
            } catch {
                if let staticSlots {
                    for slot in staticSlots.reversed()
                    where DRTBundledPatchService.activeSlot(in: slot.group) == slot {
                        _ = try? DRTBundledPatchService.toggle(slot)
                    }
                }
                throw error
            }
        }
    }

    func deactivate() throws -> Int {
        var restored = 0
        if try DRTRemotePatchSelectionStore.deactivate(appID: "3105") {
            restored += 1
        }
        try DRTBundledPatchService.recoverInterruptedTransactions(in: [.hologram, .avatar])
        for group in [DRTBundledPatchGroup.hologram, .avatar] {
            guard let active = DRTBundledPatchService.activeSlot(in: group) else { continue }
            let enabled = try DRTBundledPatchService.toggle(active)
            guard !enabled, DRTBundledPatchService.activeSlot(in: group) != active else {
                throw DRTSavedPatchShortcutError.unchanged
            }
            restored += 1
        }
        return restored
    }
}

// Los App Intents pueden encontrarse en Atajos y solicitan ejecutarse
// en segundo plano sin traer nuestra app al frente del juego.
@available(iOS 16.0, *)
struct DRTActivateSavedCombinationIntent: AppIntent {
    static var title: LocalizedStringResource = "ACTIVAR combinación guardada"
    static var description = IntentDescription(
        "Ejecuta el holograma y el AIM guardados, cuando la app tenga acceso.")
    // Mantener el juego en primer plano. El acceso a otros contenedores
    // sigue sujeto al sandbox y permisos normales de iOS.
    static var openAppWhenRun: Bool = false
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        // AppIntents puede iniciar en el executor principal. La descarga
        // protegida y las operaciones de archivo no deben bloquearlo.
        try await Task.detached(priority: .userInitiated) {
            try await DRTSavedPatchShortcutCoordinator.shared.activate()
        }.value
        return .result(dialog: "Configuración guardada aplicada y comprobada.")
    }
}

@available(iOS 16.0, *)
struct DRTDeactivateSavedCombinationIntent: AppIntent {
    static var title: LocalizedStringResource = "APAGAR combinación guardada"
    static var description = IntentDescription(
        "Restaura únicamente la combinación previamente guardada.")
    // Mantener el juego en primer plano. El acceso a otros contenedores
    // sigue sujeto al sandbox y permisos normales de iOS.
    static var openAppWhenRun: Bool = false
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let count = try await Task.detached(priority: .userInitiated) {
            try await DRTSavedPatchShortcutCoordinator.shared.deactivate()
        }.value
        if count == 0 {
            return .result(dialog: "La combinación guardada no estaba activada.")
        }
        return .result(dialog: "Se restauraron los archivos originales.")
    }
}

// Diagnóstico: no lee contenedores, no aplica parches y no inicia UI.
// Comprobarlo aisla si iOS trae al frente la app por App Intents
// o si la acción de parche requiere un comportamiento incompatible.
@available(iOS 16.0, *)
struct DRTBackgroundProbeIntent: AppIntent {
    static var title: LocalizedStringResource = "PROBAR SIN ABRIR APP"
    static var description = IntentDescription(
        "Comprueba el funcionamiento de Atajos en segundo plano sin cambiar el juego.")
    static var openAppWhenRun: Bool = false
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        return .result(dialog: "Prueba completada. No se modificó ningún archivo.")
    }
}

@available(iOS 16.0, *)
struct DRTPatchAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        // El diagnóstico histórico sigue publicado: algunos atajos personales
        // lo usan para verificar el modo en segundo plano, sin abrir la app.
        AppShortcut(
            intent: DRTBackgroundProbeIntent(),
            phrases: ["Probar segundo plano con \(.applicationName)"],
            shortTitle: "PROBAR SIN ABRIR",
            systemImageName: "checkmark.shield"
        )
        AppShortcut(
            intent: DRTActivateSavedCombinationIntent(),
            phrases: ["Activar mi selección con \(.applicationName)"],
            shortTitle: "ACTIVAR",
            systemImageName: "bolt.shield.fill"
        )
        AppShortcut(
            intent: DRTDeactivateSavedCombinationIntent(),
            phrases: ["Apagar mi selección con \(.applicationName)"],
            shortTitle: "APAGAR",
            systemImageName: "power"
        )
    }
}

private enum DRTShortcutLicenseGuard {
    static func canActivate() -> Bool {
        // Consistente con la key persistente del login: su duración la
        // determina expires_at emitido por el servidor, no un límite fijo
        // de 24 horas desde la última apertura de la app.
        guard AccessKeyStore.load() != nil, !AccessKeyStore.hasExpired() else {
            return false
        }
        let now = Date().timeIntervalSince1970
        if let expiration = UserDefaults.standard.object(
            forKey: "gregg.hack.external.key-expires-at") as? TimeInterval {
            return expiration > now
        }
        // Migración desde versiones antiguas sin fecha almacenada: solo
        // conservar 24 h de gracia y validar de nuevo en la app.
        let last = UserDefaults.standard.double(
            forKey: "gregg.hack.external.last-validation")
        return last > 0 && now >= last && now - last <= 24 * 60 * 60
    }
}

// MARK: - Selección guiada (Visor 3D → Hologramas → AIM → Cielos Mod)
// Las tarjetas cambian una selección pendiente; ningún parche se aplica
// hasta pulsar GUARDAR. La activación se hace desde Atajos. Cada grupo tiene un destino independiente.
private enum DRTPatchUX {
    static let background = Color(red: 0.032, green: 0.014, blue: 0.066)
    static let card = Color(red: 0.090, green: 0.050, blue: 0.130)
    static let violet = Color(red: 0.74, green: 0.24, blue: 1.0)
    static let cyan = Color(red: 0.35, green: 0.85, blue: 1.0)
    static let muted = Color(red: 0.76, green: 0.71, blue: 0.83)
    static let gold = Color(red: 1.00, green: 0.75, blue: 0.12)
    static let goldLight = Color(red: 1.00, green: 0.96, blue: 0.60)
    static let goldDeep = Color(red: 0.55, green: 0.27, blue: 0.04)
    static let goldGradient = LinearGradient(
        colors: [goldLight, gold, goldDeep, goldLight],
        startPoint: .topLeading, endPoint: .bottomTrailing)
}
private enum DRTCombinedSelectionError: LocalizedError {
    case incomplete
    case unsupportedAntenna
    case unexpectedState
    case restorationFailed(String)
    case deactivationFailed(String)
    case preflightFailed(String)

    var errorDescription: String? {
        switch self {
        case .incomplete:
            return "Elige un holograma y un AIM."
        case .unsupportedAntenna:
            return "Esta opción no tiene un paquete CON ANTENA. Selecciona Neck, Body o Drag, o cambia a SIN ANTENA."
        case .unexpectedState:
            return "No se pudo confirmar la activación de una de las opciones."
        case .restorationFailed(let message):
            return "Una opción falló y no se pudo restaurar completamente el estado anterior: " + message
        case .deactivationFailed(let message):
            return "No se pudieron desactivar todas las opciones. Verifica lo siguiente:\n" + message
        case .preflightFailed(let message):
            return "Antes de aplicar se detectaron estos problemas:\n" + message
                + "\nNo se cambió ningún archivo."
        }
    }
}

/// Aplica únicamente hologram y avatar. Cielos Mod fue retirado del menú.
private enum DRTCombinedPatchCoordinator {
    static func apply(_ slots: [DRTBundledPatchSlot]) throws {
        try DRTBundledPatchService.ensureRemoteCatalog()
        try DRTBundledPatchService.recoverInterruptedTransactions(in: slots.map(\.group))
        guard slots.count == 2,
              slots[0].group == .hologram,
              slots[1].group == .avatar else {
            throw DRTCombinedSelectionError.incomplete
        }

        // Comprobar recursos y destinos de los tres grupos ANTES de escribir.
        // El error informa la categoría sin exponer rutas privadas del iPhone.
        var issues: [String] = []
        var prepared: [DRTBundledPatchSlot: DecodedPatchPackage] = [:]
        for slot in slots {
            let label: String
            switch slot.group {
            case .hologram: label = "Holograma"
            case .avatar: label = "AIM"
            case .sky: label = "Cielos Mod"
            }
            if !slot.hasBundledAsset {
                issues.append("\(label) (\(slot.rawValue)): falta el paquete en la IPA")
            }
            do {
                if let verified = try DRTBundledPatchService.preflightTarget(for: slot) {
                    prepared[slot] = verified
                }
            } catch let error as DRTBundledPatchError {
                switch error {
                case .targetMissing:
                    issues.append("\(label): archivo original no encontrado o inaccesible")
                default:
                    issues.append("\(label): " + error.localizedDescription)
                }
            } catch {
                issues.append("\(label): no se pudo acceder al contenedor del juego")
            }
        }
        if !issues.isEmpty {
            throw DRTCombinedSelectionError.preflightFailed(issues.joined(separator: "\n"))
        }
        let baseline = slots.map { DRTBundledPatchService.activeSlot(in: $0.group) }
        do {
            for slot in slots {
                if DRTBundledPatchService.activeSlot(in: slot.group) == slot {
                    continue
                }
                let enabled = try DRTBundledPatchService.toggle(
                    slot, preloadedPackage: prepared[slot]
                )
                guard enabled,
                      DRTBundledPatchService.confirmedActiveSlot(in: slot.group) == slot
                else { throw DRTCombinedSelectionError.unexpectedState }
            }
        } catch {
            // Revertir en orden inverso a la última combinación conocida.
            // No se borra ninguna copia de respaldo ni se falsifica un éxito.
            var failedRestorations: [String] = []
            for (index, selected) in slots.enumerated().reversed() {
                let current = DRTBundledPatchService.activeSlot(in: selected.group)
                guard current != baseline[index] else { continue }
                do {
                    if let previous = baseline[index] {
                        _ = try DRTBundledPatchService.toggle(previous)
                    } else if let current {
                        _ = try DRTBundledPatchService.toggle(current)
                    }
                } catch {
                    failedRestorations.append(selected.group == .avatar
                        ? "AIM" : (selected.group == .hologram ? "Holograma" : "Cielos Mod"))
                }
            }
            if !failedRestorations.isEmpty {
                throw DRTCombinedSelectionError.restorationFailed(
                    failedRestorations.joined(separator: ", "))
            }
            throw error
        }
    }
}

/// Componente compartido entre 3105 y 3106. No muestra URLs ni datos de APIs.
/// Interfaz minimalista: las opciones se muestran directamente sobre negro.
/// La sección de Cielos Mod y todos los fondos/fotografías se eliminaron.
struct DRTSelectionWorkflow: View {
    @State private var hologram: DRTBundledPatchSlot?
    @State private var aim: DRTBundledPatchSlot?
    @AppStorage("greeg.3105.selection.fps144") private var saved144FPS = false
    @State private var prefers144FPS = false
    @State private var withAntenna = false
    @State private var busy = false
    @State private var feedback: String?
    @State private var success = false
    @State private var remoteConfiguration: DRTRemoteAppConfiguration?
    @State private var remoteOptionSelection: Set<String> = []
    @State private var remoteConfigError: String?

    private let holograms: [DRTBundledPatchSlot] = [
        .greggPersonalizado, .cuadros, .neblusa, .tocino, .mencho, .pablo
    ]
    private let aims: [DRTBundledPatchSlot] = [
        .head, .neck, .chest, .drag, .magic
    ]

    private var antennaAllowed: Bool {
        guard let aim else { return false }
        return aim == .neck || aim == .chest || aim == .drag
    }

    private var chosenAim: DRTBundledPatchSlot? {
        guard let aim else { return nil }
        guard withAntenna else { return aim }
        switch aim {
        case .neck: return .neckAntenna
        case .chest: return .chestAntenna
        case .drag: return .dragAntenna
        default: return nil
        }
    }

    private var ready: Bool {
        if hologram == nil && aim == nil {
            return prefers144FPS != saved144FPS
        }
        return hologram != nil && chosenAim != nil
    }

    private var savedSummary: String? {
        if let saved = DRTSavedPatchProfile.load() {
            return "\(saved.hologramID) + \(saved.aimID)" + (saved144FPS ? " · 144 FPS" : "")
        }
        return saved144FPS ? "144 FPS" : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let title = remoteConfiguration?.ui.screens["options"]?.title, !title.isEmpty {
                Text(title)
                    .font(.system(size: 22, weight: .black, design: .rounded))
                    .foregroundStyle(DRTPatchUX.goldGradient)
            }
            if let subtitle = remoteConfiguration?.ui.screens["options"]?.subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(remoteColor(
                        remoteConfiguration?.ui.screens["options"]?.textColor,
                        fallback: DRTPatchUX.muted
                    ))
            }
            section("HOLOGRAMAS", subtitle: "SELECCIONA TU EFECTO",
                    icon: "sparkles", slots: holograms, selected: hologram) { slot in
                hologram = slot
                success = false
            }

            section("AIM", subtitle: "ELIGE UNA OPCIÓN",
                    icon: "scope", slots: aims, selected: aim) { slot in
                aim = slot
                // Switching between antenna-capable and regular slots
                // must not preserve an invalid antenna choice.
                if slot != .neck && slot != .chest && slot != .drag {
                    withAntenna = false
                }
                success = false
            }

            if antennaAllowed {
                VStack(alignment: .leading, spacing: 9) {
                    Label("MODO DE ANTENA", systemImage: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .foregroundStyle(DRTPatchUX.goldGradient)
                    HStack(spacing: 10) {
                        antennaCard("SIN ANTENA", enabled: !withAntenna) {
                            withAntenna = false
                        }
                        antennaCard("CON ANTENA", enabled: withAntenna) {
                            withAntenna = true
                        }
                    }
                }
            }

            section("144 FPS", subtitle: "SOLO SE GUARDA EN ESTA APP", icon: "speedometer") {
                optionButton("144 FPS", icon: "speedometer", selected: prefers144FPS,
                             unselectedText: "SIN SELECCIONAR", identifier: "drt.option.fps144") {
                    prefers144FPS.toggle()
                    success = false
                }
            }

            if let remoteConfiguration {
                let publishedOptions = remoteConfiguration.catalog.options.filter { $0.enabled }
                if !publishedOptions.isEmpty {
                    section("OPCIONES REMOTAS", subtitle: "PUBLICADAS DESDE EL SERVIDOR",
                            icon: "cloud") {
                        ForEach(publishedOptions) { option in
                            optionButton(
                                option.title,
                                icon: option.icon ?? "cloud",
                                selected: remoteOptionSelection.contains(option.id),
                                unselectedText: "REMOTA",
                                identifier: "drt.remote." + option.id
                            ) {
                                if !remoteOptionSelection.insert(option.id).inserted {
                                    remoteOptionSelection.remove(option.id)
                                }
                                success = false
                            }
                        }
                        Button("GUARDAR OPCIONES REMOTAS", action: saveRemoteOptions)
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                            .foregroundStyle(DRTPatchUX.gold)
                            .accessibilityIdentifier("drt.remote.save")
                    }
                }
            }
            if let remoteConfigError {
                Text("No se pudo actualizar el catálogo remoto: " + remoteConfigError)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(action: saveSelection) {
                HStack(spacing: 12) {
                    Image(systemName: success ? "checkmark.shield.fill" : "square.and.arrow.down.fill")
                        .font(.title3)
                    Text(success ? "SELECCIÓN GUARDADA" : "GUARDAR SELECCIÓN")
                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                        .tracking(0.7)
                    Spacer()
                    Image(systemName: "checkmark")
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 17)
                .frame(height: 56)
                .background(
                    LinearGradient(
                        colors: [Color(red: 1, green: 0.92, blue: 0.55),
                                 Color(red: 0.94, green: 0.64, blue: 0.12)],
                        startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 16)
                )
                .overlay(RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.white.opacity(0.35), lineWidth: 1))
                .shadow(color: DRTPatchUX.gold.opacity(ready ? 0.60 : 0), radius: 12)
                .opacity(ready ? 1 : 0.45)
            }
            .disabled(!ready)
            .accessibilityIdentifier("drt.save.selection")

            Text("ACTIVA O APAGA AIM Y HOLOGRAMAS DESDE ATAJOS DE iOS")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .tracking(0.5)
                .foregroundStyle(Color.white.opacity(0.70))
                .fixedSize(horizontal: false, vertical: true)

            if let savedSummary {
                Label("Guardado: \(savedSummary)",
                      systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.green)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        // The background belongs to the parent screen; do not cover the
        // VIP lightning artwork with an opaque fullscreen color here.
        .background {
            if let url = remoteConfiguration?.ui.screens["options"]?.backgroundURL {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.clear
                }
            } else if let color = remoteConfiguration?.ui.screens["options"]?.backgroundColor {
                remoteColor(color, fallback: .clear)
            } else {
                Color.clear
            }
        }
        .tint(remoteColor(remoteConfiguration?.ui.screens["options"]?.accentColor, fallback: DRTPatchUX.gold))
        .alert("RESULTADO", isPresented: Binding(
            get: { feedback != nil },
            set: { if !$0 { feedback = nil } }
        )) {
            Button("ACEPTAR", role: .cancel) { feedback = nil }
        } message: {
            Text(feedback ?? "")
        }
        .task {
            remoteOptionSelection = Set(
                DRTRemotePatchSelectionStore.loadIDs(appID: "3105")
            )
            do {
                let loaded = try await Task.detached(priority: .utility) {
                    try DRTBundledPatchService.fetchRemoteConfiguration()
                }.value
                guard loaded.appID == "3105" else {
                    throw DRTBundledPatchError.unexpectedContents
                }
                remoteConfiguration = loaded
                remoteConfigError = nil
                remoteOptionSelection.formIntersection(
                    Set(loaded.catalog.options.filter { $0.enabled }.map(\.id))
                )
                DRTRemotePatchSelectionStore.saveIDs(
                    Array(remoteOptionSelection), appID: "3105"
                )
            } catch {
                remoteConfigError = error.localizedDescription
            }
        }
        .onAppear {
            prefers144FPS = saved144FPS
            success = saved144FPS
            guard let saved = DRTSavedPatchProfile.load(),
                  let h = saved.hologramSlot, let a = saved.aimSlot
            else { return }
            hologram = h
            switch a {
            case .neckAntenna:
                aim = .neck; withAntenna = true
            case .chestAntenna:
                aim = .chest; withAntenna = true
            case .dragAntenna:
                aim = .drag; withAntenna = true
            default:
                aim = a; withAntenna = false
            }
            success = true
        }
    }

    private func section(_ title: String, subtitle: String, icon: String,
                         slots: [DRTBundledPatchSlot], selected: DRTBundledPatchSlot?,
                         onSelect: @escaping (DRTBundledPatchSlot) -> Void) -> some View {
        section(title, subtitle: subtitle, icon: icon) {
            ForEach(slots, id: \.rawValue) { slot in
                optionButton(titleFor(slot), icon: symbol(for: slot), selected: selected == slot,
                             unselectedText: slot.hasBundledAsset ? "DISPONIBLE" : "PAQUETE PENDIENTE",
                             identifier: "drt.option." + slot.rawValue) {
                    onSelect(slot)
                }
            }
        }
    }

    private func section<Cards: View>(_ title: String, subtitle: String, icon: String,
                                      @ViewBuilder cards: () -> Cards) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(DRTPatchUX.goldGradient)
                    .shadow(color: DRTPatchUX.gold.opacity(0.60), radius: 7)
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 17, weight: .black, design: .rounded))
                        .tracking(1.1)
                        .foregroundStyle(DRTPatchUX.goldGradient)
                        .shadow(color: DRTPatchUX.gold.opacity(0.65), radius: 8)
                    Text(subtitle)
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1.1)
                        .foregroundStyle(DRTPatchUX.goldLight.opacity(0.87))
                }
                Spacer()
            }
            Rectangle()
                .fill(DRTPatchUX.goldGradient)
                .frame(height: 1.4)
                .opacity(0.84)
                .shadow(color: DRTPatchUX.gold.opacity(0.70), radius: 5)
                .padding(.horizontal, 2)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 11),
                                GridItem(.flexible(), spacing: 11)], spacing: 11) {
                cards()
            }
        }
    }

    private func optionButton(_ title: String, icon: String, selected: Bool,
                              unselectedText: String, identifier: String,
                              action: @escaping () -> Void) -> some View {
        Button {
            action()
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            optionCard(title, icon: icon, selected: selected, unselectedText: unselectedText)
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // Tarjetas negro/violeta de alto contraste con borde oro facetado.
    // Se conservan nombres, selecciones y acciones originales.
    private func optionCard(_ title: String, icon: String, selected: Bool,
                            unselectedText: String) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .black))
                    .foregroundStyle(DRTPatchUX.goldGradient)
                    .shadow(color: DRTPatchUX.gold.opacity(0.50), radius: 6)
                Spacer()
                Image(systemName: selected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(selected ? DRTPatchUX.goldLight : DRTPatchUX.gold.opacity(0.72))
            }
            Spacer(minLength: 0)
            Text(title)
                .font(.system(size: 12, weight: .black, design: .rounded))
                .foregroundStyle(DRTPatchUX.goldGradient)
                .shadow(color: DRTPatchUX.gold.opacity(selected ? 0.55 : 0.25), radius: 3)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .minimumScaleFactor(0.80)
            Text(selected ? "SELECCIONADO" : unselectedText)
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(selected ? DRTPatchUX.goldLight : DRTPatchUX.muted)
        }
        .padding(13)
        .frame(maxWidth: .infinity, minHeight: 118, maxHeight: 118, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .fill(LinearGradient(colors: [
                    Color(red: selected ? 0.17 : 0.105, green: 0.052, blue: selected ? 0.20 : 0.137),
                    Color(red: 0.030, green: 0.018, blue: 0.057),
                    Color(red: 0.075, green: 0.032, blue: 0.10)
                ], startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .stroke(DRTPatchUX.goldGradient, lineWidth: selected ? 2.4 : 1.4)
        )
        .overlay(alignment: .top) {
            Capsule()
                .fill(DRTPatchUX.goldGradient)
                .frame(height: 2)
                .opacity(selected ? 0.96 : 0.60)
                .padding(.horizontal, 27)
                .padding(.top, 6)
                .allowsHitTesting(false)
        }
        .shadow(color: DRTPatchUX.gold.opacity(selected ? 0.46 : 0.23),
                radius: selected ? 13 : 7)
    }

    private func antennaCard(_ label: String, enabled: Bool,
                             onTap: @escaping () -> Void) -> some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                Image(systemName: enabled ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(enabled ? DRTPatchUX.goldLight : DRTPatchUX.gold)
                Text(label)
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundStyle(DRTPatchUX.goldGradient)
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 47)
            .background(DRTPatchUX.card.opacity(0.96),
                        in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12)
                .stroke(DRTPatchUX.goldGradient, lineWidth: enabled ? 2.0 : 1.1))
            .shadow(color: DRTPatchUX.gold.opacity(enabled ? 0.35 : 0.14),
                    radius: enabled ? 8 : 4)
        }
        .buttonStyle(.plain)
        .disabled(busy)
    }

    private func symbol(for slot: DRTBundledPatchSlot) -> String {
        slot.group == .hologram ? (slot == .cuadros ? "square.grid.2x2.fill" : "bolt.fill") : "scope"
    }

    private func tint(for slot: DRTBundledPatchSlot) -> Color {
        switch slot.group {
        case .hologram: return slot == .celeste ? DRTPatchUX.cyan : DRTPatchUX.violet
        case .avatar: return Color(red: 1, green: 0.78, blue: 0.26)
        case .sky: return DRTPatchUX.cyan
        }
    }

    private func titleFor(_ slot: DRTBundledPatchSlot) -> String {
        switch slot {
        case .morado: return "HOLOGRAMA MORADO"
        case .celeste: return "HOLOGRAMA CELESTE" // Solo diagnóstico de versiones anteriores.
        case .greggPersonalizado: return "GREGG PERZONALIZADO"
        case .cuadros: return "HOLOGRAMA CUADROS"
        case .neblusa: return "HOLOGRAMA NEBLUSA"
        case .tocino: return "HOLOGRAMA MORTY"
        case .pablo: return "HOLOGRAMA NARCOS P"
        case .mencho: return "HOLOGRAMA BICHO RARO"
        case .head: return "HEAD"
        case .neck: return "NECK"
        case .chest: return "BODY"
        case .drag: return "DRAG"
        case .magic: return "BALAS MÁGICAS"
        default: return slot.rawValue
        }
    }

    private func remoteColor(_ hex: String?, fallback: Color) -> Color {
        guard let hex, hex.hasPrefix("#"),
              let value = UInt64(hex.dropFirst(), radix: 16) else { return fallback }
        return Color(.sRGB,
            red: Double((value >> 16) & 0xff) / 255,
            green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255,
            opacity: 1)
    }

    private func saveRemoteOptions() {
        let allowed = Set(remoteConfiguration?.catalog.options
            .filter { $0.enabled }.map(\.id) ?? [])
        let selected = remoteOptionSelection.intersection(allowed)
        DRTRemotePatchSelectionStore.saveIDs(Array(selected), appID: "3105")
        feedback = selected.isEmpty
            ? "Se retiraron las opciones remotas guardadas."
            : "Se guardaron \\(selected.count) opciones remotas. ACTIVAR y DESACTIVAR las usarán desde Atajos."
        success = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private func saveSelection() {
        guard ready else { return }
        if let hologram, let aim = chosenAim {
            guard DRTSavedPatchProfile.save(hologram: hologram, aim: aim) else {
                feedback = "No se pudo guardar la combinación en este iPhone."
                return
            }
            feedback = "Guardado: \(hologram.rawValue) + \(aim.rawValue)" +
                (prefers144FPS ? " · 144 FPS." : ".")
        } else {
            feedback = "Preferencia de 144 FPS guardada en este iPhone."
        }
        saved144FPS = prefers144FPS
        success = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

}
