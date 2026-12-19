import Foundation

/// Aplica paquetes únicamente dentro del contenedor privado de ITUNES STORE.
/// Los bundleID del paquete se conservan como espacios lógicos aislados; nunca
/// se resuelven contenedores de otras aplicaciones.
enum DevicePatchService {
    private static let workspaceFolder = "ITUNES STORE"
    private static let appliedFolder = "Applied"
    private static let targetsFolder = "Targets"

    static func apply(project: PatchProject) throws -> PatchTransactionReceipt {
        let bundleIDs = orderedBundleIdentifiers(in: project)
        let roots = try internalTargetRoots(bundleIDs: bundleIDs)
        return try PatchTransaction.apply(
            project: project,
            backupRoot: try PatchProjectLibrary.backupRootURL(),
            containerResolver: { bundleID in
                guard let root = roots[bundleID] else {
                    throw PatchPackageError.targetAppUnavailable(bundleID)
                }
                return root
            },
            // Esta operación escribe dentro del sandbox de la propia app.
            // No solicita permisos de acceso a contenedores externos.
            requiresScopedTargetGrants: false
        )
    }

    static func inspectRestore(receipt: PatchTransactionReceipt) throws -> PatchRestoreInspection {
        let bundleIDs = try PatchTransaction.requiredBundleIdentifiers(for: receipt)
        let roots = try internalTargetRoots(bundleIDs: bundleIDs)
        return try PatchTransaction.inspectRestore(
            receipt: receipt,
            containerResolver: { bundleID in
                guard let root = roots[bundleID] else {
                    throw PatchPackageError.targetAppUnavailable(bundleID)
                }
                return root
            }
        )
    }

    static func restore(
        receipt: PatchTransactionReceipt,
        allowChangedTargets: Bool = false
    ) throws {
        let bundleIDs = try PatchTransaction.requiredBundleIdentifiers(for: receipt)
        let roots = try internalTargetRoots(bundleIDs: bundleIDs)
        try PatchTransaction.restore(
            receipt: receipt,
            allowChangedTargets: allowChangedTargets,
            containerResolver: { bundleID in
                guard let root = roots[bundleID] else {
                    throw PatchPackageError.targetAppUnavailable(bundleID)
                }
                return root
            }
        )
    }

    static func resetToAppliedState(
        receipt: PatchTransactionReceipt,
        project: PatchProject
    ) throws {
        let bundleIDs = try PatchTransaction.requiredBundleIdentifiers(for: receipt)
        let roots = try internalTargetRoots(bundleIDs: bundleIDs)
        try PatchTransaction.resetToAppliedState(
            receipt: receipt,
            fallbackProject: project,
            containerResolver: { bundleID in
                guard let root = roots[bundleID] else {
                    throw PatchPackageError.targetAppUnavailable(bundleID)
                }
                return root
            }
        )
    }

    static func latestReceipt(projectID: UUID) -> PatchTransactionReceipt? {
        guard let backupRoot = try? PatchProjectLibrary.backupRootURL() else { return nil }
        return PatchTransaction.latestReceipt(projectID: projectID, backupRoot: backupRoot)
    }

    /// Restaura solo transacciones previas que se solapan con la selección entrante.
    static func restoreConflictingTransactions(for projects: [PatchProject]) throws {
        guard !projects.isEmpty else { return }
        let backupRoot = try PatchProjectLibrary.backupRootURL()
        let receipts = PatchTransaction.conflictingReceipts(
            for: projects,
            backupRoot: backupRoot
        )
        for receipt in receipts {
            let inspection = try inspectRestore(receipt: receipt)
            guard inspection.changedTargets.isEmpty else {
                throw PatchPackageError.restoreTargetsChanged(
                    inspection.changedTargets.map(\\.displayPath)
                )
            }
            try restore(receipt: receipt, allowChangedTargets: false)
        }
    }

    static func confirmedAppliedReceipt(projectID: UUID) -> PatchTransactionReceipt? {
        guard let receipt = latestReceipt(projectID: projectID),
              PatchTransaction.isConfirmedApplied(receipt) else { return nil }
        return receipt
    }

    private static func orderedBundleIdentifiers(in project: PatchProject) -> [String] {
        project.allBundleIdentifiers
    }

    private static func internalTargetRoots(bundleIDs: [String]) throws -> [String: URL] {
        let fileManager = FileManager.default
        let applicationSupport = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let appliedRoot = applicationSupport
            .appendingPathComponent(workspaceFolder, isDirectory: true)
            .appendingPathComponent(appliedFolder, isDirectory: true)
        let targetsRoot = appliedRoot.appendingPathComponent(targetsFolder, isDirectory: true)
        try fileManager.createDirectory(at: targetsRoot, withIntermediateDirectories: true)

        var roots: [String: URL] = [:]
        for rawBundleID in bundleIDs {
            let bundleID = try PatchPathValidator.canonicalBundleIdentifier(rawBundleID)
            guard bundleID == rawBundleID else { throw PatchPackageError.invalidProject }
            let root = targetsRoot.appendingPathComponent(bundleID, isDirectory: true)
            try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
            roots[bundleID] = PatchPathValidator.canonicalFileURL(root)
        }
        return roots
    }
}
