import SwiftUI
import SceneKit
import GLTFSceneKit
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
    private enum Provider {
        case primary, alternate, secondary
    }

    private struct Response {
        let snapshot: VMWardrobeSnapshot
        let outfitURLs: [URL]
    }

    private static let allowedHosts: Set<String> = [
        "freefireapis.lat", "freefirefwx-beta.squareweb.app",
        "hostfreefire-api.squareweb.app"
    ]

    private static func safeURL(_ raw: String) -> URL? {
        guard let url = URL(string: raw),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              allowedHosts.contains(host) else { return nil }
        return url
    }

    static func load(uid: String, preferredRegion: String?,
                     forceRefresh: Bool) async throws -> VMWardrobeResult {
        guard (5...15).contains(uid.count), uid.allSatisfy({ $0.isNumber }) else {
            throw URLError(.badURL)
        }

        let region = preferredRegion?.uppercased() ?? "SAC"
        var requests: [(Provider, String)] = [
            (.primary, region),
            (.alternate, "br"),
            (.secondary, "br"),
            (.primary, "SAC"),
            (.primary, "BR"),
            (.primary, "NA"),
            (.alternate, "sg"),
            (.secondary, "sg"),
            (.alternate, "ind")
        ]
        var attempted = Set<String>()
        requests = requests.filter {
            attempted.insert(String(describing: $0.0) + ":" + $0.1).inserted
        }

        var firstValid: VMWardrobeSnapshot?
        for (provider, candidateRegion) in requests {
            try Task.checkCancellation()
            guard let response = try? await fetch(uid: uid,
                                                  region: candidateRegion,
                                                  provider: provider,
                                                  forceRefresh: forceRefresh) else {
                continue
            }
            if firstValid == nil { firstValid = response.snapshot }

            // La imagen del atuendo corresponde a los IDs devueltos por
            // esta misma respuesta, nunca a otra cuenta ni a otro perfil.
            if let image = await downloadOutfit(from: response.outfitURLs) {
                return VMWardrobeResult(snapshot: response.snapshot, image: image)
            }
            if let saved = VMWardrobeCache.image(for: response.snapshot) {
                return VMWardrobeResult(snapshot: response.snapshot, image: saved)
            }
        }

        if let firstValid {
            return VMWardrobeResult(snapshot: firstValid,
                                    image: VMWardrobeCache.image(for: firstValid))
        }
        throw URLError(.resourceUnavailable)
    }

    private static func fetch(uid: String, region: String,
                              provider: Provider,
                              forceRefresh: Bool) async throws -> Response? {
        let isPrimary: Bool
        let endpoint: String
        switch provider {
        case .primary:
            isPrimary = true
            endpoint = "https://freefireapis.lat/GetPlayer"
        case .alternate:
            isPrimary = false
            endpoint = "https://freefirefwx-beta.squareweb.app/api/info_player"
        case .secondary:
            isPrimary = false
            endpoint = "https://hostfreefire-api.squareweb.app/api/info_player"
        }
        guard var parts = URLComponents(string: endpoint) else { return nil }
        parts.queryItems = isPrimary ? [
            URLQueryItem(name: "uid", value: uid),
            URLQueryItem(name: "region", value: region),
            URLQueryItem(name: "images", value: "true"),
            URLQueryItem(name: "forceRefresh", value: forceRefresh ? "true" : "false")
        ] : [
            URLQueryItem(name: "uid", value: uid),
            URLQueryItem(name: "region", value: region),
            URLQueryItem(name: "clothes", value: "true")
        ]
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.timeoutInterval = 9
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              data.count < 3_000_000,
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["success"] as? Bool != false,
              root["error"] == nil else { return nil }

        let result = root["result"] as? [String: Any] ?? root
        let info = result["basicInfo"] as? [String: Any] ?? [:]
        let profile = result["profileInfo"] as? [String: Any] ?? [:]
        let inventory = result["inventory"] as? [String: Any] ?? [:]
        let clothingObject = profile["clothes"] as? [String: Any] ?? [:]

        // Los proveedores usan esquemas distintos; un objeto 'clothes'
        // puede llevar una lista 'ids' o ser ya una lista numérica.
        let lists: [[Any]] = [
            inventory["clothes"] as? [Any] ?? [],
            profile["clothes"] as? [Any] ?? [],
            clothingObject["ids"] as? [Any] ?? []
        ]
        let IDs = (lists.first(where: { !$0.isEmpty }) ?? [])
            .map { String(describing: $0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.allSatisfy({ $0.isNumber }) }
        guard !IDs.isEmpty else { return nil }

        if let returnedUID = info["accountId"].map({ String(describing: $0) }),
           returnedUID != uid { return nil }

        var links: [URL] = []
        func addLink(_ value: Any?) {
            if let link = value as? String, let url = safeURL(link) {
                links.append(url)
            } else if let array = value as? [String] {
                for link in array {
                    if let url = safeURL(link) { links.append(url) }
                }
            }
        }

        let images = result["images"] as? [String: Any] ?? [:]
        let card = (result["clothesCard"] as? [String: Any])
            ?? (root["clothesCard"] as? [String: Any])
            ?? (images["clothesCard"] as? [String: Any]) ?? [:]
        for format in ["png", "jpg", "webp", "jpeg"] {
            addLink(card[format])
        }
        addLink(images["outfit"])
        addLink(clothingObject["images"])

        let name = info["nickname"] as? String ?? "Jugador de Free Fire"
        let reportedRegion = info["region"] as? String ?? region.uppercased()
        let snapshot = VMWardrobeSnapshot(uid: uid, nickname: name,
                                         region: reportedRegion,
                                         clothes: IDs, fetchedAt: Date())
        return Response(snapshot: snapshot, outfitURLs: links)
    }

    private static func downloadOutfit(from URLs: [URL]) async -> UIImage? {
        var tried = Set<String>()
        for url in URLs {
            guard tried.insert(url.absoluteString).inserted else { continue }
            if tried.count > 4 { break }
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
            request.timeoutInterval = 10
            request.setValue("image/*", forHTTPHeaderField: "Accept")
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse,
                  http.statusCode == 200, data.count < 8_000_000,
                  http.mimeType?.lowercased().hasPrefix("image/") == true,
                  let image = UIImage(data: data),
                  image.size.width >= 128, image.size.height >= 128
            else { continue }
            return image
        }
        return nil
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
private struct VMWardrobeCatalogEntry {
    let name: String
    let type: String
    let rarity: String
}

@MainActor
private final class VMWardrobeLocalCatalog: ObservableObject {
    @Published private(set) var entries: [String: VMWardrobeCatalogEntry] = [:]
    @Published private(set) var status = "Catálogo sin descargar"
    private var attempted = false

    private static let source = URL(string:
        "https://raw.githubusercontent.com/Duenss/clothers/main/ROPA/TXT/_TODOS.txt")!

    private static var storedFile: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("VMWardrobe", isDirectory: true)
            .appendingPathComponent("ropa.tsv")
    }

    init() {
        if let file = Self.storedFile,
           let data = try? Data(contentsOf: file),
           let text = String(data: data, encoding: .utf8) {
            let parsed = Self.parse(text)
            if parsed.count > 5_000 {
                entries = parsed
                status = "Catálogo guardado: \(parsed.count) prendas"
            }
        }
    }

    func loadIfNeeded() async {
        guard !attempted, entries.isEmpty else { return }
        attempted = true
        status = "Descargando catálogo de prendas…"

        var request = URLRequest(url: Self.source, cachePolicy: .reloadIgnoringLocalCacheData)
        request.timeoutInterval = 25
        request.setValue("text/plain", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  http.statusCode == 200,
                  data.count > 100_000, data.count < 6_000_000,
                  let text = String(data: data, encoding: .utf8) else {
                status = "No se pudo descargar el catálogo; los IDs siguen disponibles"
                return
            }
            let parsed = Self.parse(text)
            guard parsed.count > 5_000 else {
                status = "El catálogo descargado no tiene el formato esperado"
                return
            }
            entries = parsed
            status = "Catálogo guardado: \(parsed.count) prendas"
            if let file = Self.storedFile {
                try? FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: file, options: .atomic)
            }
        } catch {
            status = "Sin catálogo local: se muestran los IDs del jugador"
        }
    }

    private static func parse(_ text: String) -> [String: VMWardrobeCatalogEntry] {
        var parsed: [String: VMWardrobeCatalogEntry] = [:]
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let cells = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard cells.count >= 5 else { continue }
            let id = String(cells[0]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard (5...15).contains(id.count), id.allSatisfy({ $0.isNumber }) else { continue }
            let name = String(cells[2]).trimmingCharacters(in: .whitespacesAndNewlines)
            let type = String(cells[3]).trimmingCharacters(in: .whitespacesAndNewlines)
            let rarity = String(cells[4]).trimmingCharacters(in: .whitespacesAndNewlines)
            parsed[id] = VMWardrobeCatalogEntry(name: name, type: type, rarity: rarity)
        }
        return parsed
    }

    static func iconURL(for id: String) -> URL? {
        guard (5...15).contains(id.count), id.allSatisfy({ $0.isNumber }) else {
            return nil
        }
        return URL(string:
            "https://cdn.jsdelivr.net/gh/Duenss/clothers@main/ROPA/imagenes/" + id + ".png")
    }
}

