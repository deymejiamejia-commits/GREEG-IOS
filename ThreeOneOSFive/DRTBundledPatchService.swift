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
    case neckAntenna = "NECK_ANTENA"
    case chestAntenna = "BODY_ANTENA"
    case dragAntenna = "DRAG_ANTENA"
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
        return NSDataAsset(name: updatedAssetName) != nil
    }

    var legacyPackageID: UUID? {
        guard hasUpdatedPackage else { return nil }
        switch self {
        case .head: return UUID(uuidString: "999A6A8D-CDC9-4261-87BB-8D8BC98B5B8D")!
        case .neck: return UUID(uuidString: "9E4CE8DB-9373-45CA-8943-3D68F6E7CBD5")!
        case .chest: return UUID(uuidString: "98CBA4C2-0F07-4009-ADC4-94A86B8E2F48")!
        case .drag: return UUID(uuidString: "0B96A6A5-407C-4C34-88AC-B21ED9CB22CE")!
        default: return nil
        }
    }

    var assetName: String {
        if hasUpdatedPackage, let updatedAssetName { return updatedAssetName }
        switch self {
        case .neckAntenna: return "DRTAntennaNeck"
        case .chestAntenna: return "DRTAntennaBody"
        case .dragAntenna: return "DRTAntennaDrag"
        case .mia, .scarface, .cartas: return "CieloMod\(rawValue.capitalized)"
        case .morado, .celeste: return "DRTLocal\(rawValue.capitalized)"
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
        case .pablo, .mencho, .neblusa, .cuadros, .tocino, .morado, .celeste: return .hologram
        case .mia, .scarface, .cartas: return .sky
        }
    }

    var packageID: UUID {
        if hasUpdatedPackage {
            switch self {
            case .head: return UUID(uuidString: "9A5645AE-097B-466E-B1BF-9EE91A840D92")!
            case .neck: return UUID(uuidString: "9A49F34D-FA2D-4B7C-B940-6F090CFA4587")!
            case .chest: return UUID(uuidString: "57738A73-2BAD-4EFE-A24E-668DAD8D06BE")!
            case .drag: return UUID(uuidString: "FA58AF1D-A8FA-4752-A51E-2271A3268013")!
            default: break
            }
        }
        switch self {
        case .head: return UUID(uuidString: "999A6A8D-CDC9-4261-87BB-8D8BC98B5B8D")!
        case .neck: return UUID(uuidString: "9E4CE8DB-9373-45CA-8943-3D68F6E7CBD5")!
        case .chest: return UUID(uuidString: "98CBA4C2-0F07-4009-ADC4-94A86B8E2F48")!
        case .neckAntenna: return UUID(uuidString: "5884D38A-0F4C-469A-9ABF-4B17CE4D54F4")!
        case .chestAntenna: return UUID(uuidString: "514F4AF1-48DC-4C69-B2C3-0B894F94FDEE")!
        case .dragAntenna: return UUID(uuidString: "28E4623E-4A50-410C-9C7A-5E7DD7395B1E")!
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
        if hasUpdatedPackage {
            switch self {
            case .head: return "a2ea9abe9af190fcd89dba4ea987bdb3f34c89abcc82d101dfa8db9c9319ffe8"
            case .neck: return "0ed999d2ad7e19ec65d6426eda293f9bf5120d2eb4447f094c9f4aa8342c80c4"
            case .chest: return "703bbd92891a92cefb225aa88c92189496d76729adecda413444fe41847e4071"
            case .drag: return "53d0a6fa084690fece74cf810ec819642c2396a4f15397ec1dd49b5c6d9db621"
            default: break
            }
        }
        switch self {
        case .head: return "00da0c6314c914b94f870ec99731776c6283bebb0beb0c47ec37fddeb4ed7204"
        case .neck: return "e2527dfceb2ac7e5edfdce1d0e27bece7961555d2a7f4d578d10d26caf68087c"
        case .chest: return "649fb189846e4a47e35c52ac96dec12e8c0649a710c9e582c5db936a1530f160"
        case .neckAntenna: return "30b9b9db158da86639f931c22482a42ef00a8cc964dc31ce775ca15397e107eb"
        case .chestAntenna: return "c9c51e882694587c9aafca543bdd9563693194275ae6ca06a72615adf9e459ff"
        case .dragAntenna: return "81d0e139abbe8df427741d5b1c7d603f558b21663fa8ea8ee0d77538c93b67e3"
        case .magic: return "2d2fdde8465ceb483bba14ac1bfcfcbbaaf173eb87611d68546c2a1e24b78cc0"
        case .drag: return "955e32d69131bd727a87412ed2f1521dfd9fffbf18d84e705f509fed2650ad1d"
        case .pablo: return "89ea297e3556fcbf37e170472a0fd839113de19f3a615d2acfeee8efd7ac62ed"
        case .mencho: return "de2a736b58e77b93d9b005d5b164ac38093fde64837f7a43860cacb63528e3cd"
        case .neblusa: return "57c13e4b9335782089aa702c5925292e6ab5750e8d07f713935bb147469a0416"
        case .cuadros: return "b3df8a3c740835fb2b71efa8eea426299d6a6549a38a460221d36fe34a323a6c"
        case .tocino: return "7ebdf3116399f27905193b4ac5f8975b6a7cb9249986d8a54c43767f00f1cad9"
        case .morado: return "f0c08be7e45b9f5878db5404fe6b4a0b0004794522aec4a826f53c21292d128c"
        case .celeste: return "3da5c11510546d6211bb1127ed467380a200d158f22d43291b4965be41be6525"
        case .mia: return "0e1cab4dd853b0365e9ecee54b70492e3e7edfd6e7d7af410ea41fade4250d56"
        case .scarface: return "cfe32f2242e9f789ad836eaad763b65f31d1b47a517ba548117a0736d9eec938"
        case .cartas: return "33b150daaf7bf7577298a76bad6802f29625ba9928b68bc6127176b8f8a39afe"
        }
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
    private static let freeFireBundleID = "com.dts.freefireth"
    private static let avatarPath =
        "Documents/contentcache/Compulsory/ios/gameassetbundles/avatar/assetindexer.U6Zffc4YIR3DslNj3cXvYGAqz58~3D"
    private static let hologramPath =
        "Documents/contentcache/Optional/ios/gameassetbundles/shaders.P0K3UG2TfecMBhWMMV~2Fu8ReudIk~3D"
    private static let skyPath =
        "Documents/contentcache/Optional/ios/optionalmapponyres/gameassetbundles/optionalmap_pony.aDRiwWZdw34CHQQbXGPW1cF1SDk~3D"
    // Capa de protección para que un ZIP de la IPA no contenga archivos .3105
    // visibles. La clave está en el ejecutable: no sustituye un servidor de
    // licencias ni evita la extracción por ingeniería inversa.
    private static let vaultKey = Data(base64Encoded: "LyCj47IHO2GDEtMIhDi2nDBOHzSrD0+bJkUU5KHysYk=")!

    /// Instala copias en la biblioteca de Parches que trae 3105, sin aplicar
    /// ningún reemplazo a Free Fire al iniciar la app.
    static func ensureInstalled(in group: DRTBundledPatchGroup? = nil) throws {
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
            slot.group == group && latestReceipt(for: slot) != nil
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
    static func toggle(_ slot: DRTBundledPatchSlot) throws -> Bool {
        try ensureInstalled(in: slot.group)
        // No crear un destino nuevo si el recurso original del juego no existe.
        try requireExistingGameTarget(for: slot.group)
        if let previouslyActive = activeSlot(in: slot.group) {
            guard let receipt = latestReceipt(for: previouslyActive)
            else { throw DRTBundledPatchError.unexpectedContents }
            let inspection = try DevicePatchService.inspectRestore(receipt: receipt)
            guard inspection.changedTargets.isEmpty else {
                // Si el juego YA recuperó el respaldo original, solo cerramos
                // el diario. No escribimos ni reactivamos nada automáticamente.
                // El usuario podrá seleccionar de nuevo el efecto si desea.
                if try DevicePatchService.acknowledgeAlreadyRestored(receipt: receipt) {
                    return false
                }
                // Si el archivo no coincide con el parche NI con el respaldo,
                // bloquear para no sobrescribir una versión distinta.
                throw DRTBundledPatchError.changedTarget
            }
            try DevicePatchService.restore(receipt: receipt)
            if previouslyActive == slot { return false }
        }

        let (_, package) = try bundledPackage(slot)
        _ = try DevicePatchService.apply(project: package.project)
        return true
    }


    /// Restaura TODOS los grupos que tengan un comprobante pendiente,
    /// aunque la selección visual haya cambiado o se haya reiniciado la app.
    /// Usa los respaldos originales; no necesita que el paquete modificado
    /// continúe disponible en Assets ni fuerza restauraciones incompatibles.
    static func deactivateAll() throws -> Int {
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
                let inspection = try DevicePatchService.inspectRestore(receipt: receipt)
                if inspection.changedTargets.isEmpty {
                    try DevicePatchService.restore(receipt: receipt)
                } else {
                    // Puede que el juego ya haya restaurado el original por
                    // su cuenta. Conciliar el diario solo cuando sea idéntico.
                    guard try DevicePatchService.acknowledgeAlreadyRestored(receipt: receipt) else {
                        throw DRTBundledPatchError.changedTarget
                    }
                }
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
    fileprivate static func requireExistingGameTarget(for group: DRTBundledPatchGroup) throws {
        guard let containerPath = ContainerStore.resolveAppContainerPath(bundleID: freeFireBundleID),
              ContainerStore.isApplicationContainerPath(containerPath)
        else {
            throw PatchPackageError.targetAppUnavailable(freeFireBundleID)
        }
        let relativePath: String
        switch group {
        case .avatar: relativePath = avatarPath
        case .hologram: relativePath = hologramPath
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
        let vault = try encryptedVaultData(for: slot)
        let data: Data
        if slot == .morado || slot == .celeste || slot.hasUpdatedPackage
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
        case .hologram: expectedPath = hologramPath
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


// MARK: - Selección guiada (Visor 3D → Hologramas → AIM → Cielos Mod)
// Las tarjetas cambian una selección pendiente; ningún parche se aplica
// hasta pulsar el botón APLICAR. Cada grupo tiene un destino independiente.
private enum DRTPatchUX {
    static let background = Color(red: 0.040, green: 0.025, blue: 0.075)
    static let card = Color(red: 0.09, green: 0.068, blue: 0.14)
    static let violet = Color(red: 0.67, green: 0.28, blue: 1.0)
    static let cyan = Color(red: 0.35, green: 0.85, blue: 1.0)
    static let muted = Color(red: 0.69, green: 0.66, blue: 0.78)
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
            return "Elige un holograma, un AIM, un Cielo Mod y el modo de antena."
        case .unsupportedAntenna:
            return "Esta opción no tiene un paquete CON ANTENA. Selecciona Neck, Body o Drag, o cambia a SIN ANTENA."
        case .unexpectedState:
            return "No se pudo confirmar la activación de una de las tres opciones."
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

/// Orquesta los tres grupos existentes: hologram, avatar y sky.
/// 'Textura' es una etiqueta visual para el grupo 'sky' heredado;
/// no cambia los contenidos de esos paquetes ni inventa rutas nuevas.
private enum DRTCombinedPatchCoordinator {
    static func apply(_ slots: [DRTBundledPatchSlot]) throws {
        guard slots.count == 3,
              slots[0].group == .hologram,
              slots[1].group == .avatar,
              slots[2].group == .sky else {
            throw DRTCombinedSelectionError.incomplete
        }

        // Comprobar recursos y destinos de los tres grupos ANTES de escribir.
        // El error informa la categoría sin exponer rutas privadas del iPhone.
        var issues: [String] = []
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
                try DRTBundledPatchService.requireExistingGameTarget(for: slot.group)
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
                let enabled = try DRTBundledPatchService.toggle(slot)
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
struct DRTSelectionWorkflow: View {
    @State private var hologram: DRTBundledPatchSlot?
    @State private var aim: DRTBundledPatchSlot?
    @State private var texture: DRTBundledPatchSlot?
    @State private var withAntenna: Bool?
    @State private var busy = false
    @State private var feedback: String?
    @State private var success = false
    @AppStorage("vmstore.background.selection") private var backgroundSelection = "auto"
    @State private var automaticBackgroundIndex = 1

    // Solo existen tres fondos en el catálogo: oso, runas y dos personajes.
    private var currentBackground: Int {
        backgroundSelection == "auto" ? automaticBackgroundIndex
            : min(3, max(1, Int(backgroundSelection) ?? 1))
    }

    private func backgroundName(for index: Int) -> String {
        switch index {
        case 2: return "XterminioHologramRunes"
        case 3: return "XterminioSkyTwoMen"
        default: return "XterminioPanelBear"
        }
    }

    private func backgroundTitle(for index: Int) -> String {
        switch index {
        case 2: return "HOLOGRAMAS"
        case 3: return "CIELOS"
        default: return "PERSONAJE"
        }
    }

    private let holograms: [DRTBundledPatchSlot] = [
        .morado, .celeste, .cuadros, .neblusa, .tocino, .pablo
    ]
    private let aims: [DRTBundledPatchSlot] = [
        .head, .neck, .chest, .drag, .magic
    ]
    private let textures: [DRTBundledPatchSlot] = [
        .mia, .scarface, .cartas
    ]

    private var eligibleAntenna: Bool {
        guard let aim else { return false }
        return aim == .neck || aim == .chest || aim == .drag
    }

    private var chosenAim: DRTBundledPatchSlot? {
        guard let aim, let withAntenna else { return nil }
        if !withAntenna { return aim }
        switch aim {
        case .neck: return .neckAntenna
        case .chest: return .chestAntenna
        case .drag: return .dragAntenna
        default: return nil
        }
    }

    private var complete: Bool {
        hologram != nil && chosenAim != nil && texture != nil && withAntenna != nil
    }

    private var selectionText: String {
        let holo = hologram.map(title(for:)) ?? "Sin elegir"
        let selectedAim = aim.map(title(for:)) ?? "Sin elegir"
        let selectedTexture = texture.map(title(for:)) ?? "Sin elegir"
        let mode = withAntenna.map { $0 ? "Con antena" : "Sin antena" } ?? "Sin elegir"
        return "HOLO: " + holo + "\nAIM: " + selectedAim
            + " · " + mode + "\nCIELO MOD: " + selectedTexture
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            header


            selectionSection(
                index: "01", title: "HOLOGRAMAS", subtitle: "Selecciona un holograma",
                icon: "sparkles", slots: holograms, selected: hologram, enabled: !busy
            ) { value in
                hologram = value
                success = false
            }

            selectionSection(
                index: "02", title: "AIM", subtitle: "Selecciona tu aim",
                icon: "scope", slots: aims, selected: aim,
                enabled: hologram != nil && !busy
            ) { value in
                aim = value
                withAntenna = nil
                success = false
            }

            if aim != nil {
                modeSection
                    .opacity(busy ? 0.6 : 1)
            }

            selectionSection(
                index: "03", title: "CIELOS MOD",
                subtitle: "Selecciona un cielo mod",
                icon: "square.3.layers.3d",
                slots: textures, selected: texture,
                enabled: hologram != nil && chosenAim != nil && !busy
            ) { value in
                texture = value
                success = false
            }

            summary
            Button(action: applySelection) {
                HStack(spacing: 12) {
                    if busy {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "bolt.shield.fill")
                            .font(.title3)
                    }
                    Text(busy ? "APLICANDO..." : (success ? "VOLVER A APLICAR" : "APLICAR"))
                        .font(.system(size: 17, weight: .heavy, design: .rounded))
                        .tracking(1.2)
                    Spacer()
                    Image(systemName: "arrow.right")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .frame(height: 60)
                .background(
                    LinearGradient(
                        colors: [DRTPatchUX.violet, Color(red: 0.36, green: 0.14, blue: 0.76)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 16)
                )
                .shadow(color: DRTPatchUX.violet.opacity(complete ? 0.4 : 0.05), radius: 14)
                .opacity(complete && !busy ? 1 : 0.43)
            }
            .disabled(!complete || busy)
            .accessibilityIdentifier("drt.apply.selection")

            Button(action: deactivateSelection) {
                HStack(spacing: 12) {
                    if busy {
                        ProgressView().tint(DRTPatchUX.cyan)
                    } else {
                        Image(systemName: "power")
                            .font(.title3.weight(.bold))
                    }
                    Text("DESACTIVAR TODO")
                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                        .tracking(1.1)
                    Spacer()
                    Image(systemName: "arrow.uturn.backward")
                }
                .foregroundStyle(Color(red: 1.0, green: 0.42, blue: 0.50))
                .padding(.horizontal, 20)
                .frame(height: 57)
                .background(DRTPatchUX.card, in: RoundedRectangle(cornerRadius: 16))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Color(red: 0.95, green: 0.26, blue: 0.40), lineWidth: 1.5)
                )
            }
            .disabled(busy)
            .opacity(busy ? 0.45 : 1.0)
            .accessibilityIdentifier("drt.deactivate.all")

            // Previsualizaciones reales: antes se referenciaban imágenes
            // VMStoreFondo1...7 que no existen en Assets.xcassets.
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("FONDOS DISPONIBLES")
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(.white)
                    Spacer()
                    Button {
                        backgroundSelection = "auto"
                        automaticBackgroundIndex = 1
                    } label: {
                        Label("AUTO 10 S", systemImage: "arrow.triangle.2.circlepath")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.yellow)
                    }
                    .buttonStyle(.plain)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 11) {
                        ForEach(1...3, id: \.self) { index in
                            Button {
                                backgroundSelection = String(index)
                            } label: {
                                VStack(spacing: 6) {
                                    Image(backgroundName(for: index))
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 133, height: 90)
                                        .background(.black)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                    Text(backgroundTitle(for: index))
                                        .font(.system(size: 10, weight: .heavy))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                }
                                .frame(width: 139)
                                .padding(6)
                                .background(.black.opacity(0.78),
                                            in: RoundedRectangle(cornerRadius: 14))
                                .overlay(RoundedRectangle(cornerRadius: 14)
                                    .stroke(currentBackground == index
                                            ? Color.yellow : Color.purple.opacity(0.6),
                                            lineWidth: currentBackground == index ? 2.5 : 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .accessibilityIdentifier("vmexternal.background.preview")

            Text("Las tres opciones se preparan juntas. Si alguna falla, se intenta recuperar la selección anterior.")
                .font(.system(size: 11))
                .foregroundStyle(DRTPatchUX.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 20)
        }
        .frame(maxWidth: 650)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 25)
        .padding(.bottom, 22)
        .background { VMStoreBackdrop(index: currentBackground) }
        .task(id: backgroundSelection) {
            guard backgroundSelection == "auto" else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 10_000_000_000) }
                catch { return }
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.65)) {
                    automaticBackgroundIndex = (automaticBackgroundIndex % 3) + 1
                }
            }
        }

        .alert("RESULTADO", isPresented: Binding(
            get: { feedback != nil },
            set: { if !$0 { feedback = nil } }
        )) {
            Button("ACEPTAR", role: .cancel) { feedback = nil }
        } message: {
            Text(feedback ?? "")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Image(systemName: "hexagon.fill")
                    .font(.system(size: 31, weight: .black))
                    .foregroundStyle(DRTPatchUX.violet)
                    .shadow(color: DRTPatchUX.violet.opacity(0.8), radius: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text("VM EXTERNAL")
                        .font(.system(size: 27, weight: .black, design: .rounded))
                        .tracking(2.1)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color(red: 1, green: 0.93, blue: 0.56),
                                         Color(red: 0.95, green: 0.67, blue: 0.13),
                                         Color(red: 0.57, green: 0.28, blue: 0.04)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .shadow(color: .orange.opacity(0.48), radius: 7)
                    Text("PATCHES  ·  SELECCIÓN DE EFECTOS")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .tracking(1.5)
                        .foregroundStyle(DRTPatchUX.muted)
                }
                Spacer()
                Image(systemName: "checkmark.shield.fill")
                    .font(.title3)
                    .foregroundStyle(.green)
            }
            .foregroundStyle(.white)

            Text("HOLOGRAMAS · AIM · CIELOS MOD")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DRTPatchUX.muted)
        }
    }

    private func selectionSection(
        index: String, title: String, subtitle: String, icon: String,
        slots: [DRTBundledPatchSlot], selected: DRTBundledPatchSlot?,
        enabled: Bool,
        onSelect: @escaping (DRTBundledPatchSlot) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .foregroundStyle(DRTPatchUX.violet)
                Text(title)
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .tracking(1.0)
                    .foregroundStyle(.white)
                Spacer()
                Text("PASO " + index)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(DRTPatchUX.muted)
            }
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(DRTPatchUX.muted)

            // Cada sección presenta su fotografía completa y sin recortes.
            Image(index == "01" ? "XterminioHologramRunes"
                  : (index == "02" ? "XterminioPanelBear" : "XterminioSkyTwoMen"))
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity)
                .frame(height: 164)
                .background(.black, in: RoundedRectangle(cornerRadius: 15))
                .clipShape(RoundedRectangle(cornerRadius: 15))
                .overlay(RoundedRectangle(cornerRadius: 15)
                    .stroke(DRTPatchUX.violet.opacity(0.55), lineWidth: 1))
                .accessibilityLabel("Imagen de fondo de " + title)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 10)],
                      spacing: 10) {
                ForEach(slots, id: \.self) { slot in
                    let active = selected == slot
                    Button {
                        onSelect(slot)
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        optionCard(slot: slot, selected: active)
                    }
                    .disabled(!enabled)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("drt.option." + slot.rawValue)
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            .opacity(enabled ? 1 : 0.45)
        }
    }

    private func optionCard(slot: DRTBundledPatchSlot, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: symbol(for: slot))
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(tint(for: slot))
                Spacer()
                Image(systemName: selected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(selected ? DRTPatchUX.violet : .gray)
            }
            Spacer(minLength: 0)
            Text(title(for: slot))
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
            Text(selected ? "SELECCIONADO" : (slot.hasBundledAsset ? "DISPONIBLE" : "PAQUETE PENDIENTE"))
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(selected ? .green : DRTPatchUX.muted)
        }
        .padding(13)
        .frame(maxWidth: .infinity, minHeight: 113, maxHeight: 113, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 17)
                .fill(selected ? Color(red: 0.18, green: 0.10, blue: 0.29) : DRTPatchUX.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 17)
                .stroke(selected ? DRTPatchUX.violet : DRTPatchUX.violet.opacity(0.24),
                        lineWidth: selected ? 2 : 1)
        )
        .shadow(color: selected ? DRTPatchUX.violet.opacity(0.4) : .clear, radius: 10)
    }

    private var modeSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .foregroundStyle(DRTPatchUX.violet)
                Text("MODO DE ANTENA")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
            }
            HStack(spacing: 10) {
                modeButton(title: "SIN ANTENA", value: false, disabled: busy)
                modeButton(title: "CON ANTENA", value: true,
                           disabled: busy || !eligibleAntenna)
            }
            if !eligibleAntenna {
                Text("CON ANTENA solo está disponible para NECK, BODY y DRAG.")
                    .font(.system(size: 10))
                    .foregroundStyle(DRTPatchUX.muted)
            }
        }
    }

    private func modeButton(title: String, value: Bool, disabled: Bool) -> some View {
        let selected = withAntenna == value
        return Button {
            withAntenna = value
            success = false
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(selected ? DRTPatchUX.violet : .gray)
                Text(title)
                    .font(.system(size: 11, weight: .bold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(DRTPatchUX.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(selected ? DRTPatchUX.violet : DRTPatchUX.violet.opacity(0.20),
                            lineWidth: selected ? 2 : 1)
            )
        }
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .buttonStyle(.plain)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("TU SELECCIÓN", systemImage: "checklist")
                .font(.system(size: 12, weight: .heavy))
                .foregroundStyle(.white)
            Text(selectionText)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(DRTPatchUX.muted)
                .lineSpacing(5)
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DRTPatchUX.card, in: RoundedRectangle(cornerRadius: 15))
        .overlay(
            RoundedRectangle(cornerRadius: 15)
                .stroke(DRTPatchUX.violet.opacity(0.28), lineWidth: 1)
        )
    }

    private func title(for slot: DRTBundledPatchSlot) -> String {
        switch slot {
        case .morado: return "HOLOGRAMA MORADO"
        case .celeste: return "HOLOGRAMA CELESTE"
        case .cuadros: return "HOLOGRAMA CUADROS"
        case .neblusa: return "HOLOGRAMA NEBLUSA"
        case .tocino: return "HOLOGRAMA TOCINO"
        case .pablo: return "HOLOGRAMA PABLO"
        case .head: return "HEAD"
        case .neck, .neckAntenna: return "NECK"
        case .chest, .chestAntenna: return "BODY"
        case .drag, .dragAntenna: return "DRAG"
        case .magic: return "BALAS MÁGICAS"
        case .mia: return "CIELO MOD MIA KHALIFA"
        case .scarface: return "CIELO MOD SCARFACE"
        case .cartas: return "CIELO MOD CARTAS"
        default: return slot.rawValue
        }
    }

    private func symbol(for slot: DRTBundledPatchSlot) -> String {
        switch slot.group {
        case .hologram: return slot == .cuadros ? "square.grid.2x2.fill" : "bolt.fill"
        case .avatar: return "scope"
        case .sky: return "square.3.layers.3d"
        }
    }

    private func tint(for slot: DRTBundledPatchSlot) -> Color {
        switch slot.group {
        case .hologram: return slot == .celeste ? DRTPatchUX.cyan : DRTPatchUX.violet
        case .avatar: return .orange
        case .sky: return DRTPatchUX.cyan
        }
    }


    private func deactivateSelection() {
        guard !busy else { return }
        busy = true
        success = false
        Task.detached(priority: .userInitiated) {
            let result: Result<Int, Error> = Result {
                try DRTBundledPatchService.deactivateAll()
            }
            await MainActor.run {
                busy = false
                switch result {
                case .success(let count):
                    // Ninguna selección de la pantalla puede fingir estar
                    // aplicada después de recuperar los archivos originales.
                    hologram = nil
                    aim = nil
                    texture = nil
                    withAntenna = nil
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    feedback = count == 0
                        ? "No había hologramas, AIM ni Cielos Mod activos."
                        : "Desactivación completada. Se restauraron los archivos originales de \(count) grupo(s)."
                case .failure(let error):
                    // Conservar las tarjetas para permitir un reintento; no
                    // ocultar restauraciones fallidas ni anunciar éxito.
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                    feedback = error.localizedDescription
                }
            }
        }
    }

    private func applySelection() {
        guard !busy else { return }
        guard let hologram, let aim = chosenAim, let texture else {
            feedback = DRTCombinedSelectionError.incomplete.localizedDescription
            return
        }
        let group = [hologram, aim, texture]
        busy = true
        success = false
        Task.detached(priority: .userInitiated) {
            let result: Result<Void, Error> = Result {
                try DRTCombinedPatchCoordinator.apply(group)
            }
            await MainActor.run {
                busy = false
                switch result {
                case .success:
                    success = true
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    feedback = "Se confirmaron las tres opciones seleccionadas."
                case .failure(let error):
                    success = false
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                    feedback = error.localizedDescription
                }
            }
        }
    }
}


/// Presenta únicamente los tres fondos realmente incluidos en el catálogo.
private struct VMStoreBackdrop: View {
    let index: Int

    private var assetName: String {
        switch index {
        case 2: return "XterminioHologramRunes"
        case 3: return "XterminioSkyTwoMen"
        default: return "XterminioPanelBear"
        }
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black
                Image(assetName)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .blur(radius: 10)
                    .clipped()

                // Evita recortar la fotografía completa: se conserva al centro.
                Image(assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: geometry.size.width, height: geometry.size.height,
                           alignment: .top)
                    .clipped()

                Color.black.opacity(0.65)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
    }
}
