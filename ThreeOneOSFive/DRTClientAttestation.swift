import CryptoKit
import Foundation

/// Client-side challenge/signature protocol for the Render -> Supabase bridge.
/// Each protected API call gets a fresh, one-use challenge. A per-installation
/// software P-256 key signs requests and is stored in the app-private directory.
enum DRTClientAttestation {
    private struct State: Codable {
        var keyID: String
        var registeredAt: TimeInterval?
    }

    private static let stateFileName = "client-attestation-state.json"
    private static let lock = NSLock()
    private static let renewalInterval: TimeInterval = 47 * 60 * 60

    private static func state() throws -> State {
        let url = try DRTSecureEnclaveDeviceKey.storageURL(fileName: stateFileName)
        if let data = try? Data(contentsOf: url),
           let value = try? JSONDecoder().decode(State.self, from: data) {
            // If the installation key was lost or corrupted, force a fresh
            // enrollment instead of reusing a server registration for a new key.
            if value.registeredAt != nil {
                let keyIsUsable = try DRTSecureEnclaveDeviceKey.hasUsablePrivateKey()
                if !keyIsUsable {
                    return State(keyID: UUID().uuidString.lowercased(), registeredAt: nil)
                }
            }
            return value
        }
        return State(keyID: UUID().uuidString.lowercased(), registeredAt: nil)
    }

