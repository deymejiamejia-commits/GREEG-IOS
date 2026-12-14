import SwiftUI
import SceneKit
import UIKit
import Security
import AVFoundation
import Vision
import CoreImage
import CoreVideo
import UniformTypeIdentifiers
import WebKit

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
    static func activate(_ key: String) async throws -> KeyResponse {
        try await send(key, activation: true)
    }

    static func validate(_ key: String) async throws -> KeyResponse {
        try await send(key, activation: false)
    }

    private static func send(_ key: String, activation: Bool) async throws -> KeyResponse {
        let configured = Bundle.main.object(forInfoDictionaryKey: "NEXUS_LICENSE_URL") as? String
        let activationURL = configured ?? "https://x-terminio-gregg-bot-new.onrender.com/v1/keys/activate"
        let endpoint = activation ? activationURL : activationURL.replacingOccurrences(
            of: "/activate", with: "/validate"
        )
        guard let url = URL(string: endpoint), url.scheme == "https",
              url.host == "x-terminio-gregg-bot-new.onrender.com" else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "key": key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
            "device_id": DeviceIdentityStore.identifier(),
            "app_id": "3105"
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        guard response.statusCode == 200 else {
            if let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let detail = body["detail"] as? String {
                throw NSError(domain: "XTerminioLicense", code: response.statusCode,
                              userInfo: [NSLocalizedDescriptionKey: detail])
            }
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
    @State private var compassUnlocked = false
    var body: some View {
        Group {
            if !compassUnlocked {
                CompassEntryGate {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        compassUnlocked = true
                    }
                }
            } else if restoring {
                ZStack {
                    Neon.ink.ignoresSafeArea()
                    ProgressView("Verificando acceso…").tint(Neon.red)
                }
            } else if authorizedKey != nil {
                DRTExternalPanel()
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
            } catch {
                let failure = error as NSError
                if failure.domain == "XTerminioLicense" && (failure.code == 401 || failure.code == 403) {
                    logout()
                }
                // Los errores de red no borran una licencia que no pudo verificarse.
            }
        }
        restoring = false
    }
    @MainActor private func revalidate() async {
        guard let key = authorizedKey else { return }
        do {
            if (try await AccessAPI.validate(key)).valid {
                AccessKeyStore.markValidated()
            } else {
                logout()
            }
        } catch {
            let failure = error as NSError
            if failure.domain == "XTerminioLicense" && (failure.code == 401 || failure.code == 403) {
                logout()
            }
            // Una caída temporal del servidor conserva la sesión hasta reintentar.
        }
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
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            ZStack {
                Image("GreggWarriorLogin")
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
                    .ignoresSafeArea()
                    .accessibilityHidden(true)

                HStack(spacing: 8) {
                    Image(systemName: "key.fill")
                        .foregroundStyle(.white)
                    Group {
                        if showKey {
                            TextField("", text: $key)
                        } else {
                            SecureField("", text: $key)
                        }
                    }
                    .font(.system(size: max(14, width * 0.035), weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .tint(.white)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .submitLabel(.go)
                    .focused($keyboardFocused)
                    .onSubmit { Task { await checkKey() } }
                    Button { showKey.toggle() } label: {
                        Image(systemName: showKey ? "eye.slash" : "eye")
                            .foregroundStyle(.white)
                    }
                    .accessibilityLabel(showKey ? "Ocultar key" : "Mostrar key")
                }
                .padding(.horizontal, 12)
                .frame(width: width * 0.67, height: max(44, height * 0.064))
                .background((keyboardFocused || !key.isEmpty) ? Color.black.opacity(0.94) : Color.clear,
                            in: Capsule())
                .position(x: width * 0.55, y: height * 0.807)

                Button { Task { await checkKey() } } label: {
                    Text(loading && !granted ? "VERIFICANDO..." : "ACTIVAR")
                        .font(.system(size: max(16, width * 0.047), weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(width: width * 0.34, height: max(48, height * 0.085))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(loading || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .position(x: width * 0.5, y: height * 0.90)

                if !message.isEmpty && !granted {
                    Text(message)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(9)
                        .frame(maxWidth: width * 0.86)
                        .background(.black.opacity(0.9), in: RoundedRectangle(cornerRadius: 9))
                        .position(x: width * 0.5, y: height * 0.70)
                }
                if loading && !granted {
                    ProgressView()
                        .tint(.white)
                        .position(x: width * 0.88, y: height * 0.807)
                }
            }
            .frame(width: width, height: height)
            .background(.black)
        }
        .preferredColorScheme(.dark)
    }

    @MainActor private func checkKey() async {
        guard !loading else { return }
        let cleaned = key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleaned.isEmpty else { return }
        keyboardFocused = false
        loading = true; message = ""
        defer { loading = false }
        do {
            let result = try await AccessAPI.activate(cleaned)
            if result.valid {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    granted = true
                    message = "" // Solo anuncio de voz; no se muestra texto bajo ENTER.
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                announcer.announce("Lucio Cheats, tu mejor opción")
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
        } catch {
            let failure = error as NSError
            if failure.domain == "XTerminioLicense" {
                message = failure.localizedDescription
            } else {
                message = "No se pudo verificar la key. Comprueba tu conexión e inténtalo de nuevo."
            }
        }
    }
}

private enum Target: String, Hashable {
    case head = "HEAD", neck = "NECK", chest = "CHEST"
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


private struct LucioRotatableCharacter: UIViewRepresentable {
    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.backgroundColor = .clear
        view.isOpaque = false
        view.antialiasingMode = .multisampling4X
        view.autoenablesDefaultLighting = true
        view.allowsCameraControl = true

        // Mostrar un recurso local inmediatamente; la importación del OBJ
        // empaquetado se realiza fuera del hilo principal.
        let initialScene = SCNScene()
        let placeholder = SCNPlane(width: 1.9, height: 3.0)
        placeholder.firstMaterial?.diffuse.contents = UIImage(named: "DRTTurn0")
        placeholder.firstMaterial?.isDoubleSided = true
        initialScene.rootNode.addChildNode(SCNNode(geometry: placeholder))
        let initialCamera = SCNNode()
        initialCamera.camera = SCNCamera()
        initialCamera.camera?.fieldOfView = 38
        initialCamera.position = SCNVector3(0, 0, 5.5)
        initialScene.rootNode.addChildNode(initialCamera)
        view.scene = initialScene
        view.pointOfView = initialCamera

        DispatchQueue.global(qos: .userInitiated).async { [weak view] in
            let scene = SCNScene()
            var modelData = Data()
            for number in 1...18 {
                guard let part = NSDataAsset(name: "XTerminioCharacterModelPart\\(number)")?.data else {
                    modelData.removeAll()
                    break
                }
                modelData.append(part)
            }

            var modelLoaded = false
            if modelData.count == 4_543_397 {
                do {
                    let folder = FileManager.default.temporaryDirectory
                        .appendingPathComponent("LucioCharacter3D", isDirectory: true)
                    let modelURL = folder.appendingPathComponent("model.obj")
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
                        if let texture = NSDataAsset(name: "XTerminioCharacterTexture\\(index + 1)") {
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
                let plane = SCNPlane(width: 1.9, height: 3.0)
                plane.firstMaterial?.diffuse.contents = UIImage(named: "DRTTurn0")
                plane.firstMaterial?.isDoubleSided = true
                scene.rootNode.addChildNode(SCNNode(geometry: plane))
            }

            let cameraNode = SCNNode()
            cameraNode.camera = SCNCamera()
            cameraNode.camera?.fieldOfView = 38
            cameraNode.position = SCNVector3(0, 0, 5.5)
            scene.rootNode.addChildNode(cameraNode)

            DispatchQueue.main.async { [weak view] in
                guard let view else { return }
                view.scene = scene
                view.pointOfView = cameraNode
                view.setNeedsDisplay(view.bounds)
            }
        }
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {}
}

private struct DRTFreeFireProfileSummary {
    let uid: String
    let nickname: String
    let level: String
    let region: String
    let clanName: String
    let rank: String
    let rankPoints: String
    let csRank: String
    let csRankPoints: String
    let likes: String
    let creditScore: String
    let equippedClothingIDs: [String]
    let outfitPreview: UIImage?
}

private struct DRTExternalPanel: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("lucio.backdrop.choice.v2") private var selectedBackdrop = DRTAvatarBackdrop.starfield.rawValue
    @EnvironmentObject private var appState: AppState
    @StateObject private var announcer = DRTAudioAnnouncer.shared
    @State private var activeTargets: Set<Target> = []
    @State private var patchBusy = false
    @State private var patchDiagnostic: String?
    @State private var showingHologramWeapons = false
    @State private var showingDiagnostics = false
    @State private var showingLucioInfo = false
    @State private var showingOfflineWorkshop = false
    @State private var showingLogs = false
    @State private var showingCompass = false
    @State private var showingLegacyTools = false
    @State private var characterFacingFrame = 0
    @State private var characterDragStartFrame = 0
    @State private var activeHologram: DRTHologramChoice?
    @State private var weaponIndex = 0
    @State private var freeFireProfileBusy = false
    @State private var freeFireProfileError: String?
    @State private var freeFireProfile: DRTFreeFireProfileSummary?
    @State private var showingFreeFireProfile = false

    // La pantalla reúne las tres familias de parches; el servicio original
    // sigue decidiendo qué recurso aplica y confirma el estado real.
    private let lucioViolet = Color(red: 0.68, green: 0.10, blue: 1.0)
    private let lucioDeepViolet = Color(red: 0.36, green: 0.015, blue: 0.58)

    var body: some View {
        NexusRemoteWebView(
            appID: "3105",
            url: URL(string: "https://nexus-seguridad-3105.onrender.com/nexus-ui")!
        ) { action, name in
            switch action {
            case "toggle":
                if let target = Target(rawValue: name) { togglePatch(target) }
            case "hologram":
                let slot: DRTBundledPatchSlot?
                switch name {
                case "GREGG PERSONALIZADO": slot = .greggPersonalizado
                case "HOLOGRAMA CUADRO", "HOLOGRAMA CUADROS": slot = .cuadros
                case "HOLOGRAMA NEBLUSA": slot = .neblusa
                case "HOLOGRAMA MORTY", "HOLOGRAMA TOCINO": slot = .tocino
                case "HOLOGRAMA BICHO RARO": slot = .mencho
                case "HOLOGRAMA PABLO ESCOBAR": slot = .pablo
                default: slot = nil
                }
                if let slot { toggleLucioSlot(slot, title: name) }
            case "profile":
                if let data = name.data(using: .utf8),
                   let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                   let uid = payload["uid"] as? String,
                   let region = payload["region"] as? String {
                    Task { await loadFreeFireProfile(uid: uid, region: region) }
                }
            case "stats": break
            case "sky": selectedBackdrop = name == "ESTRELLAS" ? DRTAvatarBackdrop.starfield.rawValue : DRTAvatarBackdrop.original.rawValue
            case "textures": showingLegacyTools = true
            default: break
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showingFreeFireProfile) {
            if let profile = freeFireProfile {
                NavigationStack {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            Text(profile.nickname)
                                .font(.system(size: 23, weight: .black))
                                .foregroundStyle(.white)
                            Text("UID \(profile.uid)  ·  NIVEL \(profile.level)  ·  REGIÓN \(profile.region.uppercased())")
                                .font(.system(size: 10, weight: .heavy, design: .monospaced))
                                .foregroundStyle(Neon.cyan)
                            Text("CLAN: \(profile.clanName)")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white.opacity(0.85))
                            Text("BR: \(profile.rank) · \(profile.rankPoints) PTS   CS: \(profile.csRank) · \(profile.csRankPoints) PTS")
                                .font(.system(size: 10, weight: .heavy, design: .monospaced))
                                .foregroundStyle(Neon.cyan)
                            Text("LIKES: \(profile.likes)  ·  CRÉDITO: \(profile.creditScore)")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.75))
                            if let image = profile.outfitPreview {
                                Image(uiImage: image)
                                    .resizable()
                                    .interpolation(.high)
                                    .scaledToFit()
                                    .frame(maxWidth: .infinity)
                                    .clipShape(RoundedRectangle(cornerRadius: 16))
                            } else {
                                Text("La API no entregó la vista previa del atuendo.")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.65))
                            }
                            Text("IDS DE PRENDAS EQUIPADAS")
                                .font(.system(size: 10, weight: .black))
                                .foregroundStyle(Neon.cyan)
                            Text(profile.equippedClothingIDs.isEmpty
                                 ? "No se recibieron IDs de prendas."
                                 : profile.equippedClothingIDs.joined(separator: " · "))
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.78))
                                .textSelection(.enabled)
                            Text("La imagen es una vista previa. Para cambiar la geometría del modelo 3D hacen falta prendas 3D compatibles.")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                        .padding(18)
                    }
                    .background(Neon.ink.ignoresSafeArea())
                    .navigationTitle("ESTADO FREE FIRE")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("LISTO") { showingFreeFireProfile = false }
                                .tint(Neon.red)
                        }
                    }
                }
                .preferredColorScheme(.dark)
            }
        }
        .alert("ESTADO FREE FIRE", isPresented: Binding(
            get: { freeFireProfileError != nil },
            set: { if !$0 { freeFireProfileError = nil } }
        )) {
            Button("Cerrar", role: .cancel) { freeFireProfileError = nil }
        } message: {
            Text(freeFireProfileError ?? "")
        }
        .onAppear {
            refreshPatchSelections()
            Task.detached(priority: .utility) {
                do {
                    try DRTBundledPatchService.ensureInstalled(in: .avatar)
                    try DRTBundledPatchService.ensureInstalled(in: .hologram)
                } catch { }
                await MainActor.run { if !patchBusy { refreshPatchSelections() } }
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active && !patchBusy { refreshPatchSelections() }
        }
        .sheet(isPresented: $showingDiagnostics) {
            SettingsView().environmentObject(appState).presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingOfflineWorkshop) {
            DRTOfflineWorkshopView().presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingLogs) {
            LogView().presentationDragIndicator(.visible)
        }
        .fullScreenCover(isPresented: $showingLegacyTools) {
            ZStack(alignment: .topTrailing) {
                ContentView()
                Button { showingLegacyTools = false } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 29))
                        .foregroundStyle(.white).padding(16)
                }
                .accessibilityLabel("Cerrar herramientas 3105")
            }.preferredColorScheme(.dark)
        }
        .fullScreenCover(isPresented: $showingCompass) {
            ZStack(alignment: .topTrailing) {
                CompassEntryGate { showingCompass = false }
                Button { showingCompass = false } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 29))
                        .foregroundStyle(.white).padding(16)
                }
                .accessibilityLabel("Cerrar brújula")
            }.preferredColorScheme(.dark)
        }
        .alert("LUCIO CHEATS", isPresented: $showingLucioInfo) {
            Button("Cerrar", role: .cancel) { }
        } message: {
            Text("Lucio Cheats con el motor de parches 3105. Solo se confirma una opción cuando la operación finaliza. iOS: \\(AppInfo.osVersion).")
        }
    }

    @MainActor private func loadFreeFireProfile(uid: String, region: String) async {
        guard !freeFireProfileBusy else { return }
        let cleanUID = uid.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRegion = region.lowercased()
        guard (5...15).contains(cleanUID.count),
              cleanUID.allSatisfy({ $0.isNumber }) else {
            freeFireProfileError = "El UID debe contener entre 5 y 15 números."
            return
        }
        guard ["br", "ind", "sg"].contains(cleanRegion) else {
            freeFireProfileError = "Selecciona una región válida."
            return
        }
        guard let key = AccessKeyStore.load(), !key.isEmpty else {
            freeFireProfileError = "La sesión expiró. Inicia sesión de nuevo."
            return
        }
        guard let base = URL(string: GREEGProtectedPatchDelivery.configuredBaseURL),
              base.scheme?.lowercased() == "https",
              var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            freeFireProfileError = "El servidor privado no está configurado."
            return
        }
        components.path = "/api/v1/freefire/profile"
        guard let endpoint = components.url else {
            freeFireProfileError = "La dirección del servidor no es válida."
            return
        }
        let deviceID = DeviceIdentityStore.identifier()
        freeFireProfileBusy = true
        defer { freeFireProfileBusy = false }
        do {
            let bodyData: Data = try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        let configuration = URLSessionConfiguration.ephemeral
                        configuration.urlCache = nil
                        let session = URLSession(configuration: configuration)
                        defer { session.finishTasksAndInvalidate() }
                        let payload = try DRTClientAttestation.attestedPayload(
                            endpoint: endpoint, appID: "3105", license: key,
                            deviceID: deviceID, session: session
                        )
                        var complete = payload
                        complete["uid"] = cleanUID
                        complete["region"] = cleanRegion
                        let encoded = try JSONSerialization.data(
                            withJSONObject: complete, options: [.sortedKeys]
                        )
                        continuation.resume(returning: encoded)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"
            request.timeoutInterval = 40
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
            request.httpBody = bodyData
            let configuration = URLSessionConfiguration.ephemeral
            configuration.urlCache = nil
            let session = URLSession(configuration: configuration)
            defer { session.finishTasksAndInvalidate() }
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            guard http.statusCode == 200 else {
                let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"] as? String
                throw NSError(domain: "DRTFreeFireProfile3105", code: http.statusCode,
                              userInfo: [NSLocalizedDescriptionKey: detail ?? "El servidor respondió HTTP \(http.statusCode)."])
            }
            let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            let image = (root["outfitPreviewImageBase64"] as? String)
                .flatMap { Data(base64Encoded: $0) }.flatMap { UIImage(data: $0) }
            let clothingIDs = (root["equippedClothingIDs"] as? [String] ?? []).prefix(32).map { $0 }
            freeFireProfile = DRTFreeFireProfileSummary(
                uid: cleanUID,
                nickname: root["nickname"] as? String ?? "Jugador",
                level: String(describing: root["level"] ?? "—"),
                region: root["region"] as? String ?? cleanRegion,
                clanName: root["clanName"] as? String ?? "Sin clan",
                rank: String(describing: root["rank"] ?? "—"),
                rankPoints: String(describing: root["rankingPoints"] ?? "—"),
                csRank: String(describing: root["csRank"] ?? "—"),
                csRankPoints: String(describing: root["csRankingPoints"] ?? "—"),
                likes: String(describing: root["likes"] ?? "—"),
                creditScore: String(describing: root["creditScore"] ?? "—"),
                equippedClothingIDs: clothingIDs,
                outfitPreview: image
            )
            if let initialModelURL = root["modelURL"] as? String {
                NotificationCenter.default.post(name: .nexusGeneratedModelReady, object: initialModelURL)
            }
            if let modelJob = root["modelJob"] as? [String: Any],
               let jobID = modelJob["job_id"] as? String, !jobID.isEmpty {
                Task { await pollFreeFireModel(jobID: jobID, uid: cleanUID, region: cleanRegion, key: key) }
            }
            showingFreeFireProfile = true
        } catch {
            freeFireProfileError = error.localizedDescription
        }
    }


    @MainActor private func pollFreeFireModel(jobID: String, uid: String, region: String, key: String) async {
        guard let base = URL(string: GREEGProtectedPatchDelivery.configuredBaseURL),
              var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return }
        components.path = "/api/v1/freefire/model/status"
        guard let endpoint = components.url else { return }
        let deviceID = DeviceIdentityStore.identifier()
        for _ in 0..<20 {
            do {
                try await Task.sleep(nanoseconds: 3_000_000_000)
                let body: Data = try await withCheckedThrowingContinuation { continuation in
                    DispatchQueue.global(qos: .utility).async {
                        do {
                            let config = URLSessionConfiguration.ephemeral
                            config.urlCache = nil
                            let session = URLSession(configuration: config)
                            defer { session.finishTasksAndInvalidate() }
                            var payload = try DRTClientAttestation.attestedPayload(
                                endpoint: endpoint, appID: "3105", license: key,
                                deviceID: deviceID, session: session
                            )
                            payload["uid"] = uid
                            payload["region"] = region
                            payload["job_id"] = jobID
                            continuation.resume(returning: try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]))
                        } catch { continuation.resume(throwing: error) }
                    }
                }
                var request = URLRequest(url: endpoint)
                request.httpMethod = "POST"
                request.timeoutInterval = 25
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
                request.httpBody = body
                let config = URLSessionConfiguration.ephemeral
                config.urlCache = nil
                let session = URLSession(configuration: config)
                defer { session.finishTasksAndInvalidate() }
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      let result = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                if let modelURL = result["modelURL"] as? String, !modelURL.isEmpty {
                    NotificationCenter.default.post(name: .nexusGeneratedModelReady, object: modelURL)
                    return
                }
                if let status = result["status"] as? String, status == "failed" || status == "error" {
                    freeFireProfileError = "No se pudo generar la ropa 3D: " + (result["error"] as? String ?? "error del generador")
                    return
                }
            } catch { continue }
        }
        freeFireProfileError = "La ropa 3D sigue en cola. Vuelve a consultar el UID en un momento."
    }

    // Abre la brújula nativa; la lectura del rumbo es del iPhone.
    private var compassNavigation: some View {
        Button { showingCompass = true } label: {
            HStack(spacing: 11) {
                Image(systemName: "safari.fill")
                    .font(.system(size: 20, weight: .black))
                Text("BRÚJULA · NAVEGACIÓN")
                    .font(.system(size: 12, weight: .black, design: .rounded))
                    .tracking(1.2)
                Spacer()
                Image(systemName: "chevron.right")
            }
            .foregroundStyle(Neon.gold)
            .padding(.horizontal, 16)
            .frame(height: 49)
            .background(.black.opacity(0.94), in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15)
                .stroke(lucioViolet.opacity(0.98), lineWidth: 1.7))
            .shadow(color: lucioViolet.opacity(0.78), radius: 12)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Abrir brújula interactiva")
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
                Image("LucioCompassLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 33, height: 33)
                    .shadow(color: lucioViolet, radius: 12)
                Text("LUCIO")
                    .font(.system(size: 28, weight: .black, design: .serif))
                    .tracking(1.2)
                Text("CHEATS")
                    .font(.system(size: 36, weight: .black, design: .serif))
                    .tracking(1.4)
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
                            .accessibilityLabel("Modelo 3D giratorio de Lucio Cheats")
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
        return Button { togglePatch(target) } label: {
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
        .disabled(patchBusy)
        .accessibilityValue(active ? "Activado" : "Desactivado")
    }

    private var weaponsSection: some View {
        let all = DRTHologramChoice.allCases
        let choice = all[min(max(weaponIndex, 0), all.count - 1)]
        let active = activeHologram == choice
        return lucioCard {
            VStack(spacing: 10) {
                lucioSectionTitle("ARMAS", subtitle: "Fotos de los tres efectos",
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
        }
    }

    private var hologramsSection: some View {
        lucioCard {
            VStack(alignment: .leading, spacing: 8) {
                lucioSectionTitle("HOLOGRAMAS", subtitle: "Toca para activar o restaurar",
                                  symbol: "person.3.fill")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach([DRTHologramChoice.neblusa, .tocino, .cuadros], id: \.self) { choice in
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
        if let avatar, let target = Target(rawValue: avatar.rawValue) {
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
                    return "iOS 27: no se pudo abrir el contenedor de Free Fire. Esta versión de Lucio Cheats no tiene verificado el acceso a archivos de otras aplicaciones. Revisa el registro MHA-C2; cambiar la lista de versiones no concede permisos."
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
            togglePatch(target)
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
        .disabled(patchBusy)
        .opacity(patchBusy ? 0.72 : 1)
        .accessibilityLabel(target.rawValue)
        .accessibilityValue(active ? "Activado" : "Desactivado")
    }

    private func extraModeButton(_ target: Target, symbol: String, width: CGFloat) -> some View {
        let active = activeTargets.contains(target)
        return Button { togglePatch(target) } label: {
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
        .disabled(patchBusy)
        .opacity(patchBusy ? 0.72 : 1)
        .accessibilityLabel(target.spokenName)
        .accessibilityValue(active ? "Activado" : "Desactivado")
    }

    private func togglePatch(_ target: Target) {
        guard !patchBusy,
              let slot = DRTBundledPatchSlot(rawValue: target.rawValue) else { return }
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
                    announcer.announce("\(target.spokenName) \(enabled ? target.activationWord : target.deactivationWord)")
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            } catch {
                let previous = DRTBundledPatchService.confirmedActiveSlot()
                let explanation = Self.patchFailureDescription(error)
                log("DRT patch \(target.rawValue) failed: \(String(reflecting: error)); access=\(KernelExploit.requiresSandboxEscape ? "sandbox-required" : "legacy")")
                await MainActor.run {
                    activeTargets = previous.flatMap { Target(rawValue: $0.rawValue) }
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
    case neblusa = "HOLOGRAMA NEBLUSA"
    case tocino = "HOLOGRAMA TOCINO"
    case cuadros = "HOLOGRAMA CUADRO"

    var previewAssetName: String {
        switch self {
        case .neblusa: return "LucioHologramNeblusa"
        case .tocino: return "LucioHologramTocino"
        case .cuadros: return "LucioHologramCuadro"
        }
    }

    var symbol: String {
        switch self {
        case .neblusa: return "cloud.fill"
        case .tocino: return "flame.fill"
        case .cuadros: return "square.grid.2x2.fill"
        }
    }

    var index: String {
        switch self {
        case .neblusa: return "01"
        case .tocino: return "02"
        case .cuadros: return "03"
        }
    }

    var slot: DRTBundledPatchSlot {
        switch self {
        case .neblusa: return .neblusa
        case .tocino: return .tocino
        case .cuadros: return .cuadros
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
                                Text("LUCIO CHEATS")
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

                        Text("HEAD, NECK, CHEST, BALAS MÁGICAS y DRAG están en el panel principal.")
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
            .navigationTitle("LUCIO CHEATS · ID")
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
                        Text("Importa un archivo desde Archivos, prepara una copia con el paquete incluido en LUCIO CHEATS y guarda el resultado. No requiere acceso al contenedor privado de Free Fire.")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.88))

                        VStack(alignment: .leading, spacing: 12) {
                            Text("1 · ELIGE LA OPCION")
                                .font(.caption.weight(.black))
                                .foregroundStyle(violet)
                            Picker("Efecto", selection: $selectedSlotName) {
                                Section("HEAD / NECK / CHEST") {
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
                                prepared = nil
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
        prepared = nil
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


private extension Notification.Name { static let nexusGeneratedModelReady = Notification.Name("NexusGeneratedModelReady") }

/// Remote NEXUS UI. The HTML/CSS/JS stays on the private Render service;
/// this native bridge exposes only the small set of approved device actions.
private struct NexusRemoteWebView: UIViewRepresentable {
    let appID: String
    let url: URL
    let onAction: (String, String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(appID: appID, host: url.host ?? "", onAction: onAction)
    }

    func makeUIView(context: Context) -> WKWebView {
        let content = WKUserContentController()
        content.add(context.coordinator, name: "nexus")
        let configuration = WKWebViewConfiguration()
        configuration.userContentController = content
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        context.coordinator.webView = view
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.backgroundColor = .black
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData,
                             timeoutInterval: 30))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.onAction = onAction
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "nexus")
        if let observer = coordinator.modelObserver { NotificationCenter.default.removeObserver(observer) }
        coordinator.webView = nil
        view.navigationDelegate = nil
        view.stopLoading()
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        let appID: String
        let host: String
        var onAction: (String, String) -> Void
        weak var webView: WKWebView?
        var modelObserver: NSObjectProtocol?

        init(appID: String, host: String, onAction: @escaping (String, String) -> Void) {
            self.appID = appID
            self.host = host
            self.onAction = onAction
            self.modelObserver = NotificationCenter.default.addObserver(
                forName: .nexusGeneratedModelReady, object: nil, queue: .main
            ) { [weak self] note in
                guard let self, let modelURL = note.object as? String,
                      let data = try? JSONEncoder().encode(modelURL),
                      let json = String(data: data, encoding: .utf8),
                      let view = self.webView else { return }
                view.evaluateJavaScript("window.setOutfitModel && window.setOutfitModel(\(json));")
            }
        }

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.name == "nexus",
                  message.frameInfo.securityOrigin.protocol == "https",
                  message.frameInfo.securityOrigin.host == host,
                  let body = message.body as? [String: Any],
                  body["app_id"] as? String == appID,
                  let action = body["action"] as? String,
                  let name = body["name"] as? String,
                  ["toggle", "hologram", "stats", "sky", "texture", "textures", "profile"].contains(action),
                  name.count <= 80 else { return }
            onAction(action, name)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let target = navigationAction.request.url,
                  target.scheme == "https", target.host == host else {
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}
