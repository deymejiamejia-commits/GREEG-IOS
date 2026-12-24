import CryptoKit
import Foundation

/// ITUNES 27.3 ships the patch payload inside the application bundle.
///
/// The manifest in `ITUNES273Patches/catalog.json` describes every option of
/// the ITUNES STORE interface and the replacement bytes travel next to it,
/// each one with the route where it has to be written inside the game
/// container.
///
/// There is no private catalog and no .3105 package in this build: the app
/// reads the manifest and the files locally, so an option is available
/// whenever its payload is part of the IPA.
enum DRTLocalPatchBundle {
    enum LocalError: LocalizedError {
        case missingManifest
        case missingPayload(String)
        case invalidManifest(String)
        case digestMismatch(String)

        var errorDescription: String? {
            switch self {
            case .missingManifest:
                return "La app no incluye el catalogo local de parches."
            case .missingPayload(let slot):
                return "El parche \(slot) no viene incluido en la app."
            case .invalidManifest(let reason):
                return "El catalogo local de parches no es valido: \(reason)."
            case .digestMismatch(let slot):
                return "El archivo del parche \(slot) no coincide con el catalogo local."
            }
        }
    }

    /// One option of the local catalog: identity, label and the route of the
    /// file that replaces the original one inside the game container.
    struct Entry: Decodable {
        let displayName: String?
        let packageID: UUID
        let sha256: String
        let enabled: Bool?
        let deleted: Bool?
        let generation: Int?
        let category: String?
        let file: String
        let bundleID: String
        let relativePath: String
        let replacementFilename: String
        let sizeBytes: Int?

        enum CodingKeys: String, CodingKey {
            case displayName, packageID, sha256, enabled, deleted, generation, category
            case file, bundleID, relativePath, replacementFilename
            case sizeBytes = "size_bytes"
        }
    }

    private struct Manifest: Decodable {
        let version: Int
        let appID: String
        let slots: [String: Entry]

        enum CodingKeys: String, CodingKey {
            case version, slots
            case appID = "app_id"
        }
    }

    /// Folder reference copied into the bundle as `ITUNES273Patches`.
    static let resourceFolder = "ITUNES273Patches"

    private static let lock = NSLock()
    private static var cachedManifest: Manifest?
    private static var cachedManifestData: Data?
    private static var publishedDigest: String?

    /// True when the payload travels inside the application bundle.
    static var isAvailable: Bool { manifestURL() != nil }

    /// The manifest exactly as the catalog model expects it.
    static func catalogData() -> Data? {
        lock.lock()
        defer { lock.unlock() }
        if let cachedManifestData { return cachedManifestData }
        return loadCatalogData()
    }

    /// Publish the local catalog so the interface reads the same labels,
    /// categories and availability it read from the private catalog.
    static func refreshCatalog() throws {
        guard let data = catalogData() else { throw LocalError.missingManifest }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        lock.lock()
        let unchanged = publishedDigest == digest
        lock.unlock()
        // The manifest does not change while the app runs: publish it once.
        guard !unchanged else { return }
        try DRTPrivatePatchMetadata.update(data)
        lock.lock()
        publishedDigest = digest
        lock.unlock()
    }

    static func entry(for slot: DRTBundledPatchSlot) -> Entry? {
        manifest()?.slots[slot.privateCatalogKey]
    }

    /// The option is offered when the manifest publishes it and the payload
    /// file is part of the bundle.
    static func isOptionAvailable(_ slot: DRTBundledPatchSlot) -> Bool {
        guard let entry = entry(for: slot) else { return false }
        guard entry.enabled != false, entry.deleted != true else { return false }
        guard let url = payloadURL(for: entry) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// Build the patch project of one option from the bundled file.
    static func package(for slot: DRTBundledPatchSlot) throws -> DecodedPatchPackage {
        let key = slot.privateCatalogKey
        guard let entry = entry(for: slot) else { throw LocalError.missingPayload(key) }
        let data = try payload(for: entry, slot: key)
        let rule = PatchRule(
            bundleID: entry.bundleID,
            relativePath: entry.relativePath,
            replacementFilename: entry.replacementFilename,
            replacementData: data
        )
        let project = PatchProject(
            id: entry.packageID,
            name: (entry.displayName ?? key).uppercased(),
            bundleIdentifiers: [entry.bundleID],
            directories: [],
            rules: [rule]
        )
        return DecodedPatchPackage(project: project, contentKey: contentKey(for: data))
    }

    // MARK: - Private

    private static func manifestURL() -> URL? {
        guard let root = Bundle.main.resourceURL else { return nil }
        let url = root
            .appendingPathComponent(resourceFolder, isDirectory: true)
            .appendingPathComponent("catalog.json")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Caller holds the lock.
    private static func loadCatalogData() -> Data? {
        guard let url = manifestURL(), let data = try? Data(contentsOf: url) else { return nil }
        cachedManifestData = data
        return data
    }

    /// Caller holds the lock.
    private static func manifest() -> Manifest? {
        if let cachedManifest { return cachedManifest }
        guard let data = cachedManifestData ?? loadCatalogData(),
              let parsed = try? JSONDecoder().decode(Manifest.self, from: data) else {
            return nil
        }
        cachedManifest = parsed
        return parsed
    }

    private static func payloadURL(for entry: Entry) -> URL? {
        guard let root = Bundle.main.resourceURL else { return nil }
        return root
            .appendingPathComponent(resourceFolder, isDirectory: true)
            .appendingPathComponent(entry.file)
    }

    private static func payload(for entry: Entry, slot: String) throws -> Data {
        guard let url = payloadURL(for: entry),
              let data = try? Data(contentsOf: url) else {
            throw LocalError.missingPayload(slot)
        }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest == entry.sha256 else {
            throw LocalError.digestMismatch(slot)
        }
        return data
    }

    /// Deterministic key derived from the payload: the local build never
    /// encrypts anything, but the patch model expects a key to travel with
    /// the project.
    private static func contentKey(for data: Data) -> Data {
        Data(SHA256.hash(data: data))
    }
}