    private static func save(_ value: State) throws {
        let data = try JSONEncoder().encode(value)
        let url = try DRTSecureEnclaveDeviceKey.storageURL(fileName: stateFileName)
        do {
            try data.write(to: url, options: [.atomic])
            try FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: url.path)
        } catch {
            throw AttestationError.statePersistence(error.localizedDescription)
        }
    }

    private static func endpoint(_ source: URL, path: String) throws -> URL {
        guard var parts = URLComponents(url: source, resolvingAgainstBaseURL: false) else {
            throw AttestationError.invalidURL
        }
        parts.path = path
        parts.query = nil
        parts.fragment = nil
        guard let url = parts.url, url.scheme?.lowercased() == "https" else {
            throw AttestationError.invalidURL
        }
        return url
    }

    private static func sendJSON(_ object: [String: Any], to url: URL, session: URLSession) throws -> [String: Any] {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 35
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.httpBody = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])

        let box = ResponseBox()
        let semaphore = DispatchSemaphore(value: 0)
        let task = session.dataTask(with: request) { data, response, error in
            box.set(data, response, error)
            semaphore.signal()
        }
        task.resume()
        guard semaphore.wait(timeout: .now() + 40) == .success else {
            task.cancel()
            throw AttestationError.timeout
        }
        let (data, response, error) = box.snapshot()
        if error != nil { throw AttestationError.transport }
        guard let http = response as? HTTPURLResponse else { throw AttestationError.transport }
        guard (200...299).contains(http.statusCode), let data,
              let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AttestationError.serverRejected((response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        return parsed
    }

    private final class ResponseBox: @unchecked Sendable {
        private let mutex = NSLock()
        private var value: (Data?, URLResponse?, Error?) = (nil, nil, nil)
        func set(_ data: Data?, _ response: URLResponse?, _ error: Error?) {
            mutex.lock()
            value = (data, response, error)
            mutex.unlock()
        }
        func snapshot() -> (Data?, URLResponse?, Error?) {
            mutex.lock()
            defer { mutex.unlock() }
            return value
        }
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func sign(_ message: String, reason: String) throws -> String {
        let signature = try DRTSecureEnclaveDeviceKey.sign(Data(message.utf8), reason: reason)
        guard signature.count == 64 else { throw AttestationError.invalidSignatureEncoding }
        return signature.base64EncodedString()
    }

    private static func challenge(
        endpoint: URL, appID: String, license: String, deviceID: String,
        purpose: String, scope: String, keyID: String?, session: URLSession
    ) throws -> (id: String, token: String) {
        var body: [String: Any] = [
            "key": license, "device_id": deviceID, "app_id": appID,
            "purpose": purpose, "request_scope": scope
        ]
        if let keyID { body["key_id"] = keyID }
        let url = try self.endpoint(endpoint, path: "/api/v1/attestation/challenge")
        let result = try sendJSON(body, to: url, session: session)
        guard let id = result["challenge_id"] as? String,
              let token = result["challenge"] as? String,
              token.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil else {
            throw AttestationError.invalidChallenge
        }
        return (id, token)
    }

    private static func registerIfNeeded(
        endpoint: URL, appID: String, license: String, deviceID: String,
        state initial: State, session: URLSession
    ) throws -> State {
        var current = initial
        if let registeredAt = current.registeredAt,
           Date().timeIntervalSince1970 - registeredAt < renewalInterval {
            return current
        }

        if current.registeredAt != nil {
            try DRTSecureEnclaveDeviceKey.rotate()
            current = State(keyID: UUID().uuidString.lowercased(), registeredAt: nil)
            try save(current)
        }

        let publicKey = try DRTSecureEnclaveDeviceKey.publicKeyData(
            reason: "Registrar este dispositivo para proteger los paquetes privados"
        )
        guard publicKey.count == 65, publicKey.first == 0x04 else {
            throw AttestationError.invalidPublicKey(length: publicKey.count, firstByte: publicKey.first.map { Int($0) })
        }
        let publicKeyB64 = publicKey.base64EncodedString()
        let enrollment = try challenge(
            endpoint: endpoint, appID: appID, license: license, deviceID: deviceID,
            purpose: "enroll", scope: "register", keyID: nil, session: session
        )
        let message = ([
            "VMSTORE-CLIENT-KEY-ENROLL-V1", appID, sha256(Data(license.utf8)),
            sha256(Data(deviceID.utf8)), enrollment.id, enrollment.token,
            current.keyID, publicKeyB64
        ]).joined(separator: "\n")
        let signature = try sign(
            message, reason: "Confirmar el registro seguro de este dispositivo"
        )
        let registerURL = try self.endpoint(endpoint, path: "/api/v1/attestation/register")
        _ = try sendJSON([
            "key": license, "device_id": deviceID, "app_id": appID,
            "challenge_id": enrollment.id, "challenge": enrollment.token,
            "key_id": current.keyID, "public_key_b64": publicKeyB64,
            "client_signature": signature
        ], to: registerURL, session: session)
        current.registeredAt = Date().timeIntervalSince1970
        try save(current)
        return current
    }

    /// Returns the exact POST body expected by the existing private gateway.
    /// The signature binds app, license, device, path, method, body and time.
    static func attestedPayload(
        endpoint: URL, appID: String, license: String, deviceID: String,
        session: URLSession
    ) throws -> [String: Any] {
        guard !Thread.isMainThread else { throw AttestationError.mainThreadRequired }
        lock.lock()
        defer { lock.unlock() }

        var current = try registerIfNeeded(
            endpoint: endpoint, appID: appID, license: license, deviceID: deviceID,
            state: state(), session: session
        )
        let scope = endpoint.path
        var requestChallenge: (id: String, token: String)
        do {
            requestChallenge = try challenge(
                endpoint: endpoint, appID: appID, license: license, deviceID: deviceID,
                purpose: "request", scope: scope, keyID: current.keyID, session: session
            )
        } catch AttestationError.serverRejected(let status) where status == 409 {
            // The isolated server may not know a key registered on the former server.
            // Rotate once and enroll it on the new isolated registry.
            try DRTSecureEnclaveDeviceKey.rotate()
            current = State(keyID: UUID().uuidString.lowercased(), registeredAt: nil)
            try save(current)
            current = try registerIfNeeded(
                endpoint: endpoint, appID: appID, license: license, deviceID: deviceID,
                state: current, session: session
            )
            requestChallenge = try challenge(
                endpoint: endpoint, appID: appID, license: license, deviceID: deviceID,
                purpose: "request", scope: scope, keyID: current.keyID, session: session
            )
        }
        let base: [String: Any] = [
            "app_id": appID, "device_id": deviceID, "key": license
        ]
        let canonicalBody = try JSONSerialization.data(withJSONObject: base, options: [.sortedKeys])
        let bodyHash = sha256(canonicalBody)
        let sentAt = Int64(Date().timeIntervalSince1970 * 1000)
        let message = ([
            "VMSTORE-CLIENT-REQUEST-V1", appID, sha256(Data(license.utf8)),
            sha256(Data(deviceID.utf8)), requestChallenge.id, requestChallenge.token,
            scope, "POST", scope, bodyHash, String(sentAt)
        ]).joined(separator: "\n")
        let signature = try sign(
            message, reason: "Autorizar de forma segura esta operación protegida"
        )
        var payload = base
        payload["attestation"] = [
            "key_id": current.keyID,
            "challenge_id": requestChallenge.id,
            "challenge": requestChallenge.token,
            "request_scope": scope,
            "body_sha256": bodyHash,
            "sent_at_ms": sentAt,
            "client_signature": signature
        ] as [String: Any]
        return payload
    }

    enum AttestationError: Error {
        case invalidURL, invalidChallenge
        case invalidPublicKey(length: Int, firstByte: Int?)
        case invalidSignatureEncoding
        case mainThreadRequired, timeout, transport
        case serverRejected(Int), statePersistence(String)
    }
}

extension DRTClientAttestation.AttestationError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "La URL de atestación no es HTTPS válida."
        case .invalidChallenge:
            return "El servidor devolvió un desafío de atestación con formato inválido."
        case let .invalidPublicKey(length, firstByte):
            let prefix = firstByte.map { String($0) } ?? "ausente"
            return "La clave pública P-256 tiene formato inesperado: longitud=" + String(length) + ", primerByte=" + prefix + "; se esperaban 65 bytes y primer byte 4 (X9.63 P-256)."
        case .invalidSignatureEncoding:
            return "La clave P-256 devolvió una firma con formato inesperado."
        case .mainThreadRequired:
            return "La atestación debe ejecutarse fuera del hilo principal."
        case .timeout:
            return "Se agotó el tiempo de espera al solicitar la atestación."
        case .transport:
            return "Falló la conexión durante la atestación."
        case let .serverRejected(status):
            return "El servidor rechazó la atestación (HTTP " + String(status) + ")."
        case let .statePersistence(message):
            return "No se pudo guardar el estado local de atestación: " + message
        }
    }
}
