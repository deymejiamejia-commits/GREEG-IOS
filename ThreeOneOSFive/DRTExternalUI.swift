import SwiftUI
import SceneKit
import CryptoKit
import UIKit
import Security
import AVFoundation
import Vision
import CoreImage
import CoreVideo
import UniformTypeIdentifiers



// Efecto visual breve, únicamente tras una activación confirmada.
// No toca los archivos del juego ni altera las operaciones existentes.
private struct VMActivationLightning: View {
    let trigger: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var travel: CGFloat = 0
    @State private var intensity: Double = 0

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let bolt = Path { p in
                p.move(to: CGPoint(x: 0, y: h * 0.52))
                p.addLine(to: CGPoint(x: w * 0.13, y: h * 0.36))
                p.addLine(to: CGPoint(x: w * 0.26, y: h * 0.66))
                p.addLine(to: CGPoint(x: w * 0.43, y: h * 0.35))
                p.addLine(to: CGPoint(x: w * 0.56, y: h * 0.61))
                p.addLine(to: CGPoint(x: w * 0.73, y: h * 0.31))
                p.addLine(to: CGPoint(x: w * 0.87, y: h * 0.59))
                p.addLine(to: CGPoint(x: w, y: h * 0.45))
            }
            ZStack {
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color(red: 1, green: 0.75, blue: 0.1), lineWidth: 2.5)
                    .shadow(color: Color.purple, radius: 12)
                if !reduceMotion {
                    bolt.trim(from: 0, to: travel)
                        .stroke(Color.purple, style: StrokeStyle(lineWidth: 12, lineCap: .round, lineJoin: .round))
                        .blur(radius: 6)
                    bolt.trim(from: 0, to: travel)
                        .stroke(Color(red: 1, green: 0.81, blue: 0.22),
                                style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                        .shadow(color: .purple, radius: 5)
                    bolt.trim(from: 0, to: travel)
                        .stroke(.white, style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                }
            }
            .opacity(intensity)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: trigger) { value in
            guard value > 0 else { return }
            travel = 0
            intensity = 1
            if !reduceMotion {
                withAnimation(.easeOut(duration: 0.55)) { travel = 1 }
            }
            withAnimation(.easeOut(duration: reduceMotion ? 0.2 : 1.05)) {
                intensity = 0
            }
        }
    }
}


// VM STORE: consulta no oficial de atuendos públicos por UID.
// Una tarjeta de ropa 2D NO es una malla 3D ni modifica el avatar original.
// La consulta por UID usa los IDs de prendas como fuente de verdad.
// No necesita generar tarjetas de ropa ni descargar fotografías.
private struct VMWardrobeSnapshot: Codable {
    let uid: String
    let nickname: String
    let region: String
    let clothes: [String]
    // Opcional para descodificar sin error los perfiles guardados anteriormente.
    var slotIDs: [String: String]? = nil
    let fetchedAt: Date
}

private struct VMWardrobeResult {
    let snapshot: VMWardrobeSnapshot
    let image: UIImage?
}

private enum VMWardrobeCache {
    private static func key(for uid: String) -> String {
        "vmexternal.wardrobe.cachedUID.v2." + uid
    }

    static func load(uid: String) -> VMWardrobeSnapshot? {
        guard let data = UserDefaults.standard.data(forKey: key(for: uid)),
              let saved = try? JSONDecoder().decode(VMWardrobeSnapshot.self, from: data),
              saved.uid == uid else { return nil }
        return saved
    }

    static func save(_ snapshot: VMWardrobeSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        UserDefaults.standard.set(data, forKey: key(for: snapshot.uid))
    }

    private static func imageURL(for snapshot: VMWardrobeSnapshot) -> URL {
        // Asociar imagen a los IDs concretos. Nunca mezclar ropa de otros UID.
        let signature = snapshot.uid + "|" + snapshot.clothes.joined(separator: ",")
        let hash = SHA256.hash(data: Data(signature.utf8))
            .map { String(format: "%02x", $0) }.joined()
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("VMWardrobe", isDirectory: true)
            .appendingPathComponent(hash + ".png")
    }

    static func image(for snapshot: VMWardrobeSnapshot) -> UIImage? {
        guard let data = try? Data(contentsOf: imageURL(for: snapshot)),
              data.count < 8_000_000 else { return nil }
        return UIImage(data: data)
    }

    static func save(_ image: UIImage, for snapshot: VMWardrobeSnapshot) {
        guard let data = image.pngData(), data.count < 8_000_000 else { return }
        let url = imageURL(for: snapshot)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            // La imagen es opcional. Los IDs permanecen disponibles sin disco.
        }
    }
}

private enum VMWardrobeAPI {
    private enum Provider: CaseIterable {
        case paulafredo, zeroXMe, publicProfile
        case nftAuto, nftRegion, freeFF, primary
        case alternate, alternateSAC, secondary, cached

        var label: String {
            switch self {
            case .nftAuto: return "NFToken-auto"
            case .nftRegion: return "NFToken"
            case .freeFF: return "FreeFF"
            case .primary: return "FreeFireAPIs"
            case .paulafredo: return "Paulafredo"
            case .zeroXMe: return "0xMe"
            case .publicProfile: return "PRINCE-LKTEAM"
            case .alternate: return "FWX-LATAM"
            case .alternateSAC: return "FWX-SAC"
            case .secondary: return "HostFreeFire"
            case .cached: return "HostFreeFire-cache"
            }
        }

        var routeKey: String {
            switch self {
            case .nftAuto: return "nftoken.player-info"
            case .nftRegion: return "nftoken.get"
            case .freeFF: return "freeff.account"
            case .primary: return "freefireapis.GetPlayer"
            case .paulafredo: return "paulafredo.info"
            case .zeroXMe: return "0xme.get_player_personal_show"
            case .publicProfile: return "freefireinfo.player-profile"
            case .alternate, .alternateSAC: return "fwx.info_player"
            case .secondary: return "hostfreefire.info_player"
            case .cached: return "hostfreefire.info_player_cached"
            }
        }
    }

    // Los 404 de jugador NO desactivan endpoints. Solo se descartan rutas
    // que devuelven un 404 de ruta, por ejemplo HTML o `Not Found` genérico.
    private actor RouteHealth {
        private var deadRoutes = Set<String>()
        private var emptyStockUntil: [String: Date] = [:]

        func isDead(_ key: String) -> Bool { deadRoutes.contains(key) }
        func markDead(_ key: String) { deadRoutes.insert(key) }

        // ACCOUNTS_EMPTY es un fallo del inventario del proveedor, no
        // una prueba de que el UID sea inválido. Saltar esa combinación
        // de proveedor+región durante 90 segundos, pero probar otras.
        func isStockEmpty(_ key: String) -> Bool {
            guard let expiry = emptyStockUntil[key] else { return false }
            if Date() < expiry { return true }
            emptyStockUntil.removeValue(forKey: key)
            return false
        }
        func markStockEmpty(_ key: String) {
            emptyStockUntil[key] = Date().addingTimeInterval(90)
        }
    }

    private static let routeHealth = RouteHealth()

    private struct EndpointFailure: LocalizedError {
        let detail: String
        let routeNotFound: Bool
        let stockUnavailable: Bool

        var errorDescription: String? { detail }
    }

    private struct Response {
        let snapshot: VMWardrobeSnapshot
    }

    enum LookupError: LocalizedError {
        case invalidUID
        case unavailable([String])

        var errorDescription: String? {
            switch self {
            case .invalidUID:
                return "El UID debe contener entre 5 y 15 números."
            case .unavailable(let attempts):
                if attempts.contains(where: {
                    $0.contains("ACCOUNTS_EMPTY") ||
                    $0.contains("sin cuentas disponibles")
                }) {
                    return "El proveedor no tiene cuentas disponibles ahora. " +
                        "Cambia de región o toca REINTENTAR más tarde."
                }
                return "No se pudo consultar la ropa de este UID. " +
                    "Cambia de región o toca REINTENTAR."
            }
        }

        var technicalDetails: String? {
            switch self {
            case .invalidUID:
                return nil
            case .unavailable(let attempts):
                let providers = ["Paulafredo", "PRINCE-LKTEAM", "0xMe",
                                 "NFToken-auto", "NFToken", "FreeFF",
                                 "FreeFireAPIs", "FWX-LATAM", "FWX-SAC",
                                 "HostFreeFire"]
                let details = providers.compactMap { name in
                    attempts.first(where: { $0.hasPrefix(name + " [") })
                }
                let selected = details.isEmpty
                    ? Array(attempts.prefix(8)) : details
                return selected.joined(separator: "\n")
            }
        }
    }

    // Validate the detected region against documented region codes.
    // No location or credentials of the player are needed.
    private static let regions: Set<String> = [
        "BD", "BR", "CIS", "EU", "ID", "IND", "ME", "NA",
        "PK", "RU", "SAC", "SG", "TH", "TW", "US", "VN"
    ]

    private static func regionFrom(_ endpoint: String, uid: String) async -> String? {
        guard var components = URLComponents(string: endpoint) else { return nil }
        components.queryItems = [URLQueryItem(name: "id", value: uid)]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.timeoutInterval = 3.5
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              data.count < 100_000,
              let json = try? JSONSerialization.jsonObject(with: data),
              let root = json as? [String: Any] else { return nil }

        // /api/region may return account_uid; do not accept another player.
        if let returnedUID = root["account_uid"] ?? root["uid"] {
            let identity = (returnedUID as? String)
                ?? (returnedUID as? NSNumber)?.stringValue ?? ""
            guard identity == uid else { return nil }
        }
        let region = ((root["player_region"] as? String)
                    ?? (root["region"] as? String)
                    ?? (root["server"] as? String) ?? "").uppercased()
        let normalized = (region == "LAT" || region == "LATAM") ? "SAC" : region
        return regions.contains(normalized) ? normalized : nil
    }

    static func load(uid: String, preferredRegion: String?,
                     forceRefresh: Bool) async throws -> VMWardrobeResult {
        guard (5...15).contains(uid.count), uid.allSatisfy({ $0.isNumber }) else {
            throw LookupError.invalidUID
        }

        // La región manual se consulta antes. Se evita esperar los
        // descubridores FWX que ya regresaban 404 para el UID reportado.
        var regionOrder: [String] = []
        for candidate in [preferredRegion,
                          "SAC", "BR", "US", "NA", "IND", "SG", "BD",
                          "ID", "EU", "VN", "TH", "ME", "PK", "RU", "CIS", "TW"] {
            guard let raw = candidate?.uppercased() else { continue }
            let canonical = (raw == "LAT" || raw == "LATAM") ? "SAC" : raw
            guard regions.contains(canonical),
                  !regionOrder.contains(canonical) else { continue }
            regionOrder.append(canonical)
        }

        // Estas APIs usan servidores US/BR/IND/etc., no SAC o NA.
        // SAC/NA se prueban vía US como alias, sin afirmar que la cuenta
        // pertenezca a US; una respuesta se valida contra el UID real.
        let supportedServers: Set<String> = [
            "IND", "SG", "RU", "ID", "TW", "US",
            "VN", "TH", "ME", "PK", "CIS", "BR", "BD"
        ]
        var candidates: [(Provider, String)] = [(.paulafredo, "AUTO")]
        var triedServers = Set<String>()
        for region in regionOrder {
            let server = (region == "SAC" || region == "NA") ? "US" : region
            guard supportedServers.contains(server),
                  triedServers.insert(server).inserted else { continue }
            // Ambos endpoints son principales. PRINCE responde a /player-profile,
            // 0xMe a /get_player_personal_show.
            candidates.append((.publicProfile, server))
            candidates.append((.zeroXMe, server))
            if triedServers.count >= 7 { break }
        }

        // Respaldo únicamente cuando ninguno de los tres proveedores
        // principales entrega ropa. Sin nuevas llamadas a FWX/HostFreeFire,
        // que repetían 404 en todas las regiones probadas.
        candidates.append((.nftAuto, "AUTO"))
        for region in regionOrder.prefix(3) {
            candidates.append((.nftRegion, region))
            if supportedServers.contains(region) {
                candidates.append((.freeFF, region))
            }
            candidates.append((.primary, region))
        }

        var diagnostics: [String] = []
        for start in stride(from: 0, to: candidates.count, by: 6) {
            try Task.checkCancellation()
            let batch = Array(candidates[start..<min(start + 6, candidates.count)])
            let outcome = await withTaskGroup(
                of: (Response?, String).self,
                returning: (Response?, [String]).self
            ) { group in
                for (provider, region) in batch {
                    group.addTask {
                        let label = provider.label + " [" + region + "]"
                        let stockKey = provider.routeKey + "|" + region
                        if await routeHealth.isDead(provider.routeKey) {
                            return (nil, label + ": ruta no disponible (404)")
                        }
                        if await routeHealth.isStockEmpty(stockKey) {
                            return (nil, label + ": sin stock temporalmente")
                        }
                        do {
                            guard let response = try await fetch(
                                uid: uid, region: region,
                                provider: provider, forceRefresh: forceRefresh
                            ) else {
                                return (nil, label + ": respuesta vacía")
                            }
                            guard !response.snapshot.clothes.isEmpty else {
                                return (nil, label + ": sin IDs equipados")
                            }
                            return (response, "")
                        } catch let error as EndpointFailure {
                            if error.routeNotFound {
                                await routeHealth.markDead(provider.routeKey)
                            }
                            if error.stockUnavailable {
                                await routeHealth.markStockEmpty(stockKey)
                            }
                            return (nil, label + ": " + error.detail)
                        } catch {
                            return (nil, label + ": " + error.localizedDescription)
                        }
                    }
                }
                var errors: [String] = []
                for await (response, message) in group {
                    if let response {
                        group.cancelAll()
                        return (response, errors)
                    }
                    if !message.isEmpty { errors.append(message) }
                }
                return (nil, errors)
            }
            if let response = outcome.0 {
                return VMWardrobeResult(
                    snapshot: response.snapshot,
                    image: VMWardrobeCache.image(for: response.snapshot))
            }
            diagnostics.append(contentsOf: outcome.1)
        }
        throw LookupError.unavailable(diagnostics)
    }

