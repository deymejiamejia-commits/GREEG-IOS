import Foundation
import CommonCrypto

final class SecurityGuardService {
    static let shared = SecurityGuardService()

    private init() {}

    // Devuelve nil si el archivo no puede leerse: nunca se interpreta como válido.
    func fileSHA256(path: String) -> String? {
        let url = URL(fileURLWithPath: path)
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        data.withUnsafeBytes { bytes in
            _ = CC_SHA256(bytes.baseAddress, CC_LONG(data.count), &digest)
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Verificación heredada: cualquier fallo de red, HTTP, formato o hash bloquea.
    /// La autorización principal de paquetes continúa en el gateway con atestación.
    func verifyGameIntegrityAndCompatibility(
        localFilePath: String,
        completion: @escaping (Bool, String) -> Void
    ) {
        guard let url = URL(string: "https://drt-telegram-bot.onrender.com/compatibility?app_build=7"),
              url.scheme?.lowercased() == "https" else {
            completion(false, "No se pudo validar la seguridad con el servidor.")
            return
        }

        URLSession.shared.dataTask(with: url) { [weak self] data, response, error in
            func finish(_ allowed: Bool, _ message: String) {
                DispatchQueue.main.async { completion(allowed, message) }
            }

            guard error == nil,
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let enabled = json["enabled"] as? Bool,
                  let hashes = json["sha256"] as? [String: String],
                  let serverAvatarHash = hashes["avatar"]?.lowercased(),
                  serverAvatarHash.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil,
                  let localHash = self?.fileSHA256(path: localFilePath)?.lowercased(),
                  localHash.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil else {
                finish(false, "No se pudo verificar la integridad. Parches bloqueados por seguridad.")
                return
            }

            guard enabled else {
                let message = json["message"] as? String ?? "Parches pausados por seguridad."
                finish(false, message)
                return
            }

            guard localHash == serverAvatarHash else {
                finish(false, "Free Fire se ha actualizado o el archivo no coincide. Parches bloqueados.")
                return
            }

            finish(true, "OK")
        }.resume()
    }

    // Nunca colocar tokens administrativos ni claves maestras dentro del ejecutable.
}
