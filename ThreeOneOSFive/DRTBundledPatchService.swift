import CryptoKit
import Security
import Foundation
import UIKit
import SwiftUI

// MARK: - Recursos privados 3105 empaquetados y cifrados en la IPA

enum DRTPrivatePatchMetadata {
    struct Entry: Codable {
        let packageID: UUID
        let sha256: String
        let resource: String
        let size: Int
        let format: Int
        let legacyID: UUID?
        let displayName: String?
        let imageURL: String?
        let enabled: Bool?
        let deleted: Bool?
        let generation: Int?
        let category: String?
        let targetPath: String?

        enum CodingKeys: String, CodingKey {
            case packageID = "package_id"
            case sha256, resource, size, format, legacyID, displayName, imageURL
            case enabled, deleted, generation, category
            case targetPath = "target_path"
        }
    }

    private struct Manifest: Decodable {
        let appID: String
        let version: Int
        let packages: [String: Entry]
        enum CodingKeys: String, CodingKey {
            case appID = "app_id"
            case version, packages
        }
    }

    private struct SignedManifest: Decodable {
        let signedPayload: String
        let signature: String
        enum CodingKeys: String, CodingKey {
            case signedPayload = "signed_payload"
            case signature
        }
    }

    // Se reemplaza durante el build por la clave pública derivada del secreto
    // Ed25519 almacenado exclusivamente en Codemagic.
    static let manifestPublicKeyBase64 = "BUILD_GENERATED_ED25519_PUBLIC_KEY"

    private static let manifest: Manifest? = {
        let url = Bundle.main.bundleURL
            .appendingPathComponent("ProtectedPackages", isDirectory: true)
            .appendingPathComponent("manifest.json")
        guard let data = try? Data(contentsOf: url),
              let signed = try? JSONDecoder().decode(SignedManifest.self, from: data),
              let payload = Data(base64Encoded: signed.signedPayload),
              let signature = Data(base64Encoded: signed.signature),
              let publicBytes = Data(base64Encoded: manifestPublicKeyBase64),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: publicBytes),
              publicKey.isValidSignature(signature, for: payload),
              let value = try? JSONDecoder().decode(Manifest.self, from: payload),
              value.appID == "3105", value.version == 1,
              value.packages.count == 17 else { return nil }
        return value
    }()

    static func entry(for name: String) -> Entry? { manifest?.packages[name] }
    static func recentlyUpdated() -> Bool { manifest != nil }
    static func backgroundImageURL() -> URL? { nil }
    static func update(_ raw: Data) throws { throw DRTBundledPatchError.unexpectedContents }
    static func remoteUIConfigData() -> Data? { nil }
    static func remoteAssets() -> [String: RemoteAsset] { [:] }
    static func remoteAssetsData() -> Data? { nil }
    static func entriesData() -> Data? { nil }
    static func remoteModel3DURL() -> URL? { nil }

    struct RemoteAsset: Codable {
        let displayName: String
        let category: String
        let url: String
        let contentType: String?
        let fileName: String?
        let materialAssetKey: String?
        let textureAssetKeys: [String]?
    }

    static func displayName(for slot: DRTBundledPatchSlot) -> String? {
        entry(for: slot.offlineResourceKey ?? "")?.displayName
    }
    static func imageURL(for slot: DRTBundledPatchSlot) -> URL? { nil }
    static func isEnabled(_ slot: DRTBundledPatchSlot) -> Bool {
        guard let key = slot.offlineResourceKey else { return false }
        return entry(for: key) != nil
    }
}

// MARK: - 3105: paquetes locales cifrados AES-256-GCM

enum GREEGProtectedPatchDelivery {
    private static let magic = Data("G3105AESG1".utf8)
    private static let cacheLock = NSLock()
    private static var memoryCache: [String: Data] = [:]

    enum DeliveryError: LocalizedError {
        case invalidConfiguration, missingLicense, missingDeviceID
        case mainThreadRequest, requestTimedOut, transportFailure
        case forbidden, invalidPayload, packageNotPrepared
        case decryptionFailed(String)
        case httpStatus(Int)