    // Variantes de inventario publicadas por los proveedores de Free Fire.
    // No tomar fotos o imágenes del perfil como identificadores de ropa.
    private static func extractIDs(_ value: Any?) -> [String] {
        var result: [String] = []
        var seen = Set<String>()

        func add(_ raw: Any?) {
            let id = (raw as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? (raw as? NSNumber)?.stringValue ?? ""
            guard (5...15).contains(id.count),
                  id.allSatisfy({ $0.isNumber }),
                  seen.insert(id).inserted else { return }
            result.append(id)
        }

        func traverse(_ value: Any?, depth: Int) {
            guard depth < 7, let value else { return }
            if let array = value as? [Any] {
                for entry in array { traverse(entry, depth: depth + 1) }
                return
            }
            if let object = value as? [String: Any] {
                if let id = object["itemId"] ?? object["item_id"]
                    ?? object["itemID"] ?? object["id"] {
                    add(id)
                }
                for name in ["ids", "items", "clothes", "outfit",
                             "equipped", "equippedItems", "equipedItems",
                             "avatar", "wardrobe", "equipment", "slots"] {
                    if let nested = object[name] {
                        traverse(nested, depth: depth + 1)
                    }
                }
                for slot in VMClothingSlot.allCases {
                    if let nested = object[slot.rawValue] {
                        traverse(nested, depth: depth + 1)
                    }
                }
                return
            }
            add(value)
        }

        traverse(value, depth: 0)
        return result
    }

    private static func fetch(uid: String, region: String,
                              provider: Provider,
                              forceRefresh: Bool) async throws -> Response? {
        let urlString: String
        let items: [URLQueryItem]
        switch provider {
        case .paulafredo:
            // GET /info?uid=...; respuesta basicInfo/profileInfo.
            urlString = "https://glob-info2.vercel.app/info"
            items = [
                URLQueryItem(name: "uid", value: uid)
            ]
        case .zeroXMe:
            // GET /get_player_personal_show?server=br&uid=...
            urlString = "https://freefire-api-six.vercel.app/get_player_personal_show"
            items = [
                URLQueryItem(name: "server", value: region.lowercased()),
                URLQueryItem(name: "uid", value: uid),
                URLQueryItem(name: "need_gallery_info", value: "false")
            ]
        case .nftAuto:
            // Respuesta documentada AccountProfileInfo.EquippedOutfit.
            // Descubre región automáticamente, no exige API key.
            urlString = "https://api2.nftoken.info/player-info"
            items = [URLQueryItem(name: "uid", value: uid)]
        case .nftRegion:
            urlString = "https://api2.nftoken.info/get"
            items = [
                URLQueryItem(name: "uid", value: uid),
                URLQueryItem(name: "region",
                             value: region == "EU" ? "EUROPE" : region)
            ]
        case .freeFF:
            // Ruta pública que documenta basicInfo y profileInfo.clothes.
            urlString = "https://free-ff-api-src-5plp.onrender.com/api/v1/account"
            items = [
                URLQueryItem(name: "uid", value: uid),
                URLQueryItem(name: "region", value: region)
            ]
        case .primary:
            // Contrato vigente: GetPlayer?uid=...&region=SAC&formatar=false...
            // SAC (no "LAT") es la región documentada para este proveedor.
            urlString = "https://freefireapis.lat/GetPlayer"
            items = [
                URLQueryItem(name: "uid", value: uid),
                URLQueryItem(name: "region", value: region),
                URLQueryItem(name: "formatar", value: "false"),
                URLQueryItem(name: "images", value: "false"),
                URLQueryItem(name: "forceRefresh",
                             value: forceRefresh ? "true" : "false")
            ]
        case .publicProfile:
            // Proveedor adicional documentado: param "server", JSON
            // "basicinfo"/"profileinfo" (ambos en minúsculas).
            urlString = "https://freefireinfo-zy9l.onrender.com/api/v1/player-profile"
            let server = (region == "SAC" || region == "NA") ? "US" : region
            items = [
                URLQueryItem(name: "uid", value: uid),
                URLQueryItem(name: "server", value: server),
                URLQueryItem(name: "need_gallery_info", value: "false")
            ]
        case .alternate, .alternateSAC:
            // La ruta documentada es /api/info_player.
            // Un 404 puede ser player_not_found, NO ruta muerta.
            urlString = "https://freefirefwx-beta.squareweb.app/api/info_player"
            let regionValue: String
            if region == "SAC" {
                regionValue = provider == .alternateSAC ? "sac" : "latam"
            } else {
                regionValue = region.lowercased()
            }
            items = [
                URLQueryItem(name: "uid", value: uid),
                URLQueryItem(name: "region", value: regionValue),
                URLQueryItem(name: "clothes", value: "false")
            ]
        case .secondary:
            urlString = "https://hostfreefire-api.squareweb.app/api/info_player"
            items = [
                URLQueryItem(name: "uid", value: uid),
                URLQueryItem(name: "region", value: region.lowercased()),
                URLQueryItem(name: "clothes", value: "false")
            ]
        case .cached:
            urlString = "https://hostfreefire-api.squareweb.app/api/info_player_cached"
            items = [
                URLQueryItem(name: "uid", value: uid),
                URLQueryItem(name: "region", value: region.lowercased()),
                URLQueryItem(name: "clothes", value: "false"),
                URLQueryItem(name: "refresh", value: forceRefresh ? "true" : "false")
            ]
        }

        guard var parts = URLComponents(string: urlString) else { return nil }
        parts.queryItems = items
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        // Vercel / Render pueden requerir despertar una instancia.
        request.timeoutInterval = 8
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)

        func failure(_ details: String, routeMissing: Bool = false,
                     stockEmpty: Bool = false) -> EndpointFailure {
            EndpointFailure(
                detail: details, routeNotFound: routeMissing,
                stockUnavailable: stockEmpty
            )
        }

        // Leer la respuesta de error ANTES de rechazar un HTTP 404.
        // Algunas APIs usan 404 para player_not_found, no para rutas muertas.
        let parsed = (try? JSONSerialization.jsonObject(with: data))
            as? [String: Any]
        func errorDetails(_ object: [String: Any]?) -> String {
            guard let object else { return "" }
            let keys = ["error", "message", "solution", "detail", "type"]
            return keys.compactMap { key -> String? in
                let raw = object[key]
                let value = (raw as? String)
                    ?? (raw as? NSNumber)?.stringValue ?? ""
                guard !value.isEmpty else { return nil }
                let short = String(value.prefix(100))
                    .replacingOccurrences(of: "\n", with: " ")
                return key + "=" + short
            }.joined(separator: "; ")
        }

        guard let http = response as? HTTPURLResponse else {
            throw failure("sin estado HTTP")
        }
        let errorInfo = errorDetails(parsed)
        if http.statusCode != 200 {
            let errorCode = ((parsed?["error"] as? String)
                            ?? (parsed?["detail"] as? String) ?? "")
                .lowercased()
            // JSON player_not_found = ruta existente, cuenta no encontrada.
            // HTML 404 o JSON genérico Not Found = ruta probablemente rota.
            let bodyMessage = ((parsed?["message"] as? String) ??
                               (parsed?["detail"] as? String) ?? "")
                .lowercased()
            let missingRoute = http.statusCode == 404 && (
                parsed == nil || errorCode == "not found"
                || errorCode == "route_not_found"
                || errorCode == "endpoint_not_found"
                || bodyMessage == "not found"
                || (errorCode.isEmpty && bodyMessage.isEmpty)
            )
            throw failure(
                "HTTP \(http.statusCode)" +
                (errorInfo.isEmpty ? "" : "; " + errorInfo),
                routeMissing: missingRoute
            )
        }

        guard !data.isEmpty, data.count < 3_000_000,
              let root = parsed else {
            throw failure("HTTP 200, JSON vacío o inválido")
        }

        let successFalse = (root["success"] as? Bool) == false ||
            (root["success"] as? String)?.lowercased() == "false"
        let statusFailed = (root["status"] as? String)?.lowercased() == "error"
        let errorCode = ((root["error"] as? String) ?? "").uppercased()
        let message = ((root["message"] as? String) ?? "").lowercased()
        let noStock = errorCode == "ACCOUNTS_EMPTY" ||
            message.contains("no accounts are available")
        if successFalse || statusFailed || noStock {
            throw failure(
                "HTTP 200, " + (noStock ? "sin stock (ACCOUNTS_EMPTY)" : "sin datos") +
                (errorInfo.isEmpty ? "" : "; " + errorInfo),
                stockEmpty: noStock
            )
        }
        if let error = root["error"] as? String, !error.isEmpty {
            throw failure("HTTP 200; " +
                          (errorInfo.isEmpty ? "error=" + error : errorInfo))
        }

        let outer = (root["result"] as? [String: Any])
            ?? (root["data"] as? [String: Any]) ?? root
        let result = (outer["result"] as? [String: Any]) ?? outer
        let info = (result["basicInfo"] as? [String: Any])
            ?? (result["basicinfo"] as? [String: Any])
            ?? (result["accountBasicInfo"] as? [String: Any])
            ?? (result["AccountInfo"] as? [String: Any]) ?? [:]
        let inventory = result["inventory"] as? [String: Any] ?? [:]
        let profile = (result["profileInfo"] as? [String: Any])
            ?? (result["profileinfo"] as? [String: Any])
            ?? (result["AccountProfileInfo"] as? [String: Any]) ?? [:]

        // A valid accountId is mandatory. It prevents displaying the
        // clothing of an unrelated player if an upstream gateway misroutes.
        let returned = info["accountId"] ?? info["accountid"]
            ?? info["account_id"] ?? info["AccountID"]
            ?? info["AccountId"] ?? info["AccountUid"]
            ?? info["AccountUID"] ?? result["accountId"]
            ?? result["accountid"] ?? result["uid"]
            ?? result["UID"] ?? root["uid"]
        let returnedUID = (returned as? String)
            ?? (returned as? NSNumber)?.stringValue ?? ""
        // El ejemplo público de NFToken omite accountId en AccountInfo.
        // En ese caso solo se admite su respuesta para el UID solicitado
        // si incluye el esquema AccountInfo + EquippedOutfit. Si devuelve
        // otra identidad explícita, se rechaza siempre.
        let nftProvider = provider == .nftAuto || provider == .nftRegion
        let nftProfile = result["AccountProfileInfo"] as? [String: Any]
        let nftBoundToRequest = nftProvider && returnedUID.isEmpty &&
            result["AccountInfo"] is [String: Any] &&
            nftProfile?["EquippedOutfit"] is [Any]
        guard returnedUID == uid || nftBoundToRequest else {
            throw failure("HTTP 200, UID ausente o diferente del consultado")
        }

        let options: [Any?] = [
            profile["EquippedOutfit"], profile["equippedOutfit"],
            profile["equippedoutfit"], result["EquippedOutfit"],
            inventory["clothes"], profile["clothes"], result["clothes"],
            inventory["outfit"], profile["outfit"], result["outfit"],
            result["equippedItems"], result["equipedItems"],
            profile["equippedItems"], profile["equipedItems"],
            inventory["equippedItems"], inventory["equipedItems"],
            result["avatar"], profile["avatar"],
            inventory, profile, result["equipment"], result["slots"]
        ]
        var clothes: [String] = []
        var seenIDs = Set<String>()
        var slotIDs: [String: String] = [:]
        for value in options {
            // Acepta JSON con ranuras nominadas o elementos con "slot".
            // Los arrays numéricos sin ranuras se cruzan con el catálogo.
            for (slot, id) in VMOutfitProfileNormalizer.slots(from: value) {
                if slotIDs[slot] == nil { slotIDs[slot] = id }
            }
            for id in extractIDs(value) where seenIDs.insert(id).inserted {
                clothes.append(id)
            }
        }
        // Codable service complements the legacy gateway parser without
        // changing its endpoints or the existing UI/navigation behavior.
        if let typed = try? VMOutfitUIDService.decode(data, expectedUID: uid) {
            for (slot, id) in typed.slotIDs where slotIDs[slot] == nil {
                slotIDs[slot] = id
            }
            for id in typed.clothingIDs where seenIDs.insert(id).inserted {
                clothes.append(id)
            }
        }
        if clothes.isEmpty {
            clothes = VMClothingSlot.allCases.compactMap { slotIDs[$0.rawValue] }
        }
        // Solo catalogar la ranura cuando este ID exacto tiene tipo
        // comprobado en el catálogo incluido: no inferir de prefijos.
        for id in clothes {
            if let slot = VMVerifiedOutfitSlots.slot(for: id),
               slotIDs[slot.rawValue] == nil {
                slotIDs[slot.rawValue] = id
            }
        }

        let nickname = (info["nickname"] as? String)
            ?? (info["accountName"] as? String)
            ?? (info["AccountName"] as? String) ?? "Jugador de Free Fire"
        let actualRegion = (info["region"] as? String)
            ?? (info["AccountRegion"] as? String)
            ?? (result["region"] as? String)
            ?? (region == "AUTO" ? "SIN REGIÓN" : region)
        let snapshot = VMWardrobeSnapshot(
            uid: uid, nickname: nickname, region: actualRegion.uppercased(),
            clothes: clothes, slotIDs: slotIDs, fetchedAt: Date()
        )
        return Response(snapshot: snapshot)
    }

    static func itemURL(for id: String) -> URL? {
        guard (5...15).contains(id.count),
              id.allSatisfy({ $0.isNumber }) else { return nil }
        return URL(string: "https://freefireapis.lat/items/" + id + ".png")
    }
}

/// El atuendo completo se muestra si la API entrega el render auténtico.
/// El modelo SceneKit sigue visible cuando no existe imagen del outfit.
/// Ninguna imagen plana se presenta como vestimenta 3D giratoria.

/**
 Catálogo descargable de prendas Free Fire (metadatos, NO mallas 3D).
 El TSV se descarga una sola vez y se conserva en Application Support.
 Ningún archivo del juego ni clave privada se modifica o consulta.
 Los nombres/tipos proceden de un archivo comunitario de terceros.
 */
private struct VMWardrobeCatalogEntry: Codable {
    let name: String
    let type: String
    let rarity: String
}

@MainActor
private final class VMWardrobeLocalCatalog: ObservableObject {
    @Published private(set) var entries: [String: VMWardrobeCatalogEntry] = [:]
    @Published private(set) var status = "Catálogo local"
    private var refreshing = false
    private var resolving = false

    // Fuente pública: al actualizarse en GitHub, ambas IPA reciben los IDs
    // nuevos sin instalar otra versión. Un espejo aporta disponibilidad.
    private static let sources = [
        URL(string: "https://raw.githubusercontent.com/Duenss/clothers/main/ROPA/TXT/_TODOS.txt")!,
        URL(string: "https://cdn.jsdelivr.net/gh/Duenss/clothers@main/ROPA/TXT/_TODOS.txt")!
    ]
    private static let catalogueInterval: TimeInterval = 12 * 60 * 60
    private static let unknownRetryInterval: TimeInterval = 24 * 60 * 60
    private static let lastDownloadKey = "vmstore.wardrobe.catalog.lastSuccessfulDownload"
    private static let missedKey = "vmstore.wardrobe.catalog.unknownRetries"

    private static var folder: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("VMWardrobe", isDirectory: true)
    }

    private static var indexFile: URL? {
        folder?.appendingPathComponent("ropa.tsv")
    }
    private static var additionsFile: URL? {
        folder?.appendingPathComponent("extras.json")
    }

    init() {
        if let file = Self.indexFile,
           let data = try? Data(contentsOf: file),
           data.count < 12_000_000,
           let text = String(data: data, encoding: .utf8) {
            entries = Self.parseTSV(text)
        }
        if let file = Self.additionsFile,
           let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([String: VMWardrobeCatalogEntry].self, from: data) {
            entries.merge(saved) { _, newer in newer }
        }
        status = "Catálogo guardado: \(entries.count) prendas"
    }

    func loadIfNeeded(force: Bool = false) async {
        guard !refreshing else { return }
        let latest = UserDefaults.standard.double(forKey: Self.lastDownloadKey)
        let elapsed = Date().timeIntervalSince1970 - latest
        guard force || entries.isEmpty || elapsed >= Self.catalogueInterval else { return }

        refreshing = true
        defer { refreshing = false }
        status = "Actualizando catálogo de prendas…"

        for url in Self.sources {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
            request.timeoutInterval = 25
            request.setValue("text/plain", forHTTPHeaderField: "Accept")
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse,
                  http.statusCode == 200,
                  data.count > 100_000, data.count < 12_000_000,
                  let text = String(data: data, encoding: .utf8) else {
                continue
            }
            let downloaded = Self.parseTSV(text)
            guard downloaded.count >= 5_000 else { continue }
            var merged = downloaded
            if let extras = Self.loadAdditions() {
                merged.merge(extras) { _, newer in newer }
            }
            entries = merged
            status = "Catálogo actualizado: \(entries.count) prendas"
            UserDefaults.standard.set(Date().timeIntervalSince1970,
                                      forKey: Self.lastDownloadKey)
            if let file = Self.indexFile {
                try? FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: file, options: .atomic)
            }
            return
        }
        status = entries.isEmpty
            ? "Catálogo remoto no disponible; se conserva el UID"
            : "Sin conexión al catálogo; usando \(entries.count) prendas guardadas"
    }

    // El índice puede no incluir ropa nueva o exclusiva. Preguntamos por el
    // archivo individual que mantiene la fuente pública, una vez por día.
    // Nunca inventamos un nombre cuando el ID no existe en el servidor.
    func resolveMissing(ids: [String]) async {
        guard !resolving else { return }
        let unknown = Array(Set(ids.filter {
            (5...15).contains($0.count) && $0.allSatisfy({ $0.isNumber }) &&
                entries[$0] == nil
        })).sorted().prefix(20)
        guard !unknown.isEmpty else { return }

        resolving = true
        defer { resolving = false }
        var attempts = UserDefaults.standard.dictionary(forKey: Self.missedKey)
            as? [String: Double] ?? [:]
        var additions = Self.loadAdditions() ?? [:]
        let now = Date().timeIntervalSince1970
        var changed = false

        for id in unknown {
            if Task.isCancelled { return }
            if let last = attempts[id], now - last < Self.unknownRetryInterval { continue }
            attempts[id] = now
            var request = URLRequest(url: URL(string:
                "https://raw.githubusercontent.com/Duenss/clothers/main/ROPA/TXT/\(id).txt")!,
                cachePolicy: .reloadIgnoringLocalCacheData)
            request.timeoutInterval = 8
            request.setValue("text/plain", forHTTPHeaderField: "Accept")
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse,
                  http.statusCode == 200, data.count < 15_000,
                  let content = String(data: data, encoding: .utf8),
                  let entry = Self.parseItem(content, matching: id) else { continue }
            additions[id] = entry
            entries[id] = entry
            changed = true
        }

        // Acotar el registro local de errores de búsqueda para que no crezca.
        attempts = attempts.filter { now - $0.value < 7 * 24 * 60 * 60 }
        UserDefaults.standard.set(attempts, forKey: Self.missedKey)
        if changed, let file = Self.additionsFile,
           let data = try? JSONEncoder().encode(additions) {
            try? FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
        status = "Catálogo disponible: \(entries.count) prendas"
    }

    private static func loadAdditions() -> [String: VMWardrobeCatalogEntry]? {
        guard let file = additionsFile, let data = try? Data(contentsOf: file),
              data.count < 2_000_000 else { return nil }
        return try? JSONDecoder().decode([String: VMWardrobeCatalogEntry].self, from: data)
    }

    private static func parseItem(_ text: String, matching id: String)
        -> VMWardrobeCatalogEntry? {
        var fields: [String: String] = [:]
        for line in text.split(separator: "\n") {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colon)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            fields[key] = value
        }
        guard fields["ITEM ID"] == id,
              let name = fields["NOMBRE"], !name.isEmpty else { return nil }
        return VMWardrobeCatalogEntry(name: name, type: fields["TIPO"] ?? "",
                                      rarity: fields["RAREZA"] ?? "")
    }

    private static func parseTSV(_ text: String) -> [String: VMWardrobeCatalogEntry] {
        var result: [String: VMWardrobeCatalogEntry] = [:]
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let columns = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard columns.count >= 5 else { continue }
            let id = String(columns[0]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard (5...15).contains(id.count), id.allSatisfy({ $0.isNumber }) else { continue }
            let name = String(columns[2]).trimmingCharacters(in: .whitespacesAndNewlines)
            let type = String(columns[3]).trimmingCharacters(in: .whitespacesAndNewlines)
            let rarity = String(columns[4]).trimmingCharacters(in: .whitespacesAndNewlines)
            result[id] = VMWardrobeCatalogEntry(name: name, type: type, rarity: rarity)
        }
        return result
    }

    static func iconURL(for id: String) -> URL? {
        guard (5...15).contains(id.count), id.allSatisfy({ $0.isNumber }) else {
            return nil
        }
        return URL(string:
            "https://cdn.jsdelivr.net/gh/Duenss/clothers@main/ROPA/imagenes/" + id + ".png")
    }
}


private struct VMWardrobeRegionControls: View {
    @Binding var selectedRegion: String
    let canRetry: Bool
    let isLoading: Bool
    let retry: () -> Void

    private let supported = [
        "AUTO", "LAT", "SAC", "BR", "US",
        "NA", "IND", "SG", "BD", "ID", "EU", "VN"
    ]

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(supported, id: \.self) { code in
                    Button(code == "AUTO" ? "Detección automática" : code) {
                        selectedRegion = code
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "globe.americas.fill")
                    Text(selectedRegion == "AUTO" ? "REGIÓN AUTO" :
                         "REGIÓN " + selectedRegion)
                    Image(systemName: "chevron.down")
                }
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(VMStoreTheme.gold)
                .padding(.vertical, 8)
                .padding(.horizontal, 9)
                .background(Color.white.opacity(0.07),
                            in: RoundedRectangle(cornerRadius: 8))
            }
            Spacer(minLength: 0)
            Button(action: retry) {
                Label("REINTENTAR", systemImage: "arrow.clockwise")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 9)
                    .background(VMStoreTheme.purple.opacity(0.28),
                                in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .disabled(!canRetry || isLoading)
            .opacity(canRetry && !isLoading ? 1 : 0.5)
        }
        .accessibilityIdentifier("vmstore.uid.region-and-retry")
    }
}

