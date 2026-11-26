import Darwin
import Foundation
import LocalAuthentication
import MachO
import Security

/// Release-only runtime checks for sensitive patch operations.
/// This is a risk signal, not proof that a device is compromised.
enum DRTRuntimeIntegrity {
    static let indicators = [
        "frida", "fridaGadget", "cycript", "lldb", "flexloader"
    ]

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
        let result = sysctl(&mib, u_int(mib.count), &processInfo, &size, nil, 0)
        guard result == 0 else { return false }
        return (processInfo.kp_proc.p_flag & P_TRACED) != 0
    }

    static func detectedIndicators(imagePaths: [String]? = nil) -> [String] {
        let paths = imagePaths ?? loadedImagePaths()
        return indicators.filter { indicator in
            paths.contains { $0.contains(indicator.lowercased()) }
        }
    }

    /// Debug builds remain usable under Xcode. Release builds deny only the
    /// sensitive operation; they do not forcibly terminate the whole app.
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

/// A non-exportable P-256 signing key protected by Secure Enclave and the
/// current biometric set. The biometric authorizes each signature; it is not
/// used as key material or as a nonce.
enum DRTBiometricDeviceKey {
    private static let applicationTag = Data("com.drt.runtime-attestation.p256.v1".utf8)

    static func publicKeyData() throws -> Data {
        let key = try privateKey(authenticationContext: nil)
        guard let publicKey = SecKeyCopyPublicKey(key),
              let data = SecKeyCopyExternalRepresentation(publicKey, nil) as Data?
        else { throw KeyError.publicKeyUnavailable }
        return data
    }

    static func sign(_ challenge: Data, reason: String) throws -> Data {
        let context = LAContext()
        context.localizedReason = reason
        let key = try privateKey(authenticationContext: context)
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(
            key,
            .ecdsaSignatureMessageX962SHA256,
            challenge as CFData,
            &error
        ) as Data? else {
            throw error?.takeRetainedValue() ?? KeyError.signatureFailed as CFError
        }
        return signature
    }

    private static func privateKey(authenticationContext: LAContext?) throws -> SecKey {
        var query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: applicationTag,
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
            kSecReturnRef as String: true
        ]
        if let authenticationContext {
            query[kSecUseAuthenticationContext as String] = authenticationContext
        }

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let key = item as! SecKey? { return key }
        guard status == errSecItemNotFound else { throw KeyError.keychain(status) }

        var accessError: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            [.privateKeyUsage, .biometryCurrentSet],
            &accessError
        ) else {
            throw accessError?.takeRetainedValue() ?? KeyError.accessControlFailed as CFError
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

    enum KeyError: Error {
        case publicKeyUnavailable
        case signatureFailed
        case accessControlFailed
        case secureEnclaveUnavailable
        case keychain(OSStatus)
    }
}