        var errorDescription: String? {
            switch self {
            case .invalidConfiguration:
                return "No se encontró el paquete cifrado dentro de la IPA."
            case .missingLicense:
                return "Valida tu key para desbloquear los paquetes de esta instalación."
            case .missingDeviceID:
                return "No fue posible identificar este dispositivo."
            case .mainThreadRequest:
                return "La preparación del paquete debe realizarse fuera del hilo principal."
            case .requestTimedOut:
                return "La preparación del paquete tardó demasiado."
            case .transportFailure:
                return "No se pudo preparar el paquete local."
            case .forbidden:
                return "La licencia no autoriza el uso de estos paquetes."
            case .invalidPayload:
                return "El paquete cifrado está vacío o dañado."
            case .packageNotPrepared:
                return "El paquete local todavía no está preparado."
            case .decryptionFailed(let reason):
                return "No se pudo descifrar el paquete local: \(reason)"
            case .httpStatus(let status):
                return "Error de preparación local: \(status)."
            }
        }
    }

    static var isEnabled: Bool {
        DRTPrivatePatchMetadata.recentlyUpdated()
    }

    static func purgeLegacyPackageCache() {
        if let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            for name in ["DRTEncryptedShortcutPackages", "DRTPrivateShortcutPackages"] {
                try? FileManager.default.removeItem(at: root.appendingPathComponent(name, isDirectory: true))
            }
        }
        cacheLock.lock()
        memoryCache.removeAll()
        cacheLock.unlock()
    }

    static func refreshCatalog(force: Bool = false) throws {
        guard isEnabled else { throw DeliveryError.invalidConfiguration }
    }

    static func prefetchSelected(_ slot: DRTBundledPatchSlot) {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = try? download(slot)
        }
    }

    static func download(_ slot: DRTBundledPatchSlot) throws -> Data {
        guard let resourceKey = slot.offlineResourceKey,
              let entry = DRTPrivatePatchMetadata.entry(for: resourceKey) else {
            throw DRTBundledPatchError.optionUnavailable
        }
        guard let keyData = AccessKeyStore.loadPackageKey(), keyData.count == 32 else {
            throw DeliveryError.missingLicense
        }
        cacheLock.lock()
        if let cached = memoryCache[resourceKey] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let fileURL = Bundle.main.bundleURL
            .appendingPathComponent("ProtectedPackages", isDirectory: true)
            .appendingPathComponent(entry.resource + ".enc")
        guard let encrypted = try? Data(contentsOf: fileURL),
              encrypted.count > magic.count + 12 + 16,
              encrypted.prefix(magic.count) == magic else {
            throw DeliveryError.invalidPayload
        }
        do {
            let combined = Data(encrypted.dropFirst(magic.count))
            let box = try AES.GCM.SealedBox(combined: combined)
            let aad = Data("ITUNES-STORE|3105|\(resourceKey)|1".utf8)
            let plaintext = try AES.GCM.open(box, using: SymmetricKey(data: keyData), authenticating: aad)
            let digest = SHA256.hash(data: plaintext).map { String(format: "%02x", $0) }.joined()
            guard digest == entry.sha256, plaintext.count == entry.size else {
                throw DeliveryError.invalidPayload
            }
            cacheLock.lock()
            memoryCache[resourceKey] = plaintext
            cacheLock.unlock()
            return plaintext
        } catch let error as DeliveryError {
            throw error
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
    case holoGreggLogo = "HOLO_GREGG_LOGO"
    case goku = "GOKU"
    case gordo = "GORDO"
    case zelikaGordo = "ZELIKA_GORDO"
    case javierMiller = "JAVIER_MILLER"
    case maduroPreso2 = "MADURO_PRESO_2"
    case holoPersonaje = "HOLO_PERSONAJE"
    case holoMorty = "HOLO_MORTY"
    case holoBichoRaro = "HOLO_BICHO_RARO"
    case holoRelieve = "HOLO_RELIEVE"
    case holoPlasmatic = "HOLO_PLASMATIC"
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

    // Recurso local asociado a cada uno de los 17 paquetes cifrados de esta IPA.
    var offlineResourceKey: String? {
        switch self {
        case .head: return "aim_head"
        case .headAntenna: return "aim_head_sin_antena"
        case .neck: return "aim_cuello"
        case .neckAntenna: return "aim_cuello_sin_antena"
        case .chest: return "aim_pecho"
        case .chestAntenna: return "aim_pecho_sin_antena"
        case .drag: return "aim_drag"
        case .dragAntenna: return "aim_drag_sin_antena"
        case .bubbles: return "holo_calavera"
        case .nexusLogo: return "holo_fuego"
        case .holoPersonaje: return "holo_hallowen"
        case .pablo: return "holo_sangre"
        case .neblusa: return "holo_neblusa"
        case .tocino: return "holo_tocino"
        case .holoRelieve: return "holo_relieve"
        case .holoPlasmatic: return "holo_plasmatic"
        case .mencho: return "holo_verde"
        default: return nil
        }
    }

    /// Canonical private catalog keys shared with 3106.
    /// Keep legacy enum raw values for old receipts and map only at the catalog boundary.
    var privateCatalogKey: String {
        switch self {
        // Los nombres de interfaz/recibos se traducen a las claves de slot
        // que acepta /api/v1/patches/{slot}; el gateway las resuelve a
        // los asset_key reales del almacenamiento privado.
        // El gateway traduce estas claves a los asset_key privados de Storage.
        case .tocino: return "holo_tocino"
        case .neblusa: return "holo_neblusa"
        case .holoMorty: return "holo_morty"
        case .mencho: return "holo_verde"
        case .holoBichoRaro: return "holo_bicho_raro"
        case .greggPersonalizado, .holoGreggLogo: return "holo_gregg_logo"
        case .holoRelieve: return "holo_relieve"
        case .holoPlasmatic: return "holo_plasmatic"
        case .headAntenna: return "head_antena"
        case .neckAntenna: return "neck_antena"
        case .chestAntenna: return "body_antena"
        case .dragAntenna: return "drag_antena"
        case .nexusLogo: return "holo_fuego"
        case .bubbles: return "holo_calavera"
        case .pablo: return "holo_sangre"
        case .holoPersonaje: return "holo_hallowen"
        case .textureMaduroPreso2: return "texture_maduro_preso_2"
        case .texturePresidenteElSalvador: return "texture_presidente_el_salvador"
        case .remoteControlOption:
            if let key = DRTRemoteOptionSelectionStore.selectedKey(for: .avatar),
               let entry = DRTPrivatePatchMetadata.entry(for: key),
               entry.category?.lowercased() == "control",
               entry.enabled != false, entry.deleted != true { return key }
            DRTRemoteOptionSelectionStore.select(nil, for: .avatar)
            return ""
        case .remoteHologramOption:
            if let key = DRTRemoteOptionSelectionStore.selectedKey(for: .hologram),
               let entry = DRTPrivatePatchMetadata.entry(for: key),
               entry.category?.lowercased() == "hologram",
               entry.enabled != false, entry.deleted != true { return key }
            DRTRemoteOptionSelectionStore.select(nil, for: .hologram)
            return ""
        case .remoteTextureOption: return ""
        default: return rawValue.lowercased()
        }
    }

    // Los recibos anteriores pueden seguir restaurándose, pero los paquetes nuevos
    // obtienen su identidad desde el manifiesto local cifrado.
    var legacyPackageID: UUID? { nil }

    var hasBundledAsset: Bool {
        GREEGProtectedPatchDelivery.isEnabled && DRTPrivatePatchMetadata.isEnabled(self)
    }

    var group: DRTBundledPatchGroup {
        switch self {
        case .head, .headAntenna, .neck, .chest, .magic, .drag, .aimCustom, .neckAntenna, .chestAntenna, .dragAntenna: return .avatar
        case .pablo, .mencho, .neblusa, .cuadros, .tocino, .morado, .celeste, .greggPersonalizado, .holoGreggLogo, .holoPersonaje, .holoMorty, .holoBichoRaro, .holoRelieve, .holoPlasmatic, .bubbles, .nexusLogo: return .hologram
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

    var packageID: UUID {
        DRTPrivatePatchMetadata.entry(for: offlineResourceKey ?? "")?.packageID
            ?? UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
    }

    var bundledSHA256: String {
        DRTPrivatePatchMetadata.entry(for: offlineResourceKey ?? "")?.sha256 ?? ""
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
            return "Esta opción fue eliminada del catálogo. Selecciona otra opción antes de activar."
        }
    }
}

enum DRTBundledPatchService {
    static func ensureRemoteCatalog() throws {
        guard GREEGProtectedPatchDelivery.isEnabled else {
            throw GREEGProtectedPatchDelivery.DeliveryError.invalidConfiguration
        }
        try GREEGProtectedPatchDelivery.refreshCatalog(force: false)
    }

    /// Descarga los paquetes habilitados en memoria después de validar la key.
    /// Nunca escribe paquetes en Documents ni los incorpora a la IPA.
    static func prewarmAvailablePackages() {
        guard GREEGProtectedPatchDelivery.isEnabled else { return }
        do { try GREEGProtectedPatchDelivery.refreshCatalog(force: false) }
        catch { return }
        var seen = Set<String>()
        let slots = DRTBundledPatchSlot.allCases.filter { slot in
            slot.group != .textures &&
            DRTPrivatePatchMetadata.isEnabled(slot) &&
            seen.insert(slot.privateCatalogKey).inserted
        }
        let semaphore = DispatchSemaphore(value: 4)
        let group = DispatchGroup()
        for slot in slots {
            group.enter()
            DispatchQueue.global(qos: .utility).async {
                semaphore.wait()
                defer { semaphore.signal(); group.leave() }
                _ = try? GREEGProtectedPatchDelivery.download(slot)
            }
        }
        group.wait()
    }

    /// Verifica la disponibilidad remota al guardar. Los paquetes se
    /// descargan nuevamente desde el servidor cuando la app los activa.
    static func validateSelectedSlots(_ slots: [DRTBundledPatchSlot]) throws {
        guard GREEGProtectedPatchDelivery.isEnabled else {
            throw GREEGProtectedPatchDelivery.DeliveryError.invalidConfiguration
        }
        // El catálogo recién comprobado por GUARDAR se reutiliza; si venció,
        // refreshCatalog lo consulta de nuevo antes de preparar los paquetes.
        try GREEGProtectedPatchDelivery.refreshCatalog(force: false)
        guard (1...4).contains(slots.count), Set(slots.map { String(describing: $0.group) }).count == slots.count else {
            throw DRTCombinedSelectionError.incomplete
        }
        for slot in slots {
            guard DRTPrivatePatchMetadata.isEnabled(slot) else {
                throw DRTBundledPatchError.optionUnavailable
            }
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
    /// Se usa para comprobar que el catálogo privado esté actualizado.
    static func refreshRemoteCatalogIfNeeded() throws {
        guard GREEGProtectedPatchDelivery.isEnabled else {
            throw GREEGProtectedPatchDelivery.DeliveryError.invalidConfiguration
        }
        try GREEGProtectedPatchDelivery.refreshCatalog(force: false)
    }

    // Los recursos del catálogo se obtienen exclusivamente desde el servidor privado.

    /// Verifica el catálogo remoto sin instalar ni activar paquetes al iniciar.
    static func ensureInstalled(in group: DRTBundledPatchGroup? = nil) throws {
        // No se importan paquetes desde recursos locales de la aplicación.
        try ensureRemoteCatalog()
    }

    // Prefer the current catalog identities over legacy aliases that share the same package ID.
    private static var statusOrderedSlots: [DRTBundledPatchSlot] {
        let canonical: [DRTBundledPatchSlot] = [.neblusa, .tocino, .holoRelieve, .holoPlasmatic]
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
            // de red dentro del tiempo limitado de ejecución de la app.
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

    /// El archivo se debe encontrar en el contenedor real antes de empezar.
    /// De lo contrario un paquete podría escribirse en una carpeta vacía
    /// y dar la impresión de haber activado un efecto que el juego no utiliza.
    /// El preflight de combinaciones utiliza la misma ruta validada del
    /// paquete privado que el botón individual. No depende de rutas locales
    /// eliminadas durante la compilación protegida.
    fileprivate static func preflightTarget(
        for slot: DRTBundledPatchSlot,
        refreshCatalog: Bool = true
    ) throws -> DecodedPatchPackage? {
        guard GREEGProtectedPatchDelivery.isEnabled else {
            throw GREEGProtectedPatchDelivery.DeliveryError.invalidConfiguration
        }
        // Una llamada independiente refresca el catálogo antes de descargar.
        // En una combinación, el coordinador ya lo refrescó una sola vez y
        // pasa false para reutilizar ese manifiesto validado sin otro handshake.
        // Se conserva también la forma parametrizada bundledPackage(slot, refreshCatalog: refreshCatalog)
        // como contrato explícito del parámetro de preflight.
        let package: DecodedPatchPackage
        if refreshCatalog {
            let (_, freshPackage) = try bundledPackage(slot, refreshCatalog: true)
            package = freshPackage
        } else {
            let (_, validatedPackage) = try bundledPackage(slot, refreshCatalog: false)
            package = validatedPackage
        }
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
        defer { SandboxAccess.release(grant) }
        let root = URL(fileURLWithPath: containerPath, isDirectory: true)
        let target = try PatchPathValidator.resolveContainedTargetURL(
            relativePath: relativePath, containerRoot: root
        )
        guard FileManager.default.fileExists(atPath: target.path) else {
            throw DRTBundledPatchError.targetMissing
        }
    }

    private static func bundledPackage(
        _ slot: DRTBundledPatchSlot,
        refreshCatalog: Bool = true,
    ) throws -> (Data, DecodedPatchPackage) {
        guard GREEGProtectedPatchDelivery.isEnabled else {
            throw GREEGProtectedPatchDelivery.DeliveryError.invalidConfiguration
        }
        if refreshCatalog {
            try GREEGProtectedPatchDelivery.refreshCatalog(force: true)
        }
        guard DRTPrivatePatchMetadata.isEnabled(slot) else {
            throw DRTBundledPatchError.optionUnavailable
        }
        let data = try GREEGProtectedPatchDelivery.download(slot)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest == slot.bundledSHA256 else { throw DRTBundledPatchError.unexpectedContents }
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
        // The private catalog may publish the approved target DIRECTORY,
        // whereas the authenticated .3105 package holds the actual file path.
        // Never use the directory as an output file or invent a filename.
        // Require the decoded package rule to stay inside that server-approved
        // directory (or to match an exact file hint) before writing anything.
        if let serverTarget = DRTPrivatePatchMetadata.entry(for: slot.privateCatalogKey)?.targetPath {
            guard (try? PatchPathValidator.canonicalRelativePath(serverTarget)) == serverTarget,
                  rule.relativePath == serverTarget ||
                    rule.relativePath.hasPrefix(serverTarget + "/")
            else {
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
    case unexpectedFilename
    case invalidSource
    case sourceTooLarge
    case emptyReplacement
    case documentsUnavailable

    var errorDescription: String? {
        switch self {
        case .unexpectedFilename:
            return "El nombre del archivo seleccionado no es válido. No selecciones un paquete privado."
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



// MARK: - Selección guiada (Visor 3D → Hologramas → AIM → Texturas)
// Las tarjetas cambian una selección pendiente; ningún parche se aplica
// hasta pulsar ACTIVAR. La activación se hace con el botón ACTIVAR. Cada grupo tiene un destino independiente.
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
        // ACTIVAR descarga los paquetes del catálogo privado; no hay paquetes
        // cifrados ni copias de recursos en la IPA o en el almacenamiento local.
        try DRTBundledPatchService.recoverInterruptedTransactions(in: slots.map(\.group))
        let allowedHolograms: Set<DRTBundledPatchSlot> = [
            .bubbles, .nexusLogo, .holoPersonaje, .pablo, .mencho,
            .neblusa, .tocino,
            .holoMorty, .holoBichoRaro, .holoRelieve, .holoPlasmatic,
            .greggPersonalizado, .holoGreggLogo
        ]
        let allowedAims: Set<DRTBundledPatchSlot> = [
            .head, .headAntenna, .neck, .neckAntenna,
            .chest, .chestAntenna, .drag, .dragAntenna
        ]
        let allowedTextures: Set<DRTBundledPatchSlot> = []
        let allSlotsAllowed = slots.allSatisfy { slot in
            switch slot.group {
            case .hologram: return allowedHolograms.contains(slot)
            case .avatar: return allowedAims.contains(slot)
            case .textures: return allowedTextures.contains(slot)
            }
        }
        guard (1...4).contains(slots.count),
              Set(slots.map { String(describing: $0.group) }).count == slots.count,
              allSlotsAllowed else {
            throw DRTCombinedSelectionError.incomplete
        }
        // Refrescar/validar el manifiesto antes de comprobar los slots:
        // al iniciar o al vencer la caché, la selección puede existir en el
        // catálogo remoto aunque todavía no esté cargada en memoria.
        try GREEGProtectedPatchDelivery.refreshCatalog(force: false)
        guard slots.allSatisfy({ DRTPrivatePatchMetadata.isEnabled($0) }) else {
            throw DRTBundledPatchError.optionUnavailable
        }
        // A second tap with the SAME already-applied package is idempotent:
        // check the on-device transaction receipt and replacement checksum
        // before deciding whether to download or rewrite anything. Never
        // treat a mere saved selection as an applied file.
        if slots.allSatisfy({ slot in
            DRTBundledPatchService.confirmedActiveSlot(in: slot.group) == slot &&
            UserDefaults.standard.string(forKey: activeHashKey(for: slot)) == slot.bundledSHA256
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
                if let verified = try DRTBundledPatchService.preflightTarget(for: slot, refreshCatalog: false) {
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
        // Preflight for every selected slot is complete. Now restore only
        // prior transactions whose complete target set belongs to this same
        // selection, and only when their replacement hashes still match.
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
                // When applying a mixed AIM + holo selection, leave an already
                // verified category untouched. Do not spend time restoring and
                // reapplying its identical replacement file.
                if previous == slot,
                   UserDefaults.standard.string(forKey: activeHashKey(for: slot)) == slot.bundledSHA256,
                   DRTBundledPatchService.confirmedActiveSlot(in: slot.group) == slot {
                    continue
                }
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

    /// DESACTIVAR restaura exactamente los pads de la combinación activada.
    /// No descarga recursos: cada restauración usa el recibo verificado localmente.
    static func deactivate(_ slots: [DRTBundledPatchSlot]) throws -> Int {
        // Restaurar exactamente los pads de la última combinación activada; no recalcular ni sustituir los paths de otros grupos.
        // Restaura exactamente los pads de la última combinación activada, sin tocar otros grupos.
        guard !slots.isEmpty,
              Set(slots.map { String(describing: $0.group) }).count == slots.count else {
            throw DRTCombinedSelectionError.incomplete
        }
        try DRTBundledPatchService.recoverInterruptedTransactions(in: slots.map(\.group))
        var restored = 0
        var failures: [String] = []
        for slot in slots {
            guard let current = DRTBundledPatchService.activeSlot(in: slot.group) else {
                continue
            }
            guard current == slot else {
                failures.append("\(slot.group): hay otro pad activo; no se modificó.")
                continue
            }
            do {
                let enabled = try DRTBundledPatchService.toggle(slot)
                guard !enabled,
                      DRTBundledPatchService.activeSlot(in: slot.group) != slot else {
                    throw DRTCombinedSelectionError.unexpectedState
                }
                UserDefaults.standard.removeObject(forKey: activeHashKey(for: slot))
                restored += 1
            } catch {
                failures.append("\(slot.rawValue): " + error.localizedDescription)
            }
        }
        if !failures.isEmpty {
            throw DRTCombinedSelectionError.deactivationFailed(failures.joined(separator: "\n"))
        }
        return restored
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
        // Opciones que corresponden exactamente a los nueve paquetes 3105
        // entregados: calavera, fuego, hallowen, sangre, neblusa, tocino,
        // relieve, plasmatic y verde. No mostrar opciones antiguas sin paquete.
        [.bubbles, .nexusLogo, .holoPersonaje, .pablo,
          .neblusa, .tocino, .holoRelieve, .holoPlasmatic, .mencho]
            .filter { DRTPrivatePatchMetadata.isEnabled($0) }
    }
    private var aims: [DRTBundledPatchSlot] {
        [.head, .neck, .chest, .drag]
            .filter { DRTPrivatePatchMetadata.isEnabled($0) }
    }
    private var chosenAim: DRTBundledPatchSlot? {
        guard let aim else { return nil }
        return DRTPrivatePatchMetadata.isEnabled(aim) ? aim : nil
    }
    private var ready: Bool {
        hologram != nil || chosenAim != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            section("HOLOGRAMAS", subtitle: "SELECCIONA TU EFECTO",
                    icon: "sparkles", slots: holograms, selected: hologram) { slot in
                hologram = hologram == slot ? nil : slot
                success = false
            }

            HStack(spacing: 10) {
                Button(action: activateSelection) {
                    Label(busy ? "PROCESANDO…" : "ACTIVAR", systemImage: "bolt.fill")
                        .font(.system(size: 14, weight: .black))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(DRTPatchUX.goldGradient, in: RoundedRectangle(cornerRadius: 14))
                }
                .disabled(busy || !ready)
                .accessibilityIdentifier("drt.activate.selection")

                Button(action: deactivateSelection) {
                    Label(busy ? "PROCESANDO…" : "DESACTIVAR", systemImage: "power")
                        .font(.system(size: 14, weight: .black))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Color.red.opacity(0.22), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.red, lineWidth: 1.4))
                }
                .disabled(busy)
                .accessibilityIdentifier("drt.deactivate.selection")
            }

            section("AIM", subtitle: "ELIGE UNA OPCIÓN",
                    icon: "scope", slots: aims, selected: aim) { slot in
                aim = aim == slot ? nil : slot
                success = false
            }



            EmptyView()

            Text("Selecciona las opciones y usa ACTIVAR o DESACTIVAR.")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .tracking(0.5)
                .foregroundStyle(Color.white.opacity(0.70))
                .fixedSize(horizontal: false, vertical: true)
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

    private static let activatedSlotsKey = "greeg.3105.workflow-activated-slots.v1"

    private func activateSelection() {
        guard ready, !busy else { return }
        let selected = [hologram, chosenAim].compactMap { $0 }
        guard Set(selected.map { String(describing: $0.group) }).count == selected.count else {
            feedback = "Selecciona solo una opción por categoría."
            return
        }
        let previousIDs = UserDefaults.standard.stringArray(forKey: Self.activatedSlotsKey) ?? []
        let selectedGroups = Set(selected.map { String(describing: $0.group) })
        let retainedSlots = previousIDs.compactMap { DRTBundledPatchSlot(rawValue: $0) }
            .filter { !selectedGroups.contains(String(describing: $0.group)) }
        let trackedSlots = retainedSlots + selected

        busy = true
        Task.detached(priority: .userInitiated) {
            let result = Result<Void, Error> { try DRTCombinedPatchCoordinator.apply(selected) }
            await MainActor.run {
                busy = false
                switch result {
                case .success:
                    UserDefaults.standard.set(trackedSlots.map(\.rawValue), forKey: Self.activatedSlotsKey)
                    success = true
                    feedback = "Combinación activada correctamente."
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                case .failure(let error):
                    success = false
                    feedback = error.localizedDescription
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
            }
        }
    }

    private func deactivateSelection() {
        guard !busy else { return }
        let ids = UserDefaults.standard.stringArray(forKey: Self.activatedSlotsKey) ?? []
        let selected = ids.compactMap { DRTBundledPatchSlot(rawValue: $0) }
        guard !selected.isEmpty else {
            feedback = "No hay una combinación activada para desactivar."
            return
        }
        busy = true
        Task.detached(priority: .userInitiated) {
            let result = Result<Int, Error> { try DRTCombinedPatchCoordinator.deactivate(selected) }
            await MainActor.run {
                busy = false
                switch result {
                case .success(let restored):
                    UserDefaults.standard.removeObject(forKey: Self.activatedSlotsKey)
                    success = false
                    feedback = restored > 0 ? "Combinación desactivada." : "La combinación ya estaba desactivada."
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                case .failure(let error):
                    feedback = error.localizedDescription
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
            }
        }
    }
}
