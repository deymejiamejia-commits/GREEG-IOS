import CryptoKit
import AppIntents
import Security
import Foundation
import UIKit
import SwiftUI
import CryptoKit
import Security


// MARK: - Identidades remotas 3105 (el binario no integra UUID/SHA de parches)
//
// La app mantiene una copia en Keychain únicamente después de recibirla del
// servidor con una key autorizada. Los bytes NO se incorporan a la IPA.
enum DRTPrivatePatchMetadata {
    struct Entry: Codable {
        let packageID: UUID
        let sha256: String
        let legacyID: UUID?
        let displayName: String?
        let imageURL: String?
        let enabled: Bool?
        let deleted: Bool?
        let generation: Int?
        let category: String?
        let targetPath: String?
    }

    struct RemoteAsset: Codable {
        let displayName: String
        let category: String
        let url: String
        let contentType: String?
        let fileName: String?
        let materialAssetKey: String?
        let textureAssetKeys: [String]?
    }

    private struct Catalog: Decodable {
        let version: Int
        let app_id: String
        let slots: [String: Entry]
        let backgroundImageURL: String?
        let ui_config: String?
        let ui_version: Int?
        let remote_assets: [String: RemoteAsset]?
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

        func backgroundImageURL() -> URL? {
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
            guard let value = current?.backgroundImageURL,
                  let url = URL(string: value),
                  url.scheme?.lowercased() == "https",
                  url.host != nil else { return nil }
            return url
        }

        func fresh(maxAge: TimeInterval) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard current != nil, let refreshedAt else { return false }
            return Date().timeIntervalSince(refreshedAt) < maxAge
        }

        func uiConfigData() -> Data? {
            lock.lock()
            defer { lock.unlock() }
            guard let raw = current?.ui_config, !raw.isEmpty else { return nil }
            return Data(raw.utf8)
        }
        func remoteAssets() -> [String: RemoteAsset] {
            lock.lock()
            defer { lock.unlock() }
            return current?.remote_assets ?? [:]
        }
        func remoteAssetsData() -> Data? {
            lock.lock()
            defer { lock.unlock() }
            guard let values = current?.remote_assets else { return nil }
            return try? JSONEncoder().encode(values)
        }
        func entriesData() -> Data? {
            lock.lock()
            defer { lock.unlock() }
            guard let values = current?.slots else { return nil }
            return try? JSONEncoder().encode(values)
        }
        func remoteModel3DURL() -> URL? {
            lock.lock()
            defer { lock.unlock() }
            guard let raw = current?.ui_config,
                  let data = raw.data(using: .utf8),
                  let config = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let key = config["model3DURL"] as? String,
                  let asset = current?.remote_assets?[key],
                  asset.category == "model3d",
                  let url = URL(string: asset.url),
                  url.scheme?.lowercased() == "https", url.host != nil else { return nil }
            return url
        }

        private func isValid(_ manifest: Catalog) -> Bool {
            // Debe coincidir con los 25 paquetes .3105 habilitados (8 INICIO, 8 hologramas, 9 texturas).
            // en catalog_assets. Las imágenes de vista previa no son paquetes.
            let requiredSlots: Set<String> = [
                // INICIO: 8 paquetes .3105
                "head", "neck", "chest", "drag",
                "head_antena", "body_antena", "neck_antena", "drag_antena",
                // HOLOGRAMAS: claves públicas de slot del gateway privado (no asset_key de Storage).
                "bubbles", "nexus_logo", "holo_personaje", "pablo",
                "mencho", "holo_morty", "holo_bicho_verde", "holo_gregg",
                // CIELO MOD fue retirado del catálogo de la aplicación.
                // TEXTURAS: claves de slot del gateway privado.
                "texture_goku", "texture_gordo", "texture_javier_miller",
                "texture_maduro_nike", "texture_maduro_normal", "texture_maduro_preso_2",
                "texture_presidente_el_salvador", "texture_zelika_gordo", "texture_zelika_normal"
            ]
            // El servidor y el cliente deben aceptar exactamente el mismo catálogo.
            // No se permiten slots adicionales aunque tengan nombres sintácticamente válidos.
            let allowedSlots = requiredSlots
            let receivedSlots = Set(manifest.slots.keys)
            guard manifest.version == 2,
                  manifest.app_id == "3105",
                  requiredSlots.isSubset(of: receivedSlots),
                  receivedSlots.isSubset(of: allowedSlots) else {
                return false
            }
            if let rawBackground = manifest.backgroundImageURL {
                guard rawBackground.utf8.count <= 1_500,
                      let url = URL(string: rawBackground),
                      url.scheme?.lowercased() == "https",
                      url.host != nil else { return false }
            }
            for (_, item) in manifest.slots {
                guard item.sha256.utf8.count == 64,
                      item.sha256.utf8.allSatisfy({
                        ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102)
                      }) else { return false }
                if let name = item.displayName {
                    guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                          name.utf8.count <= 48,
                          name.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
                        return false
                    }
                }
                if let rawURL = item.imageURL {
                    guard rawURL.utf8.count <= 1_500,
                          let url = URL(string: rawURL),
                          url.scheme?.lowercased() == "https",
                          url.host != nil else { return false }
                }
                if let targetPath = item.targetPath {
                    guard !targetPath.isEmpty, targetPath.utf8.count <= 512,
                          !targetPath.hasPrefix("/"), !targetPath.contains("\\"),
                          !targetPath.contains("?"), !targetPath.contains("#"),
                          !targetPath.split(separator: "/").contains("..") else { return false }
                }
                if let generation = item.generation, generation < 0 { return false }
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
    static func recentlyUpdated() -> Bool { shared.fresh(maxAge: 120) }
    static func backgroundImageURL() -> URL? { shared.backgroundImageURL() }
    static func update(_ raw: Data) throws { try shared.update(raw) }
    static func remoteUIConfigData() -> Data? { shared.uiConfigData() }
    static func remoteAssets() -> [String: RemoteAsset] { shared.remoteAssets() }
    static func remoteAssetsData() -> Data? { shared.remoteAssetsData() }
    static func entriesData() -> Data? { shared.entriesData() }
    static func remoteModel3DURL() -> URL? { shared.remoteModel3DURL() }

    static func displayName(for slot: DRTBundledPatchSlot) -> String? {
        guard let value = entry(for: slot.privateCatalogKey)?.displayName?
            .trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }

    static func imageURL(for slot: DRTBundledPatchSlot) -> URL? {
        guard let value = entry(for: slot.privateCatalogKey)?.imageURL,
              let url = URL(string: value), url.scheme?.lowercased() == "https", url.host != nil else {
            return nil
        }
        return url
    }

    static func isEnabled(_ slot: DRTBundledPatchSlot) -> Bool {
        guard let metadata = entry(for: slot.privateCatalogKey) else { return false }
        return metadata.enabled != false && metadata.deleted != true
    }
}

// MARK: - 3105: distribución privada de paquetes (optativa)
//
// El modo protegido solo se activa cuando Codemagic inserta el endpoint HTTPS.
// No altera el motor KERNAL ni guarda los paquetes descargados en Documents.

/// Descarga remota bajo demanda; no se guardan paquetes de activación en el dispositivo.
/// en segundo plano. La clave AES-GCM vive en Keychain y los bytes nunca quedan
/// en claro en disco. El catálogo remoto sigue validándose antes de cada activación.
// Paquetes privados preparados para Atajos: solo se conserva ciphertext autenticado.
// La clave AES-GCM es única por instalación y permanece en Keychain.
private enum DRTShortcutPackageCache {
    private static let service = "com.greeg.3105.shortcut-package-cache"

    private enum CacheError: Error {
        case keychain(OSStatus)
        case invalidPackage
        case unavailable
    }

    private static func encryptionKey() throws -> SymmetricKey {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "aes-gcm-cache-key",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let lookupStatus = SecItemCopyMatching(query as CFDictionary, &result)
        if lookupStatus == errSecSuccess,
           let raw = result as? Data, raw.count == 32 {
            return SymmetricKey(data: raw)
        }
        guard lookupStatus == errSecItemNotFound else {
            throw CacheError.keychain(lookupStatus)
        }

        let raw = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        var insert: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "aes-gcm-cache-key",
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        insert[kSecValueData as String] = raw
        let addStatus = SecItemAdd(insert as CFDictionary, nil)
        if addStatus == errSecSuccess {
            return SymmetricKey(data: raw)
        }
        if addStatus == errSecDuplicateItem {
            var existing: CFTypeRef?
            let retryStatus = SecItemCopyMatching(query as CFDictionary, &existing)
            if retryStatus == errSecSuccess,
               let existingRaw = existing as? Data, existingRaw.count == 32 {
                return SymmetricKey(data: existingRaw)
            }
        }
        throw CacheError.keychain(addStatus)
    }

