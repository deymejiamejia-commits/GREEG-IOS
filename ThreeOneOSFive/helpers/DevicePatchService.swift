import Foundation

enum DevicePatchService {
    static func apply(project: PatchProject) throws -> PatchTransactionReceipt {
        guard DRTRuntimeIntegrity.isAcceptableForSensitiveOperation else {
            throw DRTRuntimeIntegrityError.instrumentationDetected
        }
        let bundleIDs = orderedBundleIdentifiers(in: project)
        return try withResolvedContainers(bundleIDs: bundleIDs) { roots in
            try PatchTransaction.apply(
                project: project,
                backupRoot: try PatchProjectLibrary.backupRootURL(),
                containerResolver: { bundleID in
                    guard let root = roots[bundleID] else {
                        throw PatchPackageError.targetAppUnavailable(bundleID)
                    }
                    return root
                }
            )
        }
    }

    static func inspectRestore(receipt: PatchTransactionReceipt) throws -> PatchRestoreInspection {
        let bundleIDs = try PatchTransaction.requiredBundleIdentifiers(for: receipt)
        return try withResolvedContainers(bundleIDs: bundleIDs) { roots in
            try PatchTransaction.inspectRestore(
                receipt: receipt,
                containerResolver: { bundleID in
                    guard let root = roots[bundleID] else {
                        throw PatchPackageError.targetAppUnavailable(bundleID)
                    }
                    return root
                }
            )
        }
    }

    /// Reconciliación solo de metadatos cuando ya se recuperó exactamente
    /// la copia original. Nunca fuerza una restauración incompatible.
    static func acknowledgeAlreadyRestored(
        receipt: PatchTransactionReceipt
    ) throws -> Bool {
        let bundleIDs = try PatchTransaction.requiredBundleIdentifiers(for: receipt)
        return try withResolvedContainers(bundleIDs: bundleIDs) { roots in
            try PatchTransaction.acknowledgeAlreadyRestored(
                receipt: receipt,
                containerResolver: { bundleID in
                    guard let root = roots[bundleID] else {
                        throw PatchPackageError.targetAppUnavailable(bundleID)
                    }
                    return root
                }
            )
        }
    }

    static func restore(
        receipt: PatchTransactionReceipt,
        allowChangedTargets: Bool = false
    ) throws {
        let bundleIDs = try PatchTransaction.requiredBundleIdentifiers(for: receipt)
        try withResolvedContainers(bundleIDs: bundleIDs) { roots in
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
    }

    static func resetToAppliedState(
        receipt: PatchTransactionReceipt,
        project: PatchProject
    ) throws {
        let bundleIDs = try PatchTransaction.requiredBundleIdentifiers(for: receipt)
        try withResolvedContainers(bundleIDs: bundleIDs) { roots in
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
    }

    /// Safely unwind older projects that own a target required by the new
    /// selection. restore() verifies each target against its exact recorded
    /// replacement/original digest and refuses unknown modifications.
    @discardableResult
    static func restoreConflictingTransactions(for projects: [PatchProject]) throws -> Int {
        let targetKeys = Set(projects.flatMap { project in
            project.rules.map { $0.bundleID + "\\0" + $0.relativePath }
        })
        let incomingIDs = Set(projects.map(\\.id))
        guard !targetKeys.isEmpty else { return 0 }
        let backupRoot = try PatchProjectLibrary.backupRootURL()
        let receipts = PatchTransaction.receiptsAffectingTargets(
            targetKeys,
            excludingProjectIDs: incomingIDs,
            backupRoot: backupRoot
        )
        for receipt in receipts {
            try restore(receipt: receipt)
        }
        return receipts.count
    }

    static func latestReceipt(projectID: UUID) -> PatchTransactionReceipt? {
        guard let backupRoot = try? PatchProjectLibrary.backupRootURL() else { return nil }
        return PatchTransaction.latestReceipt(projectID: projectID, backupRoot: backupRoot)
    }

    /// Only committed applied journals count as an active option in the UI.
    /// An interrupted "prepared" journal remains available for recovery via
    /// latestReceipt, but must not be misrepresented as activated.
    static func confirmedAppliedReceipt(projectID: UUID) -> PatchTransactionReceipt? {
        guard let receipt = latestReceipt(projectID: projectID),
              PatchTransaction.isConfirmedAppliedReceipt(receipt) else { return nil }
        return receipt
    }

    private static func orderedBundleIdentifiers(in project: PatchProject) -> [String] {
        project.allBundleIdentifiers
    }

    private static func withResolvedContainers<T>(
        bundleIDs: [String],
        operation: ([String: URL]) throws -> T
    ) throws -> T {
        var roots: [String: URL] = [:]
        // Mantener vivo el permiso temporal durante la escritura/restauración.
        // El acceso previo al catálogo no concede acceso permanente al destino.
        var accessGrants: [Int64] = []
        defer {
            for grant in accessGrants { bad_query_release(grant) }
        }

        for bundleID in bundleIDs {
            // Consultar antes de escribir: no confundir versión de iOS
            // reconocida con autorización para abrir otra app.
            guard let path = ContainerStore.resolveAppContainerPath(bundleID: bundleID) else {
                log("patch: no container path for \(bundleID); operation not started")
                throw PatchPackageError.targetAppUnavailable(bundleID)
            }
            guard ContainerStore.isApplicationContainerPath(path) else {
                log("patch: invalid container location for \(bundleID); operation not started")
                throw PatchPackageError.targetAppUnavailable(bundleID)
            }
            let grant = ContainerStore.grantContainerAccess(path)
            if grant >= 0 { accessGrants.append(grant) }
            roots[bundleID] = PatchPathValidator.canonicalFileURL(URL(fileURLWithPath: path, isDirectory: true))
        }
        return try operation(roots)
    }
}
