import Foundation

enum DevicePatchService {
    static func apply(project: PatchProject) throws -> PatchTransactionReceipt {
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
                },
                backupCenter: .shared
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

    static func latestReceipt(projectID: UUID) -> PatchTransactionReceipt? {
        guard let backupRoot = try? PatchProjectLibrary.backupRootURL() else { return nil }
        return PatchTransaction.latestReceipt(projectID: projectID, backupRoot: backupRoot)
    }

    /// Restores only previous applied transactions whose complete target
    /// set is contained in the incoming selection. Changed targets fail closed.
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
                    inspection.changedTargets.map(\.displayPath)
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

    private static func withResolvedContainers<T>(
        bundleIDs: [String],
        operation: ([String: URL]) throws -> T
    ) throws -> T {
        var roots: [String: URL] = [:]
        var accessGrants: [Int64] = []
        defer {
            for grant in accessGrants { SandboxAccess.release(grant) }
        }

        for bundleID in bundleIDs {
            guard let path = ContainerStore.resolveAppContainerPath(bundleID: bundleID),
                  ContainerStore.isApplicationContainerPath(path) else {
                throw DRTContainerAccessError.containerNotResolved(bundleID)
            }
            // iOS 26+ requires a valid scoped grant before a file transaction.
            // Older supported systems use their existing access model.
            let grant = ContainerStore.grantContainerAccess(path)
            if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26,
               grant < 0 {
                throw DRTContainerAccessError.accessGrantDenied(path)
            }
            // Keep the token for the whole transaction.
            if grant >= 0 { accessGrants.append(grant) }
            roots[bundleID] = PatchPathValidator.canonicalFileURL(URL(fileURLWithPath: path, isDirectory: true))
        }
        return try operation(roots)
    }
}