    private static func fileURL(for slot: DRTBundledPatchSlot) -> URL? {
        guard let root = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first else { return nil }
        return root
            .appendingPathComponent("DRTPrivateShortcutPackages", isDirectory: true)
            .appendingPathComponent(slot.rawValue + ".sealed", isDirectory: false)
    }

    private static func authenticatedData(for slot: DRTBundledPatchSlot) -> Data {
        let generation = DRTPrivatePatchMetadata.entry(for: slot.privateCatalogKey)?.generation ?? 0
        let identity = [
            "3105",
            slot.rawValue,
            slot.privateCatalogKey,
            slot.packageID.uuidString,
            String(generation),
            slot.bundledSHA256
        ].joined(separator: "|")
        return Data(identity.utf8)
    }

    static func store(_ data: Data, for slot: DRTBundledPatchSlot) throws {
        guard !data.isEmpty, data.count <= 32 * 1024 * 1024,
              slot.bundledSHA256.count == 64,
              let url = fileURL(for: slot) else {
            throw CacheError.invalidPackage
        }
        let key = try encryptionKey()
        let sealed = try AES.GCM.seal(data, using: key, authenticating: authenticatedData(for: slot))
        guard let combined = sealed.combined else { throw CacheError.invalidPackage }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try combined.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func load(for slot: DRTBundledPatchSlot) -> Data? {
        guard let url = fileURL(for: slot),
              let combined = try? Data(contentsOf: url),
              !combined.isEmpty, combined.count <= 32 * 1024 * 1024 + 64,
              let key = try? encryptionKey() else { return nil }
        do {
            let box = try AES.GCM.SealedBox(combined: combined)
            let data = try AES.GCM.open(box, using: key, authenticating: authenticatedData(for: slot))
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard digest == slot.bundledSHA256 else {
                try? FileManager.default.removeItem(at: url)
                return nil
            }
            return data
        } catch {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
    }
}

enum GREEGProtectedPatchDelivery {
    enum DeliveryError: LocalizedError {
        case invalidConfiguration, missingLicense, missingDeviceID
        case mainThreadRequest, requestTimedOut, transportFailure
        case forbidden, invalidPayload
        case decryptionFailed(String)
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
            case .decryptionFailed(let reason): return "No se pudo descifrar la respuesta privada: \\(reason)"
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

    // El paso minimize_release_surface.py elimina la clave del Info.plist
    // y la inyecta como bytes ofuscados en DRTObfuscatedEndpoints para Release.
    // Leer el plist en Release dejaba isEnabled=false y bloqueaba TODO el catálogo.
    static var configuredBaseURL: String {
#if DEBUG
        return Bundle.main.object(forInfoDictionaryKey: "GREEG_3105_PATCH_API_URL") as? String ?? ""
#else
        return DRTObfuscatedEndpoints.patchAPIURL
#endif
    }

    static var isEnabled: Bool {
        let value = configuredBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: value) else { return false }
        return url.scheme?.lowercased() == "https" && url.host != nil
    }

    private static func url(for slot: DRTBundledPatchSlot) throws -> URL {
        let candidate = URL(string: configuredBaseURL.trimmingCharacters(in: .whitespacesAndNewlines))
        guard let base = candidate,
              base.scheme?.lowercased() == "https",
              base.host != nil, base.user == nil, base.password == nil,
              base.query == nil, base.fragment == nil
        else { throw DeliveryError.invalidConfiguration }
        return base.appendingPathComponent("api/v1/patches", isDirectory: true)
            .appendingPathComponent(slot.privateCatalogKey)
    }

    static func refreshCatalog(force: Bool = false) throws {
        guard isEnabled else { throw DeliveryError.invalidConfiguration }
        if !force && DRTPrivatePatchMetadata.recentlyUpdated() { return }
        // Two levels are checked: the key server authorises the request, and
        // private Storage holds the metadata and original package content.
        let url = try url(for: .head)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("catalog")
        let raw = try post(to: url, maximumBytes: 256 * 1024)
        try DRTPrivatePatchMetadata.update(raw)
    }

    static func download(_ slot: DRTBundledPatchSlot) throws -> Data {
        guard isEnabled else { throw DeliveryError.invalidConfiguration }
        try refreshCatalog()
        guard DRTPrivatePatchMetadata.isEnabled(slot) else { throw DRTBundledPatchError.optionUnavailable }
        return try post(to: url(for: slot), maximumBytes: 32 * 1024 * 1024)
    }

    // Elimina únicamente la carpeta de caché en claro de versiones antiguas.
    // La caché cifrada DRTPrivateShortcutPackages nunca se borra aquí.
    static func purgeLegacyPackageCache() {
        guard let root = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first else { return }
        let directory = root.appendingPathComponent("DRTShortcutPackages", isDirectory: true)
        try? FileManager.default.removeItem(at: directory)
    }

    private static func post(to endpoint: URL, maximumBytes: Int) throws -> Data {
        guard !Thread.isMainThread else { throw DeliveryError.mainThreadRequest }
        // Un 503/502/504 temporal no debe abortar la carga de catálogo a la
        // primera. Cada intento vuelve a crear el desafío de atestación.
        for attempt in 0..<3 {
            do {
                return try postOnce(to: endpoint, maximumBytes: maximumBytes)
            } catch {
                if let attestation = error as? DRTClientAttestation.AttestationError,
                   case .serverRejected(let status) = attestation,
                   status == 401 || status == 403 {
                    throw DeliveryError.forbidden
                }
                guard attempt < 2, isTransientDeliveryError(error) else { throw error }
                Thread.sleep(forTimeInterval: attempt == 0 ? 0.6 : 1.4)
            }
        }
        throw DeliveryError.transportFailure
    }

    private static func isTransientDeliveryError(_ error: Error) -> Bool {
        func transient(_ status: Int) -> Bool {
            [429, 500, 502, 503, 504].contains(status)
        }
        if let delivery = error as? DeliveryError {
            switch delivery {
            case .requestTimedOut, .transportFailure:
                return true
            case .httpStatus(let status):
                return transient(status)
            default:
                return false
            }
        }
        if let attestation = error as? DRTClientAttestation.AttestationError {
            switch attestation {
            case .timeout, .transport:
                return true
            case .serverRejected(let status):
                return transient(status)
            default:
                return false
            }
        }
        return false
    }

    private static func postOnce(to endpoint: URL, maximumBytes: Int) throws -> Data {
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
        let attestedPayload = try DRTClientAttestation.attestedPayload(
            endpoint: endpoint, appID: "3105", license: key,
            deviceID: deviceID, session: session
        )
        request.httpBody = try JSONSerialization.data(
            withJSONObject: attestedPayload, options: [.sortedKeys]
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
        guard let encrypted = data, !encrypted.isEmpty,
              encrypted.count <= maximumBytes * 2 + 16_384 else {
            throw DeliveryError.invalidPayload
        }
        do {
            return try DRTClientAttestation.decryptResponse(
                encrypted, endpoint: endpoint, appID: "3105",
                deviceID: deviceID, attestedPayload: attestedPayload,
                maximumBytes: maximumBytes
            )
        } catch let attestationError as DRTClientAttestation.AttestationError {
            throw DeliveryError.decryptionFailed(attestationError.localizedDescription)
        } catch {
            throw DeliveryError.decryptionFailed(error.localizedDescription)
        }
    }
}

/// Los parches de un mismo grupo comparten un archivo de destino. Mantener
/// una sola opción activa por grupo protege las copias de restauración.
enum DRTBundledPatchGroup: Equatable { case avatar, hologram, sky, textures }

enum DRTRemoteOptionSelectionStore {
    private static func storageKey(for group: DRTBundledPatchGroup) -> String {
        switch group {
        case .avatar: return "nexus.remote-option.control"
        case .hologram: return "nexus.remote-option.hologram"
        case .textures: return "nexus.remote-option.texture"
        case .sky: return "nexus.remote-option.sky"
        }
    }

    static func selectedKey(for group: DRTBundledPatchGroup) -> String? {
        UserDefaults.standard.string(forKey: storageKey(for: group))
    }

    static func select(_ key: String?, for group: DRTBundledPatchGroup) {
        let storageKey = storageKey(for: group)
        if let key, key.range(of: "^[a-z][a-z0-9_]{1,49}$", options: .regularExpression) != nil {
            UserDefaults.standard.set(key, forKey: storageKey)
        } else {
            UserDefaults.standard.removeObject(forKey: storageKey)
        }
    }
}

enum DRTBundledPatchSlot: String, CaseIterable {
    case head = "HEAD"
    case headAntenna = "HEAD_ANTENA"
    case neck = "NECK"
    case chest = "CHEST"
    case magic = "MAGIC"
    case drag = "DRAG"
    case bubbles = "BUBBLES"
    case nexusLogo = "NEXUS_LOGO"
    case aimCustom = "AIM_CUSTOM"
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
    case goku = "GOKU"
    case gordo = "GORDO"
    case zelikaGordo = "ZELIKA_GORDO"
    case javierMiller = "JAVIER_MILLER"
    case maduroPreso2 = "MADURO_PRESO_2"
    case holoPersonaje = "HOLO_PERSONAJE"
    case holoMorty = "HOLO_MORTY"
    case holoBichoRaro = "HOLO_BICHO_RARO"
    case holoGreggLogo = "HOLO_GREGG_LOGO"
    case skyMia = "SKY_MIA"
    case skyScarface = "SKY_SCARFACE"
    case skyNexus = "SKY_NEXUS"
    case textureGoku = "TEXTURE_GOKU"
    case textureGordo = "TEXTURE_GORDO"
    case textureJavierMiller = "TEXTURE_JAVIER_MILLER"
    case textureMaduroNike = "TEXTURE_MADURO_NIKE"
    case textureMaduroPreso2 = "TEXTURE_MADURO_PRESO_2"
    case textureMaduroNormal = "TEXTURE_MADURO_NORMAL"
    case texturePresidenteElSalvador = "TEXTURE_PRESIDENTE_EL_SALVADOR"
    case textureZelikaGordo = "TEXTURE_ZELIKA_GORDO"
    case textureZelikaNormal = "TEXTURE_ZELIKA_NORMAL"
    case remoteControlOption = "REMOTE_CONTROL_OPTION"
    case remoteHologramOption = "REMOTE_HOLOGRAM_OPTION"
    case remoteTextureOption = "REMOTE_TEXTURE_OPTION"

    /// Canonical private catalog keys shared with 3106.
    /// Keep legacy enum raw values for old receipts and map only at the catalog boundary.
    var privateCatalogKey: String {
        switch self {
        // Los nombres de interfaz/recibos se traducen a las claves de slot
        // que acepta /api/v1/patches/{slot}; el gateway las resuelve a
        // los asset_key reales del almacenamiento privado.
        // El gateway traduce estas claves a los asset_key privados de Storage.
        case .tocino, .holoMorty: return "holo_morty"
        case .mencho: return "mencho"
        case .holoBichoRaro: return "holo_bicho_verde"
        case .greggPersonalizado, .holoGreggLogo: return "holo_gregg"
        case .mia, .skyMia: return "sky_mia"
        case .scarface, .skyScarface: return "sky_scarface"
        case .skyNexus, .cartas: return "sky_nexus"
        case .neckAntenna: return "neck_antena"
        case .chestAntenna: return "body_antena"
        case .dragAntenna: return "drag_antena"
        case .nexusLogo: return "nexus_logo"
        case .bubbles: return "bubbles"
        case .pablo: return "pablo"
        case .holoPersonaje: return "holo_personaje"
        case .textureMaduroPreso2: return "texture_maduro_preso_2"
        case .texturePresidenteElSalvador: return "texture_presidente_el_salvador"
        case .remoteControlOption: return DRTRemoteOptionSelectionStore.selectedKey(for: .avatar) ?? ""
        case .remoteHologramOption: return DRTRemoteOptionSelectionStore.selectedKey(for: .hologram) ?? ""
        case .remoteTextureOption: return DRTRemoteOptionSelectionStore.selectedKey(for: .textures) ?? ""
        default: return rawValue.lowercased()
        }
    }

    /// Todos los hologramas de este catálogo deben sustituir el mismo recurso
    /// shaders del juego. La huella evita que un paquete mal asociado escriba
    /// sobre otro archivo del contenedor.
    var expectedProtectedRelativePathSHA256: String? {
        // Only these legacy packages have a verified exact path in the staging manifest.
        switch self {
        case .mencho, .tocino, .holoMorty, .holoBichoRaro:
            return "38cb0d63890d12a99a45be66dff18f76771dc9b42860fbfe0c7f70d9013c020d"
        default:
            return nil
        }
    }

    /// Each patch category must target its own game resource family.
    var expectedProtectedTargetFilenamePrefix: String? {
        switch group {
        // El paquete firmado define el path AIM exacto. No imponer un nombre
        // de archivo no verificado: preflight valida ruta, contenedor y hash.
        case .avatar: return nil
        case .hologram: return "shaders."
        case .sky: return "optionalmap_pony."
        case .textures: return nil
        }
    }

    /// Los paquetes nuevos se integran como recursos de datos en Assets.xcassets.
    /// Hasta que estén presentes se conserva el comportamiento local anterior.
    // ID de recibo antiguo autorizado, entregado por el servidor privado.
    var legacyPackageID: UUID? {
        DRTPrivatePatchMetadata.entry(for: privateCatalogKey)?.legacyID
    }

    // Verificar también los paquetes divididos en siete recursos. Una opción
    // sin datos reales nunca se anuncia como disponible.
    var hasBundledAsset: Bool {
        GREEGProtectedPatchDelivery.isEnabled && DRTPrivatePatchMetadata.isEnabled(self)
    }

    var group: DRTBundledPatchGroup {
        switch self {
        case .head, .headAntenna, .neck, .chest, .magic, .drag, .aimCustom, .neckAntenna, .chestAntenna, .dragAntenna: return .avatar
        case .pablo, .mencho, .neblusa, .cuadros, .tocino, .morado, .celeste, .greggPersonalizado, .holoPersonaje, .holoMorty, .holoBichoRaro, .holoGreggLogo, .bubbles, .nexusLogo: return .hologram
                case .mia, .scarface, .cartas, .skyMia, .skyScarface, .skyNexus: return .sky
        case .goku, .gordo, .zelikaGordo, .javierMiller, .maduroPreso2,
             .textureGoku, .textureGordo, .textureJavierMiller, .textureMaduroNike,
             .textureMaduroPreso2, .textureMaduroNormal, .texturePresidenteElSalvador, .textureZelikaGordo,
             .textureZelikaNormal: return .textures
        case .remoteControlOption: return .avatar
        case .remoteHologramOption: return .hologram
        case .remoteTextureOption: return .textures
        }
    }

    var isRemoteCatalogOption: Bool {
        switch self {
        case .remoteControlOption, .remoteHologramOption, .remoteTextureOption: return true
        default: return false
        }
    }

    var storageKey: String {
        isRemoteCatalogOption ? rawValue + "_" + privateCatalogKey : rawValue
    }

    // Los UUID y SHA concretos no forman parte del binario iOS.
    // Sin una respuesta previamente autorizada, se falla de forma segura.
    var packageID: UUID {
        DRTPrivatePatchMetadata.entry(for: privateCatalogKey)?.packageID ?? UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
    }

    var bundledSHA256: String {
        DRTPrivatePatchMetadata.entry(for: privateCatalogKey)?.sha256 ?? ""
    }

}

enum DRTBundledPatchError: LocalizedError {
    case missingFile
    case unexpectedContents
    case changedTarget
    case targetMissing
    case optionUnavailable

    var errorDescription: String? {
        switch self {
        case .missingFile:
            return "No se pudo obtener el paquete desde el catálogo privado. No se aplicó ningún cambio."
        case .unexpectedContents:
            return "El paquete no coincide con su firma o contenido esperado. No se aplicó ningún cambio."
        case .changedTarget:
            return "El archivo del juego cambió desde la última activación. Se detuvo la operación para proteger el respaldo."
        case .targetMissing:
            return "No se encontró el archivo original del juego en la ruta configurada, o iOS no permite acceder a él. Comprueba la versión del juego y los permisos; no se aplicó ningún cambio."
        case .optionUnavailable:
            return "Esta opción fue eliminada del catálogo. Guarda otra opción antes de activar desde Atajos."
        }
    }
}

enum DRTBundledPatchService {
    static func ensureRemoteCatalog() throws {
        guard GREEGProtectedPatchDelivery.isEnabled else {
            throw GREEGProtectedPatchDelivery.DeliveryError.invalidConfiguration
        }
        try GREEGProtectedPatchDelivery.refreshCatalog(force: true)
    }

    /// Descarga y verifica la combinación mientras la app está abierta.
    /// ACTIVAR solo hace lectura local de estos paquetes, evitando agotar
    /// el tiempo de ejecución de App Intents en segundo plano.
    static func prepareShortcutPackages(_ slots: [DRTBundledPatchSlot]) throws {
        guard GREEGProtectedPatchDelivery.isEnabled else {
            throw GREEGProtectedPatchDelivery.DeliveryError.invalidConfiguration
        }
        // El catálogo recién comprobado por GUARDAR se reutiliza; si venció,
        // refreshCatalog lo consulta de nuevo antes de preparar los paquetes.
        try GREEGProtectedPatchDelivery.refreshCatalog(force: false)
        GREEGProtectedPatchDelivery.purgeLegacyPackageCache()
        guard (1...4).contains(slots.count), Set(slots.map { String(describing: $0.group) }).count == slots.count else {
            throw DRTCombinedSelectionError.incomplete
        }
        for slot in slots {
            guard DRTPrivatePatchMetadata.isEnabled(slot) else {
                throw DRTBundledPatchError.optionUnavailable
            }
            // Guardar para Atajos solo descarga y verifica el paquete privado.
            // No debe exigir acceso al contenedor de Free Fire; esa comprobación
            // se realiza al activar, dentro del preflight protegido.
            let (data, _) = try bundledPackage(slot, resolveSkyTarget: false, refreshCatalog: false)
            try DRTShortcutPackageCache.store(data, for: slot)
        }
    }

    static func refreshRemoteCatalogNow() throws {
        // ACTIVAR desde Atajos conserva su comprobación remota forzada.
        guard GREEGProtectedPatchDelivery.isEnabled else {
            throw GREEGProtectedPatchDelivery.DeliveryError.invalidConfiguration
        }
        try GREEGProtectedPatchDelivery.refreshCatalog(force: true)
    }

    /// Guarda puede reutilizar el catálogo privado comprobado durante 120 s.
    /// No cambia la comprobación forzada que se ejecuta al activar.
    static func refreshRemoteCatalogIfNeeded() throws {
        guard GREEGProtectedPatchDelivery.isEnabled else {
            throw GREEGProtectedPatchDelivery.DeliveryError.invalidConfiguration
        }
        try GREEGProtectedPatchDelivery.refreshCatalog(force: false)
    }

    // Capa de protección para que un ZIP de la IPA no contenga archivos .3105
    // visibles. La clave está en el ejecutable: no sustituye un servidor de
    // licencias ni evita la extracción por ingeniería inversa.

    /// Instala copias en la biblioteca de Parches que trae 3105, sin aplicar
    /// ningún reemplazo a Free Fire al iniciar la app.
    static func ensureInstalled(in group: DRTBundledPatchGroup? = nil) throws {
        // No se importan paquetes desde recursos locales de la aplicación.
        try ensureRemoteCatalog()
    }

    // Prefer the current catalog identities over legacy aliases that share the same package ID.
    private static var statusOrderedSlots: [DRTBundledPatchSlot] {
        let canonical: [DRTBundledPatchSlot] = [.holoMorty, .holoBichoRaro, .holoGreggLogo]
        return canonical + DRTBundledPatchSlot.allCases.filter {
            !canonical.contains($0) && (!$0.isRemoteCatalogOption || !$0.privateCatalogKey.isEmpty)
        }
    }

    static func activeSlot(in group: DRTBundledPatchGroup = .avatar) -> DRTBundledPatchSlot? {
        statusOrderedSlots.first { slot in
            slot.group == group && confirmedReceipt(for: slot) != nil
        }
    }

    /// Recover interrupted "prepared" journals before a new activation or
    /// deactivation. PatchTransaction.restore validates each current target
    /// against its original/replacement digest and refuses unknown contents.
    static func recoverInterruptedTransactions(in groups: [DRTBundledPatchGroup]) throws {
        for slot in DRTBundledPatchSlot.allCases where groups.contains(slot.group) &&
            (!slot.isRemoteCatalogOption || !slot.privateCatalogKey.isEmpty) {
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
        statusOrderedSlots.first { slot in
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
        preloadedPackage: DecodedPatchPackage? = nil,
        forceReapply: Bool = false
    ) throws -> Bool {
        try recoverInterruptedTransactions(in: [slot.group])
        let alreadyActive = activeSlot(in: slot.group) == slot
        // La desactivación es una operación local basada en el recibo y el
        // backup verificado. No debe depender de que el catálogo remoto responda.
        if !alreadyActive || forceReapply {
            // Una combinación ya validó el catálogo y preparó todos sus paquetes
            // antes de escribir. Reutilizar ese paquete evita repetir llamadas
            // de red dentro del tiempo limitado de ejecución de Atajos.
            if preloadedPackage == nil {
                try ensureRemoteCatalog()
            }
        }
        // Para restaurar, usar solo el recibo original; no volver a descargar
        // un parche ni comprobar su path antes de inspeccionar el respaldo.
        let remotePackage: DecodedPatchPackage?
        if !alreadyActive || forceReapply {
            remotePackage = try preloadedPackage ?? bundledPackage(slot).1
        } else {
            remotePackage = nil
        }
        if !alreadyActive || forceReapply {
            // El coordinador de combinación ya validó el catálogo cuando
            // proporciona un paquete preloaded. Las acciones individuales
            // conservan su comprobación remota habitual.
            if preloadedPackage == nil {
                try ensureInstalled(in: slot.group)
            }
            guard let remotePackage, let rule = remotePackage.project.rules.first else {
                throw DRTBundledPatchError.unexpectedContents
            }
            try requireExistingGameTarget(for: slot.group,
                                          relativePathOverride: rule.relativePath,
                                          bundleIDOverride: rule.bundleID)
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
            if previouslyActive == slot && !forceReapply { return false }
        }

        guard let package = remotePackage else {
            throw GREEGProtectedPatchDelivery.DeliveryError.invalidConfiguration
        }
        _ = try DevicePatchService.apply(project: package.project)
        return true
    }


    /// APAGAR restaura recibos actuales y heredados: INICIO, HOLOGRAMAS,
    /// CIELO MOD (solo limpieza de instalaciones antiguas) y TEXTURAS.
    /// CIELO MOD no se ofrece como opción seleccionable en la interfaz actual.
    static func deactivateAll() throws -> Int {
        // APAGAR restaura únicamente los grupos vigentes de la interfaz.
        // Cielo MOD no forma parte del catálogo actual ni de esta acción.
        try recoverInterruptedTransactions(in: [.hologram, .avatar, .textures])
        let groups: [(group: DRTBundledPatchGroup, name: String)] = [
            (.hologram, "Hologramas"),
            (.avatar, "INICIO"),
            (.textures, "Texturas")
        ]
        var restored = 0
        var failures: [String] = []

        // Puede haber más de un recibo histórico activo dentro del mismo grupo.
        // Se restauran uno por uno, sin depender de la selección guardada.
        for entry in groups {
            while let slot = activeSlot(in: entry.group) {
                do {
                    guard let receipt = latestReceipt(for: slot) else {
                        throw DRTBundledPatchError.unexpectedContents
                    }
                    // La restauración transaccional admite estados mixtos seguros:
                    // originales ya restaurados, reemplazos aún aplicados y destinos
                    // ausentes con respaldo. Los contenidos desconocidos siguen bloqueados.
                    try DevicePatchService.restore(receipt: receipt)
                    guard confirmedReceipt(for: slot) == nil else {
                        throw DRTBundledPatchError.unexpectedContents
                    }
                    restored += 1
                } catch {
                    failures.append(entry.name + ": " + error.localizedDescription)
                    // Evitar un bucle si el recibo de este grupo no se pudo restaurar.
                    break
                }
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
        guard GREEGProtectedPatchDelivery.isEnabled else {
            throw GREEGProtectedPatchDelivery.DeliveryError.invalidConfiguration
        }
        // apply(_:) ya actualizó el catálogo una vez para toda la combinación.
        let (_, package) = try bundledPackage(slot, refreshCatalog: false)
        guard let rule = package.project.rules.first else {
            throw DRTBundledPatchError.unexpectedContents
        }
        try requireExistingGameTarget(for: slot.group,
                                      relativePathOverride: rule.relativePath,
                                      bundleIDOverride: rule.bundleID)
        return package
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
        guard let relativePath = relativePathOverride,
              !relativePath.isEmpty,
              (try? PatchPathValidator.canonicalRelativePath(relativePath)) == relativePath else {
            throw DRTBundledPatchError.unexpectedContents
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

    /// Resuelve el recurso de cielo dentro del contenedor autorizado del juego.
    /// Usa la ubicación y el nombre exactos confirmados para este paquete.
    /// No crea destinos ni busca archivos alternativos.
    /// Solo acepta un archivo regular y confirma explícitamente que no es
    /// un enlace simbólico antes de validar que permanezca dentro del contenedor.
    private static func packageWithResolvedSkyTarget(
        _ package: DecodedPatchPackage
    ) throws -> DecodedPatchPackage {
        guard package.project.rules.count == 1,
              var rule = package.project.rules.first,
              (try? PatchPathValidator.canonicalBundleIdentifier(rule.bundleID)) == rule.bundleID,
              let containerPath = ContainerStore.resolveAppContainerPath(bundleID: rule.bundleID),
              ContainerStore.isApplicationContainerPath(containerPath)
        else {
            throw DRTBundledPatchError.unexpectedContents
        }

        // La ruta exacta y el nombre del archivo vienen dentro del paquete
        // privado firmado; no se incrustan rutas concretas del juego en la IPA.
        let relativePath = rule.relativePath
        guard (try? PatchPathValidator.canonicalRelativePath(relativePath)) == relativePath,
              !relativePath.contains(".."),
              !relativePath.contains("\\"),
              !relativePath.hasPrefix("/") else {
            throw DRTBundledPatchError.targetMissing
        }

        let grant = ContainerStore.grantContainerAccess(containerPath)
        defer { if grant >= 0 { bad_query_release(grant) } }
        let root = URL(fileURLWithPath: containerPath, isDirectory: true)
        let candidate = try PatchPathValidator.resolveContainedTargetURL(
            relativePath: relativePath, containerRoot: root
        )
        let values = try? candidate.resourceValues(forKeys: [
            .isRegularFileKey, .isSymbolicLinkKey
        ])
        guard values?.isRegularFile == true,
              values?.isSymbolicLink == false,
              FileManager.default.fileExists(atPath: candidate.path) else {
            throw DRTBundledPatchError.targetMissing
        }

        let standardizedRoot = root.standardizedFileURL.path
        let standardizedCandidate = candidate.standardizedFileURL.path
        guard standardizedCandidate.hasPrefix(standardizedRoot + "/") else {
            throw DRTBundledPatchError.targetMissing
        }
        let verifiedRelativePath = String(
            standardizedCandidate.dropFirst(standardizedRoot.count + 1)
        )
        guard verifiedRelativePath == relativePath,
              (try? PatchPathValidator.canonicalRelativePath(verifiedRelativePath)) == verifiedRelativePath
        else {
            throw DRTBundledPatchError.targetMissing
        }

        rule.relativePath = verifiedRelativePath
        var project = package.project
        project.rules = [rule]
        return DecodedPatchPackage(project: project, contentKey: package.contentKey)
    }

    private static func packageWithRemoteTarget(
        _ package: DecodedPatchPackage,
        slot: DRTBundledPatchSlot
    ) throws -> DecodedPatchPackage {
        guard slot.isRemoteCatalogOption,
              let targetPath = DRTPrivatePatchMetadata.entry(for: slot.privateCatalogKey)?.targetPath,
              (try? PatchPathValidator.canonicalRelativePath(targetPath)) == targetPath,
              !targetPath.contains(".."), !targetPath.contains("\\\\"),
              !targetPath.hasPrefix("/"), package.project.rules.count == 1,
              let originalRule = package.project.rules.first else {
            throw DRTBundledPatchError.unexpectedContents
        }
        var rule = originalRule
        rule.relativePath = targetPath
        var project = package.project
        project.rules = [rule]
        return DecodedPatchPackage(project: project, contentKey: package.contentKey)
    }

    private static func bundledPackage(
        _ slot: DRTBundledPatchSlot,
        resolveSkyTarget: Bool = true,
        refreshCatalog: Bool = true
    ) throws -> (Data, DecodedPatchPackage) {
        guard GREEGProtectedPatchDelivery.isEnabled else {
            throw GREEGProtectedPatchDelivery.DeliveryError.invalidConfiguration
        }
        GREEGProtectedPatchDelivery.purgeLegacyPackageCache()
        if refreshCatalog {
            try GREEGProtectedPatchDelivery.refreshCatalog(force: true)
        }
        guard DRTPrivatePatchMetadata.isEnabled(slot) else {
            throw DRTBundledPatchError.optionUnavailable
        }
        let cached = DRTShortcutPackageCache.load(for: slot)
        let data: Data
        if let cached {
            data = cached
        } else {
            data = try GREEGProtectedPatchDelivery.download(slot)
        }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest == slot.bundledSHA256 else { throw DRTBundledPatchError.unexpectedContents }
        let summary = try PatchPackageCodec.inspect(data)
        guard summary.packageID == slot.packageID, !summary.isPasswordProtected else {
            throw DRTBundledPatchError.unexpectedContents
        }
        let decodedPackage = try PatchPackageCodec.decode(data, password: nil)
        let package: DecodedPatchPackage
        if slot.isRemoteCatalogOption {
            package = try packageWithRemoteTarget(decodedPackage, slot: slot)
        } else if slot.group == .sky && resolveSkyTarget {
            package = try packageWithResolvedSkyTarget(decodedPackage)
        } else {
            package = decodedPackage
        }
        let project = package.project
        guard let rule = project.rules.first,
              (try? PatchPathValidator.canonicalRelativePath(rule.relativePath)) == rule.relativePath,
              !rule.relativePath.contains(".."),
              !rule.relativePath.contains("\\"),
              !rule.relativePath.hasPrefix("/") else {
            throw DRTBundledPatchError.unexpectedContents
        }
        if let expectedPrefix = slot.expectedProtectedTargetFilenamePrefix,
           !URL(fileURLWithPath: rule.relativePath).lastPathComponent.hasPrefix(expectedPrefix) {
            throw DRTBundledPatchError.unexpectedContents
        }
        if let requiredPathHash = slot.expectedProtectedRelativePathSHA256 {
            let actualPathHash = SHA256.hash(data: Data(rule.relativePath.utf8))
                .map { String(format: "%02x", $0) }.joined()
            guard actualPathHash == requiredPathHash else {
                throw DRTBundledPatchError.unexpectedContents
            }
        }
        guard !project.isPrivate, project.rules.count == 1,
              (try? PatchPathValidator.canonicalBundleIdentifier(project.rules[0].bundleID)) == project.rules[0].bundleID,
              project.rules[0].relativePath == rule.relativePath else {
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
        case .textures: throw DRTBundledPatchError.optionUnavailable
        }

        let name = source.lastPathComponent
        guard name.hasPrefix(expectedPrefix),
              name.utf8.count <= 255,
              !name.contains("/") else {
            throw DRTOfflinePreparationError.unexpectedFilename(expectedPrefix)
        }

        // Se valida el paquete descargado del catálogo privado, igual que en el flujo normal.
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
    private static let legacyStorageKey = "vm.saved-combination.v1"
    private static let storageKey = "greeg.3105.saved-combination.v2"
    private static let filename = "greeg-3105-current-combination.json"

    let hologramID: String?
    let aimID: String?
    let skyID: String?
    let textureID: String?
    let skyGeneration: Int?
    let textureGeneration: Int?
    let hologramGeneration: Int?
    let aimGeneration: Int?
    let savedAt: Date

    var hologramSlot: DRTBundledPatchSlot? { hologramID.flatMap { DRTBundledPatchSlot(rawValue: $0) } }
    var aimSlot: DRTBundledPatchSlot? { aimID.flatMap { DRTBundledPatchSlot(rawValue: $0) } }
    var skySlot: DRTBundledPatchSlot? { skyID.flatMap { DRTBundledPatchSlot(rawValue: $0) } }
    var textureSlot: DRTBundledPatchSlot? { textureID.flatMap { DRTBundledPatchSlot(rawValue: $0) } }

    private static let validHolograms: Set<DRTBundledPatchSlot> = [.nexusLogo, .holoPersonaje, .bubbles]
    private static let validAims: Set<DRTBundledPatchSlot> = [.head, .headAntenna, .neck, .neckAntenna, .chest, .chestAntenna, .drag, .dragAntenna]
    private static let validSkies: Set<DRTBundledPatchSlot> = [.skyMia, .skyScarface, .skyNexus]
    private static let validTextures: Set<DRTBundledPatchSlot> = [
        .textureGoku, .textureGordo, .textureJavierMiller, .textureMaduroNike,
        .textureMaduroPreso2, .textureMaduroNormal, .texturePresidenteElSalvador, .textureZelikaGordo, .textureZelikaNormal
    ]

    private var valid: Bool {
        let selected = [hologramSlot, aimSlot, skySlot, textureSlot].compactMap { $0 }
        guard Set(selected.map { String(describing: $0.group) }).count == selected.count else { return false }
        if let h = hologramSlot {
            guard h.group == .hologram,
                  hologramGeneration == DRTPrivatePatchMetadata.entry(for: h.privateCatalogKey)?.generation else { return false }
        }
        if let a = aimSlot {
            guard a.group == .avatar,
                  aimGeneration == DRTPrivatePatchMetadata.entry(for: a.privateCatalogKey)?.generation else { return false }
        }
        if let sky = skySlot {
            guard sky.group == .sky,
                  skyGeneration == DRTPrivatePatchMetadata.entry(for: sky.privateCatalogKey)?.generation else { return false }
        }
        if let texture = textureSlot {
            guard texture.group == .textures,
                  textureGeneration == DRTPrivatePatchMetadata.entry(for: texture.privateCatalogKey)?.generation else { return false }
        }
        return true
    }

    private static func profileURL() -> URL? {
        guard let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return root.appendingPathComponent(filename, isDirectory: false)
    }

    static func load() -> DRTSavedPatchProfile? {
        // UserDefaults es la fuente primaria porque se actualiza antes que la
        // copia de archivo. Así una copia antigua no puede ocultar una selección
        // recién guardada si Application Support está temporalmente bloqueado.
        for key in [storageKey, legacyStorageKey] {
            if let data = UserDefaults.standard.data(forKey: key),
               let item = try? JSONDecoder().decode(Self.self, from: data),
               item.valid { return item }
        }
        // Compatibilidad/recuperación para instalaciones con el perfil antiguo
        // guardado únicamente en Application Support.
        if let url = profileURL(),
           let data = try? Data(contentsOf: url),
           let item = try? JSONDecoder().decode(Self.self, from: data),
           item.valid {
            return item
        }
        return nil
    }

    @discardableResult
    static func save(hologram: DRTBundledPatchSlot?,
                     aim: DRTBundledPatchSlot?,
                     sky: DRTBundledPatchSlot?,
                     texture: DRTBundledPatchSlot?) -> Bool {
        let selected = [hologram, aim, sky, texture].compactMap { $0 }
        guard Set(selected.map { String(describing: $0.group) }).count == selected.count,
              hologram.map({ $0.group == .hologram }) ?? true,
              aim.map({ $0.group == .avatar }) ?? true,
              sky.map({ $0.group == .sky }) ?? true,
              texture.map({ $0.group == .textures }) ?? true else { return false }
        let item = Self(
            hologramID: hologram?.rawValue, aimID: aim?.rawValue,
            skyID: sky?.rawValue, textureID: texture?.rawValue,
            skyGeneration: sky.flatMap { DRTPrivatePatchMetadata.entry(for: $0.privateCatalogKey)?.generation },
            textureGeneration: texture.flatMap { DRTPrivatePatchMetadata.entry(for: $0.privateCatalogKey)?.generation },
            hologramGeneration: hologram.flatMap { DRTPrivatePatchMetadata.entry(for: $0.privateCatalogKey)?.generation },
            aimGeneration: aim.flatMap { DRTPrivatePatchMetadata.entry(for: $0.privateCatalogKey)?.generation },
            savedAt: Date()
        )
        guard let data = try? JSONEncoder().encode(item) else { return false }
        // Persistir primero en el almacén de preferencias del contenedor de la
        // app: no hacer depender GUARDAR de que Application Support permita
        // crear/escribir un archivo en ese instante.
        guard let verified = try? JSONDecoder().decode(Self.self, from: data),
              verified.valid,
              verified.hologramID == item.hologramID,
              verified.aimID == item.aimID,
              verified.skyID == item.skyID,
              verified.textureID == item.textureID else { return false }
        UserDefaults.standard.set(data, forKey: storageKey)
        _ = UserDefaults.standard.synchronize()
        if let stored = UserDefaults.standard.data(forKey: storageKey),
           let reloaded = try? JSONDecoder().decode(Self.self, from: stored),
           reloaded.valid,
           reloaded.hologramID == item.hologramID,
           reloaded.aimID == item.aimID,
           reloaded.skyID == item.skyID,
           reloaded.textureID == item.textureID,
           reloaded.savedAt == item.savedAt {
            // tratarlo como caché secundaria y no como condición de éxito.
            if let url = profileURL() {
                try? FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try? data.write(to: url, options: .atomic)
            }
            return true
        }

        // Algunos contenedores iOS pueden no confirmar UserDefaults durante
        // la misma operación. En ese caso guardar y verificar el perfil en
        // Application Support, que también es leído por el App Intent.
        UserDefaults.standard.removeObject(forKey: storageKey)
        UserDefaults.standard.removeObject(forKey: legacyStorageKey)
        _ = UserDefaults.standard.synchronize()
        guard let url = profileURL() else { return false }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: url, options: .atomic)
            guard let storedFile = try? Data(contentsOf: url),
                  let reloaded = try? JSONDecoder().decode(Self.self, from: storedFile),
                  reloaded.valid,
                  reloaded.hologramID == item.hologramID,
                  reloaded.aimID == item.aimID,
                  reloaded.skyID == item.skyID,
                  reloaded.textureID == item.textureID,
                  reloaded.savedAt == item.savedAt else { return false }
            return true
        } catch {
            return false
        }
    }
}

private enum DRTSavedPatchShortcutError: LocalizedError {
    case noSelection
    case notAuthorized
    case unchanged

    var errorDescription: String? {
        switch self {
        case .noSelection:
            return "Primero guarda al menos una opción en Nexus Hub para usar ACTIVAR."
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
    private static let activatedGroupsKey = "greeg.3105.shortcut-activated-slots.v1"

    func activate() throws {
        guard DRTShortcutLicenseGuard.canActivate() else {
            throw DRTSavedPatchShortcutError.notAuthorized
        }
        guard let selection = DRTSavedPatchProfile.load() else {
            throw DRTSavedPatchShortcutError.noSelection
        }
        let slots = [selection.hologramSlot, selection.aimSlot, selection.textureSlot].compactMap { $0 }
        guard !slots.isEmpty else { throw DRTSavedPatchShortcutError.noSelection }
        try DRTCombinedPatchCoordinator.apply(slots)
        UserDefaults.standard.set(slots.map(\.rawValue), forKey: Self.activatedGroupsKey)
    }

    func deactivate() throws -> Int {
        // APAGAR restaura todos los recibos activos, sin depender de la selección guardada.
        // La clave se elimina solo cuando todas las restauraciones terminaron correctamente.
        let restored = try DRTBundledPatchService.deactivateAll()
        UserDefaults.standard.removeObject(forKey: Self.activatedGroupsKey)
        return restored
    }
    func deactivateTexture() throws -> Bool {
        // Restaurar solo el recibo de la textura actualmente aplicada.
        // No consulta el catálogo ni toca AIM, hologramas ni otras opciones.
        guard let active = DRTBundledPatchService.activeSlot(in: .textures) else {
            return false
        }
        let enabled = try DRTBundledPatchService.toggle(active)
        guard !enabled,
              DRTBundledPatchService.activeSlot(in: .textures) != active else {
            throw DRTSavedPatchShortcutError.unchanged
        }
        let savedIDs = UserDefaults.standard.stringArray(forKey: Self.activatedGroupsKey) ?? []
        let retained = savedIDs.compactMap { DRTBundledPatchSlot(rawValue: $0) }
            .filter { $0.group != .textures }
        UserDefaults.standard.set(retained.map(\.rawValue), forKey: Self.activatedGroupsKey)
        return true
    }

}

// Los App Intents pueden encontrarse en Atajos y solicitan ejecutarse
// en segundo plano sin traer nuestra app al frente del juego.
private struct DRTShortcutActivationIntentError: LocalizedError {
    let detail: String
    var errorDescription: String? {
        "No se pudo activar la combinación: " + detail
    }
}

@available(iOS 16.0, *)
struct DRTActivateSavedCombinationIntent: AppIntent {
    static var title: LocalizedStringResource = "ACTIVAR combinación guardada"
    static var description = IntentDescription(
        "Aplica únicamente las categorías guardadas, con autorización vigente.")
    // Mantener el juego en primer plano. El acceso a otros contenedores
    // sigue sujeto al sandbox y permisos normales de iOS.
    static var openAppWhenRun: Bool = false
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        // Ejecutar la operación fuera del executor principal y convertir los
        // errores localizados en un diálogo útil para Atajos, no en "error desconocido".
        do {
            try await Task.detached(priority: .userInitiated) {
                try await DRTSavedPatchShortcutCoordinator.shared.activate()
            }.value
            return .result(dialog: "Selección guardada aplicada y comprobada.")
        } catch {
            let detail = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            throw DRTShortcutActivationIntentError(detail: String(detail.prefix(400)))
        }
    }
}

@available(iOS 16.0, *)
struct DRTDeactivateSavedCombinationIntent: AppIntent {
    static var title: LocalizedStringResource = "APAGAR combinación guardada"
    static var description = IntentDescription(
        "Restaura todos los grupos activos: INICIO, hologramas, AIM y texturas.")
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
            return .result(dialog: "No había opciones activas que restaurar.")
        }
        return .result(dialog: "Se restauraron todas las opciones activas: INICIO, hologramas, AIM y texturas.")
    }
}


@available(iOS 16.0, *)
struct DRTDeactivateTextureIntent: AppIntent {
    static var title: LocalizedStringResource = "DESACTIVAR TEXTURA"
    static var description = IntentDescription(
        "Restaura únicamente el archivo original de la textura activa, sin modificar AIM ni hologramas.")
    static var openAppWhenRun: Bool = false
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let restored = try await Task.detached(priority: .userInitiated) {
            try await DRTSavedPatchShortcutCoordinator.shared.deactivateTexture()
        }.value
        if restored {
            return .result(dialog: "Textura desactivada. Se restauró su archivo original; las demás opciones no se modificaron.")
        }
        return .result(dialog: "No hay ninguna textura activa que desactivar.")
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
        AppShortcut(
            intent: DRTDeactivateTextureIntent(),
            phrases: ["Desactivar textura con \(.applicationName)"],
            shortTitle: "DESACTIVAR TEXTURA",
            systemImageName: "eraser"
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

// MARK: - Selección guiada (Visor 3D → Hologramas → INICIO)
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
            return "Selecciona al menos una categoría y una sola opción por categoría."
        case .unsupportedAntenna:
            return "Esta opción no tiene un paquete alternativo disponible."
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

/// Aplica únicamente las categorías incluidas en la selección guardada.
private enum DRTCombinedPatchCoordinator {
    static func apply(_ slots: [DRTBundledPatchSlot]) throws {
        // El catálogo autorizado recientemente durante GUARDAR basta por su ventana corta; evita forzar otra ronda de red desde el App Intent.
        try DRTBundledPatchService.refreshRemoteCatalogIfNeeded()
        try DRTBundledPatchService.recoverInterruptedTransactions(in: slots.map(\.group))
        guard (1...4).contains(slots.count),
              Set(slots.map { String(describing: $0.group) }).count == slots.count else {
            throw DRTCombinedSelectionError.incomplete
        }
        // Las opciones creadas desde el panel solo pueden aplicarse en su
        // familia autorizada. El path procede del paquete firmado y el
        // manifiesto privado; no se acepta una categoría cruzada.
        let remoteCategoriesAllowed = slots.allSatisfy { slot in
            guard slot.isRemoteCatalogOption else { return true }
            guard let entry = DRTPrivatePatchMetadata.entry(for: slot.privateCatalogKey),
                  entry.enabled != false, entry.deleted != true,
                  let targetPath = entry.targetPath, !targetPath.isEmpty else {
                return false
            }
            switch slot.group {
            case .hologram: return entry.category == "hologram"
            case .avatar: return entry.category == "control"
            case .textures: return entry.category == "texture"
            case .sky: return false
            }
        }
        guard remoteCategoriesAllowed else {
            throw DRTCombinedSelectionError.incomplete
        }
        guard slots.allSatisfy({ DRTPrivatePatchMetadata.isEnabled($0) }) else {
            throw DRTBundledPatchError.optionUnavailable
        }

        // Comprobar recursos y destinos de todos los grupos seleccionados ANTES de escribir.
        // El error informa la categoría sin exponer rutas privadas del iPhone.
        var issues: [String] = []
        var prepared: [DRTBundledPatchSlot: DecodedPatchPackage] = [:]
        for slot in slots {
            let label: String
            switch slot.group {
            case .hologram: label = "Holograma"
            case .avatar: label = "AIM"
            case .sky: label = "Opción antigua"
            case .textures: label = "Textura"
            }
            // En Release protegido, cielos, hologramas y texturas llegan
            // desde el catálogo/Storage privado. Exigir un recurso dentro de
            // la IPA bloqueaba las opciones remotas aunque ya estuvieran autorizadas.
            if !GREEGProtectedPatchDelivery.isEnabled && !slot.hasBundledAsset {
                issues.append("\(label) (\(slot.rawValue)): falta el paquete local")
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
        // Before applying the new combination, unwind any older project
        // that still owns one of the same game targets. Restoration is digest-
        // verified and fails closed if the current file is not our exact patch.
        try DevicePatchService.restoreConflictingTransactions(
            for: slots.compactMap { prepared[$0]?.project }
        )
        let baseline = slots.map { DRTBundledPatchService.activeSlot(in: $0.group) }
        let baselineHashes = baseline.map { previous in
            previous.flatMap { UserDefaults.standard.string(forKey: activeHashKey(for: $0)) }
        }
        do {
            for slot in slots {
                let previous = DRTBundledPatchService.activeSlot(in: slot.group)
                // Un recibo confirma una transacción anterior, no que el juego
                // conserve actualmente el reemplazo. En cada ejecución de ACTIVAR,
                // revalidar el paquete privado y hacer restore+apply con verificación
                // de hashes para evitar declarar éxito por un recibo obsoleto.
                let forceReapply = previous == Optional(slot)
                // A reused native slot can have an old receipt with the same
                // packageID. Force a verified restore followed by the new package.
                let enabled = try DRTBundledPatchService.toggle(
                    slot,
                    preloadedPackage: prepared[slot],
                    forceReapply: forceReapply
                )
                guard enabled,
                      DRTBundledPatchService.confirmedActiveSlot(in: slot.group) == slot
                else { throw DRTCombinedSelectionError.unexpectedState }
                if let previous, previous != slot {
                    UserDefaults.standard.removeObject(forKey: activeHashKey(for: previous))
                }
                UserDefaults.standard.set(slot.bundledSHA256, forKey: activeHashKey(for: slot))
            }
        } catch {
            // Roll back only to a package version whose hash was recorded locally.
            // If a slot was replaced remotely, restore its verified original instead
            // of pretending the previous package version is still available.
            var failedRestorations: [String] = []
            for (index, selected) in slots.enumerated().reversed() {
                let current = DRTBundledPatchService.activeSlot(in: selected.group)
                let currentHash = current.flatMap {
                    UserDefaults.standard.string(forKey: activeHashKey(for: $0))
                }
                let previous = baseline[index]
                let previousHash = baselineHashes[index]
                if current == previous && currentHash == previousHash {
                    continue
                }
                do {
                    if let previous, previous != current, previousHash == Optional(previous.bundledSHA256) {
                        _ = try DRTBundledPatchService.toggle(previous)
                        UserDefaults.standard.set(previousHash, forKey: activeHashKey(for: previous))
                    } else if let current {
                        _ = try DRTBundledPatchService.toggle(current)
                        UserDefaults.standard.removeObject(forKey: activeHashKey(for: current))
                    }
                } catch {
                    let groupName: String
                    switch selected.group {
                    case .avatar: groupName = "AIM"
                    case .hologram: groupName = "Holograma"
                    case .sky: groupName = "Opción antigua"
                    case .textures: groupName = "Texturas"
                    }
                    failedRestorations.append(groupName)
                }
            }
            if !failedRestorations.isEmpty {
                throw DRTCombinedSelectionError.restorationFailed(
                    failedRestorations.joined(separator: ", "))
            }
            throw error
        }
    }

    private static func activeHashKey(for slot: DRTBundledPatchSlot) -> String {
        "vmstore.active-package-sha256.\(slot.storageKey.lowercased())"
    }
}

/// Componente compartido entre 3105 y 3106. No muestra URLs ni datos de APIs.
/// Interfaz minimalista: las opciones se muestran directamente sobre negro.
/// La sección de Cielo MOD se eliminó; HOLOGRAMAS y TEXTURAS permanecen independientes.
struct DRTSelectionWorkflow: View {
    @State private var hologram: DRTBundledPatchSlot?
    @State private var aim: DRTBundledPatchSlot?
    @State private var texture: DRTBundledPatchSlot?
    @State private var busy = false
    @State private var feedback: String?
    @State private var success = false
    @State private var catalogRevision = 0

    private var holograms: [DRTBundledPatchSlot] {
        [.nexusLogo, .holoPersonaje, .bubbles]
            .filter { DRTPrivatePatchMetadata.isEnabled($0) }
    }
    private var aims: [DRTBundledPatchSlot] {
        [.head, .neck, .chest, .drag]
            .filter { DRTPrivatePatchMetadata.isEnabled($0) }
    }
    private var skies: [DRTBundledPatchSlot] {
        [.skyMia, .skyScarface, .skyNexus].filter { DRTPrivatePatchMetadata.isEnabled($0) }
    }
    private var textures: [DRTBundledPatchSlot] {
        [.textureGoku, .textureGordo, .textureZelikaGordo, .textureZelikaNormal,
         .textureJavierMiller, .textureMaduroPreso2, .textureMaduroNormal, .texturePresidenteElSalvador]
            .filter { DRTPrivatePatchMetadata.isEnabled($0) }
    }

    private var chosenAim: DRTBundledPatchSlot? {
        guard let aim else { return nil }
        return DRTPrivatePatchMetadata.isEnabled(aim) ? aim : nil
    }
    private var chosenTexture: DRTBundledPatchSlot? {
        guard let texture else { return nil }
        return DRTPrivatePatchMetadata.isEnabled(texture) ? texture : nil
    }

    private var ready: Bool {
        hologram != nil || chosenAim != nil || chosenTexture != nil
            || DRTSavedPatchProfile.load() != nil
    }

    private var savedSummary: String? {
        guard let saved = DRTSavedPatchProfile.load() else { return nil }
        return "\(saved.hologramID) + \(saved.aimID) + \(saved.textureID ?? "")"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            section("HOLOGRAMAS", subtitle: "SELECCIONA TU EFECTO",
                    icon: "sparkles", slots: holograms, selected: hologram) { slot in
                hologram = hologram == slot ? nil : slot
                success = false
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

            section("AIM", subtitle: "ELIGE UNA OPCIÓN",
                    icon: "scope", slots: aims, selected: aim) { slot in
                aim = aim == slot ? nil : slot
                success = false
            }



            section("TEXTURAS", subtitle: "ELIGE UNA TEXTURA", icon: "square.3.layers.3d",
                    slots: textures, selected: texture) { slot in
                texture = texture == slot ? nil : slot
                success = false
            }

            Text("ACTIVA O APAGA AIM, HOLOGRAMAS Y TEXTURAS DESDE ATAJOS")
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
        .background(Color.clear)
        .alert("RESULTADO", isPresented: Binding(
            get: { feedback != nil },
            set: { if !$0 { feedback = nil } }
        )) {
            Button("ACEPTAR", role: .cancel) { feedback = nil }
        } message: {
            Text(feedback ?? "")
        }
        .onAppear {
            guard let saved = DRTSavedPatchProfile.load() else { return }
            hologram = saved.hologramSlot
            texture = saved.textureSlot
            if let a = saved.aimSlot {
                switch a {
                case .neckAntenna: aim = .neck
                case .chestAntenna: aim = .chest
                case .dragAntenna: aim = .drag
                default: aim = a
                }
            }
            success = true
        }
        .task {
            while !Task.isCancelled {
                await Task.detached(priority: .utility) {
                    try? GREEGProtectedPatchDelivery.refreshCatalog()
                }.value
                if Task.isCancelled { break }
                catalogRevision &+= 1
                do {
                    try await Task.sleep(nanoseconds: 35_000_000_000)
                } catch {
                    break
                }
            }
        }
        .animation(.none, value: catalogRevision)
    }

    private func section(_ title: String, subtitle: String, icon: String,
                         slots: [DRTBundledPatchSlot], selected: DRTBundledPatchSlot?,
                         onSelect: @escaping (DRTBundledPatchSlot) -> Void) -> some View {
        section(title, subtitle: subtitle, icon: icon) {
            ForEach(slots, id: \.rawValue) { slot in
                optionButton(titleFor(slot), icon: symbol(for: slot), selected: selected == slot,
                             unselectedText: slot.hasBundledAsset ? "DISPONIBLE" : "PAQUETE PENDIENTE",
                             identifier: "drt.option." + slot.storageKey) {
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

    private func symbol(for slot: DRTBundledPatchSlot) -> String {
        slot.group == .hologram ? (slot == .cuadros ? "square.grid.2x2.fill" : "bolt.fill") : "scope"
    }

    private func tint(for slot: DRTBundledPatchSlot) -> Color {
        switch slot.group {
        case .hologram: return slot == .celeste ? DRTPatchUX.cyan : DRTPatchUX.violet
        case .avatar: return Color(red: 1, green: 0.78, blue: 0.26)
        case .sky: return DRTPatchUX.cyan
        case .textures: return DRTPatchUX.gold
        }
    }

    private func titleFor(_ slot: DRTBundledPatchSlot) -> String {
        if let remoteName = DRTPrivatePatchMetadata.displayName(for: slot) {
            return remoteName
        }
        switch slot {
        case .morado: return "HOLOGRAMA MORADO"
        case .celeste: return "HOLOGRAMA CELESTE" // Solo diagnóstico de versiones anteriores.
        case .greggPersonalizado: return "GREGG PERZONALIZADO"
        case .cuadros: return "HOLOGRAMA CUADROS"
        case .neblusa: return "HOLOGRAMA NEBLUSA"
        case .pablo: return "HOLOGRAMA NARCOS P"
        case .head: return "HEAD"
        case .neck: return "NECK"
        case .chest: return "BODY"
        case .drag: return "DRAG"
      default: return slot.rawValue
        }
    }

    private func saveSelection() {
        guard ready else { return }
        guard DRTSavedPatchProfile.save(
            hologram: hologram, aim: chosenAim, sky: nil, texture: chosenTexture
        ) else {
            feedback = "No se pudo guardar la selección en este iPhone."
            return
        }
        let selected = [hologram, chosenAim, chosenTexture].compactMap { $0 }
        success = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        guard !selected.isEmpty else {
            feedback = "Preferencia guardada."
            return
        }
        busy = true
        feedback = "Selección guardada. Verificando paquetes remotos para Atajos…"
        Task {
            do {
                try await Task.detached(priority: .utility) {
                    try DRTBundledPatchService.prepareShortcutPackages(selected)
                }.value
                feedback = "Selección guardada y verificada. Ya puedes usar ACTIVAR desde Atajos."
            } catch {
                feedback = "La selección quedó guardada, pero no se pudo preparar para Atajos: " + error.localizedDescription
            }
            busy = false
        }
    }
}