private struct VMWardrobePanel: View {
    @AppStorage("vmstore.wardrobe.lastUID") private var savedUID = ""
    @StateObject private var localCatalog = VMWardrobeLocalCatalog()
    @State private var uid = ""
    @State private var regionChoice = "AUTO"
    @State private var providerDetails: String?
    @State private var showProviderDetails = false
    @State private var snapshot: VMWardrobeSnapshot?
    @State private var outfit: UIImage?
    @State private var loading = false
    @State private var requestedUID = ""
    @State private var usingCachedIDs = false
    @State private var usingCachedImage = false
    @State private var statusMessage: String?
    @State private var show3D = false
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var uidFocused: Bool


    private var validUID: Bool {
        (5...15).contains(uid.count) && uid.allSatisfy({ $0.isNumber })
    }

    private func restoreCache(for uid: String) {
        snapshot = VMWardrobeCache.load(uid: uid)
        outfit = snapshot.flatMap { VMWardrobeCache.image(for: $0) }
        usingCachedIDs = snapshot != nil
        usingCachedImage = outfit != nil
    }

    var body: some View {
        // HUD without decorative images or cards: UID immediately above Alok.
        VStack(spacing: 10) {
            HStack(spacing: 11) {
                Image(systemName: "number")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(VMStoreTheme.gold)
                TextField("Ingresa tu ID", text: $uid)
                    .keyboardType(.numberPad)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($uidFocused)
                    .font(.system(size: 16, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white)
                    .onChange(of: uid) { value in
                        let clean = String(value.filter { $0.isNumber }.prefix(15))
                        if uid != clean { uid = clean }
                        if snapshot?.uid != clean {
                            restoreCache(for: clean)
                            statusMessage = nil
                            providerDetails = nil
                            showProviderDetails = false
                        }
                    }
                if loading { ProgressView().tint(VMStoreTheme.gold) }
            }
            .padding(.horizontal, 13)
            .frame(height: 54)
            .overlay(RoundedRectangle(cornerRadius: 11)
                .stroke(VMStoreTheme.purple, lineWidth: 1.2))
            Button {
                guard validUID, !loading else { return }
                uidFocused = false
                Task { await refresh(force: true) }
            } label: {
                HStack(spacing: 10) {
                    if loading {
                        ProgressView()
                            .tint(.black)
                    } else {
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 15, weight: .bold))
                    }
                    Text(loading ? "CONSULTANDO CUENTA..." : "CONSULTAR ID")
                        .font(.system(size: 15, weight: .black, design: .rounded))
                        .tracking(0.7)
                    Spacer()
                    Image(systemName: "arrow.right")
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 17)
                .frame(maxWidth: .infinity)
                .frame(height: 51)
                .background(VMStoreTheme.goldGradient,
                            in: RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13)
                    .stroke(.white.opacity(0.33), lineWidth: 1))
                .shadow(color: VMStoreTheme.purple.opacity(validUID ? 0.50 : 0),
                        radius: 11)
            }
            .buttonStyle(.plain)
            .disabled(!validUID || loading)
            .opacity(validUID && !loading ? 1 : 0.55)
            .accessibilityIdentifier("vmstore.uid.submit")

            VMWardrobeRegionControls(
                selectedRegion: $regionChoice,
                canRetry: validUID,
                isLoading: loading,
                retry: {
                    uidFocused = false
                    Task { await refresh(force: true) }
                }
            )

            if let statusMessage, !statusMessage.isEmpty {
                Text(statusMessage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            if let providerDetails, !providerDetails.isEmpty {
                DisclosureGroup(
                    "VER DETALLES DE LOS SERVICIOS",
                    isExpanded: $showProviderDetails
                ) {
                    Text(providerDetails)
                        .font(.system(size: 9, weight: .regular,
                                      design: .monospaced))
                        .foregroundStyle(.white.opacity(0.76))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.system(size: 10, weight: .semibold))
                .tint(VMStoreTheme.gold)
            }
            if let profile = snapshot, profile.uid == uid,
               !profile.clothes.isEmpty {
                VStack(spacing: 5) {
                    Text("\(profile.nickname) · \(profile.region)")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(VMStoreTheme.gold)
                    Text(profile.clothes.prefix(8).map { id in
                        localCatalog.entries[id]?.name ?? "ID " + id
                    }.joined(separator: " · "))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.87))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Prendas equipadas identificadas para este UID")
            }
            VMAlokModelView(uid: uid, clothingIDs: snapshot?.clothes ?? [],
                            slotIDs: snapshot?.slotIDs ?? [:])
                .frame(maxWidth: .infinity)
                .frame(height: 370)
                .accessibilityLabel("Modelo tridimensional de Alok")
        }
        .padding(.horizontal, 12)
        .background(Color.clear)
        .task {
            if uid.isEmpty { uid = savedUID }
            if validUID { restoreCache(for: uid) }
            await localCatalog.loadIfNeeded()
        }
        .onChange(of: scenePhase) { phase in
            // Al volver de Free Fire, solicitar ropa actualizada sin
            // retraso de 60 s. Una consulta en curso no se duplica.
            guard phase == .active, validUID, !loading,
                  snapshot?.uid == uid else { return }
            Task { await refresh(force: true) }
        }
    }

    @MainActor private func refresh(force: Bool) async {
        guard validUID else { return }
        let query = uid
        guard !loading || requestedUID != query else { return }
        loading = true
        requestedUID = query
        savedUID = query
        defer { if requestedUID == query { loading = false } }
        do {
            let response = try await VMWardrobeAPI.load(
                uid: query,
                preferredRegion: regionChoice == "AUTO"
                    ? snapshot?.region : regionChoice,
                forceRefresh: force)
            guard uid == query else { return }

            let result = response.snapshot
            providerDetails = nil
            showProviderDetails = false
            if result.clothes.isEmpty,
               let saved = VMWardrobeCache.load(uid: query),
               !saved.clothes.isEmpty {
                snapshot = saved
                statusMessage = "El servicio respondió sin IDs de ropa. Se conservan los últimos datos verificados de esta cuenta."
                return
            }
            let currentImage = response.image ?? VMWardrobeCache.image(for: result)
            snapshot = result
            // Resolver faltantes en segundo plano: no bloquear el formulario.
            Task {
                await localCatalog.loadIfNeeded()
                await localCatalog.resolveMissing(ids: result.clothes)
            }
            outfit = currentImage
            VMWardrobeCache.save(result)
            if let image = response.image {
                VMWardrobeCache.save(image, for: result)
            }
            usingCachedIDs = false
            usingCachedImage = response.image == nil && currentImage != nil
            show3D = false
            if result.clothes.isEmpty {
                statusMessage = "Cuenta encontrada, pero el servidor no entregó los IDs de sus prendas equipadas."
            } else {
                statusMessage = "Cuenta \(result.nickname) · \(result.region): \(result.clothes.count) IDs de prendas equipadas verificados. El visor conserva el Alok original; los IDs no contienen mallas 3D."
            }
        } catch {
            guard uid == query else { return }
            restoreCache(for: query)
            let lookupError = error as? VMWardrobeAPI.LookupError
            providerDetails = lookupError?.technicalDetails
            showProviderDetails = false
            let message = lookupError?.errorDescription
                ?? "No se pudo conectar con el servidor de perfiles."
            statusMessage = (snapshot?.clothes.isEmpty == false)
                ? "Consulta fallida. Conservamos las prendas previamente verificadas. " + message
                : message
            show3D = false
        }
    }
}

private enum VMStoreTheme {
    static let gold = Color(red: 1.0, green: 0.75, blue: 0.11)
    static let goldLight = Color(red: 1.0, green: 0.98, blue: 0.62)
    static let purple = Color(red: 0.88, green: 0.12, blue: 1.0)
    static let dark = Color(red: 0.06, green: 0.0, blue: 0.12)
    static let goldGradient = LinearGradient(
        colors: [goldLight, gold, Color(red: 0.65, green: 0.26, blue: 0.01), goldLight],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
}

/// Fondo y marca VM STORE dibujados por SwiftUI. Los controles del login
/// quedan encima y siguen siendo editables y accesibles en cualquier iPhone.

/// Pantalla VIP basada en la fotografía aprobada por el usuario.
/// El JPG es un recurso de 750 px optimizado; texto y decoración proceden
/// exclusivamente del diseño. Los controles sobrepuestos sí son nativos.
/// La imagen completa se escala proporcionalmente y NUNCA se recorta.
/// Reuses the actual VM STORE VIP login artwork as a decorative backdrop.
/// The baked-in key prompt starts around y=1138/1672; the crop stops
/// above 52% of the artwork, hiding the key label, field and button.
private struct VMStoreMainBackdrop: View {
    var body: some View {
        GeometryReader { geo in
            let artWidth = min(max(geo.size.width, 1), 540.0)
            let artHeight = artWidth * (1672.0 / 941.0)
            let cropHeight = min(artHeight * 0.52, max(geo.size.height * 0.42, 250))

            ZStack(alignment: .top) {
                Color.black

                // Gold lettering and violet lightning from the VIP artwork,
                // without displaying the key field or ENTRAR graphic.
                Image("VMStoreVIPLogin")
                    .resizable()
                    .interpolation(.high)
                    .frame(width: artWidth, height: artHeight)
                    .frame(width: geo.size.width, height: cropHeight, alignment: .top)
                    .clipped()
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .white, location: 0),
                                .init(color: .white, location: 0.56),
                                .init(color: .white.opacity(0.75), location: 0.75),
                                .init(color: .clear, location: 1)
                            ],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                    .frame(maxHeight: .infinity, alignment: .top)

                Ellipse()
                    .fill(RadialGradient(
                        colors: [Color(red: 0.52, green: 0.07, blue: 0.82).opacity(0.32),
                                 Color.purple.opacity(0.10), .clear],
                        center: .center, startRadius: 0, endRadius: 235
                    ))
                    .frame(width: geo.size.width * 1.65, height: 430)
                    .blur(radius: 30)
                    .offset(x: -geo.size.width * 0.21, y: geo.size.height * 0.40)

                Ellipse()
                    .fill(RadialGradient(
                        colors: [Color(red: 0.68, green: 0.16, blue: 0.95).opacity(0.26),
                                 .clear],
                        center: .center, startRadius: 0, endRadius: 215
                    ))
                    .frame(width: geo.size.width * 1.3, height: 400)
                    .blur(radius: 32)
                    .offset(x: geo.size.width * 0.36, y: geo.size.height * 0.71)

                LinearGradient(colors: [
                    .clear, .black.opacity(0.16), .black.opacity(0.42)
                ], startPoint: .top, endPoint: .bottom)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct VMExternalExactLoginView: View {
    @Binding var key: String
    let busy: Bool
    let errorMessage: String?
    let onEnter: () -> Void
    @FocusState private var keyFocused: Bool

    var body: some View {
        GeometryReader { geo in
            let artWidth = min(max(geo.size.width, 1), 540.0)
            let scale = artWidth / 941.0
            let artHeight = 1672.0 * scale
            let canEnter = !busy && !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

            ZStack {
                Color.black.ignoresSafeArea()
                RadialGradient(
                    colors: [Color(red: 0.19, green: 0.02, blue: 0.33), .black],
                    center: .center, startRadius: 20, endRadius: 420
                )
                .ignoresSafeArea()

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        ZStack(alignment: .topLeading) {
                            Image("VMStoreVIPLogin")
                                .resizable()
                                .interpolation(.high)
                                .frame(width: artWidth, height: artHeight)
                                .accessibilityHidden(true)

                            // El placeholder original permanece visible cuando
                            // la key está vacía. Al editar, cubrimos SOLO el texto
                            // impreso, para que no se superponga con el TextField.
                            TextField("", text: $key)
                                .font(.system(size: min(19, max(13, artWidth * 0.040)),
                                              weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                                .tint(Color(red: 0.95, green: 0.75, blue: 1))
                                .textInputAutocapitalization(.characters)
                                .autocorrectionDisabled()
                                .keyboardType(.asciiCapable)
                                .submitLabel(.go)
                                .focused($keyFocused)
                                .onSubmit {
                                    guard canEnter else { return }
                                    keyFocused = false
                                    onEnter()
                                }
                                .padding(.horizontal, 8 * scale)
                                .frame(width: 552 * scale, height: 78 * scale)
                                .background(
                                    (key.isEmpty && !keyFocused
                                     ? Color.clear
                                     : Color(red: 0.055, green: 0.006, blue: 0.12).opacity(0.96)),
                                    in: RoundedRectangle(cornerRadius: 11 * scale)
                                )
                                .contentShape(Rectangle())
                                .position(x: 545 * scale, y: 1138 * scale)
                                .accessibilityLabel("KEY DE ACCESO")

                            Button {
                                guard canEnter else { return }
                                keyFocused = false
                                onEnter()
                            } label: {
                                ZStack {
                                    Color.clear
                                    if busy {
                                        Color.black.opacity(0.55)
                                        ProgressView().tint(.white)
                                    }
                                }
                                .frame(width: 690 * scale, height: 112 * scale)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!canEnter)
                            .position(x: 468 * scale, y: 1293 * scale)
                            .accessibilityLabel(busy ? "VERIFICANDO KEY" : "ENTRAR")

                            if let errorMessage, !errorMessage.isEmpty {
                                Text(errorMessage)
                                    .font(.system(size: max(11, 24 * scale), weight: .semibold))
                                    .foregroundStyle(.white)
                                    .multilineTextAlignment(.center)
                                    .padding(10)
                                    .frame(width: 748 * scale)
                                    .background(.black.opacity(0.93),
                                                in: RoundedRectangle(cornerRadius: 12))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 12)
                                            .stroke(.purple, lineWidth: 1)
                                    }
                                    .position(x: 470 * scale, y: 1484 * scale)
                                    .accessibilityAddTraits(.updatesFrequently)
                            }
                        }
                        .frame(width: artWidth, height: artHeight)

                        // En pantallas altas, el diseño se mantiene centrado.
                        // Con el teclado abierto, ScrollView permite editar.
                    }
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: geo.size.height)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct VMStoreLoginVisual: View {
    var body: some View {
        GeometryReader { geo in
            ZStack {
                RadialGradient(
                    colors: [Color(red: 0.36, green: 0.01, blue: 0.52),
                             Color(red: 0.10, green: 0.00, blue: 0.21), .black],
                    center: .init(x: 0.5, y: 0.36),
                    startRadius: 8,
                    endRadius: max(geo.size.height, geo.size.width) * 0.70
                )
                .ignoresSafeArea()

                Canvas { context, size in
                    let bolts: [[CGPoint]] = [
                        [.init(x: 0.00, y: 0.02), .init(x: 0.13, y: 0.12), .init(x: 0.08, y: 0.23), .init(x: 0.22, y: 0.30), .init(x: 0.14, y: 0.48)],
                        [.init(x: 1.00, y: 0.03), .init(x: 0.85, y: 0.14), .init(x: 0.92, y: 0.25), .init(x: 0.79, y: 0.34), .init(x: 0.89, y: 0.49)],
                        [.init(x: 0.00, y: 0.55), .init(x: 0.15, y: 0.48), .init(x: 0.08, y: 0.67), .init(x: 0.23, y: 0.79), .init(x: 0.12, y: 1.00)],
                        [.init(x: 1.00, y: 0.53), .init(x: 0.83, y: 0.45), .init(x: 0.95, y: 0.65), .init(x: 0.78, y: 0.80), .init(x: 0.90, y: 1.00)],
                        [.init(x: 0.05, y: 0.00), .init(x: 0.22, y: 0.12), .init(x: 0.15, y: 0.21), .init(x: 0.26, y: 0.31)],
                        [.init(x: 0.95, y: 0.00), .init(x: 0.77, y: 0.10), .init(x: 0.87, y: 0.23), .init(x: 0.74, y: 0.31)]
                    ]
                    for points in bolts {
                        var path = Path()
                        for (index, point) in points.enumerated() {
                            let position = CGPoint(x: point.x * size.width, y: point.y * size.height)
                            if index == 0 { path.move(to: position) }
                            else { path.addLine(to: position) }
                        }
                        context.stroke(path, with: .color(VMStoreTheme.purple.opacity(0.80)), lineWidth: 6)
                        context.stroke(path, with: .color(Color.white.opacity(0.92)), lineWidth: 1.5)
                    }
                }
                .blur(radius: 1.8)
                .shadow(color: VMStoreTheme.purple, radius: 20)
                .allowsHitTesting(false)

                Image("VMStoreHero")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: geo.size.width * 1.34)
                    .mask(LinearGradient(
                        colors: [.white, .white, .white.opacity(0.45)],
                        startPoint: .top, endPoint: .bottom
                    ))
                    .shadow(color: VMStoreTheme.purple, radius: 22)
                    .shadow(color: VMStoreTheme.purple.opacity(0.75), radius: 34)
                .position(x: geo.size.width / 2, y: geo.size.height * 0.29)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityHidden(true)
    }
}

// DRT IOS EXTERNAL: interfaz nativa. No modifica los servicios de parche existentes.
private enum Neon {
    // Lucio Cheats: violeta eléctrico, negro brillante y verde únicamente para ON.
    static let red = Color(red: 0.69, green: 0.10, blue: 1.00)
    static let pink = Color(red: 0.88, green: 0.56, blue: 1.00)
    static let cyan = Color(red: 0.76, green: 0.60, blue: 1.00)
    static let blue = Color(red: 0.32, green: 0.08, blue: 0.76)
    static let green = Color(red: 0.13, green: 0.98, blue: 0.55)
    static let electricBlue = Color(red: 0.61, green: 0.13, blue: 1.00)
    static let gold = Color(red: 0.90, green: 0.69, blue: 1.00)
    static let purple = Color(red: 0.64, green: 0.12, blue: 1.00)
    static let ink = Color(red: 0.008, green: 0.003, blue: 0.018)
    static let panel = Color(red: 0.018, green: 0.005, blue: 0.035)
}

/// Plasma rojo continuo en el cuadro entero y electricidad dorada en las acciones.
/// Son materiales de fondo; los textos siguen siendo controles accesibles de SwiftUI.
private enum DRTElectricMaterial: Equatable { case card, field, gold }

private struct DRTElectricSurface: View {
    let material: DRTElectricMaterial
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var charged = false

    var body: some View {
        GeometryReader { geo in
            Group {
                if material == .card {
                    Image("DRTLightningRedCard")
                        .resizable().interpolation(.high).scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                } else {
                    Image(material == .gold ? "DRTLightningGoldButton" : "DRTLightningRedField")
                        .resizable().interpolation(.high).scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }
            }
            .hueRotation(.degrees(275))
            .saturation(material == .gold ? 1.47 : 1.58)
            .contrast(material == .gold ? 1.25 : 1.32)
            .opacity(charged ? 1 : 0.91)
        }
        .allowsHitTesting(false)
        .onAppear(perform: updatePulse)
        .onChange(of: scenePhase) { _ in updatePulse() }
        .onChange(of: reduceMotion) { _ in updatePulse() }
        .onDisappear { charged = false }
    }

    private func updatePulse() {
        guard !reduceMotion, !ProcessInfo.processInfo.isLowPowerModeEnabled,
              scenePhase == .active else {
            withAnimation(.none) { charged = true }
            return
        }
        charged = false
        withAnimation(.easeInOut(duration: 1.35).repeatForever(autoreverses: true)) {
            charged = true
        }
    }
}

private struct DRTElectricFrame: View {
    let cornerRadius: CGFloat
    var prominence: Double = 1
    var tint: Color = Neon.red
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var glowing = false

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .stroke(LinearGradient(colors: [tint, .white.opacity(0.98),
                                            tint, tint.opacity(0.85)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 2.25)
            .shadow(color: tint.opacity((glowing ? 1 : 0.76) * prominence),
                    radius: glowing ? 14 : 8)
        .allowsHitTesting(false)
        .onAppear(perform: updateGlow)
        .onChange(of: scenePhase) { _ in updateGlow() }
        .onChange(of: reduceMotion) { _ in updateGlow() }
        .onDisappear { glowing = false }
    }

    private func updateGlow() {
        guard !reduceMotion, !ProcessInfo.processInfo.isLowPowerModeEnabled,
              scenePhase == .active else {
            withAnimation(.none) { glowing = true }
            return
        }
        glowing = false
        withAnimation(.easeInOut(duration: 1.45).repeatForever(autoreverses: true)) {
            glowing = true
        }
    }
}

/// Reproduce los tres audios originales y anuncia el texto variable.
/// AVSpeechSynthesizer no clona la voz grabada: los nombres nuevos usan la voz del sistema.
@MainActor
private final class DRTAudioAnnouncer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = DRTAudioAnnouncer()

    private let speaker = AVSpeechSynthesizer()
    private var recordedPlayer: AVAudioPlayer?

    private func recordingName(for phrase: String) -> String? {
        let upper = phrase.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if upper.hasSuffix(" DESACTIVADO") || upper.hasSuffix(" DESACTIVADAS") {
            return "DRTVoiceDesactivar"
        }
        if upper.hasSuffix(" ACTIVADO") || upper.hasSuffix(" ACTIVADAS") {
            return "DRTVoiceActivar"
        }
        return nil
    }

    func announce(_ phrase: String) {
        speaker.stopSpeaking(at: .immediate)
        recordedPlayer?.stop()
        recordedPlayer = nil
        // Permite oír el aviso incluso si el iPhone está en modo silencio.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default,
                                                         options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        // Reproduce solo la grabación de activar/desactivar, sin una segunda voz.
        if let name = recordingName(for: phrase),
           let data = NSDataAsset(name: name)?.data,
           let player = try? AVAudioPlayer(data: data) {
            recordedPlayer = player
            player.delegate = self
            player.volume = 1
            player.prepareToPlay()
            if player.play() { return }
        }
        recordedPlayer = nil
        speak(phrase)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer,
                                                 successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.recordedPlayer === player else { return }
            self.recordedPlayer = nil
        }
    }

    private func speak(_ phrase: String) {
        let utterance = AVSpeechUtterance(string: phrase)
        utterance.voice = AVSpeechSynthesisVoice(language: "es-MX")
        // Timbre más grave, con pausas marcadas estilo asistente de ciencia ficción.
        utterance.pitchMultiplier = 0.82
        utterance.rate = 0.47
        utterance.preUtteranceDelay = 0.07
        utterance.postUtteranceDelay = 0.08
        utterance.volume = 1
        speaker.speak(utterance)
    }
}

/// Recorta solo el fondo de la foto original usando Vision en el iPhone.
/// Conserva los píxeles y la apariencia del personaje; no genera otro modelo.
private enum DRTOriginalCharacterSegmentation {
    static func removeBackground(from image: UIImage) -> UIImage? {
        guard let source = image.cgImage else { return nil }
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8

        do {
            try VNImageRequestHandler(cgImage: source, options: [:]).perform([request])
            guard let personMask = request.results?.first?.pixelBuffer else { return nil }

            let original = CIImage(cgImage: source)
            // El JPEG original mide solo 597 x 335. Ampliarlo directamente
            // en SwiftUI agranda los bloques y suaviza las facciones.
            // Lanczos calcula primero una superficie 3x de mejor calidad;
            // el enfoque moderado mejora los bordes sin inventar detalles.
            let enhanced = original
                .applyingFilter("CILanczosScaleTransform", parameters: [
                    kCIInputScaleKey: 3.0,
                    kCIInputAspectRatioKey: 1.0
                ])
                .applyingFilter("CISharpenLuminance", parameters: [
                    kCIInputSharpnessKey: 0.68,
                    kCIInputRadiusKey: 1.15
                ])
            let mask = CIImage(cvPixelBuffer: personMask)
            let fittedMask = mask.transformed(by: CGAffineTransform(
                scaleX: enhanced.extent.width / mask.extent.width,
                y: enhanced.extent.height / mask.extent.height))
                .applyingFilter("CIColorControls", parameters: [
                    kCIInputContrastKey: 1.75
                ])
            let transparent = CIImage(color: .clear).cropped(to: enhanced.extent)
            guard let composite = CIFilter(name: "CIBlendWithMask", parameters: [
                kCIInputImageKey: enhanced,
                kCIInputBackgroundImageKey: transparent,
                kCIInputMaskImageKey: fittedMask
            ])?.outputImage,
                let cutout = CIContext().createCGImage(composite, from: enhanced.extent)
            else { return nil }

            return UIImage(cgImage: cutout, scale: image.scale, orientation: image.imageOrientation)
        } catch {
            return nil
        }
    }
}

private enum DRTCharacterCutoutCache {
    static let images = NSCache<NSString, UIImage>()
}

private struct DRTOriginalCharacterCutout: View {
    @State private var cutout: UIImage?
    @State private var prepared = false

    var body: some View {
        Group {
            if let cutout {
                Image(uiImage: cutout)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                Color.clear
            }
        }
        .accessibilityLabel("Personaje original de la fotografía compartida")
        .task {
            guard !prepared, let original = UIImage(named: "DRTOriginalCharacter") else { return }
            prepared = true
            let cacheKey: NSString = "DRTOriginalCharacter"
            if let cached = DRTCharacterCutoutCache.images.object(forKey: cacheKey) {
                cutout = cached
                return
            }
            let transparentImage = await Task.detached(priority: .utility) {
                DRTOriginalCharacterSegmentation.removeBackground(from: original)
            }.value
            guard !Task.isCancelled else { return }
            let result = transparentImage ?? original
            DRTCharacterCutoutCache.images.setObject(result, forKey: cacheKey)
            cutout = result
        }
    }
}

private enum AccessKeyStore {
    private static let account = "gregg.hack.external.access-key"
    // Short offline grace prevents a Render Free cold start from forcing the
    // login screen; revocation and expiry are still checked with the server.
    private static let validatedAtKey = "gregg.hack.external.last-validation"
    private static let offlineGrace: TimeInterval = 24 * 60 * 60
    static func load() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrAccount as String: account,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var value: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    @discardableResult static func save(_ key: String) -> Bool {
        remove()
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrAccount as String: account,
                                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                                kSecValueData as String: Data(key.utf8)]
        let status = SecItemAdd(q as CFDictionary, nil)
        if status == errSecSuccess { markValidated() }
        return status == errSecSuccess
    }
    static func markValidated() {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: validatedAtKey)
    }
    static func hasRecentValidation() -> Bool {
        let last = UserDefaults.standard.double(forKey: validatedAtKey)
        let elapsed = Date().timeIntervalSince1970 - last
        return last > 0 && elapsed >= 0 && elapsed <= offlineGrace
    }
    static func remove() {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
        UserDefaults.standard.removeObject(forKey: validatedAtKey)
    }
}

/// Identidad aleatoria de esta instalación, protegida por el Keychain del iPhone.
/// ThisDeviceOnly evita que se migre a otro teléfono mediante una copia de seguridad.
private enum DeviceIdentityStore {
    private static let service = "gregg.hack.external.device-license"
    private static let account = "device-id-v1"

    private static func load() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8),
              UUID(uuidString: value) != nil else { return nil }
        return value
    }

