import CryptoKit
import Foundation
import Security

/// Apple PKI and hostname validation remain mandatory; issuer allowlisting is defense in depth.
enum DRTObfuscatedEndpoints {
    // Values are injected by minimize_release_surface.py in the disposable Release checkout.
    static let licenseValidationURL = ""
    static let patchAPIURL = ""
}

final class DRTServerTrustPinningDelegate: NSObject, URLSessionDelegate {
    private let expectedHost: String

    private enum ObfuscatedTrustAnchors {
        /// Raices en las que termina la cadena del servidor actual (Cloudflare).
        static let trustedRootSubjects: [String] = [
            "ISRG Root X1", "ISRG Root X2", "Root YE", "GTS Root",
            "Baltimore CyberTrust Root", "Cloudflare Inc",
        ]

        static let trustedIssuerCertificateSHA256: [String] = [
            "96bcec06264976f37460779acf28c5a7cfe8a3c0aae11a8ffcee05c0bddf08c6",
            "69729b8e15a86efc177a57afb7171dfc64add28c2fca8cf1507e34453ccb1470",
            "d947432abde7b7fa90fc2e6b59101b1280e0e1c7e4e40fa3c6887fff57a7f4cf",
            "8d25cd97229dbf70356bda4eb3cc734031e24cf00fafcfd32dc76eb5841c7ea8",
            "34d8a73ee208d9bcdb0d956520934b4e40e69482596e8b6f73c8426b010a6f48",
            "349dfa4058c5e263123b398ae795573c4e1313c83fe68f93556cd5e8031b3c7d"
        ]
    }

    private static var trustedIssuerCertificateSHA256: Set<String> {
        Set(ObfuscatedTrustAnchors.trustedIssuerCertificateSHA256)
    }

    init(expectedHost: String) {
        self.expectedHost = expectedHost.lowercased()
        super.init()
    }

    @inline(never)
    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              challenge.protectionSpace.host.lowercased() == expectedHost,
              let trust = challenge.protectionSpace.serverTrust
        else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }

        let policy = SecPolicyCreateSSL(true, expectedHost as CFString)
        guard SecTrustSetPolicies(trust, policy) == errSecSuccess,
              SecTrustEvaluateWithError(trust, nil),
              let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate]
        else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }

        let issuerPinned = chain.contains { certificate in
            let der = SecCertificateCopyData(certificate) as Data
            let digest = SHA256.hash(data: der)
            let fingerprint = digest.map { String(format: "%02x", $0) }.joined()
            return Self.trustedIssuerCertificateSHA256.contains(fingerprint)
        }

        let knownRoot = chain.contains { certificate in
            let summary = (SecCertificateCopySubjectSummary(certificate) as String?) ?? ""
            return ObfuscatedTrustAnchors.trustedRootSubjects.contains { summary.contains($0) }
        }

        let accepted = issuerPinned || knownRoot

        completionHandler(
            accepted ? .useCredential : .cancelAuthenticationChallenge,
            accepted ? URLCredential(trust: trust) : nil
        )
    }
}
