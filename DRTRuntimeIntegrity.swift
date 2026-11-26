import CryptoKit
import CoreFoundation
import Darwin
import Foundation
import LocalAuthentication
import MachO
import Security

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

/// Non-exportable P-256 signing key protected by Secure Enclave and the
/// current biometric enrollment. Biometrics authorize signing; they are
/// never treated as cryptographic key material or as a nonce.
enum DRTBiometricDeviceKey {
    private static let applicationTag = Data("com.drt.runtime-attestation.p256.v1".utf8)

    static func publicKeyData(reason: String) throws -> Data {
        let context = LAContext()
        context.localizedReason = reason
        let key = try privateKey(authenticationContext: context)
        guard let publicKey = SecKeyCopyPublicKey(key),
              let external = SecKeyCopyExternalRepresentation(publicKey, nil)
        else { throw KeyError.publicKeyUnavailable }
        return external as Data
    }

    static func sign(_ challenge: Data, reason: String) throws -> Data {
        let context = LAContext()
        context.localizedReason = reason
        let key = try privateKey(authenticationContext: context)
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(
            key, .ecdsaSignatureMessageX962SHA256, challenge as CFData, &error
        ) else {
            if let error { throw error.takeRetainedValue() as Error }
            throw KeyError.signatureFailed
        }
        return try P256.Signing.ECDSASignature(derRepresentation: signature as Data).rawRepresentation
    }


    /// Removes the previous Secure Enclave key so the next access creates a
    /// fresh P-256 key during the 47-hour renewal window.
    static func rotate() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: applicationTag,
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeyError.keychain(status)
        }
    }

    private static func privateKey(authenticationContext: LAContext?) throws -> SecKey {
        var query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: applicationTag,
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecReturnRef as String: true
        ]
        if let authenticationContext {
            query[kSecUseAuthenticationContext as String] = authenticationContext
        }

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess {
            guard let item else {
                throw KeyError.keychainReturnedNoItem
            }
            let actualTypeID = CFGetTypeID(item)
            let expectedTypeID = SecKeyGetTypeID()
            guard actualTypeID == expectedTypeID else {
                throw KeyError.invalidKeychainItem(
                    expectedTypeID: expectedTypeID,
                    actualTypeID: actualTypeID
                )
            }
            // SecItemCopyMatching returns a retained CF object. Once the
            // runtime type ID is verified, bridge it directly instead of
            // relying on conditional Swift casting of CFTypeRef.
            return unsafeBitCast(item, to: SecKey.self)
        }
        guard status == errSecItemNotFound else { throw KeyError.keychain(status) }

        var accessError: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            [.privateKeyUsage, .biometryCurrentSet],
            &accessError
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
        var creationError: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &creationError) else {
            if let creationError {
                let underlying = creationError.takeRetainedValue()
                throw KeyError.secureEnclaveCreationFailed(
                    code: CFErrorGetCode(underlying),
                    message: CFErrorCopyDescription(underlying) as String? ?? "Sin descripción"
                )
            }
            throw KeyError.secureEnclaveUnavailable
        }
        return key
    }

    enum KeyError: Error {
        case publicKeyUnavailable
        case signatureFailed
        case accessControlFailed
        case secureEnclaveUnavailable
        case secureEnclaveCreationFailed(code: Int, message: String)
        case keychainReturnedNoItem
        case invalidKeychainItem(expectedTypeID: CFTypeID, actualTypeID: CFTypeID)
        case keychain(OSStatus)
    }
}

extension DRTBiometricDeviceKey.KeyError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .publicKeyUnavailable:
            return "La clave biométrica existe, pero no se pudo obtener su clave pública."
        case .signatureFailed:
            return "Secure Enclave no pudo firmar el desafío."
        case .accessControlFailed:
            return "iOS no pudo crear la política de acceso biométrico."
        case .secureEnclaveUnavailable:
            return "Secure Enclave no está disponible para crear la clave."
        case let .secureEnclaveCreationFailed(code, message):
            return "No se pudo crear la clave Secure Enclave (CFError \(code)): \(message)"
        case .keychainReturnedNoItem:
            return "Keychain indicó éxito, pero no devolvió ningún objeto de clave."
        case let .invalidKeychainItem(expectedTypeID, actualTypeID):
            return "Keychain devolvió un objeto inesperado (tipo \(actualTypeID); se esperaba SecKey \(expectedTypeID))."
        case let .keychain(status):
            return "Error de Keychain (OSStatus \(status))."
        }
    }
}