    static func identifier() -> String {
        if let existing = load() { return existing }
        // El IDFV sirve de respaldo estable si Keychain falla temporalmente.
        let created = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData as String: Data(created.utf8)
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecSuccess { return created }
        if let existing = load() { return existing }
        // Respaldo si el Keychain está temporalmente indisponible.
        return UIDevice.current.identifierForVendor?.uuidString ?? created
    }
}

private struct KeyResponse: Decodable {
    let valid: Bool
    let state: String?
    let error: String?
    let expires_at: String?
}
private enum AccessAPI {
    static func validate(_ key: String) async throws -> KeyResponse {
        let configured = Bundle.main.object(forInfoDictionaryKey: "VM_STORE_LICENSE_URL") as? String
        guard let url = URL(string: configured ?? "https://vm-store-keys.onrender.com/api/validate") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "key": key,
            "device_id": DeviceIdentityStore.identifier(),
            "app_id": "3105"
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(KeyResponse.self, from: data)
    }
}

struct DRTExternalRootView: View {
    let onAuthorized: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var authorizedKey: String?
    @State private var restoring = true
    var body: some View {
        Group {
            if restoring {
                ZStack {
                    Color.black.ignoresSafeArea()
                    ProgressView("Verificando acceso…").tint(Neon.red)
                }
            } else if let authorizedKey {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 16) {
                        // Reveal the gold VM STORE logo and violet lightning
                        // on the reused VIP backdrop before the UID/Alok panel.
                        Color.clear.frame(height: 132)
                        VMWardrobePanel()
                            .padding(.horizontal, 11)
                        DRTSelectionWorkflow()
                    }
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .padding(.bottom, 30)
                }
                .background { VMStoreMainBackdrop() }
            } else {
                DRTExternalLogin(onAccepted: { key in
                    guard AccessKeyStore.save(key) else { return false }
                    authorizedKey = key
                    return true
                })
            }
        }
        .preferredColorScheme(.dark)
        .task { await restore() }
        .onChange(of: authorizedKey) { newKey in
            if newKey != nil { onAuthorized() }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active && authorizedKey != nil {
                Task { await revalidate() }
            }
        }
    }
    @MainActor private func restore() async {
        if let key = AccessKeyStore.load() {
            if AccessKeyStore.hasRecentValidation() {
                // Open immediately with a recently checked key. The online
                // check runs independently and logs out revoked/expired keys.
                authorizedKey = key
                restoring = false
                Task { await revalidate() }
                return
            }
            do {
                if try await AccessAPI.validate(key).valid {
                    AccessKeyStore.markValidated()
                    authorizedKey = key
                } else { logout() }
            } catch { /* Do not delete a valid key on a temporary outage. */ }
        }
        restoring = false
    }
    @MainActor private func revalidate() async {
        guard let key = authorizedKey else { return }
        do {
            if (try await AccessAPI.validate(key)).valid {
                AccessKeyStore.markValidated()
            } else { logout() }
        }
        catch { /* Un fallo temporal de red no borra la KEY. */ }
    }
    private func logout() {
        AccessKeyStore.remove()
        authorizedKey = nil
    }
}

private struct DRTExternalLogin: View {
    let onAccepted: (String) -> Bool
    @StateObject private var announcer = DRTAudioAnnouncer.shared
    @State private var key = ""
    @State private var showKey = false
    @State private var loading = false
    @State private var granted = false
    @State private var message = ""
    @FocusState private var keyboardFocused: Bool

    var body: some View {
        VMExternalExactLoginView(
            key: $key,
            busy: loading,
            errorMessage: granted ? nil : message,
            onEnter: { Task { await checkKey() } }
        )
    }

    @MainActor private func checkKey() async {
        guard !loading else { return }
        let cleaned = key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleaned.isEmpty else { return }
        keyboardFocused = false
        loading = true; message = ""
        defer { loading = false }
        do {
            let result = try await AccessAPI.validate(cleaned)
            if result.valid {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    granted = true
                    message = "" // Solo anuncio de voz; no se muestra texto bajo ENTER.
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                announcer.announce("VM EXTERNAL, acceso autorizado")
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                if !onAccepted(cleaned) {
                    granted = false
                    message = "El iPhone no pudo guardar la sesión. Revisa la firma de la app."
                }
            }
            else {
                switch result.state {
                case "revoked": message = "Esta KEY fue revocada."
                case "expired": message = "Esta KEY ha vencido."
                case "device_mismatch": message = "Esta KEY ya está vinculada a otro iPhone."
                case "device_required": message = "Actualiza la app para verificar este dispositivo."
                default: message = result.error ?? "La KEY no es válida."
                }
            }
        } catch { message = "No se pudo contactar al servidor. Comprueba tu conexión." }
    }
}

private enum Target: String, Hashable {
    case head = "HEAD", neck = "NECK", chest = "BODY"
    case magic = "MAGIC", drag = "DRAG"
    var iconName: String {
        switch self {
        case .head: return "DRTTargetHead"
        case .neck: return "DRTTargetNeck"
        case .chest: return "DRTTargetChest"
        case .magic, .drag: return ""
        }
    }
    var spokenName: String {
        self == .magic ? "BALAS MÁGICAS" : rawValue
    }
    var activationWord: String {
        self == .magic ? "ACTIVADAS" : "ACTIVADO"
    }
    var deactivationWord: String {
        self == .magic ? "DESACTIVADAS" : "DESACTIVADO"
    }
    var accent: Color {
        Neon.red
    }
}

// Fondo animado elegido por el usuario; no modifica los motores de parches.
private enum DRTAvatarBackdrop: String, CaseIterable, Identifiable {
    case original, starfield
    var id: String { rawValue }
    var title: String {
        switch self {
        case .original: return "ORIGINAL"
        case .starfield: return "ESTRELLAS"
        }
    }
    var videoName: String? {
        self == .starfield ? "DRTBackdropEstrellas" : nil
    }
}

final class DRTLoopingBackdropUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    private var videoName: String?
    private var queuePlayer: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var shouldPlay = false

    func configure(videoName newName: String, isPlaying: Bool) {
        if videoName != newName {
            stop()
            videoName = newName
            // El video Estrellas de 3106 vive en Assets.xcassets como NSDataAsset.
            let url: URL
            if let bundled = Bundle.main.url(forResource: newName, withExtension: "mp4") {
                url = bundled
            } else if let video = NSDataAsset(name: newName)?.data {
                let cached = FileManager.default.temporaryDirectory
                    .appendingPathComponent(newName + ".mp4")
                if !FileManager.default.fileExists(atPath: cached.path) {
                    try? video.write(to: cached, options: .atomic)
                }
                guard FileManager.default.fileExists(atPath: cached.path) else { return }
                url = cached
            } else {
                return
            }
            let queue = AVQueuePlayer()
            queue.isMuted = true
            queue.actionAtItemEnd = .none
            queue.preventsDisplaySleepDuringVideoPlayback = false
            let loop = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: url))
            let playerLayer = layer as? AVPlayerLayer
            playerLayer?.videoGravity = .resizeAspectFill
            playerLayer?.player = queue
            queuePlayer = queue
            looper = loop
        }
        shouldPlay = isPlaying
        syncPlayback()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        syncPlayback()
    }

    private func syncPlayback() {
        if shouldPlay && window != nil {
            queuePlayer?.play()
        } else {
            queuePlayer?.pause()
        }
    }

    func stop() {
        queuePlayer?.pause()
        (layer as? AVPlayerLayer)?.player = nil
        looper = nil
        queuePlayer = nil
        videoName = nil
    }
}

struct DRTLoopingBackdropView: UIViewRepresentable {
    let videoName: String
    let isPlaying: Bool

    func makeUIView(context: Context) -> DRTLoopingBackdropUIView {
        let view = DRTLoopingBackdropUIView()
        view.isUserInteractionEnabled = false
        view.configure(videoName: videoName, isPlaying: isPlaying)
        return view
    }

    func updateUIView(_ view: DRTLoopingBackdropUIView, context: Context) {
        view.configure(videoName: videoName, isPlaying: isPlaying)
    }

    static func dismantleUIView(_ view: DRTLoopingBackdropUIView, coordinator: ()) {
        view.stop()
    }
}


// Alok GLB import desactivado para iOS 27 beta por fallo nativo
// de SceneKit (EXC_BAD_ACCESS, KERN_INVALID_ADDRESS 0x10).
// El visor OBJ existente permanece disponible bajo demanda.
// El cargador rigged previo puede recuperarse del historial de Git.
/// Static Alok geometry is converted on Codemagic from the verified GLB.
//// SceneKit receives only OBJ, avoiding the crashing GLB importer on iOS 27 beta.
/// This is the REAL Alok base mesh, not the previous placeholder avatar.
/// Verified Alok OBJ plus a rotating neon podium. OBJ is generated at
/// build time; never import a GLB in the running iOS app.
private struct VMAlokModelView: UIViewRepresentable {
    let uid: String
    let clothingIDs: [String]
    var slotIDs: [String: String] = [:]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private static let turntableName = "vm-alok-turntable"
    private static let spinKey = "vm-alok-360-spin"

    func makeCoordinator() -> VMOutfit3DCoordinator {
        VMOutfit3DCoordinator()
    }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.backgroundColor = .clear
        view.isOpaque = false
        view.allowsCameraControl = false
        // El SCNView es solo visual: sin arrastre, paneo ni gestos de cámara.
        view.isUserInteractionEnabled = false
        view.autoenablesDefaultLighting = false
        view.antialiasingMode = .multisampling2X
        view.preferredFramesPerSecond = 30