private struct VMWardrobePanel<OriginalModel: View>: View {
    let originalModel: OriginalModel
    @AppStorage("vmstore.wardrobe.lastUID") private var savedUID = ""
    @StateObject private var localCatalog = VMWardrobeLocalCatalog()
    @State private var uid = ""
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

    init(@ViewBuilder originalModel: () -> OriginalModel) {
        self.originalModel = originalModel()
    }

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
        VStack(spacing: 13) {
            HStack(spacing: 9) {
                Image(systemName: "person.crop.rectangle.stack.fill")
                    .foregroundColor(VMStoreTheme.gold)
                VStack(alignment: .leading, spacing: 3) {
                    Text("VISOR DEL PERSONAJE · UID")
                        .font(.system(size: 16, weight: .black))
                        .foregroundStyle(VMStoreTheme.goldLight)
                    Text("Vestimenta automática del jugador")
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.78))
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 9) {
                Image(systemName: "number").foregroundColor(VMStoreTheme.gold)
                TextField("INGRESA UID DE FREE FIRE", text: $uid)
                    .keyboardType(.numberPad)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($uidFocused)
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .onChange(of: uid) { newValue in
                        let cleaned = String(newValue.filter { $0.isNumber }.prefix(15))
                        if uid != cleaned { uid = cleaned }
                        if snapshot?.uid != cleaned {
                            restoreCache(for: cleaned)
                            statusMessage = snapshot == nil ? nil :
                                "Datos guardados: comprobando cambios en el atuendo."
                        }
                    }
            }
            .padding(12)
            .background(.black, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12)
                .stroke(VMStoreTheme.purple.opacity(0.95), lineWidth: 1.6))

            Button {
                uidFocused = false
                Task { await refresh(force: true) }
            } label: {
                HStack(spacing: 8) {
                    if loading { ProgressView().tint(.black) }
                    else { Image(systemName: "arrow.clockwise") }
                    Text(loading ? "ACTUALIZANDO VESTIMENTA…" : "ACTUALIZAR VESTIMENTA")
                        .font(.system(size: 13, weight: .black))
                    Spacer(minLength: 0)
                    Image(systemName: "tshirt.fill")
                }
                .foregroundColor(.black)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(VMStoreTheme.goldGradient, in: RoundedRectangle(cornerRadius: 13))
            }
            .disabled(!validUID || loading)
            .opacity(!validUID || loading ? 0.5 : 1)

            if let snapshot {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(snapshot.nickname).font(.subheadline.bold())
                        Text("UID \(snapshot.uid) · \(snapshot.region)")
                            .font(.caption2)
                            .foregroundColor(.white.opacity(0.75))
                    }
                    Spacer()
                    Text(usingCachedIDs ? "GUARDADO" : "ACTUALIZADO")
                        .font(.caption2.bold())
                        .foregroundColor(usingCachedIDs ? .orange : .green)
                }
                .foregroundColor(.white)
            }

            if outfit != nil {
                Picker("Modo visor", selection: $show3D) {
                    Text("ROPA EQUIPADA").tag(false)
                    Text("MODELO 3D").tag(true)
                }
                .pickerStyle(.segmented)
            }

            if !show3D, let outfit {
                Image(uiImage: outfit)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .frame(height: 345)
                    .background(.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 13))
                    .accessibilityLabel("Imagen del atuendo equipado devuelta por la API del jugador")
                Text(usingCachedImage
                    ? "Atuendo guardado. Puede no reflejar cambios recientes."
                    : "Atuendo de la consulta actual. Imagen 2D del conjunto, no modelo 3D.")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.78))
            } else {
                originalModel
                    .frame(maxWidth: .infinity)
                    .frame(height: 315)
                    .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 13))
                    .accessibilityLabel("Modelo base 3D giratorio")
                Text(outfit == nil
                    ? "Visor 3D activo. La API no entregó una imagen del atuendo; los IDs disponibles aparecen debajo."
                    : "Modelo 3D original giratorio, independiente de la ropa de la imagen.")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.78))
            }

            if let snapshot, !snapshot.clothes.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Text("PRENDAS EQUIPADAS · \(snapshot.clothes.count) IDs")
                        .font(.caption.bold())
                        .foregroundStyle(VMStoreTheme.gold)
                    Text(localCatalog.status)
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.72))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 9) {
                            ForEach(Array(snapshot.clothes.enumerated()), id: \.offset) { _, id in
                                VStack(spacing: 4) {
                                    AsyncImage(url: VMWardrobeLocalCatalog.iconURL(for: id) ?? VMWardrobeAPI.itemURL(for: id)) { phase in
                                        if let image = phase.image {
                                            image.resizable().scaledToFit()
                                        } else {
                                            Image(systemName: "tshirt.fill")
                                                .foregroundColor(.white.opacity(0.55))
                                        }
                                    }
                                    .frame(width: 68, height: 68)
                                    Text(id)
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.6)
                                    if let item = localCatalog.entries[id] {
                                        Text(item.name)
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundColor(.white)
                                            .multilineTextAlignment(.center)
                                            .lineLimit(2)
                                        Text(item.type)
                                            .font(.system(size: 9))
                                            .foregroundColor(VMStoreTheme.goldLight)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(width: 120)
                                .padding(6)
                                .background(.black, in: RoundedRectangle(cornerRadius: 9))
                            }
                        }
                    }
                }
            }

            if let statusMessage {
                Label(statusMessage, systemImage: usingCachedIDs
                      ? "clock.arrow.circlepath" : "info.circle")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.75))
                    .multilineTextAlignment(.leading)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(colors: [.black, VMStoreTheme.dark, .black],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 20)
        )
        .overlay(RoundedRectangle(cornerRadius: 20)
            .stroke(VMStoreTheme.purple, lineWidth: 1.6))
        .shadow(color: VMStoreTheme.purple.opacity(0.5), radius: 15)
        .task {
            if uid.isEmpty { uid = savedUID }
            if validUID { restoreCache(for: uid) }
            await localCatalog.loadIfNeeded()
        }
        .task(id: uid) {
            guard validUID else { return }
            do { try await Task.sleep(nanoseconds: 1_000_000_000) }
            catch { return }
            guard !Task.isCancelled else { return }
            await refresh(force: false)
        }
        .onChange(of: scenePhase) { phase in
            guard phase == .active, validUID else { return }
            if let snapshot,
               Date().timeIntervalSince(snapshot.fetchedAt) < 120 { return }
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
                uid: query, preferredRegion: snapshot?.region, forceRefresh: force)
            guard uid == query else { return }

            let result = response.snapshot
            let currentImage = response.image ?? VMWardrobeCache.image(for: result)
            snapshot = result
            outfit = currentImage
            VMWardrobeCache.save(result)
            if let image = response.image {
                VMWardrobeCache.save(image, for: result)
            }
            usingCachedIDs = false
            usingCachedImage = response.image == nil && currentImage != nil
            show3D = currentImage == nil
            statusMessage = currentImage == nil
                ? "Se verificaron los IDs. El proveedor no pudo generar el conjunto visual."
                : "Vestimenta consultada para este UID."
        } catch {
            guard uid == query else { return }
            restoreCache(for: query)
            statusMessage = snapshot != nil
                ? "Consulta no disponible. Mostrando la última vestimenta guardada."
                : "No hay datos de vestimenta disponibles. El modelo 3D permanece visible."
            show3D = outfit == nil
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

private struct VMExternalArtworkCrop: View {
    let rect: CGRect

    var body: some View {
        GeometryReader { geometry in
            let fullWidth = geometry.size.width / rect.width
            let fullHeight = fullWidth / 2.0
            Image("VMExternalLoginArtwork")
                .resizable()
                .interpolation(.high)
                .frame(width: fullWidth, height: fullHeight, alignment: .topLeading)
                .offset(x: -fullWidth * rect.minX, y: -fullHeight * rect.minY)
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

/// Login real: logo y botón dorados originales, campo editable independiente.
/// Sin texto superpuesto ni recortes desplazados al abrir el teclado.
private struct VMExternalExactLoginView: View {
    @Binding var key: String
    let busy: Bool
    let errorMessage: String?
    let onEnter: () -> Void
    @FocusState private var keyFocused: Bool

    private let logoRect = CGRect(x: 0.07, y: 0, width: 0.86, height: 0.55)
    private let buttonRect = CGRect(x: 0.20, y: 0.751, width: 0.60, height: 0.182)

    var body: some View {
        GeometryReader { geo in
            let contentWidth = min(max(geo.size.width - 28, 240), 480.0)
            let logoWidth = contentWidth
            let logoHeight = logoWidth * logoRect.height / (logoRect.width * 2.0)
            let buttonWidth = min(contentWidth * 0.93, 420.0)
            let buttonHeight = buttonWidth * buttonRect.height / (buttonRect.width * 2.0)

            ZStack {
                Color.black.ignoresSafeArea()

                Image("VMExternalLoginArtwork")
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .overlay(Color.black.opacity(0.78))
                    .ignoresSafeArea()
                    .accessibilityHidden(true)

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 18) {
                        VMExternalArtworkCrop(rect: logoRect)
                            .frame(width: logoWidth, height: logoHeight)
                            .accessibilityHidden(true)

                        Color.clear.frame(height: max(25, min(105, geo.size.height * 0.13)))

                        HStack(spacing: 13) {
                            Image(systemName: "key.fill")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(Color(red: 1, green: 0.81, blue: 0.22))

                            TextField(
                                "",
                                text: $key,
                                prompt: Text("INGRESA TU KEY")
                                    .foregroundColor(Color(red: 1, green: 0.82, blue: 0.42))
                            )
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .keyboardType(.asciiCapable)
                            .submitLabel(.go)
                            .foregroundStyle(.white)
                            .tint(.yellow)
                            .focused($keyFocused)
                            .onSubmit {
                                guard !busy else { return }
                                keyFocused = false
                                onEnter()
                            }
                            .accessibilityLabel("INGRESA TU KEY")
                        }
                        .padding(.horizontal, 19)
                        .frame(height: 64)
                        .background(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.23, green: 0.02, blue: 0.29),
                                    Color(red: 0.07, green: 0.01, blue: 0.10)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: RoundedRectangle(cornerRadius: 14)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(
                                    LinearGradient(
                                        colors: [
                                            Color(red: 1, green: 0.86, blue: 0.32),
                                            Color(red: 0.98, green: 0.56, blue: 0.07),
                                            .purple
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 2.2
                                )
                        }
                        .shadow(color: .purple.opacity(0.65), radius: 16)
                        .frame(width: contentWidth)

                        Button {
                            keyFocused = false
                            onEnter()
                        } label: {
                            VMExternalArtworkCrop(rect: buttonRect)
                                .frame(width: buttonWidth, height: buttonHeight)
                                .overlay {
                                    if busy {
                                        ZStack {
                                            Color.black.opacity(0.62)
                                            ProgressView().tint(.yellow)
                                        }
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(busy || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .opacity(busy || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.68 : 1)
                        .accessibilityLabel(busy ? "VERIFICANDO KEY" : "ENTRAR")

                        if let errorMessage, !errorMessage.isEmpty {
                            Text(errorMessage)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                                .padding(13)
                                .frame(maxWidth: contentWidth)
                                .background(.black.opacity(0.85),
                                            in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12)
                                    .stroke(.purple, lineWidth: 1))
                        }

                        Color.clear.frame(height: max(25, geo.size.height * 0.08))
                    }
                    .padding(.top, max(22, geo.size.height * 0.13))
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: geo.size.height, alignment: .center)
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
                    Neon.ink.ignoresSafeArea()
                    ProgressView("Verificando acceso…").tint(Neon.red)
                }
            } else if let authorizedKey {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 18) {
                        VMWardrobePanel { LucioRotatableCharacter() }
                            .padding(.horizontal, 16)
                        DRTSelectionWorkflow()
                    }
                    .frame(maxWidth: 680)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                }
                .background(Color(red: 0.040, green: 0.025, blue: 0.075).ignoresSafeArea())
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


// GLB rigged de Alok: fuente pinneada, SHA-256 verificado y cargador glTF.
// Conserva el OBJ original como respaldo cuando el paquete aún no esté
// disponible o el renderizador no pueda importar los pesos de piel.
private enum VMAlokRiggedLoader {
    private static let expectedBytes = 1_798_008
    private static let expectedSHA256 = "9772614ac30a1e3f5768c82e884b38a55fbda7073b6882c9a7e3974513960fce"
    private static let pinnedURL = URL(string:
        "https://raw.githubusercontent.com/iamdinhduchuy/3d-free-fire/7fda93bc90579a6e15afee0f0a71b6b6fe293659/Alok/Alok_Default_Lobby.glb")!

    private static func verified(_ data: Data) -> Bool {
        guard data.count == expectedBytes else { return false }
        let digest = SHA256.hash(data: data)
        let hash = digest.map { String(format: "%02x", $0) }.joined()
        return hash == expectedSHA256
    }

    @MainActor
    static func upgrade(_ view: SCNView) async {
        // El archivo queda empaquetado por Xcode para funcionar offline.
        // Si una compilación externa omite el recurso, recurrir a caché.
        let cacheFolder = FileManager.default.urls(for: .cachesDirectory,
                                                   in: .userDomainMask)[0]
            .appendingPathComponent("VMAlokRigged", isDirectory: true)
        let cached = cacheFolder.appendingPathComponent("Alok_Default_Lobby.glb")
        let packaged = Bundle.main.url(forResource: "VMAlokRigged", withExtension: "glb")

        let modelURL: URL
        if let packaged, let bytes = try? Data(contentsOf: packaged, options: .mappedIfSafe),
           verified(bytes) {
            modelURL = packaged
        } else if let bytes = try? Data(contentsOf: cached, options: .mappedIfSafe),
                  verified(bytes) {
            modelURL = cached
        } else {
            guard let (data, response) = try? await URLSession.shared.data(from: pinnedURL),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  verified(data) else {
                // El visor OBJ queda intacto, sin pantallazo negro.
                return
            }
            do {
                try FileManager.default.createDirectory(at: cacheFolder,
                                                       withIntermediateDirectories: true)
                try data.write(to: cached, options: .atomic)
            } catch {
                return
            }
            modelURL = cached
        }

        guard !Task.isCancelled else { return }

        // GLTFSceneKit conserva los nodos y sus skinners. No clonar
        // ni convertir la malla a OBJ: eso perdería el esqueleto.
        guard let imported = try? GLTFSceneSource(url: modelURL, options: nil).scene(),
              !imported.rootNode.childNodes.isEmpty else { return }

        let character = SCNNode()
        character.name = "vm-rigged-alok"
        for node in Array(imported.rootNode.childNodes) {
            node.removeFromParentNode()
            character.addChildNode(node)
        }

        // El nodo contenedor carece de geometría propia. Calcular la caja
        // global de las mallas descendientes (incluidas las skinned), no
        // character.boundingBox, que puede estar vacía en un GLB con rig.
        var minimum = SCNVector3(
            Float.greatestFiniteMagnitude,
            Float.greatestFiniteMagnitude,
            Float.greatestFiniteMagnitude
        )
        var maximum = SCNVector3(
            -Float.greatestFiniteMagnitude,
            -Float.greatestFiniteMagnitude,
            -Float.greatestFiniteMagnitude
        )
        var foundGeometry = false
        character.enumerateChildNodes { node, _ in
            guard node.geometry != nil else { return }
            let (lo, hi) = node.boundingBox
            for x in [lo.x, hi.x] {
                for y in [lo.y, hi.y] {
                    for z in [lo.z, hi.z] {
                        let point = node.convertPosition(SCNVector3(x, y, z), to: character)
                        guard point.x.isFinite, point.y.isFinite,
                              point.z.isFinite else { continue }
                        minimum.x = min(minimum.x, point.x)
                        minimum.y = min(minimum.y, point.y)
                        minimum.z = min(minimum.z, point.z)
                        maximum.x = max(maximum.x, point.x)
                        maximum.y = max(maximum.y, point.y)
                        maximum.z = max(maximum.z, point.z)
                        foundGeometry = true
                    }
                }
            }
        }
        guard foundGeometry else { return }
        let width = maximum.x - minimum.x
        let height = maximum.y - minimum.y
        let depth = maximum.z - minimum.z
        let longest = max(width, max(height, depth))
        guard longest.isFinite, longest > 0, longest < 100_000 else { return }

        let scale = Float(3.0) / longest
        character.scale = SCNVector3(scale, scale, scale)
        character.pivot = SCNMatrix4MakeTranslation(
            (minimum.x + maximum.x) / 2,
            (minimum.y + maximum.y) / 2,
            (minimum.z + maximum.z) / 2
        )

        let scene = SCNScene()
        scene.rootNode.addChildNode(character)
        let cameraNode = SCNNode()
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.fieldOfView = 38
        cameraNode.position = SCNVector3(0, 0, 5.5)
        scene.rootNode.addChildNode(cameraNode)

        guard !Task.isCancelled else { return }
        view.scene = scene
        view.pointOfView = cameraNode
    }
}

private struct LucioRotatableCharacter: UIViewRepresentable {
    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.backgroundColor = .clear
        view.isOpaque = false
        view.antialiasingMode = .multisampling4X
        view.autoenablesDefaultLighting = true
        view.allowsCameraControl = true

        let scene = SCNScene()
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LucioCharacter3D", isDirectory: true)
        let modelURL = folder.appendingPathComponent("model.obj")
        var modelData = Data()
        for number in 1...18 {
            guard let part = NSDataAsset(name: "XTerminioCharacterModelPart\(number)")?.data else {
                modelData.removeAll()
                break
            }
            modelData.append(part)
        }

        var modelLoaded = false
        if modelData.count == 4_543_397 {
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try modelData.write(to: modelURL, options: .atomic)

                if let material = NSDataAsset(name: "XTerminioCharacterMaterial") {
                    try material.data.write(
                        to: folder.appendingPathComponent("model.mtl"), options: .atomic
                    )
                }
                let textureFiles = [
                    "1ad89bc7-5135-4a6b-a76f-ebb61da71c14.png",
                    "bca60fc9-309e-4ff5-812b-9dcdf4598933.png",
                    "2538eda4-0d95-41d5-8d5c-7d43bf3670e5.png",
                    "9eebecb0-e3c0-42cb-92ba-ef697483a410.png",
                    "938f0bd8-1573-4bf6-afa8-af6868ed94f8.png"
                ]
                for (index, filename) in textureFiles.enumerated() {
                    if let texture = NSDataAsset(name: "XTerminioCharacterTexture\(index + 1)") {
                        try texture.data.write(
                            to: folder.appendingPathComponent(filename), options: .atomic
                        )
                    }
                }
                if let imported = try? SCNScene(url: modelURL, options: nil),
                   !imported.rootNode.childNodes.isEmpty {
                    let character = SCNNode()
                    for child in imported.rootNode.childNodes {
                        character.addChildNode(child.clone())
                    }
                    let (minimum, maximum) = character.boundingBox
                    let center = SCNVector3(
                        (minimum.x + maximum.x) / 2,
                        (minimum.y + maximum.y) / 2,
                        (minimum.z + maximum.z) / 2
                    )
                    let dimensions = SCNVector3(
                        maximum.x - minimum.x,
                        maximum.y - minimum.y,
                        maximum.z - minimum.z
                    )
                    let longest = max(dimensions.x, max(dimensions.y, dimensions.z))
                    if longest > 0 {
                        let scale = Float(3.0) / longest
                        character.scale = SCNVector3(scale, scale, scale)
                        character.pivot = SCNMatrix4MakeTranslation(center.x, center.y, center.z)
                    }
                    character.enumerateChildNodes { node, _ in
                        node.geometry?.materials.forEach { material in
                            if material.diffuse.contents == nil {
                                material.diffuse.contents = UIColor(white: 0.8, alpha: 1)
                            }
                            material.isDoubleSided = true
                        }
                    }
                    scene.rootNode.addChildNode(character)
                    modelLoaded = true
                }
            } catch {
                modelLoaded = false
            }
        }

        if !modelLoaded {
            // Respaldo visible: la interfaz nunca debe quedar sin personaje.
            let plane = SCNPlane(width: 1.9, height: 3.0)
            plane.firstMaterial?.diffuse.contents = UIImage(named: "DRTTurn0")
            plane.firstMaterial?.isDoubleSided = true
            let fallback = SCNNode(geometry: plane)
            scene.rootNode.addChildNode(fallback)
        }

        let cameraNode = SCNNode()
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.fieldOfView = 38
        cameraNode.position = SCNVector3(0, 0, 5.5)
        scene.rootNode.addChildNode(cameraNode)
        view.scene = scene
        view.pointOfView = cameraNode

        // Mantener la vista original mientras se carga el modelo GLB
        // validado, desde el paquete de la IPA o caché.
        Task { @MainActor in
            await VMAlokRiggedLoader.upgrade(view)
        }
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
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
                        VMWardrobePanel { LucioRotatableCharacter() }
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

                        LucioRotatableCharacter()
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
