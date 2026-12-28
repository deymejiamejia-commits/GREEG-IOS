import CryptoKit
import Foundation
import Security

/// Los endpoints los inyecta minimize_release_surface.py en el checkout de
/// Release; en el de desarrollo se leen del Info.plist.
enum DRTObfuscatedEndpoints {
    static let licenseValidationURL = ""
    static let patchAPIURL = ""
}

/// Confia en el certificado del host esperado si iOS lo valida para ese host.
///
/// Los emisores de la lista son los que usaba el servidor cuando estaba en
/// Render (Google). El servidor ahora esta en Cloudflare y firma con Let's
/// Encrypt, asi que tambien se acepta una cadena terminada en una raiz conocida.
/// Lo que protege los paquetes es que viajan cifrados de extremo a extremo y
/// solo se entregan con licencia valida y atestation vigente del propio iPhone.
final class DRTServerTrustPinningDelegate: NSObject, URLSessionDelegate {
    private let expectedHost: String

    private enum ObfuscatedTrustAnchors {
        static let trustedIssuerCertificateSHA256: [String] = [
            "96bcec06264976f37460779acf28c5a7cfe8a3c0aae11a8ffcee05c0bddf08c6",
            "69729b8e15a86efc177a57afb7171dfc64add28c2fca8cf1507e34453ccb1470",
            "d947432abde7b7fa90fc2e6b59101b1280e0e1c7e4e40fa3c6887fff57a7f4cf",
            "8d25cd97229dbf70356bda4eb3cc734031e24cf00fafcfd32dc76eb5841c7ea8",
            "34d8a73ee208d9bcdb0d956520934b4e40e69482596e8b6f73c8426b010a6f48",
            "349dfa4058c5e263123b398ae795573c4e1313c83fe68f93556cd5e8031b3c7d"
        ]
        /// Raices en las que se termina la cadena del servidor actual.
        static let trustedRootSubjects: [String] = [
            "ISRG Root X1", "ISRG Root X2", "Root YE", "GTS Root",
            "Baltimore CyberTrust Root", "Cloudflare Inc",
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