        let scene = SCNScene()
        scene.background.contents = UIColor.clear

        // Alok and the platform share ONE pivot. Rotating the turntable
        // rotates the avatar a full 360 degrees without orbiting the camera.
        let turntable = SCNNode()
        turntable.name = Self.turntableName
        turntable.position = SCNVector3Zero // fijo: solo gira sobre Y
        scene.rootNode.addChildNode(turntable)

        let platformBase = SCNCylinder(radius: 1.48, height: 0.19)
        let baseMaterial = SCNMaterial()
        baseMaterial.lightingModel = .physicallyBased
        baseMaterial.diffuse.contents = UIColor(red: 0.08, green: 0.055, blue: 0.16, alpha: 1)
        baseMaterial.metalness.contents = 0.88
        baseMaterial.roughness.contents = 0.28
        platformBase.materials = [baseMaterial]
        let pedestal = SCNNode(geometry: platformBase)
        pedestal.name = "vm-rotating-pedestal"
        pedestal.position = SCNVector3(0, -1.63, 0)
        turntable.addChildNode(pedestal)

        let topDisc = SCNCylinder(radius: 1.37, height: 0.035)
        let topMaterial = SCNMaterial()
        topMaterial.lightingModel = .physicallyBased
        topMaterial.diffuse.contents = UIColor(red: 0.11, green: 0.09, blue: 0.21, alpha: 1)
        topMaterial.metalness.contents = 0.76
        topMaterial.roughness.contents = 0.32
        topDisc.materials = [topMaterial]
        let topNode = SCNNode(geometry: topDisc)
        topNode.position = SCNVector3(0, -1.514, 0)
        turntable.addChildNode(topNode)

        let purpleRing = SCNTorus(ringRadius: 1.43, pipeRadius: 0.035)
        let purple = SCNMaterial()
        purple.lightingModel = .constant
        purple.diffuse.contents = UIColor(red: 0.66, green: 0.12, blue: 1, alpha: 1)
        purple.emission.contents = UIColor(red: 0.56, green: 0.12, blue: 1, alpha: 1)
        purpleRing.materials = [purple]
        let purpleNode = SCNNode(geometry: purpleRing)
        purpleNode.name = "vm-neon-purple-rim"
        purpleNode.position = SCNVector3(0, -1.55, 0)
        turntable.addChildNode(purpleNode)

        let goldRing = SCNTorus(ringRadius: 1.23, pipeRadius: 0.024)
        let gold = SCNMaterial()
        gold.lightingModel = .constant
        gold.diffuse.contents = UIColor(red: 1, green: 0.74, blue: 0.18, alpha: 1)
        gold.emission.contents = UIColor(red: 1, green: 0.58, blue: 0.09, alpha: 1)
        goldRing.materials = [gold]
        let goldNode = SCNNode(geometry: goldRing)
        goldNode.name = "vm-neon-gold-rim"
        goldNode.position = SCNVector3(0, -1.49, 0)
        turntable.addChildNode(goldNode)

        // Segmented gold markers make the 360-degree rotation visible even
        // when the circular silhouette of the podium looks unchanged.
        for index in 0..<12 {
            let markerGeometry = SCNBox(width: 0.14, height: 0.022,
                                        length: 0.08, chamferRadius: 0.018)
            markerGeometry.materials = [gold]
            let marker = SCNNode(geometry: markerGeometry)
            let angle = Double(index) * 2 * Double.pi / 12
            marker.position = SCNVector3(Float(cos(angle) * 1.33), -1.486,
                                         Float(sin(angle) * 1.33))
            marker.eulerAngles.y = Float(-angle)
            turntable.addChildNode(marker)
        }

        // Only insert a genuine Alok mesh. A missing OBJ must never silently
        // display the older, unrelated placeholder character.
        if let url = Bundle.main.url(forResource: "Alok",
                                     withExtension: "obj",
                                     subdirectory: "AlokModel"),
           let imported = try? SCNScene(url: url, options: nil),
           !imported.rootNode.childNodes.isEmpty {
            let character = SCNNode()
            character.name = "vm-alok-base"
            for node in Array(imported.rootNode.childNodes) {
                node.removeFromParentNode()
                character.addChildNode(node)
            }

            var lo = SCNVector3(Float.greatestFiniteMagnitude,
                                Float.greatestFiniteMagnitude,
                                Float.greatestFiniteMagnitude)
            var hi = SCNVector3(-Float.greatestFiniteMagnitude,
                                -Float.greatestFiniteMagnitude,
                                -Float.greatestFiniteMagnitude)
            var found = false
            character.enumerateChildNodes { node, _ in
                guard node.geometry != nil else { return }
                let bounds = node.boundingBox
                for x in [bounds.min.x, bounds.max.x] {
                    for y in [bounds.min.y, bounds.max.y] {
                        for z in [bounds.min.z, bounds.max.z] {
                            let p = node.convertPosition(SCNVector3(x, y, z), to: character)
                            guard p.x.isFinite, p.y.isFinite, p.z.isFinite else { continue }
                            lo.x = min(lo.x, p.x)
                            lo.y = min(lo.y, p.y)
                            lo.z = min(lo.z, p.z)
                            hi.x = max(hi.x, p.x)
                            hi.y = max(hi.y, p.y)
                            hi.z = max(hi.z, p.z)
                            found = true
                        }
                    }
                }
            }
            if found {
                let span = max(hi.x - lo.x, max(hi.y - lo.y, hi.z - lo.z))
                if span.isFinite && span > 0 && span < 100_000 {
                    let scale = Float(3.0) / span
                    character.scale = SCNVector3(scale, scale, scale)
                    character.pivot = SCNMatrix4MakeTranslation(
                        (lo.x + hi.x) / 2,
                        (lo.y + hi.y) / 2,
                        (lo.z + hi.z) / 2)

                    // Alok's GLB was converted to OBJ with its long body axis
                    // pointing sideways (as observed on-device). SceneKit is
                    // Y-up, so stand the actual mesh upright BEFORE the
                    // podium's independent 360-degree Y-axis turntable spins.
                    let width = hi.x - lo.x
                    let height = hi.y - lo.y
                    let depth = hi.z - lo.z
                    if width > height * 1.20 && width > depth {
                        // In the current model the head points to +X:
                        // +90 degrees about Z places the head above the feet.
                        character.eulerAngles.z = Float.pi / 2
                    } else if depth > height * 1.20 && depth > width {
                        character.eulerAngles.x = -Float.pi / 2
                    }
                }
                turntable.addChildNode(character)
            }
        }

        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 38
        camera.camera?.zNear = 0.1
        camera.camera?.zFar = 80
        camera.position = SCNVector3(0, 0.3, 5.8)
        camera.look(at: SCNVector3(0, -0.04, 0))
        scene.rootNode.addChildNode(camera)

        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .omni
        keyLight.light?.intensity = 950
        keyLight.light?.color = UIColor(red: 1, green: 0.91, blue: 0.70, alpha: 1)
        keyLight.position = SCNVector3(2.5, 3.7, 4.6)
        scene.rootNode.addChildNode(keyLight)

        let rimLight = SCNNode()
        rimLight.light = SCNLight()
        rimLight.light?.type = .omni
        rimLight.light?.intensity = 620
        rimLight.light?.color = UIColor(red: 0.68, green: 0.28, blue: 1, alpha: 1)
        rimLight.position = SCNVector3(-2.6, 1.2, -2.3)
        scene.rootNode.addChildNode(rimLight)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 250
        ambient.light?.color = UIColor.white
        scene.rootNode.addChildNode(ambient)

        view.scene = scene
        view.pointOfView = camera
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        // Suspend animation for Reduce Motion and while the app is inactive.
        // The 360° rotation uses a SceneKit action, not a new view every frame.
        guard let turntable = view.scene?.rootNode.childNode(
            withName: Self.turntableName, recursively: false) else { return }
        let animate = !reduceMotion && scenePhase == .active
        if animate {
            if turntable.action(forKey: Self.spinKey) == nil {
                let spin = SCNAction.rotateBy(x: 0, y: CGFloat.pi * 2,
                                              z: 0, duration: 12)
                spin.timingMode = .linear
                turntable.runAction(.repeatForever(spin), forKey: Self.spinKey)
            }
        } else {
            turntable.removeAction(forKey: Self.spinKey)
        }
        view.isPlaying = animate

        // UID results identify clothing ITEM IDs only. Until compatible
        // garment meshes are available, do not fake an outfit on the avatar.
        VMOutfitSceneRenderer.update(
            view, coordinator: context.coordinator, uid: uid,
            clothingIDs: clothingIDs, explicitSlots: slotIDs)
    }
}

