import Foundation
import CryptoKit
import DeviceCheck
import Security

/// Apple App Attest bridge.
///
/// The custom attestation already binds the license to the device. This adds
/// the missing piece: the server can learn the truth about the app and the
/// environment from Apple instead of from the app. A patched or re-signed app
/// cannot produce a valid assertion, so the protected packages are never
/// delivered to it, not even with a valid license key.
///
/// Everything here is optional and fails open: when the device does not
/// support App Attest, or the service is not configured, the request is sent
/// without an assertion and the server keeps its previous behaviour.
enum AppAttestBridge {

    private static let service = DCAppAttestService.shared
    private static let keyIdentifierAccount = "greeg.appattest.keyIdentifier"
    private static let privateKeyAccount = "greeg.appattest.privateKey"

    /// YES when the device supports App Attest.
    static var isSupported: Bool {
        service.isSupported
    }

    /// Key identifier of the App Attest key, kept in the Keychain.
    static var keyIdentifier: String? {
        guard isSupported else { return nil }
        if let stored = read(account: keyIdentifierAccount) { return stored }
        // generateKey is asynchronous since iOS 14: it reports the key id
        // through a completion handler, so the flow is bridged with the same
        // semaphore used for the attestation calls.
        let identifier = perform { done in
            service.generateKey { keyId, error in
                if let keyId, !keyId.isEmpty {
                    done(keyId)
                } else {
                    log("appattest: key generation failed - \(error?.localizedDescription ?? "unknown")")
                    done(nil)
                }
            }
        }
        guard let identifier else { return nil }
        store(identifier, account: keyIdentifierAccount)
        return identifier
    }

    /// Attestation for the enrolment: the app proves to Apple which key it owns.
    /// The server validates it once and keeps the certificate.
    static func attestation(clientDataHash: Data) -> String? {
        guard isSupported, let identifier = keyIdentifier else { return nil }
        return perform { done in
            service.attestKey(identifier, clientDataHash: clientDataHash) { data, error in
                if let data {
                    done(data.base64EncodedString())
                } else {
                    log("appattest: attestation failed - \(error?.localizedDescription ?? "unknown")")
                    done(nil)
                }
            }
        }
    }

    /// Assertion over the request body. The server validates it with Apple on
    /// every protected request.
    static func assertion(clientDataHash: Data) -> String? {
        guard isSupported, let identifier = keyIdentifier else { return nil }
        return perform { done in
            service.generateAssertion(identifier, clientDataHash: clientDataHash) { data, error in
                if let data {
                    done(data.base64EncodedString())
                } else {
                    log("appattest: assertion failed - \(error?.localizedDescription ?? "unknown")")
                    done(nil)
                }
            }
        }
    }

    /// The attestation has to reach the server once, so it can register the key
    /// with Apple. After that the server validates the assertions.
    static var needsEnrolment: Bool {
        guard isSupported else { return false }
        return !UserDefaults.standard.bool(forKey: "greeg.appattest.enrolled")
    }

    static func markEnrolled() {
        UserDefaults.standard.set(true, forKey: "greeg.appattest.enrolled")
    }

    /// App Attest works with a callback API. The attestation flow is
    /// synchronous, so the call is bridged with a semaphore.
    private static func perform(_ body: (@escaping (String?) -> Void) -> Void) -> String? {
        let semaphore = DispatchSemaphore(value: 0)
        var result: String?
        body { value in
            result = value
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + 8) == .timedOut {
            log("appattest: the request timed out")
            return nil
        }
        return result
    }

    private static func store(_ value: String, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "greeg.appattest",
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = Data(value.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    private static func read(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "greeg.appattest",
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
