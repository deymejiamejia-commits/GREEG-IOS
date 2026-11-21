import CryptoKit
import Foundation
import UIKit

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
            // Permitir que los módulos existentes funcionen aunque aún no
            // se haya incorporado alguno de los dos nuevos datos al catálogo.
            if (slot == .morado || slot == .celeste || slot == .neckAntenna || slot == .chestAntenna || slot == .dragAntenna),
               NSDataAsset(name: slot.assetName) == nil { continue }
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

    /// El archivo se debe encontrar en el contenedor real antes de empezar.
    /// De lo contrario un paquete podría escribirse en una carpeta vacía
    /// y dar la impresión de haber activado un efecto que el juego no utiliza.
    private static func requireExistingGameTarget(for group: DRTBundledPatchGroup) throws {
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
        if slot == .morado || slot == .celeste || slot.hasUpdatedPackage || slot == .neckAntenna || slot == .chestAntenna || slot == .dragAntenna {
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
