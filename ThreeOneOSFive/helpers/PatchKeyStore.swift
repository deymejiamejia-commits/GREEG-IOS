import CryptoKit
import Foundation
import Security

enum PatchKeyStore {
    private static let service = "com.greeg.ios.3105.patch-keys"
    private static let legacyService = "com.apple.mobile.MobileHouseArrest.patch-keys"

    static func account(for summary: PatchPackageSummary) -> String {
        let fingerprint = summary.keyFingerprint.map { String(format: "%02x", $0) }.joined()
        return "\(summary.packageID.uuidString).\(fingerprint)"
    }

    static func store(_ contentKey: Data, for summary: PatchPackageSummary) throws {
        guard contentKey.count == 32,
              Data(SHA256.hash(data: contentKey)) == summary.keyFingerprint else {
            throw PatchPackageError.keychainFailed
        }
        let account = account(for: summary)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: contentKey,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else {
            throw PatchPackageError.keychainFailed
        }

        var newItem = query
        attributes.forEach { newItem[$0.key] = $0.value }
        guard SecItemAdd(newItem as CFDictionary, nil) == errSecSuccess else {
            throw PatchPackageError.keychainFailed
        }
    }

    static func load(for summary: PatchPackageSummary) throws -> Data? {
        func read(serviceName: String) throws -> (OSStatus, Data?) {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: serviceName,
                kSecAttrAccount as String: account(for: summary),
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne
            ]
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            return (status, result as? Data)
        }

        let (currentStatus, currentData) = try read(serviceName: service)
        if currentStatus == errSecSuccess {
            guard let data = currentData, data.count == 32,
                  Data(SHA256.hash(data: data)) == summary.keyFingerprint else {
                throw PatchPackageError.keychainFailed
            }
            return data
        }
        guard currentStatus == errSecItemNotFound else {
            throw PatchPackageError.keychainFailed
        }

        // Migrate an existing package key from the legacy Apple-looking
        // service namespace. Never discard the old entry until the new
        // device-only Keychain item has been written successfully.
        let (legacyStatus, legacyData) = try read(serviceName: legacyService)
        if legacyStatus == errSecItemNotFound { return nil }
        guard legacyStatus == errSecSuccess, let data = legacyData,
              data.count == 32,
              Data(SHA256.hash(data: data)) == summary.keyFingerprint else {
            throw PatchPackageError.keychainFailed
        }
        try store(data, for: summary)
        let legacyQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: legacyService,
            kSecAttrAccount as String: account(for: summary)
        ]
        let deleteStatus = SecItemDelete(legacyQuery as CFDictionary)
        guard deleteStatus == errSecSuccess || deleteStatus == errSecItemNotFound else {
            throw PatchPackageError.keychainFailed
        }
        return data
    }

    static func delete(for summary: PatchPackageSummary) throws {
        for serviceName in [service, legacyService] {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: serviceName,
                kSecAttrAccount as String: account(for: summary)
            ]
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw PatchPackageError.keychainFailed
            }
        }
    }
}
