import CryptoKit
import Security
import Darwin
import Foundation
import MachO

/// Release-only runtime checks for sensitive patch operations.
/// This is a risk signal, not proof that a device is compromised.
enum DRTRuntimeIntegrity {
    static let indicators = ["frida", "fridagadget", "cycript", "lldb", "flexloader"]

    static func loadedImagePaths() -> [String] {
        (0..<_dyld_image_count()).compactMap { index in
            guard let name = _dyld_get_image_name(index) else { return nil }
            return String(cString: name).lowercased()
        }
    }

    static func isBeingTraced() -> Bool {
        var processInfo = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, u_int(mib.count), &processInfo, &size, nil, 0) == 0 else {
            return false
        }
        return (processInfo.kp_proc.p_flag & P_TRACED) != 0
    }

    static func detectedIndicators(imagePaths: [String]? = nil) -> [String] {
        let paths = imagePaths ?? loadedImagePaths()
        return indicators.filter { indicator in paths.contains { $0.contains(indicator) } }
    }

    /// Debug builds remain usable under Xcode. Release builds deny the
    /// sensitive operation rather than forcibly terminating the application.
    static var isAcceptableForSensitiveOperation: Bool {
        #if DEBUG
        return true
        #else
        return !isBeingTraced() && detectedIndicators().isEmpty
        #endif
    }
}

enum DRTRuntimeIntegrityError: Error {
    case instrumentationDetected
}

/// Non-exportable P-256 signing key protected by the Secure Enclave.
/// No Face ID / Touch ID prompt is required; the private key never leaves the enclave.
enum DRTSecureEnclaveDeviceKey {
    private static let applicationTag = Data("com.drt.3105.client-attestation.p256.v1".utf8)