private struct DRTExternalPanel: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("lucio.backdrop.choice.v2") private var selectedBackdrop = DRTAvatarBackdrop.starfield.rawValue
    @EnvironmentObject private var appState: AppState
    @StateObject private var announcer = DRTAudioAnnouncer.shared
    @State private var activeTargets: Set<Target> = []
    @State private var antennaMenuTarget: Target?
    @State private var patchBusy = false
    @State private var patchDiagnostic: String?
    @State private var showingHologramWeapons = false
    @State private var showingDiagnostics = false
    @State private var showingLucioInfo = false
    @State private var showingOfflineWorkshop = false
    @State private var showingLogs = false
    @State private var showingLegacyTools = false
    @State private var characterFacingFrame = 0
    @State private var characterDragStartFrame = 0
    @State private var activeHologram: DRTHologramChoice?
    @State private var weaponIndex = 0
    @State private var activationBoltName = ""
    @State private var activationBoltCount = 0

    // La pantalla reúne las tres familias de parches; el servicio original
    // sigue decidiendo qué recurso aplica y confirma el estado real.
    private let lucioViolet = Color(red: 0.68, green: 0.10, blue: 1.0)
    private let lucioDeepViolet = Color(red: 0.36, green: 0.015, blue: 0.58)

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Group {
                    if selectedBackdrop == DRTAvatarBackdrop.starfield.rawValue,
                       NSDataAsset(name: "DRTBackdropEstrellas") != nil {
                        DRTLoopingBackdropView(
                            videoName: "DRTBackdropEstrellas",
                            isPlaying: scenePhase == .active
                        )
                        
                    } else {
                        // El fondo original conserva la estética X TERMINIO IOS:
                        // universo violeta de alta definición y paneles negros nativos.
                        Image("XterminioPurpleOriginal")
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .saturation(1.35)
                .contrast(1.18)
                .clipped()
                .ignoresSafeArea()
                .overlay(Color.black.opacity(0.23).ignoresSafeArea())
                .allowsHitTesting(false)

                lucioAtmosphere
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 13) {
                        lucioHeader
                        VMWardrobePanel()
                        aimbotsSection
                        weaponsSection
                        hologramsSection

                        if let patchDiagnostic {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("No se pudo completar la operación", systemImage: "exclamationmark.triangle.fill")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.orange)
                                Text(patchDiagnostic)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.white)
                                    .fixedSize(horizontal: false, vertical: true)
                                Button("Copiar diagnóstico") {
                                    UIPasteboard.general.string = patchDiagnostic
                                }
                                .font(.system(size: 12, weight: .bold))
                                .tint(lucioViolet)
                            }
                            .padding(15)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.black.opacity(0.92), in: RoundedRectangle(cornerRadius: 18))
                            .overlay(RoundedRectangle(cornerRadius: 18)
                                .stroke(.orange.opacity(0.7), lineWidth: 1))
                        }
                    }
                    .padding(.horizontal, 13)
                    .padding(.top, 10)
                    .padding(.bottom, 20)
                    .frame(maxWidth: 540)
                    .frame(maxWidth: .infinity)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    lucioNavigation
                        .padding(.horizontal, 10)
                        .padding(.top, 5)
                        .padding(.bottom, 4)
                        .background(.black.opacity(0.84))
                }
            }
            .background(.black)
        }
        .preferredColorScheme(.dark)
        .confirmationDialog(
            "SELECCIONAR MODO",
            isPresented: Binding(
                get: { antennaMenuTarget != nil },
                set: { if !$0 { antennaMenuTarget = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("SIN ANTENA") {
                if let target = antennaMenuTarget {
                    antennaMenuTarget = nil
                    togglePatch(target, useAntenna: false)
                }
            }
            Button("CON ANTENA") {
                if let target = antennaMenuTarget {
                    antennaMenuTarget = nil
                    togglePatch(target, useAntenna: true)
                }
            }
            Button("CANCELAR", role: .cancel) { antennaMenuTarget = nil }
        } message: {
            Text("Selecciona la versión de \(antennaMenuTarget?.rawValue ?? "la opción"). Solo se activa una por grupo.")
        }
        .onAppear {
            refreshPatchSelections()
            Task.detached(priority: .utility) {
                do {
                    try DRTBundledPatchService.ensureInstalled(in: .avatar)
                    try DRTBundledPatchService.ensureInstalled(in: .hologram)
                }
                catch { /* Se informará el error cuando se seleccione una opción. */ }
                await MainActor.run { if !patchBusy { refreshPatchSelections() } }
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active && !patchBusy { refreshPatchSelections() }
        }
        .sheet(isPresented: $showingDiagnostics) {
            SettingsView()
                .environmentObject(appState)
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingOfflineWorkshop) {
            DRTOfflineWorkshopView()
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingLogs) {
            LogView()
                .presentationDragIndicator(.visible)
        }
        .fullScreenCover(isPresented: $showingLegacyTools) {
            ZStack(alignment: .topTrailing) {
                ContentView()
                Button { showingLegacyTools = false } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 29))
                        .foregroundStyle(.white)
                        .padding(16)
                }
                .accessibilityLabel("Cerrar herramientas 3105")
            }
            .preferredColorScheme(.dark)
        }
        .alert("VM EXTERNAL", isPresented: $showingLucioInfo) {
            Button("Cerrar", role: .cancel) {}
        } message: {
            Text("VM EXTERNAL 3105. Solo se confirma una opción cuando la operación finaliza. iOS: \(AppInfo.osVersion).")
        }
    }

    // Fondo de galaxia: partículas y destellos de bajo coste, sin temporizadores
    // ni imágenes repetidas en las tarjetas.
    private var lucioAtmosphere: some View {
        GeometryReader { geometry in
            let w = geometry.size.width
            let h = geometry.size.height
            ZStack {
                Circle()
                    .fill(RadialGradient(
                        colors: [lucioViolet.opacity(0.48), .purple.opacity(0.15), .clear],
                        center: .center, startRadius: 0, endRadius: 225))
                    .frame(width: w * 1.25, height: w * 1.25)
                    .position(x: w * 0.84, y: h * 0.33)

                Circle()
                    .fill(RadialGradient(
                        colors: [lucioDeepViolet.opacity(0.34), lucioViolet.opacity(0.12), .clear],
                        center: .center, startRadius: 0, endRadius: 200))
                    .frame(width: w * 1.12, height: w * 1.12)
                    .position(x: w * 0.08, y: h * 0.77)

                Canvas { context, size in
                    for i in 0..<96 {
                        let x = CGFloat((i * 173 + 31) % 997) / 997 * size.width
                        let y = CGFloat((i * 227 + 71) % 991) / 991 * size.height
                        let large = i % 13 == 0
                        let radius: CGFloat = large ? 2.4 : (i % 4 == 0 ? 1.5 : 0.65)
                        let dot = Path(ellipseIn: CGRect(
                            x: x - radius, y: y - radius,
                            width: radius * 2, height: radius * 2))
                        context.fill(dot, with: .color(.white.opacity(large ? 0.97 : 0.72)))
                        if large {
                            var sparkle = Path()
                            sparkle.move(to: CGPoint(x: x - 9, y: y))
                            sparkle.addLine(to: CGPoint(x: x + 9, y: y))
                            sparkle.move(to: CGPoint(x: x, y: y - 9))
                            sparkle.addLine(to: CGPoint(x: x, y: y + 9))
                            context.stroke(sparkle, with: .color(lucioViolet.opacity(0.90)),
                                           lineWidth: 1.1)
                        }
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private var lucioHeader: some View {
        HStack(alignment: .center, spacing: 10) {
            Button { showingDiagnostics = true } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 23, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 15))
                    .overlay(RoundedRectangle(cornerRadius: 15)
                        .stroke(lucioViolet, lineWidth: 1.7))
                    .shadow(color: lucioViolet.opacity(0.95), radius: 10)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Ajustes")

            Spacer(minLength: 0)
            VStack(spacing: 0) {
                Image(systemName: "bolt.shield.fill")
                    .font(.system(size: 29, weight: .black))
                    .foregroundStyle(VMStoreTheme.goldGradient)
                    .frame(width: 33, height: 33)
                    .shadow(color: lucioViolet, radius: 12)
                Text("VM")
                    .font(.system(size: 28, weight: .black, design: .serif))
                    .tracking(1.2)
                Text("EXTERNAL")
                    .font(.system(size: 30, weight: .black, design: .serif))
                    .tracking(0.8)
                    .padding(.top, -9)
                Text("Tu mejor opción")
                    .font(.system(size: 16, weight: .semibold, design: .serif))
                    .italic()
                    .padding(.top, -4)
            }
            .minimumScaleFactor(0.7)
            .lineLimit(1)
            .foregroundStyle(LinearGradient(
                colors: [.white, Color(red: 0.85, green: 0.62, blue: 1.0), lucioViolet],
                startPoint: .top, endPoint: .bottom
            ))
            .shadow(color: lucioViolet, radius: 17)
            .shadow(color: lucioViolet.opacity(0.85), radius: 26)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)

            HStack(spacing: 4) {
                Circle().fill(Color.green).frame(width: 8, height: 8)
                VStack(spacing: 0) {
                    Text("ON").font(.system(size: 12, weight: .heavy))
                    Text("v1.0").font(.system(size: 9, weight: .bold))
                }
            }
            .foregroundStyle(.green)
            .frame(width: 53, height: 46)
            .background(.black.opacity(0.74), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14)
                .stroke(lucioViolet.opacity(0.85), lineWidth: 1.4))
            .accessibilityLabel("Interfaz abierta")
        }
        .frame(height: 110)
        .overlay(alignment: .bottom) {
            Capsule()
                .fill(LinearGradient(colors: [.clear, lucioViolet, .white, lucioViolet, .clear],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(height: 2)
                .shadow(color: lucioViolet, radius: 12)
        }
    }

    private func lucioCard<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .background {
                RoundedRectangle(cornerRadius: 23, style: .continuous)
                    .fill(LinearGradient(
                        colors: [
                            Color(red: 0.014, green: 0.006, blue: 0.026),
                            .black,
                            Color(red: 0.009, green: 0.003, blue: 0.018),
                            .black
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                    .overlay {
                        RoundedRectangle(cornerRadius: 23)
                            .fill(LinearGradient(
                                colors: [.white.opacity(0.075), .clear, .clear],
                                startPoint: .top,
                                endPoint: .bottom))
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 23)
                    .stroke(lucioViolet.opacity(0.98), lineWidth: 7)
                    .blur(radius: 9)
                    .allowsHitTesting(false)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 23)
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color(red: 0.76, green: 0.28, blue: 1.0),
                                Color(red: 0.87, green: 0.46, blue: 1.0),
                                lucioViolet,
                                Color(red: 0.36, green: 0.04, blue: 0.68)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 2.2
                    )
                    .allowsHitTesting(false)
            }
            .shadow(color: lucioViolet.opacity(1.0), radius: 22)
            .shadow(color: lucioDeepViolet.opacity(0.68), radius: 34)
    }

    private func lucioSectionTitle(
        _ title: String, subtitle: String, symbol: String
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .heavy))
                .foregroundStyle(lucioViolet)
                .shadow(color: lucioViolet, radius: 10)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 17, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.83))
            }
            Spacer()
            Image(systemName: "chevron.right.2")
                .font(.system(size: 20, weight: .heavy))
                .foregroundStyle(lucioViolet)
                .shadow(color: lucioViolet, radius: 8)
        }
        .padding(.horizontal, 13)
        .padding(.top, 12)
    }

    private var aimbotsSection: some View {
        lucioCard {
            VStack(spacing: 0) {
                lucioSectionTitle("AIMBOTS", subtitle: "Precisión y controles del personaje",
                                  symbol: "scope")
                GeometryReader { proxy in
                    let w = proxy.size.width
                    let h = proxy.size.height
                    let buttonWidth = min(w * 0.40, 175)
                    let headY = h * 0.30
                    let neckY = h * 0.43
                    let chestY = h * 0.59

                    ZStack {
                        Circle()
                            .fill(RadialGradient(
                                colors: [lucioViolet.opacity(0.15), .black.opacity(0.02), .clear],
                                center: .center, startRadius: 0, endRadius: 180))
                            .frame(width: w * 0.85, height: h * 0.83)
                            .position(x: w * 0.50, y: h * 0.48)
                            .allowsHitTesting(false)

                        VMAlokModelView(uid: "", clothingIDs: [])
                            .frame(width: w * 0.62, height: h * 0.69)
                            .position(x: w * 0.50, y: h * 0.48)
                            .shadow(color: lucioViolet.opacity(0.55), radius: 12)
                            .accessibilityLabel("Modelo 3D giratorio de VM EXTERNAL")
                            .accessibilityHint("Arrastra el personaje para girarlo a los lados")

                        lucioBeam(
                            from: CGPoint(x: w - buttonWidth - 8, y: headY),
                            to: CGPoint(x: w * 0.49, y: h * 0.28),
                            active: activeTargets.contains(.head)
                        )
                        lucioBeam(
                            from: CGPoint(x: buttonWidth + 8, y: neckY),
                            to: CGPoint(x: w * 0.49, y: h * 0.38),
                            active: activeTargets.contains(.neck)
                        )
                        lucioBeam(
                            from: CGPoint(x: w - buttonWidth - 8, y: chestY),
                            to: CGPoint(x: w * 0.51, y: h * 0.50),
                            active: activeTargets.contains(.chest)
                        )

                        lucioTargetButton(.head, width: buttonWidth)
                            .position(x: w - buttonWidth / 2 - 6, y: headY)
                        lucioTargetButton(.neck, width: buttonWidth)
                            .position(x: buttonWidth / 2 + 6, y: neckY)
                        lucioTargetButton(.chest, width: buttonWidth)
                            .position(x: w - buttonWidth / 2 - 6, y: chestY)

                        HStack(spacing: 12) {
                            lucioTargetButton(.magic, width: (w - 35) / 2)
                            lucioTargetButton(.drag, width: (w - 35) / 2)
                        }
                        .position(x: w / 2, y: h * 0.87)
                    }
                    .frame(width: w, height: h)
                }
                .frame(height: 460)
            }
            .padding(.bottom, 10)
        }
    }

    private func lucioBeam(from start: CGPoint, to end: CGPoint, active: Bool) -> some View {
        ZStack {
            Path { path in
                path.move(to: start)
                path.addLine(to: end)
            }
            .stroke(lucioViolet.opacity(active ? 1.0 : 0.86),
                    style: StrokeStyle(lineWidth: active ? 7 : 4, lineCap: .round))
            .blur(radius: active ? 7 : 5)

            Path { path in
                path.move(to: start)
                path.addLine(to: end)
            }
            .stroke(LinearGradient(
                colors: [lucioViolet, .white.opacity(0.98), lucioDeepViolet],
                startPoint: .leading, endPoint: .trailing),
                style: StrokeStyle(lineWidth: active ? 2.6 : 1.5, lineCap: .round))

            Circle()
                .stroke(lucioViolet, lineWidth: 2)
                .frame(width: 15, height: 15)
                .shadow(color: lucioViolet, radius: 6)
                .position(end)
        }
        .allowsHitTesting(false)
    }

    private func lucioTargetButton(_ target: Target, width: CGFloat) -> some View {
        let active = activeTargets.contains(target)
        return Button { pressTarget(target) } label: {
            HStack(spacing: 8) {
                Image(systemName: target == .magic ? "bolt.fill" :
                        (target == .head ? "scope" :
                         (target == .neck ? "scope" :
                          (target == .chest ? "shield.fill" : "hand.draw.fill"))))
                    .font(.system(size: 17, weight: .black))
                    .foregroundStyle(active ? .green : .white)
                    .frame(width: 24)
                Text(target == .magic ? "BALAS MÁGICAS" : target.rawValue.uppercased())
                    .font(.system(size: 12, weight: .black, design: .rounded))
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                Circle()
                    .fill(active ? .green : .white.opacity(0.55))
                    .frame(width: 7, height: 7)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(width: width, height: 58)
            .background {
                RoundedRectangle(cornerRadius: 16)
                    .fill(LinearGradient(colors: [
                        .black, Color(red: 0.065, green: 0.012, blue: 0.105), .black
                    ], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay(RoundedRectangle(cornerRadius: 16)
                .stroke(active ? .green : lucioViolet, lineWidth: active ? 2.3 : 1.8))
            .shadow(color: (active ? Color.green : lucioViolet).opacity(0.88), radius: 12)
        }
        .buttonStyle(.plain)
        .overlay { VMActivationLightning(trigger: activationBoltName == target.rawValue ? activationBoltCount : 0) }
        .disabled(patchBusy)
        .accessibilityValue(active ? "Activado" : "Desactivado")
    }

    private var weaponsSection: some View {
        let all = DRTHologramChoice.allCases
        let choice = all[min(max(weaponIndex, 0), all.count - 1)]
        let active = activeHologram == choice
        return lucioCard {
            VStack(spacing: 10) {
                lucioSectionTitle("ARMAS", subtitle: "Fotos de los seis efectos",
                                  symbol: "scope")
                HStack(spacing: 7) {
                    Button {
                        weaponIndex = (weaponIndex + all.count - 1) % all.count
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 23, weight: .black))
                            .frame(width: 39, height: 46)
                            .foregroundStyle(.black)
                            .background(lucioViolet, in: Circle())
                    }
                    .accessibilityLabel("Arma anterior")

                    lucioWeaponPreview(choice)
                        .frame(height: 166)
                        .frame(maxWidth: .infinity)
                        .overlay(RoundedRectangle(cornerRadius: 14)
                            .stroke(lucioViolet, lineWidth: 1.8))
                        .shadow(color: lucioViolet.opacity(0.85), radius: 14)

                    Button {
                        weaponIndex = (weaponIndex + 1) % all.count
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 23, weight: .black))
                            .frame(width: 39, height: 46)
                            .foregroundStyle(.black)
                            .background(lucioViolet, in: Circle())
                    }
                    .accessibilityLabel("Arma siguiente")
                }
                .padding(.horizontal, 9)

                Text(choice.rawValue)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.vertical, 2)

                Button {
                    toggleLucioSlot(choice.slot, title: choice.rawValue)
                } label: {
                    Label(active ? "DESACTIVAR EFECTO" : "SELECCIONAR EFECTO",
                          systemImage: active ? "checkmark.circle.fill" : "sparkles")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 45)
                        .background(Color(red: 0.10, green: 0.01, blue: 0.16),
                                    in: Capsule())
                        .overlay(Capsule().stroke(lucioViolet.opacity(0.75), lineWidth: 1.3))
                }
                .buttonStyle(.plain)
                .overlay { VMActivationLightning(trigger: activationBoltName == choice.rawValue ? activationBoltCount : 0) }
                .disabled(patchBusy)
                .padding(.horizontal, 16)
                .padding(.bottom, 15)
            }
        }
    }

    private func lucioWeaponPreview(_ choice: DRTHologramChoice) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [.black,
                                 Color(red: 0.020, green: 0.003, blue: 0.035),
                                 .black],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                )
                .overlay(RoundedRectangle(cornerRadius: 14)
                    .stroke(lucioViolet.opacity(0.38), lineWidth: 1))

            Image(choice.previewAssetName)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .saturation(1.62)
                .contrast(1.20)
                .shadow(color: lucioHologramTint(choice).opacity(0.56), radius: 13)
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
        }
        .accessibilityLabel("Vista previa real del diseño \(choice.rawValue)")
    }

    private func lucioHologramTint(_ choice: DRTHologramChoice) -> Color {
        switch choice {
        case .neblusa: return Color(red: 0.69, green: 0.13, blue: 1.0)
        case .tocino: return Color(red: 0.78, green: 0.17, blue: 1.0)
        case .cuadros: return Color(red: 0.66, green: 0.11, blue: 1.0)
        case .morado: return Color(red: 0.72, green: 0.14, blue: 1.0)
        case .celeste: return Color(red: 0.13, green: 0.82, blue: 1.0)
        case .pablo: return Color(red: 0.82, green: 0.18, blue: 0.95)
        }
    }

    private var hologramsSection: some View {
        lucioCard {
            VStack(alignment: .leading, spacing: 8) {
                lucioSectionTitle("HOLOGRAMAS", subtitle: "Toca para activar o restaurar",
                                  symbol: "person.3.fill")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(DRTHologramChoice.allCases, id: \.self) { choice in
                            lucioHologramButton(choice)
                        }
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 5)
                }
                .padding(.bottom, 10)
            }
        }
    }

    private func lucioHologramButton(_ choice: DRTHologramChoice) -> some View {
        let selected = activeHologram == choice
        let tint = lucioHologramTint(choice)
        return Button {
            toggleLucioSlot(choice.slot, title: choice.rawValue)
        } label: {
            VStack(spacing: 5) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.black)
                    Image(choice.previewAssetName)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .saturation(1.55)
                        .contrast(1.18)
                        .shadow(color: tint.opacity(0.55), radius: 8)
                        .padding(4)
                }
                .frame(height: 88)
                Text(choice.rawValue)
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.72)
                    .frame(width: 139, height: 30)
                    .multilineTextAlignment(.center)
                HStack(spacing: 4) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "power")
                    Text(selected ? "ACTIVO" : "ELEGIR")
                }
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(selected ? .green : tint)
            }
            .padding(7)
            .frame(width: 166, height: 168)
            .background(.black, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16)
                .stroke(lucioViolet, lineWidth: selected ? 2.5 : 1.9))
            .shadow(color: lucioViolet.opacity(0.96), radius: 15)
        }
        .buttonStyle(.plain)
        .overlay { VMActivationLightning(trigger: activationBoltName == choice.rawValue ? activationBoltCount : 0) }
        .disabled(patchBusy)
        .accessibilityValue(selected ? "Activado. Toca para desactivar" : "Desactivado. Toca para activar")
    }

    private var lucioNavigation: some View {
        HStack(spacing: 0) {
            lucioNavButton("Inicio", icon: "house.fill", active: true) {}
            Menu {
                ForEach(DRTAvatarBackdrop.allCases) { backdrop in
                    Button {
                        selectedBackdrop = backdrop.rawValue
                    } label: {
                        Label(backdrop.title,
                              systemImage: selectedBackdrop == backdrop.rawValue
                                  ? "checkmark.circle.fill" : "play.rectangle")
                    }
                }
                Divider()
                Button { showingLegacyTools = true } label: {
                    Label("Herramientas originales 3105", systemImage: "folder.fill")
                }
                Button { showingOfflineWorkshop = true } label: {
                    Label("Modo archivos 3105", systemImage: "doc.on.doc")
                }
                Button { showingLogs = true } label: {
                    Label("Registro técnico", systemImage: "text.book.closed.fill")
                }
            } label: {
                lucioNavLabel("Extras", icon: "star.fill", active: false)
            }
            .frame(maxWidth: .infinity)
            lucioNavButton("Info", icon: "chart.bar.fill", active: false) {
                showingLucioInfo = true
            }
            lucioNavButton("Cuenta", icon: "person.crop.circle", active: false) {
                showingDiagnostics = true
            }
            lucioNavButton("Soporte", icon: "headphones", active: false) {
                showingDiagnostics = true
            }
        }
        .frame(height: 56)
        .background {
            RoundedRectangle(cornerRadius: 19)
                .fill(LinearGradient(colors: [
                    .black.opacity(0.98),
                    Color(red: 0.056, green: 0.009, blue: 0.11),
                    .black.opacity(0.98)
                ], startPoint: .top, endPoint: .bottom))
        }
        .overlay(RoundedRectangle(cornerRadius: 19)
            .stroke(lucioViolet.opacity(0.68), lineWidth: 5)
            .blur(radius: 7))
        .overlay(RoundedRectangle(cornerRadius: 19)
            .stroke(LinearGradient(colors: [lucioViolet, .white, lucioViolet],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1.9))
        .shadow(color: lucioViolet.opacity(0.88), radius: 17)
    }

    private func lucioNavButton(
        _ title: String, icon: String, active: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            lucioNavLabel(title, icon: icon, active: active)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }

    private func lucioNavLabel(_ title: String, icon: String, active: Bool) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 21, weight: .bold))
            Text(title)
                .font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(active ? .white : .white.opacity(0.76))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background {
            if active {
                RoundedRectangle(cornerRadius: 15)
                    .fill(LinearGradient(colors: [
                        lucioViolet.opacity(0.70), lucioDeepViolet.opacity(0.45),
                        lucioViolet.opacity(0.35)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(RoundedRectangle(cornerRadius: 15)
                        .stroke(lucioViolet.opacity(0.95), lineWidth: 1.3))
            }
        }
        .shadow(color: active ? lucioViolet : .clear, radius: active ? 13 : 0)
    }

    private func refreshPatchSelections() {
        let avatar = DRTBundledPatchService.confirmedActiveSlot(in: .avatar)
        let hologram = DRTBundledPatchService.confirmedActiveSlot(in: .hologram)
        if let avatar, let target = visibleTarget(for: avatar) {
            activeTargets = [target]
        } else {
            activeTargets = []
        }
        activeHologram = DRTHologramChoice.allCases.first { $0.slot == hologram }
        if let activeHologram,
           let index = DRTHologramChoice.allCases.firstIndex(of: activeHologram) {
            weaponIndex = index
        }
    }

    private func toggleLucioSlot(_ slot: DRTBundledPatchSlot, title: String) {
        guard !patchBusy else { return }
        patchBusy = true
        patchDiagnostic = nil
        UISelectionFeedbackGenerator().selectionChanged()
        Task.detached(priority: .userInitiated) {
            do {
                let enabled = try DRTBundledPatchService.toggle(slot)
                await MainActor.run {
                    refreshPatchSelections()
                    patchBusy = false
                    activationBoltName = title
                    activationBoltCount += 1
                    announcer.announce("\(title) \(enabled ? "ACTIVADO" : "DESACTIVADO")")
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            } catch {
                let explanation = Self.patchFailureDescription(error)
                await MainActor.run {
                    refreshPatchSelections()
                    patchBusy = false
                    patchDiagnostic = explanation
                    announcer.announce("No se pudo cambiar \(title). Revisa el diagnóstico")
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
            }
        }
    }

    private var patchAccessDescription: String {
        if appState.kernelExploitRunning { return "PREPARÁNDOSE" }
        switch appState.exploitStatus {
        case .notStarted: return "NO INICIADO"
        case .success: return "LISTO"
        case .failed: return "FALLÓ LA PREPARACIÓN"
        case .unsupported:
            let version = AppInfo.versionTuple
            if ExploitSupportPolicy.isIOS27PublicTestVersion(
                major: version.major, minor: version.minor, patch: version.patch
            ) {
                return "iOS \(AppInfo.osVersion) · ACCESO NO VERIFICADO"
            }
            return "ACCESO NO VERIFICADO"
        }
    }

    nonisolated fileprivate static func patchFailureDescription(_ error: Error) -> String {
        if let patchError = error as? DRTBundledPatchError {
            switch patchError {
            case .missingFile: return "Falta un recurso protegido del parche en esta IPA."
            case .unexpectedContents: return "El archivo .3105 no coincide con el esperado."
            case .changedTarget: return "El archivo del juego cambió desde la última aplicación."
            case .targetMissing: return "No se encontró el archivo real del juego en la ruta esperada. No se aplicó ningún cambio; revisa la versión y los permisos de acceso."
            }
        }
        if let packageError = error as? PatchPackageError {
            switch packageError {
            case .targetAppUnavailable:
                if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
                    return "iOS 27: no se pudo abrir el contenedor de Free Fire. VM EXTERNAL no tiene verificado el acceso a archivos de otras aplicaciones. Revisa el registro MHA-C2; cambiar la lista de versiones no concede permisos."
                }
                return "No se pudo abrir el contenedor de Free Fire. Reconocer la versión de iOS no concede acceso a los archivos de otra app. Revisa el registro MHA-C2 y confirma que el juego esté instalado."
            case .unsafeTargetPath, .invalidProject:
                return "La ruta o el contenido del paquete no es válido."
            case .targetOccupied:
                return "Ya existe otro parche aplicado a este archivo."
            case .applyFailed:
                return "Falló la escritura del parche. Puede faltar permiso o haber cambiado la ruta."
            case .restoreFailed:
                return "Falló la restauración del archivo anterior."
            case .restoreTargetsChanged:
                return "El archivo original fue modificado después del parche."
            default:
                return packageError.localizedDescription
            }
        }
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain || nsError.domain == NSPOSIXErrorDomain {
            // Conservar el código de error sin mostrar rutas privadas del dispositivo.
            return "No se pudo completar la operación de archivos (\(nsError.domain), código \(nsError.code)). Revisa permisos, espacio libre y el diagnóstico de acceso."
        }
        return "No se pudo completar la operación. Comprueba la compatibilidad y vuelve a intentarlo."
    }

    private func arena(width w: CGFloat, height h: CGFloat) -> some View {
        let buttonWidth = min(159.0, max(116.0, w * 0.405))
        let extraWidth = min(164.0, max(132.0, w * 0.43))
        // Anclajes visuales de la fotografía frontal original.
        let headY = h * 0.36
        let neckY = h * 0.43
        let chestY = h * 0.54
        return ZStack {
            // El personaje conserva sus píxeles originales. Vision elimina
            // únicamente el fondo gris, sin reemplazarlo por otro personaje.
            DRTOriginalCharacterCutout()
                .frame(width: w * 1.38, height: h * 0.80)
                .position(x: w * 0.5, y: h * 0.52)

            beam(from: CGPoint(x: w - buttonWidth - 6, y: headY),
                 to: CGPoint(x: w * 0.50, y: h * 0.325), target: .head)
            beam(from: CGPoint(x: buttonWidth + 6, y: neckY),
                 to: CGPoint(x: w * 0.50, y: h * 0.385), target: .neck)
            beam(from: CGPoint(x: w - buttonWidth - 6, y: chestY),
                 to: CGPoint(x: w * 0.51, y: h * 0.465), target: .chest)

            targetButton(.head, width: buttonWidth)
                .position(x: w - buttonWidth / 2 - 7, y: headY)
            targetButton(.neck, width: buttonWidth)
                .position(x: buttonWidth / 2 + 7, y: neckY)
            targetButton(.chest, width: buttonWidth)
                .position(x: w - buttonWidth / 2 - 7, y: chestY)

            // Acciones adicionales en una fila compacta, separada del cuerpo
            // y de los tres puntos de selección del personaje.
            HStack(spacing: max(14, w * 0.055)) {
                extraModeButton(.magic, symbol: "bolt.fill", width: extraWidth)
                extraModeButton(.drag, symbol: "scope", width: extraWidth)
            }
            .position(x: w * 0.50, y: h * 0.85)

        }
        .frame(width: w, height: h)
        .clipped()
    }

    private func beam(from a: CGPoint, to b: CGPoint, target: Target) -> some View {
        let active = activeTargets.contains(target)
        let elbow = CGPoint(x: a.x > b.x ? a.x - 16 : a.x + 16, y: a.y)
        return ZStack {
            Path { p in
                p.move(to: a)
                p.addLine(to: elbow)
                p.addLine(to: b)
            }
            .stroke(Neon.red.opacity(active ? 0.80 : 0.42),
                    style: StrokeStyle(lineWidth: active ? 8 : 5, lineCap: .round, lineJoin: .round))
            .blur(radius: active ? 5 : 3)
            Path { p in
                p.move(to: a)
                p.addLine(to: elbow)
                p.addLine(to: b)
            }
            .stroke(LinearGradient(colors: [Neon.red.opacity(0.92), .white.opacity(active ? 1 : 0.72),
                                            Neon.red.opacity(0.95)],
                                   startPoint: .leading, endPoint: .trailing),
                    style: StrokeStyle(lineWidth: active ? 2.7 : 1.55,
                                       lineCap: .round, lineJoin: .round))
            .shadow(color: Neon.red, radius: active ? 7 : 4)
            Circle().stroke(Neon.red.opacity(active ? 0.95 : 0.70), lineWidth: 1.5)
                .frame(width: 15, height: 15)
                .position(b)
            Circle().fill(active ? .white : Neon.red)
                .frame(width: active ? 7 : 5, height: active ? 7 : 5)
                .shadow(color: Neon.red, radius: 5)
                .position(b)
        }
    }

    private func targetButton(_ target: Target, width: CGFloat) -> some View {
        let active = activeTargets.contains(target)
        return Button {
            pressTarget(target)
        } label: {
            HStack(spacing: 7) {
                Image(target.iconName)
                    .resizable().interpolation(.high).scaledToFit()
                    .frame(width: 32, height: 32)
                    .padding(2)
                    .background(.black.opacity(0.66), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .stroke(Neon.red.opacity(0.88), lineWidth: 1.4))
                    .shadow(color: Neon.red.opacity(active ? 0.9 : 0.43), radius: active ? 7 : 4)
                Text(target.rawValue)
                    .font(.system(size: 13, weight: .black, design: .monospaced))
                    .tracking(0.6).lineLimit(1).minimumScaleFactor(0.74)
                Spacer(minLength: 0)
                Circle().fill(active ? Neon.green : .white.opacity(0.76))
                    .frame(width: 7, height: 7)
                    .shadow(color: active ? Neon.green : Neon.red.opacity(0.34), radius: 7)
            }
            .foregroundStyle(.white)
            .padding(.leading, 7).padding(.trailing, 10)
            .frame(width: width, height: 58)
            .background(
                RoundedRectangle(cornerRadius: 17, style: .continuous).fill(LinearGradient(
                    colors: [.black.opacity(0.98),
                             Color(red: active ? 0.025 : 0.01, green: active ? 0.36 : 0.13, blue: active ? 0.045 : 0.019),
                             .black.opacity(0.97)],
                    startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(
                LinearGradient(colors: [Neon.red, .white.opacity(active ? 0.98 : 0.77),
                                        Neon.red, Neon.red.opacity(0.81)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: active ? 2.6 : 1.95))
            .overlay(alignment: .top) {
                Capsule().fill(LinearGradient(colors: [.clear, Neon.red, .white.opacity(0.95), .clear],
                                                startPoint: .leading, endPoint: .trailing))
                    .frame(height: 2)
                    .padding(.horizontal, 22)
            }
            .shadow(color: Neon.red.opacity(active ? 0.95 : 0.69), radius: active ? 19 : 12)
        }
        .buttonStyle(.plain)
        .overlay { VMActivationLightning(trigger: activationBoltName == target.rawValue ? activationBoltCount : 0) }
        .disabled(patchBusy)
        .opacity(patchBusy ? 0.72 : 1)
        .accessibilityLabel(target.rawValue)
        .accessibilityValue(active ? "Activado" : "Desactivado")
    }

    private func extraModeButton(_ target: Target, symbol: String, width: CGFloat) -> some View {
        let active = activeTargets.contains(target)
        return Button { pressTarget(target) } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .heavy))
                    .foregroundStyle(active ? Neon.gold : .white)
                    .frame(width: 23)
                Text(target.spokenName)
                    .font(.system(size: 11, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.82)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Circle()
                    .fill(active ? Neon.green : .white.opacity(0.65))
                    .frame(width: 7, height: 7)
            }
            .padding(.horizontal, 11)
            .frame(width: width, height: 52)
            .background {
                RoundedRectangle(cornerRadius: 15)
                    .fill(LinearGradient(
                        colors: [.black.opacity(0.95),
                                 Color(red: 0.007, green: 0.08, blue: 0.014),
                                 .black.opacity(0.96)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay(RoundedRectangle(cornerRadius: 15)
                .stroke(active ? Neon.gold : Neon.red, lineWidth: active ? 2 : 1.5))
            .shadow(color: (active ? Neon.gold : Neon.red).opacity(0.44), radius: 8)
        }
        .buttonStyle(.plain)
        .overlay { VMActivationLightning(trigger: activationBoltName == target.rawValue ? activationBoltCount : 0) }
        .disabled(patchBusy)
        .opacity(patchBusy ? 0.72 : 1)
        .accessibilityLabel(target.spokenName)
        .accessibilityValue(active ? "Activado" : "Desactivado")
    }

    private func visibleTarget(for slot: DRTBundledPatchSlot) -> Target? {
        switch slot {
        case .head: return .head
        case .neck, .neckAntenna: return .neck
        case .chest, .chestAntenna: return .chest
        case .drag, .dragAntenna: return .drag
        case .magic: return .magic
        default: return nil
        }
    }

    private func pressTarget(_ target: Target) {
        guard !patchBusy else { return }
        if target == .magic {
            togglePatch(target)
        } else {
            antennaMenuTarget = target
        }
    }

    private func slotForTarget(_ target: Target, useAntenna: Bool) -> DRTBundledPatchSlot {
        switch target {
        case .head: return .head // El archivo Head nuevo es idéntico al anterior.
        case .neck: return useAntenna ? .neckAntenna : .neck
        case .chest: return useAntenna ? .chestAntenna : .chest
        case .drag: return useAntenna ? .dragAntenna : .drag
        case .magic: return .magic
        }
    }

    private func togglePatch(_ target: Target, useAntenna: Bool = false) {
        guard !patchBusy else { return }
        let slot = slotForTarget(target, useAntenna: useAntenna)
        patchBusy = true
        patchDiagnostic = nil
        UISelectionFeedbackGenerator().selectionChanged()
        Task.detached(priority: .userInitiated) {
            do {
                let enabled = try DRTBundledPatchService.toggle(slot)
                await MainActor.run {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.74)) {
                        activeTargets = enabled ? [target] : []
                    }
                    patchBusy = false
                    patchDiagnostic = nil
                    activationBoltName = target.rawValue
                    activationBoltCount += 1
                    announcer.announce("\(target.spokenName) \(enabled ? target.activationWord : target.deactivationWord)")
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            } catch {
                let previous = DRTBundledPatchService.confirmedActiveSlot()
                let explanation = Self.patchFailureDescription(error)
                log("DRT patch \(target.rawValue) failed: \(String(reflecting: error)); access=\(KernelExploit.requiresSandboxEscape ? "sandbox-required" : "legacy")")
                await MainActor.run {
                    activeTargets = previous.flatMap { visibleTarget(for: $0) }
                        .map { Set([$0]) } ?? []
                    patchBusy = false
                    withAnimation(.easeInOut(duration: 0.2)) {
                        patchDiagnostic = explanation
                    }
                    announcer.announce("No se pudo cambiar \(target.spokenName). Revisa el diagnóstico en pantalla")
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
            }
        }
    }
}

/// Servicio de comunidad, no oficial de Garena. Puede devolver una imagen de
/// ropa equipada, pero no garantiza un modelo 3D ni disponibilidad permanente.
private enum DRTOutfitService {
    struct Result {
        let image: UIImage
        let nickname: String?
        let region: String
    }

    static func fetch(uid: String) async throws -> Result {
        guard (5...15).contains(uid.count),
              uid.allSatisfy({ "0123456789".contains($0) }) else {
            throw URLError(.badURL)
        }
        // El usuario introduce únicamente su UID. Probamos las regiones
        // latinoamericanas documentadas por el proveedor.
        for region in ["SAC", "NA", "US", "BR"] {
            if let result = try? await attempt(uid: uid, region: region) {
                return result
            }
        }
        throw URLError(.resourceUnavailable)
    }

    private static func attempt(uid: String, region: String) async throws -> Result? {
        var components = URLComponents(string: "https://freefireapis.lat/GetPlayer")!
        components.queryItems = [
            URLQueryItem(name: "uid", value: uid),
            URLQueryItem(name: "region", value: region),
            URLQueryItem(name: "images", value: "true")
        ]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("DRTiOSExternal/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              http.statusCode == 200, data.count < 1_500_000,
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if root["success"] as? Bool == false { return nil }
        let result = root["result"] as? [String: Any] ?? root
        let nestedImages = result["images"] as? [String: Any]
        let card = result["clothesCard"] as? [String: Any]
            ?? root["clothesCard"] as? [String: Any]
            ?? nestedImages?["clothesCard"] as? [String: Any]
        guard let rawURL = card?["png"] as? String,
              let imageURL = URL(string: rawURL),
              imageURL.scheme == "https",
              let host = imageURL.host?.lowercased(),
              host == "freefireapis.lat" || host.hasSuffix(".freefireapis.lat") else {
            return nil
        }
        var imageRequest = URLRequest(url: imageURL)
        imageRequest.timeoutInterval = 18
        let (imageData, imageResponse) = try await URLSession.shared.data(for: imageRequest)
        guard let imageHTTP = imageResponse as? HTTPURLResponse,
              imageHTTP.statusCode == 200,
              imageData.count < 10_000_000,
              let image = UIImage(data: imageData) else { return nil }
        let basic = result["basicInfo"] as? [String: Any]
        return Result(image: image, nickname: basic?["nickname"] as? String, region: region)
    }
}

/// Caché de la imagen descargada, por UID, para mostrarla al volver a abrir la app.
private enum DRTCharacterStore {
    private static func file(for uid: String) -> URL? {
        guard (5...15).contains(uid.count),
              uid.allSatisfy({ "0123456789".contains($0) }),
              let support = FileManager.default.urls(
                for: .applicationSupportDirectory, in: .userDomainMask
              ).first else { return nil }
        return support.appendingPathComponent("DRTCharacters", isDirectory: true)
            .appendingPathComponent(uid + ".png")
    }

    static func load(for uid: String) -> UIImage? {
        guard let url = file(for: uid),
              let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    static func save(_ image: UIImage, for uid: String) -> Bool {
        guard let url = file(for: uid) else { return false }
        let maxEdge: CGFloat = 1400
        let factor = min(1, maxEdge / max(image.size.width, image.size.height))
        let resized = CGSize(width: max(1, image.size.width * factor),
                             height: max(1, image.size.height * factor))
        let renderer = UIGraphicsImageRenderer(size: resized)
        let normalized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: resized))
        }
        guard let png = normalized.pngData() else { return false }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try png.write(to: url, options: .atomic)
            return true
        } catch { return false }
    }

    static func remove(for uid: String) {
        guard let url = file(for: uid) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

/// Menú de parches. Los indicadores cambian solo cuando el motor 3105
/// confirma la aplicación o restauración del archivo correspondiente.
private enum DRTHologramChoice: String, CaseIterable {
    case morado = "HOLOGRAMA MORADO"
    case celeste = "HOLOGRAMA CELESTE"
    case cuadros = "HOLOGRAMA CUADROS"
    case neblusa = "HOLOGRAMA NEBLUSA"
    case tocino = "HOLOGRAMA TOCINO"
    case pablo = "HOLOGRAMA PABLO ESCOBAR"

    var previewAssetName: String {
        switch self {
        case .morado: return "LucioHologramMorado"
        case .celeste: return "LucioHologramCeleste"
        case .cuadros: return "LucioHologramCuadro"
        case .neblusa: return "LucioHologramNeblusa"
        case .tocino: return "LucioHologramTocino"
        case .pablo: return "LucioHologramPablo"
        }
    }

    var symbol: String {
        switch self {
        case .morado, .celeste: return "sparkles"
        case .cuadros: return "square.grid.2x2.fill"
        case .neblusa: return "cloud.fill"
        case .tocino: return "flame.fill"
        case .pablo: return "person.2.fill"
        }
    }

    var index: String {
        switch self {
        case .morado: return "01"
        case .celeste: return "02"
        case .cuadros: return "03"
        case .neblusa: return "04"
        case .tocino: return "05"
        case .pablo: return "06"
        }
    }

    var slot: DRTBundledPatchSlot {
        switch self {
        case .morado: return .morado
        case .celeste: return .celeste
        case .cuadros: return .cuadros
        case .neblusa: return .neblusa
        case .tocino: return .tocino
        case .pablo: return .pablo
        }
    }
}

private struct DRTHologramWeaponsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("lucio.backdrop.choice.v2") private var selectedBackdrop = "starfield"
    @StateObject private var announcer = DRTAudioAnnouncer.shared
    @State private var activeHologram: DRTHologramChoice?
    @State private var isWorking = false
    @State private var patchError: String?
    @State private var activationBoltName = ""
    @State private var activationBoltCount = 0
    private let violet = Color(red: 0.72, green: 0.14, blue: 1.0)

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Group {
                    if selectedBackdrop == "starfield" {
                        DRTLoopingBackdropView(videoName: "DRTBackdropEstrellas",
                                               isPlaying: scenePhase == .active)
                            
                    } else {
                        Image("XterminioPurpleOriginal")
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
                .saturation(1.65)
                .contrast(1.20)
                .ignoresSafeArea()

                LinearGradient(
                    colors: [.black.opacity(0.35), .black.opacity(0.62),
                             Neon.panel.opacity(0.93), .black.opacity(0.94)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 21) {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("VM EXTERNAL")
                                    .font(.system(size: 12, weight: .black, design: .monospaced))
                                    .tracking(2.3)
                                    .foregroundStyle(violet)
                                Text("HOLOGRAMA\nARMAS")
                                    .font(.system(size: min(40, geo.size.width * 0.095),
                                                  weight: .black, design: .rounded))
                                    .tracking(0.4)
                                    .foregroundStyle(.white)
                                    .shadow(color: violet.opacity(0.95), radius: 13)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                            Button { dismiss() } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 17, weight: .black))
                                    .foregroundStyle(.white)
                                    .frame(width: 44, height: 44)
                                    .background(.black.opacity(0.76),
                                                in: RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(violet, lineWidth: 1.8))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Cerrar holograma armas")
                        }
                        .padding(.top, 28)

                        HStack(spacing: 10) {
                            Image(systemName: "bolt.circle.fill")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(violet)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("SELECCIONA UN HOLOGRAMA")
                                    .font(.system(size: 13, weight: .black, design: .rounded))
                                    .tracking(0.7)
                                    .foregroundStyle(.white)
                                Text("Toca una opción para activar o desactivar")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.72))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(.black.opacity(0.70),
                                    in: RoundedRectangle(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(violet, lineWidth: 1.8))

                        VStack(spacing: 18) {
                            ForEach(DRTHologramChoice.allCases, id: \.self) { choice in
                                hologramCard(choice)
                            }
                        }

                        if let patchError {
                            HStack(alignment: .top, spacing: 9) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(violet)
                                Text(patchError)
                                    .foregroundStyle(.white.opacity(0.90))
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.black.opacity(0.76),
                                        in: RoundedRectangle(cornerRadius: 15))
                        }

                        Text("HEAD, NECK, BODY, BALAS MÁGICAS y DRAG están en el panel principal.")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.64))
                            .frame(maxWidth: .infinity)
                            .multilineTextAlignment(.center)
                            .padding(.vertical, 12)
                    }
                    .padding(.horizontal, geo.size.width < 360 ? 16 : 22)
                    .padding(.bottom, 30)
                    .frame(maxWidth: 530)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            let currentHologram = DRTBundledPatchService.confirmedActiveSlot(in: .hologram)
            activeHologram = DRTHologramChoice.allCases.first { Optional($0.slot) == currentHologram }
        }
    }

    private func hologramCard(_ choice: DRTHologramChoice) -> some View {
        let selected = activeHologram == choice
        return Button {
            toggleHologram(choice)
        } label: {
            HStack(spacing: 13) {
                Image(systemName: choice.symbol)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(selected ? violet : violet.opacity(0.84))
                    .frame(width: 57, height: 57)
                    .background(.black.opacity(0.72),
                                in: RoundedRectangle(cornerRadius: 15))
                    .overlay(RoundedRectangle(cornerRadius: 15)
                        .stroke(violet.opacity(selected ? 1 : 0.74), lineWidth: selected ? 2.1 : 1.6))
                    .shadow(color: violet.opacity(selected ? 0.90 : 0.52), radius: selected ? 15 : 10)

                VStack(alignment: .leading, spacing: 7) {
                    Text(choice.index + " · HOLOGRAMA")
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .tracking(1.5)
                        .foregroundStyle(violet)
                    Text(choice.rawValue)
                        .font(.system(size: 17, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(selected ? "ACTIVADO" : "TOCAR PARA ACTIVAR")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(selected ? violet : .white.opacity(0.70))
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "chevron.right")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(selected ? violet : violet.opacity(0.72))
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 99, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 21)
                    .fill(Color.black.opacity(0.96))
            }
            .overlay(RoundedRectangle(cornerRadius: 21)
                .stroke(violet, lineWidth: selected ? 2.4 : 1.8))
            .shadow(color: violet.opacity(selected ? 0.82 : 0.42), radius: selected ? 22 : 14)
        }
        .buttonStyle(.plain)
        .overlay { VMActivationLightning(trigger: activationBoltName == choice.rawValue ? activationBoltCount : 0) }
        .disabled(isWorking)
        .opacity(isWorking ? 0.74 : 1)
        .accessibilityLabel(choice.rawValue)
        .accessibilityValue(selected ? "Activado" : "Desactivado")
    }

    private func toggleHologram(_ choice: DRTHologramChoice) {
        activate(choice.slot, spokenName: choice.rawValue)
    }

    private func activate(_ slot: DRTBundledPatchSlot,
                          spokenName: String) {
        guard !isWorking else { return }
        isWorking = true
        patchError = nil
        UISelectionFeedbackGenerator().selectionChanged()
        Task.detached(priority: .userInitiated) {
            do {
                let enabled = try DRTBundledPatchService.toggle(slot)
                await MainActor.run {
                    withAnimation(.easeOut(duration: 0.22)) {
                        activeHologram = enabled
                            ? DRTHologramChoice.allCases.first { $0.slot == slot }
                            : nil
                    }
                    isWorking = false
                    activationBoltName = spokenName
                    activationBoltCount += 1
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    announcer.announce("\(spokenName) \(enabled ? "ACTIVADO" : "DESACTIVADO")")
                }
            } catch {
                let currentHologram = DRTBundledPatchService.confirmedActiveSlot(in: .hologram)
                let explanation = DRTExternalPanel.patchFailureDescription(error)
                await MainActor.run {
                    isWorking = false
                    activeHologram = DRTHologramChoice.allCases.first {
                        Optional($0.slot) == currentHologram
                    }
                    patchError = "No se pudo cambiar \(spokenName). " + explanation
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
            }
        }
    }
}

private struct DRTOutfitSelector: View {
    let currentUID: String
    let onSaveUID: (String) -> Void
    let onSaveCharacter: (String, UIImage) -> Void
    let onResetCharacter: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var enteredUID: String
    @State private var loading = false
    @State private var feedback = ""
    @State private var resultNickname = ""
    @FocusState private var uidFocused: Bool

    init(
        currentUID: String,
        onSaveUID: @escaping (String) -> Void,
        onSaveCharacter: @escaping (String, UIImage) -> Void,
        onResetCharacter: @escaping (String) -> Void
    ) {
        self.currentUID = currentUID
        self.onSaveUID = onSaveUID
        self.onSaveCharacter = onSaveCharacter
        self.onResetCharacter = onResetCharacter
        _enteredUID = State(initialValue: currentUID)
    }

    private var validUID: Bool {
        (5...15).contains(enteredUID.count) &&
        enteredUID.allSatisfy { "0123456789".contains($0) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        // Sin título adicional: toda la atención va a guerrero y al ID.
                        Color.clear.frame(width: 1, height: 14)
                        Spacer()
                        Text("● ONLINE")
                            .font(.system(size: 10, weight: .black, design: .rounded))
                            .tracking(1).foregroundStyle(Neon.green)
                    }

                    // El guerrero queda visible sin un segundo encabezado ni tarjeta de título.
                    Color.clear.frame(height: 232)

                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Image(systemName: "person.crop.circle.fill")
                            Text("INTRODUCE TU ID")
                        }
                        .font(.system(size: 12, weight: .black, design: .monospaced))
                        .tracking(1.5)
                        .foregroundStyle(.white)

                        HStack(spacing: 12) {
                            Image(systemName: "number")
                                .font(.system(size: 18, weight: .black))
                                .foregroundStyle(Neon.red)
                            TextField("Tu ID de Free Fire", text: $enteredUID)
                                .keyboardType(.numberPad)
                                .autocorrectionDisabled()
                                .font(.system(size: 18, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                                .tint(Neon.red)
                                .focused($uidFocused)
                                .accessibilityLabel("UID de Free Fire")
                            if !enteredUID.isEmpty {
                                Image(systemName: validUID ? "checkmark.circle.fill" : "circle.dotted")
                                    .foregroundStyle(validUID ? Neon.green : Neon.pink)
                            }
                        }
                        .padding(.horizontal, 17).frame(height: 66)
                        .background {
                            DRTElectricSurface(material: .field)
                                .overlay(Color.black.opacity(0.48))
                                .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                        }
                        .overlay(DRTElectricFrame(cornerRadius: 17, prominence: 0.74))
                        .shadow(color: Neon.red.opacity(uidFocused ? 0.80 : 0.52),
                                radius: uidFocused ? 20 : 13)
                        .onChange(of: enteredUID) { incoming in
                            enteredUID = String(incoming.filter { "0123456789".contains($0) }.prefix(15))
                        }
                        Button {
                            uidFocused = false
                            Task { await loadOutfit() }
                        } label: {
                            HStack(spacing: 11) {
                                if loading { ProgressView().tint(.white) }
                                else { Image(systemName: "bolt.fill") }
                                Text(loading ? "BUSCANDO PERSONAJE…" : "CARGAR MI PERSONAJE")
                                    .tracking(0.8)
                            }
                            .font(.system(size: 14, weight: .black, design: .rounded))
                            .frame(maxWidth: .infinity).frame(height: 62)
                            .background {
                                DRTElectricSurface(material: .gold)
                                    .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
                            }
                            .overlay(DRTElectricFrame(cornerRadius: 21, tint: Neon.gold))
                            .shadow(color: Neon.gold.opacity(0.89), radius: 23, y: 4)
                        }
                        .buttonStyle(.plain)
                        .disabled(!validUID || loading)
                        .opacity(validUID && !loading ? 1 : 0.50)
                    }
                    .padding(20)
                    .background {
                        RoundedRectangle(cornerRadius: 27, style: .continuous)
                            .fill(.ultraThinMaterial)
                            .opacity(0.74)
                            .overlay(DRTElectricSurface(material: .card).opacity(0.94))
                            .overlay(RoundedRectangle(cornerRadius: 27)
                                .fill(.black.opacity(0.22)))
                            .clipShape(RoundedRectangle(cornerRadius: 27, style: .continuous))
                    }
                    .overlay(DRTElectricFrame(cornerRadius: 27, prominence: 0.87))
                    .overlay {
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .stroke(LinearGradient(colors: [.white.opacity(0.34), .clear, .white.opacity(0.12)],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                            .padding(3)
                            .allowsHitTesting(false)
                    }
                    .overlay(alignment: .top) {
                        Capsule().fill(LinearGradient(colors: [.clear, Neon.red, .white, Neon.red, .clear],
                            startPoint: .leading, endPoint: .trailing))
                            .frame(height: 2)
                            .padding(.horizontal, 34)
                            .shadow(color: Neon.red, radius: 11)
                    }
                    .shadow(color: Neon.red.opacity(0.76), radius: 31)

                    if !feedback.isEmpty {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: feedback.hasPrefix("✓") ? "checkmark.shield.fill" : "info.circle.fill")
                                .font(.system(size: 17))
                            Text(feedback).font(.system(size: 12, weight: .semibold))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .foregroundStyle(feedback.hasPrefix("✓") ? Neon.green : Neon.pink)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background((feedback.hasPrefix("✓") ? Neon.green : Neon.red).opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: 16))
                    }
                    if !resultNickname.isEmpty {
                        Text(resultNickname).font(.headline).foregroundStyle(Neon.cyan)
                    }

                    Button {
                        guard validUID else { return }
                        onResetCharacter(enteredUID)
                        feedback = "Se restauró el personaje predeterminado."
                    } label: {
                        Label("VOLVER AL PERSONAJE ORIGINAL", systemImage: "arrow.uturn.backward")
                    }
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.76))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .disabled(!validUID || loading)

                }
                .padding(.horizontal, 21)
                .padding(.top, 26)
                .padding(.bottom, 32)
            }
            .background {
                ZStack {
                    Neon.ink
                    Image("GreggWarriorCharacter")
                        .resizable().scaledToFill()
                        .saturation(1.65)
                        .contrast(1.26)
                    LinearGradient(colors: [.black.opacity(0.24),
                                            .black.opacity(0.47),
                                            Neon.panel.opacity(0.91),
                                            .black.opacity(0.94)],
                                   startPoint: .top, endPoint: .bottom)
                    LinearGradient(colors: [.black.opacity(0.32), .clear],
                                   startPoint: .leading, endPoint: .trailing)
                }
                .ignoresSafeArea()
            }
            .navigationTitle("VM EXTERNAL · ID")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("LISTO") { dismiss() }.fontWeight(.black).tint(Neon.red)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Listo") { uidFocused = false }.tint(Neon.red)
                }
            }
        }
        .presentationDetents([.large])
    }

    @MainActor private func loadOutfit() async {
        guard validUID, !loading else { return }
        let uid = enteredUID
        loading = true
        feedback = ""
        resultNickname = ""
        onSaveUID(uid)
        defer { loading = false }
        do {
            let result = try await DRTOutfitService.fetch(uid: uid)
            onSaveCharacter(uid, result.image)
            let nickname = result.nickname ?? "Jugador de Free Fire"
            resultNickname = nickname
            feedback = "✓ PERSONAJE ENCONTRADO. Pulsa LISTO para verlo en tu panel."
        } catch {
            feedback = "No encontramos una vista disponible para ese ID. Comprueba los números o inténtalo más tarde."
        }
    }
}

