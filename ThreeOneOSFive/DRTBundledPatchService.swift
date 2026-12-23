import CryptoKit
import Security
import Foundation
import UIKit
import SwiftUI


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
    }

    struct RemoteAsset: Codable {
        // Preview links may be intentionally stripped by the private catalog
        // gateway. Some legacy assets also omit displayName/category.
        let displayName: String?
        let category: String?
        let url: String?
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
            // Recupera el último catálogo ya validado de Keychain antes de hacer
            // una petición de red. La app puede dibujar las tarjetas al instante.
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
                    refreshedAt = Date()
                }
            }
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
                  let rawURL = asset.url,
                  let url = URL(string: rawURL),
                  url.scheme?.lowercased() == "https", url.host != nil else { return nil }
            return url
        }

        private func isValid(_ manifest: Catalog) -> Bool {
            rejectionReason(manifest) == nil
        }

        /// First reason the manifest is rejected, or nil when it is valid.
        /// The reason reaches the user: a rejected catalog is the usual cause
        /// of a package that no longer matches its published digest.
        private func rejectionReason(_ manifest: Catalog) -> String? {
            // Perfil ITUNES STORE: 8 opciones AIM y 5 hologramas obligatorios.
            // Debe coincidir con CORE_REQUIRED_SLOTS del servidor three_holograms.
            let requiredSlots: Set<String> = [
                "head", "neck", "chest", "drag",
                "head_antena", "body_antena", "neck_antena", "drag_antena",
                "holo_relieve", "holo_neblusa", "holo_tocino",
                "holo_marihuana", "holo_fantasmas"
            ]
            let receivedSlots = Set(manifest.slots.keys)
            guard manifest.version == 2 else {
                return "la versión del catálogo es \(manifest.version) y se esperaba 2"
            }
            guard manifest.app_id == "3105" else {
                return "el catálogo pertenece a la app \(manifest.app_id)"
            }
            let missing = requiredSlots.subtracting(receivedSlots).sorted()
            guard requiredSlots.isSubset(of: receivedSlots) else {
                return "faltan las opciones obligatorias \(missing.joined(separator: ", "))"
            }
            guard receivedSlots.count <= 128 else {
                return "el catálogo publica \(receivedSlots.count) opciones y el límite es 128"
            }
            let invalidNames = receivedSlots.filter {
                $0.range(of: "^[a-z][a-z0-9_]{1,49}$", options: .regularExpression) == nil
            }.sorted()
            guard invalidNames.isEmpty else {
                return "el catálogo publica nombres de opción no válidos: \(invalidNames.joined(separator: ", "))"
            }
            if let rawBackground = manifest.backgroundImageURL {
                guard rawBackground.utf8.count <= 1_500,
                      let url = URL(string: rawBackground),
                      url.scheme?.lowercased() == "https",
                      url.host != nil else {
                    return "el fondo del catálogo no es una URL https válida"
                }
            }
            for (slot, item) in manifest.slots {
                guard item.sha256.utf8.count == 64,
                      item.sha256.utf8.allSatisfy({
                        ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102)
                      }) else {
                    return "la opción \(slot) no publica un sha256 válido"
                }
                if let name = item.displayName {
                    guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                          name.utf8.count <= 48,
                          name.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
                        return "la opción \(slot) publica un nombre no válido"
                    }
                }
                if let rawURL = item.imageURL {
                    guard rawURL.utf8.count <= 1_500,
                          let url = URL(string: rawURL),
                          url.scheme?.lowercased() == "https",
                          url.host != nil else {
                        return "la opción \(slot) publica una URL de imagen no válida"
                    }
                }
                if let generation = item.generation, generation < 0 {
                    return "la opción \(slot) publica una generación negativa"
                }
            }
            return nil
        }

        func update(_ raw: Data) throws {
            guard let parsed = try? JSONDecoder().decode(Catalog.self, from: raw) else {
                throw DRTBundledPatchError.catalogRejected("el catálogo no se pudo leer")
            }
            if let reason = rejectionReason(parsed) {
                log("patch: catalog rejected - \(reason)")
                throw DRTBundledPatchError.catalogRejected(reason)
            }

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
enum GREEGProtectedPatchDelivery {
    enum DeliveryError: LocalizedError {
        case invalidConfiguration, missingLicense, missingDeviceID
        case mainThreadRequest, requestTimedOut, transportFailure
        case forbidden, deviceVerificationFailed, invalidPayload, packageNotPrepared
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
            case .forbidden: return "El servidor no autorizó esta key para este paquete."
            case .deviceVerificationFailed: return "El servidor rechazó la firma de este dispositivo. Vuelve a registrar el dispositivo en la app o contacta al soporte de tu cuenta."
            case .invalidPayload: return "El servidor devolvió datos de paquete vacíos o demasiado grandes."
            case .packageNotPrepared: return "Abre la app y vuelve a guardar la combinación para preparar los paquetes privados antes de activar desde la app."
            case .decryptionFailed(let reason): return "No se pudo descifrar la respuesta privada: \(reason)"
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


    // Paquetes privados preparados para la activación en la app: solo ciphertext AES-GCM.
    // La clave AES vive en Keychain ThisDeviceOnly; los bytes .3105 nunca se guardan en claro.
    private struct CachedShortcutPackage: Codable {
        let version: Int
        let appID: String
        let slotKey: String
        let packageID: String
        let sha256: String
        let licenseHash: String
        let generation: Int
        let expiresAt: Date
        let ciphertext: Data
    }

    private static let packageCacheKeychainService = "com.vmstore.private-shortcut-cache.3105"
    private static let packageCacheKeychainAccount = "aes-gcm-key"
    private static let packageCacheLock = NSLock()

    private static func packageCacheKey(createIfMissing: Bool) throws -> SymmetricKey? {
        packageCacheLock.lock()
        defer { packageCacheLock.unlock() }
        let identity: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: packageCacheKeychainService,
            kSecAttrAccount as String: packageCacheKeychainAccount
        ]
        var readQuery = identity
        readQuery[kSecReturnData as String] = true
        readQuery[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(readQuery as CFDictionary, &item)
        if status == errSecSuccess, let raw = item as? Data, raw.count == 32 {
            return SymmetricKey(data: raw)
        }
        guard status == errSecItemNotFound, createIfMissing else {
            if status == errSecItemNotFound { return nil }
            throw DeliveryError.invalidPayload
        }
        let generated = SymmetricKey(size: .bits256)
        let raw = generated.withUnsafeBytes { Data($0) }
        var addQuery = identity
        addQuery[kSecValueData as String] = raw
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        if addStatus == errSecSuccess { return generated }
        if addStatus == errSecDuplicateItem {
            var retryItem: CFTypeRef?
            let retryStatus = SecItemCopyMatching(readQuery as CFDictionary, &retryItem)
            guard retryStatus == errSecSuccess,
                  let retryData = retryItem as? Data, retryData.count == 32 else {
                throw DeliveryError.invalidPayload
            }
            return SymmetricKey(data: retryData)
        }
        throw DeliveryError.invalidPayload
    }

    private static func packageCacheURL(for slot: DRTBundledPatchSlot) throws -> URL {
        guard slot.privateCatalogKey.range(
            of: "^[a-z][a-z0-9_]{1,49}$", options: .regularExpression
        ) != nil,
        let root = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first else { throw DeliveryError.invalidPayload }
        return root
            .appendingPathComponent("DRTEncryptedShortcutPackages", isDirectory: true)
            .appendingPathComponent(slot.privateCatalogKey + ".cache", isDirectory: false)
    }

    private static func packageCacheAAD(
        slotKey: String, packageID: String, sha256: String,
        licenseHash: String, generation: Int, expiresAt: Date
    ) -> Data {
        Data([
            "NEXUS-PRIVATE-SHORTCUT-PACKAGE-V1", "3105",
            slotKey, packageID, sha256, licenseHash, String(generation),
            String(Int64(expiresAt.timeIntervalSince1970 * 1000))
        ].joined(separator: "\n").utf8)
    }

    static func storeShortcutPackage(_ data: Data, for slot: DRTBundledPatchSlot) throws {
        guard !data.isEmpty, data.count <= 32 * 1024 * 1024,
              let key = try packageCacheKey(createIfMissing: true) else {
            throw DeliveryError.invalidPayload
        }
        guard let license = AccessKeyStore.load(), !license.isEmpty else {
            throw DeliveryError.missingLicense
        }
        let licenseHash = SHA256.hash(data: Data(license.utf8)).map { String(format: "%02x", $0) }.joined()
        let generation = DRTPrivatePatchMetadata.entry(for: slot.privateCatalogKey)?.generation ?? 1
        let packageID = slot.packageID.uuidString.lowercased()
        let digest = slot.bundledSHA256
        let expiresAt = Date().addingTimeInterval(24 * 60 * 60)
        let aad = packageCacheAAD(
            slotKey: slot.privateCatalogKey, packageID: packageID,
            sha256: digest, licenseHash: licenseHash,
            generation: generation, expiresAt: expiresAt
        )
        let sealed = try AES.GCM.seal(data, using: key, authenticating: aad)
        guard let combined = sealed.combined else { throw DeliveryError.invalidPayload }
        let envelope = CachedShortcutPackage(
            version: 1, appID: "3105", slotKey: slot.privateCatalogKey,
            packageID: packageID, sha256: digest, licenseHash: licenseHash,
            generation: generation, expiresAt: expiresAt,
            ciphertext: combined
        )
        let encoded = try JSONEncoder().encode(envelope)
        let url = try packageCacheURL(for: slot)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: nil
        )
        try encoded.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: url.path
        )
    }

    static func cachedShortcutPackage(for slot: DRTBundledPatchSlot) -> Data? {
        guard let url = try? packageCacheURL(for: slot),
              let encoded = try? Data(contentsOf: url),
              let envelope = try? JSONDecoder().decode(CachedShortcutPackage.self, from: encoded)
        else { return nil }
        let generation = DRTPrivatePatchMetadata.entry(for: slot.privateCatalogKey)?.generation ?? 1
        let packageID = slot.packageID.uuidString.lowercased()
        guard let license = AccessKeyStore.load(), !license.isEmpty else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        let licenseHash = SHA256.hash(data: Data(license.utf8)).map { String(format: "%02x", $0) }.joined()
        guard envelope.version == 1, envelope.appID == "3105",
              envelope.slotKey == slot.privateCatalogKey,
              envelope.packageID == packageID, envelope.sha256 == slot.bundledSHA256,
              envelope.licenseHash == licenseHash,
              envelope.generation == generation, envelope.expiresAt > Date() else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        let maybeKey: SymmetricKey?
        do {
            maybeKey = try packageCacheKey(createIfMissing: false)
        } catch {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        guard let key = maybeKey else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        do {
            let aad = packageCacheAAD(
                slotKey: slot.privateCatalogKey, packageID: packageID,
                sha256: envelope.sha256, licenseHash: envelope.licenseHash,
                generation: generation, expiresAt: envelope.expiresAt
            )
            let box = try AES.GCM.SealedBox(combined: envelope.ciphertext)
            let plaintext = try AES.GCM.open(box, using: key, authenticating: aad)
            let digest = SHA256.hash(data: plaintext).map { String(format: "%02x", $0) }.joined()
            guard digest == envelope.sha256 else {
                try? FileManager.default.removeItem(at: url)
                return nil
            }
            return plaintext
        } catch {
            try? FileManager.default.removeItem(at: url)
            return nil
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

    static func download(_ slot: DRTBundledPatchSlot, cacheOnly: Bool = false) throws -> Data {
        guard isEnabled else { throw DeliveryError.invalidConfiguration }
        if let cached = cachedShortcutPackage(for: slot) { return cached }
        if cacheOnly { throw DeliveryError.packageNotPrepared }
        try refreshCatalog()
        guard DRTPrivatePatchMetadata.isEnabled(slot) else { throw DRTBundledPatchError.optionUnavailable }
        return try post(to: url(for: slot), maximumBytes: 32 * 1024 * 1024)
    }

    /// Prepara en segundo plano solo el paquete de la opción seleccionada.
    /// La selección no aplica cambios; la activación sigue siendo explícita.
    static func prefetchSelected(_ slot: DRTBundledPatchSlot) {
        DispatchQueue.global(qos: .utility).async {
            do {
                try DRTBundledPatchService.prepareShortcutPackages([slot])
            } catch {
                // La activación vuelve a validar y mostrará el error real si hace falta.
            }
        }
    }

    // Elimina paquetes en claro dejados por versiones antiguas.
    // Esta versión guarda los paquetes preparados solo como ciphertext AES-GCM autenticado
    // en DRTEncryptedShortcutPackages; nunca escribe el paquete original directamente.
    static func purgeLegacyPackageCache() {
        guard let root = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first else { return }
        let directory = root.appendingPathComponent("DRTPrivateShortcutPackages", isDirectory: true)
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
        if response.statusCode == 403,
           let data,
           let errorBody = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let detail = errorBody["detail"] as? String,
           detail == "Client attestation rejected." {
            throw DeliveryError.deviceVerificationFailed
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
enum DRTBundledPatchGroup: Equatable { case avatar, hologram, textures }

enum DRTRemoteOptionSelectionStore {
    private static func storageKey(for group: DRTBundledPatchGroup) -> String {
        switch group {
        case .avatar: return "nexus.remote-option.control"
        case .hologram: return "nexus.remote-option.hologram"
        case .textures: return "nexus.remote-option.texture"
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
    case goku = "GOKU"
    case gordo = "GORDO"
    case zelikaGordo = "ZELIKA_GORDO"
    case javierMiller = "JAVIER_MILLER"
    case maduroPreso2 = "MADURO_PRESO_2"
    case holoPersonaje = "HOLO_PERSONAJE"
    case holoMorty = "HOLO_MORTY"
    case holoBichoRaro = "HOLO_BICHO_RARO"
    case holoGreggLogo = "HOLO_GREGG_LOGO"
    case holoRelieve = "HOLO_RELIEVE"
    case holoMarihuana = "HOLO_MARIHUANA"
    case holoFantasmas = "HOLO_FANTASMAS"
    case holoPlasmatic = "HOLO_PLASMATIC"
    case holoElectrico = "HOLO_ELECTRICO"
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
        case .holoMorty: return "holo_morty"
        case .neblusa: return "holo_neblusa"
        case .tocino: return "holo_tocino"
        case .mencho: return "holo_verde"
        case .holoBichoRaro: return "holo_bicho_raro"
        case .greggPersonalizado, .holoGreggLogo: return "holo_gregg_logo"
        case .holoRelieve: return "holo_relieve"
        case .holoMarihuana: return "holo_marihuana"
        case .holoFantasmas: return "holo_fantasmas"
        case .holoPlasmatic: return "holo_plasmatic"
        case .holoElectrico: return "holo_electrico"
        // Las ocho selecciones de INICIO tienen identidades distintas en
        // /var/data/itunes-store/private/3105/packages/{slot}.3105.
        // Estos son los slots reales del catálogo Render, NO rutas de iOS.
        case .head: return "head"
        case .headAntenna: return "head_antena"
        case .neck: return "neck"
        case .neckAntenna: return "neck_antena"
        case .chest: return "chest"
        case .chestAntenna: return "body_antena"
        case .drag: return "drag"
        case .dragAntenna: return "drag_antena"
        case .nexusLogo: return "holo_fuego"
        case .bubbles: return "holo_calavera"
        case .pablo: return "holo_sangre"
        case .holoPersonaje: return "holo_hallowen"
        case .textureMaduroPreso2: return "texture_maduro_preso_2"
        case .texturePresidenteElSalvador: return "texture_presidente_el_salvador"
        case .remoteControlOption: return DRTRemoteOptionSelectionStore.selectedKey(for: .avatar) ?? ""
        case .remoteHologramOption: return DRTRemoteOptionSelectionStore.selectedKey(for: .hologram) ?? ""
        case .remoteTextureOption: return DRTRemoteOptionSelectionStore.selectedKey(for: .textures) ?? ""
        default: return rawValue.lowercased()
        }
    }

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
        case .pablo, .mencho, .neblusa, .cuadros, .tocino, .morado, .celeste, .greggPersonalizado, .holoPersonaje, .holoElectrico, .holoMorty, .holoBichoRaro, .holoGreggLogo, .holoRelieve, .holoMarihuana, .holoFantasmas, .holoPlasmatic, .bubbles, .nexusLogo: return .hologram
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

    /// El catálogo debe entregar una identidad y contenido propios a cada antena.
    var normalCounterpart: DRTBundledPatchSlot? {
        switch self {
        case .headAntenna: return .head
        case .neckAntenna: return .neck
        case .chestAntenna: return .chest
        case .dragAntenna: return .drag
        default: return nil
        }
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

enum DRTContainerAccessError: LocalizedError {
    case containerNotResolved(String)
    case accessGrantDenied(String)

    /// The backend that was in use and why it could not grant the access.
    /// The plain message is not enough to act on: the same failure means a
    /// missing App Group on worse_query and a missing iCloud Drive carrier
    /// on hotd0g.
    private static var backendDetail: String {
        let backend = SandboxAccess.backend
        if backend == .hotd0g, let reason = FFHotd0gFailureReason(), !reason.isEmpty {
            return "backend: \(backend.displayName) — \(reason)"
        }
        if backend == .worseQuery {
            let reason = FFWorseQueryFailureReason()
            if !reason.isEmpty {
                return "backend: \(backend.displayName) — \(reason)"
            }
        }
        return "backend: \(backend.displayName)"
    }

    var errorDescription: String? {
        switch self {
        case .containerNotResolved(let bundleID):
            return "No se pudo identificar el contenedor autorizado para la aplicación (\(bundleID)). \(DRTContainerAccessError.backendDetail). No se modificó ningún archivo."
        case .accessGrantDenied(let bundleID):
            return "iOS no concedió permiso para acceder al contenedor de la aplicación (\(bundleID)). \(DRTContainerAccessError.backendDetail). No se modificó ningún archivo."
        }
    }
}

enum DRTBundledPatchError: LocalizedError {
    case missingFile
    case unexpectedContents
    case changedTarget
    case targetMissing
    case optionUnavailable
    case ambiguousAntennaPackage
    case catalogRejected(String)
    case packageDigestMismatch(slot: String, expected: String, actual: String)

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
            return "Esta opción fue eliminada del catálogo. Guarda otra opción antes de activar desde la app."
        case .ambiguousAntennaPackage:
            return "ANTENA contiene los mismos datos de reemplazo que NORMAL para el mismo destino. No se aplica"
        case .catalogRejected(let reason):
            return "El catálogo privado no es válido: \(reason). No se aplicó ningún cambio."
        case .packageDigestMismatch(let slot, let expected, let actual):
            return "El paquete de \(slot) no coincide con el catálogo (esperado \(expected), recibido \(actual)). El catálogo cambió o el paquete se re-sembró. No se aplicó ningún cambio."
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
            // Preparar y cifrar cada paquete ahora, mientras la app está abierta.
            // ACTIVAR solo leerá ciphertext local y validará el paquete en memoria.
            _ = try bundledPackage(slot, refreshCatalog: false)
        }
    }

    static func refreshRemoteCatalogNow() throws {
        // Actualización forzada del catálogo desde la app, antes de guardar opciones.
        guard GREEGProtectedPatchDelivery.isEnabled else {
            throw GREEGProtectedPatchDelivery.DeliveryError.invalidConfiguration
        }
        try GREEGProtectedPatchDelivery.refreshCatalog(force: true)
    }

    /// Guarda puede reutilizar el catálogo privado comprobado durante 120 s.
    /// Se usa al guardar desde la app; ACTIVAR lee el paquete cifrado local.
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
        // Match current Render catalog IDs before legacy aliases: otherwise
        // a NORMAL slot earlier in allCases can mask a confirmed ANTENA receipt.
        if let exact = statusOrderedSlots.first(where: {
            $0.group == group &&
                DevicePatchService.confirmedAppliedReceipt(projectID: $0.packageID) != nil
        }) {
            return exact
        }
        return statusOrderedSlots.first {
            $0.group == group && confirmedReceipt(for: $0) != nil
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
        // Do not let a NORMAL legacy receipt alias shadow an exact ANTENA
        // transaction. Respect the package ID supplied by Render.
        let exact = statusOrderedSlots.first { slot in
            guard slot.group == group,
                  let receipt = DevicePatchService.confirmedAppliedReceipt(projectID: slot.packageID),
                  let inspection = try? DevicePatchService.inspectRestore(receipt: receipt)
            else { return false }
            return inspection.changedTargets.isEmpty
        }
        if let exact { return exact }
        return statusOrderedSlots.first { slot in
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
            // de red dentro del tiempo de ejecución en segundo plano.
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
            guard (try? PatchPathValidator.canonicalBundleIdentifier(rule.bundleID)) == rule.bundleID,
                  (try? PatchPathValidator.canonicalRelativePath(rule.relativePath)) == rule.relativePath else {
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
            if previouslyActive == slot && !forceReapply { return false }
        }

        guard let package = remotePackage else {
            throw GREEGProtectedPatchDelivery.DeliveryError.invalidConfiguration
        }
        _ = try DevicePatchService.apply(project: package.project)
        return true
    }


    /// DESACTIVAR restaura hologramas e INICIO.
    /// Las texturas se restauran exclusivamente con DESACTIVAR TEXTURA.
    static func deactivateAll() throws -> Int {
        let groups: [(group: DRTBundledPatchGroup, name: String)] = [
            (.hologram, "HOLOGRAMAS"),
            (.avatar, "INICIO"),
            // Solo para restaurar recibos antiguos; ya no existe en el catálogo ni en la UI.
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

    /// Restaura exactamente los grupos que la pantalla nativa confirmó como activos.
    /// No consulta el catálogo ni descarga paquetes para desactivar.
    static func deactivate(_ slots: [DRTBundledPatchSlot]) throws -> Int {
        let groups = slots.map(\.group)
        guard !slots.isEmpty, slots.count <= 3,
              Set(groups.map { String(describing: $0) }).count == slots.count else {
            throw DRTCombinedSelectionError.incomplete
        }
        try recoverInterruptedTransactions(in: groups)

        var restored = 0
        var failures: [String] = []
        for slot in slots.reversed() {
            guard let current = activeSlot(in: slot.group) else {
                UserDefaults.standard.removeObject(forKey: activeHashKey(for: slot))
                continue
            }
            guard current == slot, let receipt = latestReceipt(for: slot) else {
                failures.append(slot.rawValue + ": el estado activo no coincide con la selección guardada.")
                continue
            }
            do {
                try DevicePatchService.restore(receipt: receipt)
                guard activeSlot(in: slot.group) != slot else {
                    throw DRTBundledPatchError.unexpectedContents
                }
                UserDefaults.standard.removeObject(forKey: activeHashKey(for: slot))
                restored += 1
            } catch {
                failures.append(slot.rawValue + ": " + error.localizedDescription)
            }
        }
        if !failures.isEmpty {
            throw DRTCombinedSelectionError.deactivationFailed(
                failures.joined(separator: "\n")
            )
        }
        return restored
    }

    private static func activeHashKey(for slot: DRTBundledPatchSlot) -> String {
        "vmstore.active-package-sha256.\(slot.storageKey.lowercased())"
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
        // ACTIVAR desde la app no puede depender de una caché creada en otra sesión.
        // Si el paquete no está preparado localmente, descargarlo del servidor privado
        // autorizado y conservarlo cifrado para reutilizarlo durante esta transacción.
        // download() actualiza el catálogo antes de solicitar el .3105.
        let (_, package) = try bundledPackage(slot, refreshCatalog: false, cacheOnly: false)
        guard let rule = package.project.rules.first else {
            throw DRTBundledPatchError.unexpectedContents
        }
        // Validar la ruta del paquete sin buscar ni abrir el contenedor de otra app.
        guard !rule.bundleID.isEmpty,
              (try? PatchPathValidator.canonicalBundleIdentifier(rule.bundleID)) == rule.bundleID,
              (try? PatchPathValidator.canonicalRelativePath(rule.relativePath)) == rule.relativePath else {
            throw DRTBundledPatchError.unexpectedContents
        }

        // ANTENA and NORMAL may legitimately replace the same game file.
        // A distinct package UUID/SHA or project name does NOT prove that the
        // actual replacement content differs. Reject only an identical
        // destination AND identical payload, before modifying any file.
        if let normal = slot.normalCounterpart {
            let (_, normalPackage) = try bundledPackage(
                normal, refreshCatalog: false, cacheOnly: false
            )
            guard let normalRule = normalPackage.project.rules.first else {
                throw DRTBundledPatchError.unexpectedContents
            }
            if rule.bundleID == normalRule.bundleID &&
               rule.relativePath == normalRule.relativePath &&
               rule.replacementData == normalRule.replacementData {
                throw DRTBundledPatchError.ambiguousAntennaPackage
            }
        }
        return package
    }

    private static func bundledPackage(
        _ slot: DRTBundledPatchSlot,
        refreshCatalog: Bool = true,
        cacheOnly: Bool = false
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
        // Evitar que un paquete NORMAL mal asignado al alias ANTENA se
        // aplique y se anuncie como activación de la variante seleccionada.
        if let normal = slot.normalCounterpart,
           let antenna = DRTPrivatePatchMetadata.entry(for: slot.privateCatalogKey),
           let base = DRTPrivatePatchMetadata.entry(for: normal.privateCatalogKey),
           (antenna.packageID == base.packageID || antenna.sha256 == base.sha256) {
            throw DRTBundledPatchError.ambiguousAntennaPackage
        }
        var data: Data
        if cacheOnly {
            data = try GREEGProtectedPatchDelivery.download(slot, cacheOnly: cacheOnly)
        } else {
            data = try GREEGProtectedPatchDelivery.download(slot)
        }
        var digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        if digest != slot.bundledSHA256 {
            // The private catalog may have been re-seeded after the cached
            // copy was read. Re-read it and try once more before giving up.
            try GREEGProtectedPatchDelivery.refreshCatalog(force: true)
            data = try GREEGProtectedPatchDelivery.download(slot, cacheOnly: cacheOnly)
            digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }
        guard digest == slot.bundledSHA256 else {
            let expected = slot.bundledSHA256.isEmpty
                ? "(vacío)" : String(slot.bundledSHA256.prefix(12))
            let actual = String(digest.prefix(12))
            log("patch: digest mismatch slot=\(slot.privateCatalogKey) expected=\(expected) actual=\(actual)")
            throw DRTBundledPatchError.packageDigestMismatch(
                slot: slot.privateCatalogKey, expected: expected, actual: actual)
        }
        let summary = try PatchPackageCodec.inspect(data)
        guard summary.packageID == slot.packageID, !summary.isPasswordProtected else {
            throw DRTBundledPatchError.unexpectedContents
        }
        let decodedPackage = try PatchPackageCodec.decode(data, password: nil)
        let package = decodedPackage
        let project = package.project
        guard let rule = project.rules.first,
              (try? PatchPathValidator.canonicalRelativePath(rule.relativePath)) == rule.relativePath,
              !rule.relativePath.contains(".."),
              !rule.relativePath.contains("\\"),
              !rule.relativePath.hasPrefix("/") else {
            throw DRTBundledPatchError.unexpectedContents
        }
        guard !project.isPrivate, project.rules.count == 1,
              (try? PatchPathValidator.canonicalBundleIdentifier(project.rules[0].bundleID)) == project.rules[0].bundleID,
              project.rules[0].relativePath == rule.relativePath else {
            throw DRTBundledPatchError.unexpectedContents
        }
        if !cacheOnly {
            try GREEGProtectedPatchDelivery.storeShortcutPackage(data, for: slot)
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
    case unexpectedFilename
    case invalidSource
    case sourceTooLarge
    case emptyReplacement
    case documentsUnavailable

    var errorDescription: String? {
        switch self {
        case .unexpectedFilename:
            return "El nombre del archivo seleccionado no es válido. No selecciones un paquete .3105."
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
        guard slot.group != .textures else {
            throw DRTBundledPatchError.optionUnavailable
        }
        let name = source.lastPathComponent
        guard !name.isEmpty, name.utf8.count <= 255,
              !name.contains("/"), !name.contains("\\") else {
            throw DRTOfflinePreparationError.unexpectedFilename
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



// MARK: - Configuración local de Holograma + AIM
// GUARDAR solo persiste preferencias. No aplica parches.
struct DRTSavedPatchProfile: Codable {
    private static let legacyStorageKey = "vm.saved-combination.v1"
    private static let storageKey = "greeg.3105.saved-combination.v2"
    private static let filename = "greeg-3105-current-combination.json"

    let hologramID: String?
    let aimID: String?
    let textureID: String?
    let textureGeneration: Int?
    let hologramGeneration: Int?
    let aimGeneration: Int?
    let savedAt: Date

    var hologramSlot: DRTBundledPatchSlot? { hologramID.flatMap { DRTBundledPatchSlot(rawValue: $0) } }
    var aimSlot: DRTBundledPatchSlot? { aimID.flatMap { DRTBundledPatchSlot(rawValue: $0) } }
    var textureSlot: DRTBundledPatchSlot? { textureID.flatMap { DRTBundledPatchSlot(rawValue: $0) } }

    private static let validHolograms: Set<DRTBundledPatchSlot> = [
        .bubbles, .nexusLogo, .holoPersonaje, .pablo,
        .holoGreggLogo, .holoMorty, .holoBichoRaro, .mencho
    ]
    private static let validAims: Set<DRTBundledPatchSlot> = [.head, .headAntenna, .neck, .neckAntenna, .chest, .chestAntenna, .drag, .dragAntenna]
    private static let validTextures: Set<DRTBundledPatchSlot> = [
        .textureGoku, .textureGordo, .textureJavierMiller, .textureMaduroNike,
        .textureMaduroPreso2, .textureMaduroNormal, .texturePresidenteElSalvador, .textureZelikaGordo, .textureZelikaNormal
    ]

    private var valid: Bool {
        let selected = [hologramSlot, aimSlot, textureSlot].compactMap { $0 }
        guard Set(selected.map { String(describing: $0.group) }).count == selected.count else { return false }
        if let h = hologramSlot {
            guard h.group == .hologram,
                  hologramGeneration == DRTPrivatePatchMetadata.entry(for: h.privateCatalogKey)?.generation else { return false }
        }
        if let a = aimSlot {
            guard a.group == .avatar,
                  aimGeneration == DRTPrivatePatchMetadata.entry(for: a.privateCatalogKey)?.generation else { return false }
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
                     texture: DRTBundledPatchSlot?) -> Bool {
        let selected = [hologram, aim, texture].compactMap { $0 }
        guard Set(selected.map { String(describing: $0.group) }).count == selected.count,
              hologram.map({ $0.group == .hologram }) ?? true,
              aim.map({ $0.group == .avatar }) ?? true,
              texture.map({ $0.group == .textures }) ?? true else { return false }
        let item = Self(
            hologramID: hologram?.rawValue, aimID: aim?.rawValue,
            textureID: texture?.rawValue,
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
              verified.textureID == item.textureID else { return false }
        UserDefaults.standard.set(data, forKey: storageKey)
        _ = UserDefaults.standard.synchronize()
        if let stored = UserDefaults.standard.data(forKey: storageKey),
           let reloaded = try? JSONDecoder().decode(Self.self, from: stored),
           reloaded.valid,
           reloaded.hologramID == item.hologramID,
           reloaded.aimID == item.aimID,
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
                  reloaded.textureID == item.textureID,
                  reloaded.savedAt == item.savedAt else { return false }
            return true
        } catch {
            return false
        }
    }
}

// MARK: - Selección guiada (Visor 3D → Hologramas → AIM → Texturas)
// Las tarjetas cambian una selección pendiente; ningún parche se aplica
// hasta pulsar ACTIVAR. Cada grupo tiene un destino independiente.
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
enum DRTCombinedPatchCoordinator {
    static func apply(_ slots: [DRTBundledPatchSlot]) throws {
        // ACTIVAR en la app consulta el catálogo vigente de Render y valida
        // los paquetes remotos antes de escribir. DESACTIVAR sigue siendo local.
        try DRTBundledPatchService.recoverInterruptedTransactions(in: slots.map(\.group))
        let allowedHolograms: Set<DRTBundledPatchSlot> = [
            .bubbles, .nexusLogo, .holoPersonaje, .pablo, .mencho,
            .holoMorty, .holoBichoRaro, .holoGreggLogo, .holoRelieve,
            .holoMarihuana, .holoFantasmas, .holoPlasmatic, .holoElectrico,
            .neblusa, .tocino,
        ]
        let allowedAims: Set<DRTBundledPatchSlot> = [
            .head, .headAntenna, .neck, .neckAntenna,
            .chest, .chestAntenna, .drag, .dragAntenna
        ]
        let allowedTextures: Set<DRTBundledPatchSlot> = [
            .textureGoku, .textureGordo, .textureJavierMiller,
            .textureMaduroNike, .textureMaduroNormal, .textureMaduroPreso2,
            .texturePresidenteElSalvador, .textureZelikaGordo, .textureZelikaNormal
        ]
        let allSlotsAllowed = slots.allSatisfy { slot in
            switch slot.group {
            case .hologram: return allowedHolograms.contains(slot)
            case .avatar: return allowedAims.contains(slot)
            case .textures: return allowedTextures.contains(slot)
            }
        }
        // IDs explícitos de la combinación que se va a aplicar: evita procesar
        // dos veces la misma opción aunque llegue repetida desde una selección guardada.
        let trackedSlots = slots
        let trackedSlotIDs = trackedSlots.map(\.rawValue)
        guard (1...4).contains(slots.count),
              Set(trackedSlotIDs).count == trackedSlotIDs.count,
              Set(slots.map { String(describing: $0.group) }).count == slots.count,
              allSlotsAllowed else {
            throw DRTCombinedSelectionError.incomplete
        }
        // Render es la fuente de verdad de los slots, hashes y paquetes.
        // Actualizar el catálogo ANTES de consultar isEnabled evita rechazar una
        // opción por metadatos antiguos restaurados desde Keychain.
        PatchProgress.shared.update("Actualizando el catálogo privado…")
        try DRTBundledPatchService.refreshRemoteCatalogNow()
        guard slots.allSatisfy({ DRTPrivatePatchMetadata.isEnabled($0) }) else {
            throw DRTBundledPatchError.optionUnavailable
        }

        // Una repetición idéntica se omite únicamente si el recibo sigue
        // confirmado, los destinos siguen íntegros y el SHA coincide.
        if slots.allSatisfy({ slot in
            let previous = DRTBundledPatchService.confirmedActiveSlot(in: slot.group)
            if previous == slot,
               UserDefaults.standard.string(forKey: activeHashKey(for: slot)) == slot.bundledSHA256 {
                return true
            }
            return false
        }) {
            return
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
            case .textures: label = "Textura"
            }
            // En Release protegido, hologramas y texturas llegan
            // desde el catálogo/Storage privado. Exigir un recurso dentro de
            // la IPA bloqueaba las opciones remotas aunque ya estuvieran autorizadas.
            if !GREEGProtectedPatchDelivery.isEnabled && !slot.hasBundledAsset {
                issues.append("\(label) (\(slot.rawValue)): falta el paquete local")
            }
            do {
                PatchProgress.shared.update("Descargando el paquete de \(label.lowercased())…")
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
                // No ocultar errores de descarga, caché, descifrado o contenedor
                // bajo un mensaje genérico que atribuye todos los fallos al juego.
                log("patch: preflight failed for \(slot.rawValue): \(error.localizedDescription)")
                issues.append("\(label): " + error.localizedDescription)
            }
        }
        if !issues.isEmpty {
            throw DRTCombinedSelectionError.preflightFailed(issues.joined(separator: "\n"))
        }
        // Before applying the new combination, unwind any older project
        // that still owns one of the same game targets. Restoration is digest-
        // verified and fails closed if the current file is not our exact patch.
        PatchProgress.shared.update("Escribiendo los archivos…")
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
                let forceReapply: Bool
                if previous == slot,
                   (UserDefaults.standard.string(forKey: activeHashKey(for: slot)) != slot.bundledSHA256 ||
                    DRTBundledPatchService.confirmedActiveSlot(in: slot.group) != slot) {
                    forceReapply = true
                } else {
                    forceReapply = false
                }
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

    /// Desactiva únicamente los paquetes registrados por la última activación nativa.
    @discardableResult
    static func deactivate(_ slots: [DRTBundledPatchSlot]) throws -> Int {
        let groups = slots.map(\.group)
        guard !slots.isEmpty, slots.count <= 2,
              Set(groups.map { String(describing: $0) }).count == slots.count else {
            throw DRTCombinedSelectionError.incomplete
        }
        try DRTBundledPatchService.recoverInterruptedTransactions(in: groups)
        var failures: [String] = []
        var restored = 0
        for slot in slots.reversed() {
            guard let current = activeSlot(in: slot.group) else { continue }
            guard current == slot else {
                failures.append(slot.rawValue + ": el paquete activo no coincide con la selección registrada.")
                continue
            }
            do {
                _ = try DRTBundledPatchService.toggle(slot)
                guard activeSlot(in: slot.group) != slot else {
                    throw DRTBundledPatchError.unexpectedContents
                }
                UserDefaults.standard.removeObject(forKey: activeHashKey(for: slot))
                restored += 1
            } catch {
                failures.append(slot.rawValue + ": " + error.localizedDescription)
            }
        }
        if !failures.isEmpty {
            throw DRTCombinedSelectionError.deactivationFailed(failures.joined(separator: "\n"))
        }
        return restored
    }

    private static func activeSlot(in group: DRTBundledPatchGroup) -> DRTBundledPatchSlot? {
        DRTBundledPatchService.activeSlot(in: group)
    }

    private static func activeHashKey(for slot: DRTBundledPatchSlot) -> String {
        "vmstore.active-package-sha256.\(slot.storageKey.lowercased())"
    }
}

/// Componente compartido entre 3105 y 3106. No muestra URLs ni datos de APIs.
/// Interfaz minimalista: las opciones se muestran directamente sobre negro.
struct DRTSelectionWorkflow: View {
    @State private var hologram: DRTBundledPatchSlot?
    @State private var aim: DRTBundledPatchSlot?
    @State private var busy = false
    @State private var feedback: String?
    @State private var success = false
    @State private var catalogRevision = 0

    private var holograms: [DRTBundledPatchSlot] {
        [.bubbles, .nexusLogo, .holoPersonaje, .pablo,
         .holoGreggLogo, .holoMorty, .holoBichoRaro, .mencho]
            .filter { DRTPrivatePatchMetadata.isEnabled($0) }
    }
    private var aims: [DRTBundledPatchSlot] {
        // NORMAL and ANTENA are separate Render catalog identities.
        [.head, .headAntenna, .neck, .neckAntenna,
         .chest, .chestAntenna, .drag, .dragAntenna]
            .filter { DRTPrivatePatchMetadata.isEnabled($0) }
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
    private var ready: Bool {
        hologram != nil || chosenAim != nil
            || DRTSavedPatchProfile.load()?.hologramSlot != nil
            || DRTSavedPatchProfile.load()?.aimSlot != nil
    }

    private var savedSummary: String? {
        guard let saved = DRTSavedPatchProfile.load() else { return nil }
        return [saved.hologramID, saved.aimID].compactMap { $0 }.joined(separator: " + ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            section("HOLOGRAMAS", subtitle: "SELECCIONA TU EFECTO",
                    icon: "sparkles", slots: holograms, selected: hologram) { slot in
                hologram = hologram == slot ? nil : slot
                success = false
            }

          Button(action: activateSelection) {
                HStack(spacing: 12) {
                    Image(systemName: success ? "checkmark.shield.fill" : "bolt.fill")
                        .font(.title3)
                    Text(success ? "ACTIVADO" : "ACTIVAR SELECCIÓN")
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
            .disabled(!ready || busy)
            .accessibilityIdentifier("drt.activate.selection")

            Button(action: deactivateSelection) {
                Label("DESACTIVAR SELECCIÓN", systemImage: "power")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .frame(maxWidth: .infinity, minHeight: 42)
            }
            .disabled(busy || UserDefaults.standard.stringArray(forKey: Self.activatedSlotsKey) == nil)
            .accessibilityIdentifier("drt.deactivate.selection")

            section("AIM", subtitle: "ELIGE UNA OPCIÓN",
                    icon: "scope", slots: aims, selected: aim) { slot in
                aim = aim == slot ? nil : slot
                success = false
            }



            Text("ACTIVA O APAGA AIM Y HOLOGRAMAS DESDE LA APP")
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
            // Never collapse a saved ANTENA slot back to NORMAL.
            // The exact slot determines which package Render delivers.
            aim = saved.aimSlot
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
        case .head: return "CABEZA"
        case .neck: return "CUELLO"
        case .chest: return "PECHO"
        case .drag: return "DRAG"
      default: return slot.rawValue
        }
    }

    private static let activatedSlotsKey = "greeg.3105.native-activated-slots.v1"

    private func activateSelection() {
        guard ready, !busy else { return }
        let selected = [hologram, chosenAim].compactMap { $0 }
        guard !selected.isEmpty,
              Set(selected.map { String(describing: $0.group) }).count == selected.count else {
            feedback = "Selecciona al menos un holograma o una opción AIM."
            return
        }
        guard DRTSavedPatchProfile.save(
            hologram: hologram,
            aim: chosenAim,
            texture: nil
        ) else {
            feedback = "No se pudo guardar la selección en este iPhone."
            return
        }

        busy = true
        success = false
        feedback = "Preparando y activando la selección…"
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try DRTBundledPatchService.prepareShortcutPackages(selected)
                    try DRTCombinedPatchCoordinator.apply(selected)
                }.value
                let trackedSlots = selected
                UserDefaults.standard.set(trackedSlots.map(\.rawValue), forKey: Self.activatedSlotsKey)
                success = true
                feedback = "Selección activada correctamente."
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                feedback = "No se pudo activar la selección: " + error.localizedDescription
            }
            busy = false
        }
    }

    private func deactivateSelection() {
        guard !busy else { return }
        let ids = UserDefaults.standard.stringArray(forKey: Self.activatedSlotsKey) ?? []
        let selected = ids.compactMap { DRTBundledPatchSlot(rawValue: $0) }
        guard !selected.isEmpty else {
            feedback = "No hay una selección activa registrada para desactivar."
            return
        }
        busy = true
        feedback = "Desactivando selección…"
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try DRTCombinedPatchCoordinator.deactivate(selected)
                }.value
                UserDefaults.standard.removeObject(forKey: Self.activatedSlotsKey)
                success = false
                feedback = "Selección desactivada correctamente."
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                feedback = "No se pudo desactivar la selección: " + error.localizedDescription
            }
            busy = false
        }
    }
}
