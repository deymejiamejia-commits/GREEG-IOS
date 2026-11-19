import Foundation
import CommonCrypto

class SecurityGuardService {
    static let shared = SecurityGuardService()
    
    // Función para calcular el SHA256 de un archivo local de Free Fire
    func fileSHA256(path: String) -> String? {
        let url = URL(fileURLWithPath: path)
        guard let data = try? Data(contentsOf: url) else { return nil }
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        data.withUnsafeBytes { bytes in
            _ = CC_SHA256(bytes.baseAddress, CC_LONG(data.count), &digest)
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }
    
    // Comprueba el estado con el servidor y valida integridad
    func verifyGameIntegrityAndCompatibility(localFilePath: String, completion: @escaping (Bool, String) -> Void) {
        let urlString = "https://drt-telegram-bot.onrender.com/compatibility?app_build=7"
        guard let url = URL(string: urlString) else {
            completion(true, "URL inválida")
            return
        }
        
        URLSession.shared.dataTask(with: url) { data, response, error in
            guard let data = data, error == nil else {
                completion(true, "Sin conexión al servidor")
                return
            }
            
            do {
                if let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
                   let enabled = json["enabled"] as? Bool,
                   let hashes = json["sha256"] as? [String: String],
                   let serverAvatarHash = hashes["avatar"] {
                    
                    // Si el servidor ya desactivó globalmente los parches
                    if !enabled {
                        let message = json["message"] as? String ?? "Parches pausados por seguridad."
                        completion(false, message)
                        return
                    }
                    
                    // Validación local: Comparamos el archivo del juego con el hash autorizado
                    if let localHash = self.fileSHA256(path: localFilePath) {
                        if localHash != serverAvatarHash {
                            // ¡Garena actualizó o modificó el archivo! El hash no coincide.
                            print("¡Alerta! El hash local no coincide. Garena actualizó el juego.")
                            
                            // Opcional: Mandar POST automático a Render para apagar el sistema globalmente
                            self.triggerRemoteKillswitch()
                            
                            completion(false, "Free Fire se ha actualizado. Parches bloqueados automáticamente.")
                            return
                        }
                    }
                    
                    completion(true, "OK")
                } else {
                    completion(true, "Respuesta no válida")
                }
            } catch {
                completion(true, "Error de análisis")
            }
        }.resume()
    }
    
    // Petición automática POST para poner DRT_PATCHES_ENABLED en false en el servidor
    private func triggerRemoteKillswitch() {
        guard let url = URL(string: "https://drt-telegram-bot.onrender.com/api/admin/set-status") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Aquí puedes enviar tu ADMIN_TOKEN para autorizar el cambio automático en el servidor
        request.setValue("9218314103:AAF0uUl_7DMLPTdT4_222f-0HYHmqw6JwS4", forHTTPHeaderField: "x-killswitch-secret")
        
        let body: [String: Any] = ["disable": true]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [])
        
        URLSession.shared.dataTask(with: request).resume()
    }
}