#if DEBUG
struct DRTExternalUIPreviews: PreviewProvider {
    static var previews: some View {
        Group {
            DRTExternalLogin(onAccepted: { _ in true })
                .previewDevice("iPhone SE (3rd generation)")
            DRTExternalPanel()
                .previewDevice("iPhone 15 Pro Max")
        }
    }
}
#endif


// Componentes originales del taller 3105 conservados tras migrar la interfaz.
private struct DRTOfflineExportRequest: Identifiable {
    let id = UUID()
    let url: URL
}

private struct DRTOfflineFileExporter: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        UIDocumentPickerViewController(forExporting: [url], asCopy: true)
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}

private struct DRTOfflineWorkshopView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedSlotName = DRTBundledPatchSlot.head.rawValue
    @State private var showingImporter = false
    @State private var isPreparing = false
    @State private var prepared: DRTOfflinePreparedFiles?
    @State private var feedback: String?
    @State private var exportRequest: DRTOfflineExportRequest?
    private let violet = Color(red: 0.72, green: 0.14, blue: 1.0)

    private var selectedSlot: DRTBundledPatchSlot {
        DRTBundledPatchSlot(rawValue: selectedSlotName) ?? .head
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 19) {
                        Label("ALTERNATIVA PARA iOS 27", systemImage: "folder.badge.plus")
                            .font(.system(size: 18, weight: .black, design: .rounded))
                            .foregroundStyle(violet)
                        Text("Importa un archivo desde Archivos, prepara una copia con el paquete incluido en VM EXTERNAL y guarda el resultado. No requiere acceso al contenedor privado de Free Fire.")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.88))

                        VStack(alignment: .leading, spacing: 12) {
                            Text("1 · ELIGE LA OPCION")
                                .font(.caption.weight(.black))
                                .foregroundStyle(violet)
                            Picker("Efecto", selection: $selectedSlotName) {
                                Section("HEAD / NECK / BODY") {
                                    ForEach([DRTBundledPatchSlot.head, .neck, .chest, .magic, .drag], id: \.rawValue) { slot in
                                        Text(slot.rawValue).tag(slot.rawValue)
                                    }
                                }
                                Section("HOLOGRAMAS") {
                                    ForEach([DRTBundledPatchSlot.neblusa, .tocino, .cuadros], id: \.rawValue) { slot in
                                        Text(slot.rawValue).tag(slot.rawValue)
                                    }
                                }
                            }
                            .tint(violet)
                            .disabled(isPreparing)
                            .onChange(of: selectedSlotName) { _ in
                                discardTemporaryCopies()
                                feedback = nil
                            }

                            Text("2 · IMPORTA EL ARCHIVO ORIGINAL")
                                .font(.caption.weight(.black))
                                .foregroundStyle(violet)
                            Text(expectedFilename)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.8))
                            Button {
                                showingImporter = true
                            } label: {
                                Label("Seleccionar desde Archivos", systemImage: "square.and.arrow.down.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(violet)
                            .disabled(isPreparing)
                        }
                        .padding(17)
                        .background(Color.black.opacity(0.94), in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(violet, lineWidth: 1.7))

                        if isPreparing {
                            ProgressView("Preparando copias locales...")
                                .tint(violet)
                                .foregroundStyle(.white)
                        }

                        if let prepared {
                            VStack(alignment: .leading, spacing: 12) {
                                Label("3 · ARCHIVOS PREPARADOS", systemImage: "checkmark.shield.fill")
                                    .font(.caption.weight(.black))
                                    .foregroundStyle(violet)
                                Text("Original conservado: \(prepared.originalURL.lastPathComponent)")
                                    .font(.caption)
                                    .foregroundStyle(.white)
                                Text("SHA-256 original: \(prepared.originalSHA256)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .textSelection(.enabled)
                                    .foregroundStyle(.white.opacity(0.72))
                                Button {
                                    exportRequest = DRTOfflineExportRequest(url: prepared.modifiedURL)
                                } label: {
                                    Label("Guardar archivo MODIFICADO", systemImage: "square.and.arrow.up")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(violet)
                                Button {
                                    exportRequest = DRTOfflineExportRequest(url: prepared.originalURL)
                                } label: {
                                    Label("Guardar copia ORIGINAL", systemImage: "arrow.uturn.backward.circle")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .tint(.white)
                            }
                            .padding(17)
                            .background(Color.black.opacity(0.94), in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(violet, lineWidth: 1.7))
                        }
                        if let feedback {
                            Text(feedback)
                                .font(.footnote)
                                .foregroundStyle(Neon.pink)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Label("IMPORTANTE", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.black))
                            .foregroundStyle(violet)
                        Text("Esto NO activa efectos dentro de Free Fire ni evita sus protecciones. Solo procesa una copia seleccionada por ti. El juego puede rechazar archivos modificados o de una version distinta. Debes disponer de un metodo autorizado para utilizar cualquier archivo exportado.")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.78))
                    }
                    .padding(20)
                }
            }
            .navigationTitle("MODO ARCHIVOS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("LISTO") { dismiss() }
                        .tint(violet)
                }
            }
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first { prepareFile(url) }
            case .failure(let error):
                feedback = "No se pudo importar: \(error.localizedDescription)"
            }
        }
        .sheet(item: $exportRequest) { request in
            DRTOfflineFileExporter(url: request.url)
        }
        .onDisappear {
            // No tocar el documento elegido en Archivos por el usuario.
            // Solo retirar las copias que generó la propia aplicación.
            if exportRequest == nil { discardTemporaryCopies() }
        }
    }

    private func discardTemporaryCopies() {
        guard let item = prepared else { return }
        let directory = item.originalURL.deletingLastPathComponent()
            .deletingLastPathComponent()
        if directory.deletingLastPathComponent().lastPathComponent == "DRTOfflineExport" {
            try? FileManager.default.removeItem(at: directory)
        }
        prepared = nil
    }

    private var expectedFilename: String {
        switch selectedSlot.group {
        case .avatar: return "assetindexer.*"
        case .hologram: return "shaders.*"
        case .sky: return "optionalmap_pony.*"
        }
    }

    private func prepareFile(_ source: URL) {
        let slot = selectedSlot
        discardTemporaryCopies()
        feedback = nil
        isPreparing = true
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = Result {
                try DRTBundledPatchService.prepareOfflineExport(for: slot, importing: source)
            }
            DispatchQueue.main.async {
                isPreparing = false
                guard slot.rawValue == selectedSlotName else { return }
                switch outcome {
                case .success(let files):
                    prepared = files
                case .failure(let error):
                    feedback = "No se pudo preparar el archivo: \(error.localizedDescription)"
                }
            }
        }
    }
}