    static func storageURL(fileName: String) throws -> URL {
        let root = try FileManager.default.url(for: .applicationSupportDirectory,
            in: .userDomainMask, appropriateFor: nil, create: true)
        let directory = root.appendingPathComponent("DRTAttestation", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: directory.path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? directory.setResourceValues(values)
        return directory.appendingPathComponent(fileName, isDirectory: false)
    }

    static func hasUsablePrivateKey() throws -> Bool {
        var item: CFTypeRef?
        let status = SecItemCopyMatching(privateKeyQuery(returnReference: true) as CFDictionary, &item)
        if status == errSecSuccess { return true }
        if status == errSecItemNotFound { return false }
        throw KeyError.keychain(status)
    }

    private static func privateKeyQuery(returnReference: Bool = false) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: applicationTag,
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate
        ]
        if returnReference { query[kSecReturnRef as String] = true }
        return query
    }

    private static func privateKey() throws -> SecKey {
        // Remove the legacy exportable P-256 key file left by previous 3105 builds.
        let legacyKeyURL = try storageURL(fileName: "a.bin")
        if FileManager.default.fileExists(atPath: legacyKeyURL.path) {
            try? FileManager.default.removeItem(at: legacyKeyURL)
        }
        let query = privateKeyQuery(returnReference: true)
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let item { return item as! SecKey }
        guard status == errSecItemNotFound else { throw KeyError.keychain(status) }

        var accessError: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, [.privateKeyUsage], &accessError
        ) else {
            if let accessError { throw accessError.takeRetainedValue() as Error }
            throw KeyError.accessControlFailed
        }
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
            kSecAttrTokenID as String: kSecAttrTokenIDSecureEnclave,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrApplicationTag as String: applicationTag,
                kSecAttrAccessControl as String: access
            ]
        ]
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, nil) else {
            throw KeyError.secureEnclaveUnavailable
        }
        return key
    }

    static func publicKeyData(reason _: String) throws -> Data {
        guard let publicKey = SecKeyCopyPublicKey(try privateKey()),
              let raw = SecKeyCopyExternalRepresentation(publicKey, nil) else {
            throw KeyError.publicKeyUnavailable
        }
        return raw as Data
    }

    static func sign(_ message: Data, reason _: String) throws -> Data {
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(
            try privateKey(), .ecdsaSignatureMessageX962SHA256, message as CFData, &error
        ) else {
            if let error { throw error.takeRetainedValue() as Error }
            throw KeyError.signatureFailed
        }
        return try P256.Signing.ECDSASignature(derRepresentation: signature as Data).rawRepresentation
    }

    static func rotate() throws {
        let status = SecItemDelete(privateKeyQuery() as CFDictionary)
        let encryptionQuery: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: encryptionApplicationTag,
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate
        ]
        let encryptionStatus = SecItemDelete(encryptionQuery as CFDictionary)
        guard (status == errSecSuccess || status == errSecItemNotFound),
              (encryptionStatus == errSecSuccess || encryptionStatus == errSecItemNotFound) else {
            throw KeyError.keychain(status != errSecSuccess && status != errSecItemNotFound ? status : encryptionStatus)
        }
    }


    private static let encryptionApplicationTag = Data("com.drt.3105.client-encryption.p256.v1".utf8)

    static func encryptionPublicKeyData() throws -> Data {
        guard let publicKey = SecKeyCopyPublicKey(try encryptionPrivateKey()),
              let raw = SecKeyCopyExternalRepresentation(publicKey, nil) else {
            throw KeyError.publicKeyUnavailable
        }
        return raw as Data
    }

    static func deriveSharedSecret(peerPublicKeyData: Data, sharedInfo: Data) throws -> Data {
        guard peerPublicKeyData.count == 65, peerPublicKeyData.first == 0x04 else {
            throw KeyError.invalidPeerPublicKey
        }
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
            kSecAttrKeySizeInBits as String: 256
        ]
        guard let peer = SecKeyCreateWithData(peerPublicKeyData as CFData, attributes as CFDictionary, nil) else {
            throw KeyError.invalidPeerPublicKey
        }
        let parameters: [String: Any] = [
            kSecKeyKeyExchangeParameterRequestedSize as String: 32,
            kSecKeyKeyExchangeParameterSharedInfo as String: sharedInfo
        ]
        var error: Unmanaged<CFError>?
        guard let secret = SecKeyCopyKeyExchangeResult(
            try encryptionPrivateKey(), .ecdhKeyExchangeStandardX963SHA256, peer,
            parameters as CFDictionary, &error
        ) else {
            if let error { throw error.takeRetainedValue() as Error }
            throw KeyError.keyAgreementFailed
        }
        return secret as Data
    }

    private static func encryptionPrivateKey() throws -> SecKey {
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: encryptionApplicationTag,
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
            kSecReturnRef as String: true
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let item { return item as! SecKey }
        guard status == errSecItemNotFound else { throw KeyError.keychain(status) }

        var accessError: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, [.privateKeyUsage], &accessError
        ) else {
            if let accessError { throw accessError.takeRetainedValue() as Error }
            throw KeyError.accessControlFailed
        }
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
            kSecAttrTokenID as String: kSecAttrTokenIDSecureEnclave,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrApplicationTag as String: encryptionApplicationTag,
                kSecAttrAccessControl as String: access
            ]
        ]
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, nil) else {
            throw KeyError.secureEnclaveUnavailable
        }
        return key
    }

    enum KeyError: LocalizedError {
        case publicKeyUnavailable, signatureFailed, accessControlFailed, secureEnclaveUnavailable, invalidPeerPublicKey, keyAgreementFailed
        case keychain(OSStatus)
        var errorDescription: String? {
            switch self {
            case .publicKeyUnavailable: return "La clave pública del Secure Enclave no está disponible."
            case .signatureFailed: return "iOS no pudo firmar el desafío de atestación."
            case .invalidPeerPublicKey: return "La clave pública del servidor no es válida."
            case .keyAgreementFailed: return "No se pudo acordar una clave efímera con el servidor."
            case .accessControlFailed: return "iOS no pudo preparar la protección de la clave."
            case .secureEnclaveUnavailable: return "El Secure Enclave no pudo crear la clave segura en este dispositivo."
            case .keychain(let status): return "Error del llavero de atestación: " + String(status)
            }
        }
    }
}
