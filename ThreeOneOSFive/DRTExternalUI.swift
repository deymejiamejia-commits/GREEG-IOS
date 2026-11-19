import SwiftUI
import UIKit
import Security
import AVFoundation
import Vision
import CoreImage
import CoreVideo
import UniformTypeIdentifiers

// DRT IOS EXTERNAL: interfaz nativa. No modifica los servicios de parche existentes.
private enum Neon {
    static let red = Color(red: 1, green: 0.02, blue: 0.13)
    static let pink = Color(red: 1, green: 0.23, blue: 0.39)
    static let cyan = Color(red: 1, green: 0.19, blue: 0.28)
    static let blue = Color(red: 0.65, green: 0.015, blue: 0.10)
    static let green = Color(red: 0.05, green: 1, blue: 0.66)
    static let electricBlue = Color(red: 0.14, green: 0.56, blue: 1.0)
    static let gold = Color(red: 1.0, green: 0.72, blue: 0.13)
    static let purple = Color(red: 1, green: 0.26, blue: 0.34)
    static let ink = Color(red: 0.011, green: 0.006, blue: 0.014)
    static let panel = Color(red: 0.10, green: 0.015, blue: 0.038)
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
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default,
                                                         options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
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
        utterance.pitchMultiplier = 0.82
        utterance.rate = 0.47
        utterance.preUtteranceDelay = 0.07
        utterance.postUtteranceDelay = 0.08
        utterance.volume = 1
        speaker.speak(utterance)
    }
}

/// Recorta solo el fondo de la foto original usando Vision en el iPhone.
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
        return UIDevice.current.identifierForVendor?.uuidString ?? created
    }
}

private struct KeyResponse: Decodable {
    let valid: Bool
    let state: String?
}
private enum AccessAPI {
    static func validate(_ key: String) async throws -> KeyResponse {
        let url = URL(string: "https://gree-hack-keys.onrender.com/api/validate")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "key": key,
            "device_id": DeviceIdentityStore.identifier()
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
            } catch { }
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
        catch { }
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
            ZStack {
                Image("XterminioLoginMoon")
                    .resizable().interpolation(.high).scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height).clipped()
                    .contrast(1.33)
                    .saturation(1.75)
                    .overlay(LinearGradient(colors: [.black.opacity(0.05), .clear, .black.opacity(0.47)],
                                            startPoint: .top, endPoint: .bottom))
                    .ignoresSafeArea()
                RadialGradient(colors: [Neon.red.opacity(0.26), .clear],
                               center: .bottom, startRadius: 15, endRadius: 355)
                    .ignoresSafeArea().allowsHitTesting(false)
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        VStack(spacing: -2) {
                            Text("X-TERMINIO")
                                .font(.system(size: min(geo.size.width * 0.116, 47),
                                              weight: .black, design: .rounded))
                                .tracking(1.3)
                                .foregroundStyle(LinearGradient(
                                    colors: [.white, .orange, Neon.red],
                                    startPoint: .top, endPoint: .bottom))
                                .shadow(color: .black, radius: 7, y: 3)
                                .shadow(color: .orange.opacity(0.72), radius: 17)
                            Text("EXTERNAL")
                                .font(.system(size: min(geo.size.width * 0.072, 30),
                                              weight: .black, design: .rounded))
                                .tracking(5.5)
                                .foregroundStyle(.white)
                                .shadow(color: Neon.red.opacity(0.95), radius: 10)
                        }
                        .frame(maxWidth: min(geo.size.width - 34, 420))
                        .frame(height: 90)
                        .padding(.top, 8)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("X-TERMINIO EXTERNAL")
                        Spacer(minLength: max(72, geo.size.height * (geo.size.height < 700 ? 0.32 : 0.40)))
                        glassCard.frame(maxWidth: 395)
                        Spacer(minLength: 24)
                    }
                    .padding(.horizontal, geo.size.width < 360 ? 14 : 22)
                    .padding(.top, 12)
                    .frame(minHeight: geo.size.height)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
    }
    private var glassCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 15)
                        .fill(Neon.red.opacity(0.13))
                        .frame(width: 46, height: 46)
                    RoundedRectangle(cornerRadius: 15)
                        .stroke(Neon.red.opacity(0.9), lineWidth: 1)
                        .frame(width: 46, height: 46)
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Neon.red)
                        .shadow(color: Neon.red, radius: 8)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("ACCESO VIP")
                        .font(.system(size: 17, weight: .black, design: .rounded).italic())
                        .tracking(1.1)
                        .foregroundStyle(.white)
                    Text("X-TERMINIO · SECURE GATE")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .tracking(1.4)
                        .foregroundStyle(Neon.pink)
                }
                Spacer(minLength: 0)
                Circle().fill(Neon.green).frame(width: 8, height: 8)
                    .shadow(color: Neon.green, radius: 7)
            }
            .padding(.bottom, 23)

            HStack(spacing: 6) {
                Image(systemName: "key.fill").foregroundStyle(Neon.red)
                    .font(.system(size: 17, weight: .black))
                Text("KEY DE ACCESO")
            }
            .font(.system(size: 14, weight: .black, design: .rounded).italic())
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white.opacity(0.95))
            .padding(.top, 6).padding(.bottom, 13)

            HStack(spacing: 5) {
                Group {
                    if showKey { TextField("Pega tu key aquí", text: $key) }
                    else { SecureField("Pega tu key aquí", text: $key) }
                }
                .font(.system(size: 14, weight: .medium))
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled().keyboardType(.asciiCapable)
                .focused($keyboardFocused).submitLabel(.go)
                .onSubmit { Task { await checkKey() } }
                .tint(Neon.pink)
                Button { showKey.toggle() } label: {
                    Image(systemName: showKey ? "eye.slash" : "eye")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Neon.pink).frame(width: 38, height: 42)
                }
                .accessibilityLabel(showKey ? "Ocultar KEY" : "Mostrar KEY")
            }
            .padding(.leading, 14).padding(.trailing, 5)
            .frame(height: 58)
            .background {
                DRTElectricSurface(material: .field)
                    .overlay(Color.black.opacity(0.45))
                    .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
            }
            .overlay(DRTElectricFrame(cornerRadius: 17, prominence: 0.66))
            .shadow(color: Neon.red.opacity(keyboardFocused ? 0.88 : 0.64),
                    radius: keyboardFocused ? 21 : 13)
            .overlay(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(LinearGradient(colors: [.clear, Neon.red.opacity(0.95), .clear],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(height: 1.5)
                    .padding(.horizontal, 22)
                    .offset(y: 2)
            }

            Button { Task { await checkKey() } } label: {
                HStack(spacing: 8) {
                    if loading && !granted { ProgressView().tint(.white) }
                    else {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 17, weight: .black))
                        Text("ENTER").tracking(3)
                    }
                }
                .font(.system(size: 15, weight: .black, design: .rounded))
                .frame(maxWidth: .infinity).frame(height: 59)
                .background {
                    DRTElectricSurface(material: .gold)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                .overlay(DRTElectricFrame(cornerRadius: 20, tint: Neon.gold))
                .shadow(color: Neon.gold.opacity(0.86), radius: 23, y: 5)
            }
            .buttonStyle(.plain)
            .disabled(loading || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .padding(.top, 16)

            if !message.isEmpty && !granted {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.circle.fill")
                    Text(message)
                }
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(Neon.pink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 13)
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }
            HStack(spacing: 8) {
                Circle().fill(Neon.green).frame(width: 7, height: 7)
                    .shadow(color: Neon.green, radius: 5)
                Text("EL PAPÁ DE LOS POLLITOS")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .minimumScaleFactor(0.75).lineLimit(1)
            }
            .padding(.top, 19)
        }
        .padding(.horizontal, 23).padding(.vertical, 27)
        .background {
            RoundedRectangle(cornerRadius: 27, style: .continuous)
                .fill(.ultraThinMaterial).opacity(0.68)
                .overlay(DRTElectricSurface(material: .card).opacity(0.90))
                .overlay(RoundedRectangle(cornerRadius: 27)
                    .fill(.black.opacity(0.26)))
                .clipShape(RoundedRectangle(cornerRadius: 27, style: .continuous))
        }
        .overlay {
            DRTElectricFrame(cornerRadius: 27, prominence: 0.82)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(LinearGradient(colors: [.white.opacity(0.32), .clear, .white.opacity(0.10)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                .padding(3)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            Capsule()
                .fill(LinearGradient(colors: [.clear, Neon.red, .white.opacity(0.9), Neon.red, .clear],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(height: 2.5)
                .padding(.horizontal, 32)
                .shadow(color: Neon.red, radius: 12)
        }
        .shadow(color: Neon.red.opacity(0.81), radius: 33)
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
                    message = ""
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                announcer.announce("X-Terminio, el mejor external")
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
                default: message = "La KEY no es válida."
                }
            }
        } catch { message = "No se pudo contactar al servidor. Comprueba tu conexión." }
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

private enum DRTAvatarBackdrop: String, CaseIterable, Identifiable {
    case original, naruto, onePiece, pokemon, goku

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "Original"
        case .naruto: return "Naruto"
        case .onePiece: return "One Piece"
        case .pokemon: return "Pokémon"
        case .goku: return "Goku"
        }
    }

    var videoName: String? {
        switch self {
        case .original: return nil
        case .naruto: return "DRTBackdropNaruto"
        case .onePiece: return "DRTBackdropOnePiece"
        case .pokemon: return "DRTBackdropPokemon"
        case .goku: return "DRTBackdropGoku"
        }
    }
}

private final class DRTLoopingBackdropUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    private var videoName: String?
    private var queuePlayer: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var shouldPlay = false

    func configure(videoName newName: String, isPlaying: Bool) {
        if videoName != newName {
            stop()
            videoName = newName
            guard let url = Bundle.main.url(forResource: newName, withExtension: "mp4") else {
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

private struct DRTLoopingBackdropView: UIViewRepresentable {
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

private struct DRTExternalPanel: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("xterminio.avatar.backdrop") private var selectedBackdrop = DRTAvatarBackdrop.original.rawValue
    @EnvironmentObject private var appState: AppState
    @StateObject private var announcer = DRTAudioAnnouncer.shared
    @State private var activeTargets: Set<Target> = []
    @State private var patchBusy = false
    @State private var patchDiagnostic: String?
    @State private var showingHologramWeapons = false
    @State private var showingCielosMod = false
    @State private var showingDiagnostics = false
    @State private var showingLogs = false
    @State private var showingOfflineWorkshop = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let fullScreenWidth = w + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing
            let fullScreenHeight = h + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
            ZStack(alignment: .top) {
                arena(width: w, height: h)

                HStack(alignment: .top, spacing: 0) {
                    Color.clear.frame(width: 46, height: 48)
                    Spacer(minLength: 0)
                    Text("X-TERMINIO\nEXTERNAL")
                        .font(.system(size: min(w * 0.065, 28), weight: .black, design: .rounded))
                        .tracking(1.2)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(LinearGradient(colors: [.white, Neon.red, Neon.pink],
                                                        startPoint: .top, endPoint: .bottom))
                        .shadow(color: Neon.red.opacity(0.95), radius: 13)
                        .frame(width: min(w * 0.64, 300), height: 112)
                        .accessibilityLabel("X-TERMINIO EXTERNAL")
                    Spacer(minLength: 0)
                    Menu {
                        Button {
                            showingOfflineWorkshop = true
                        } label: {
                            Label("Modo Archivos (iOS 27)", systemImage: "folder.badge.plus")
                        }
                        Button {
                            showingHologramWeapons = true
                        } label: {
                            Label("Holograma armas", systemImage: "sparkles.rectangle.stack")
                        }
                        Button {
                            showingCielosMod = true
                        } label: {
                            Label("Cielos Mod", systemImage: "cloud.sun.fill")
                        }
                        Button {
                            showingDiagnostics = true
                        } label: {
                            Label("Diagnóstico iOS y permisos", systemImage: "checkmark.shield")
                        }
                        Button {
                            showingLogs = true
                        } label: {
                            Label("Registro técnico (MHA-C2)", systemImage: "doc.text.magnifyingglass")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 24, weight: .black))
                            .foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                            .background(.black.opacity(0.66),
                                        in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14)
                                .stroke(Neon.red.opacity(0.98), lineWidth: 1.7))
                            .shadow(color: Neon.red.opacity(0.73), radius: 11)
                    }
                    .tint(Neon.red)
                }
                .padding(.horizontal, max(10, w * 0.025))
                .padding(.top, 10)

                HStack {
                    Menu {
                        ForEach(DRTAvatarBackdrop.allCases) { backdrop in
                            Button {
                                withAnimation(.easeInOut(duration: 0.25)) {
                                    selectedBackdrop = backdrop.rawValue
                                }
                            } label: {
                                Label(
                                    backdrop.title,
                                    systemImage: selectedBackdrop == backdrop.rawValue
                                        ? "checkmark.circle.fill" : "play.rectangle"
                                )
                            }
                        }
                    } label: {
                        Label("CAMBIA EL FONDO", systemImage: "film.stack.fill")
                            .font(.system(size: 11, weight: .black, design: .rounded))
                            .tracking(0.5)
                            .foregroundStyle(Neon.gold)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 9)
                            .background(.black.opacity(0.79),
                                        in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12)
                                .stroke(Neon.gold.opacity(0.90), lineWidth: 1.3))
                    }
                    .accessibilityLabel("Cambia el fondo")
                    Spacer()
                }
                .padding(.horizontal, max(12, w * 0.025))
                .padding(.top, 112)

                if let patchDiagnostic {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("DIAGNÓSTICO DEL PARCHE")
                            .font(.system(size: 11, weight: .black, design: .monospaced))
                            .foregroundStyle(Neon.pink)
                        Text(patchDiagnostic)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Acceso X-TERMINIO: \(patchAccessDescription)")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.74))
                        Button {
                            let details = [
                                "X-TERMINIO — diagnóstico de parche",
                                "iOS \(AppInfo.osVersion) (\(AppInfo.osBuild))",
                                "Dispositivo: \(AppInfo.machineName)",
                                "Estado: \(patchAccessDescription)",
                                "Error: \(patchDiagnostic)"
                            ].joined(separator: "\n")
                            UIPasteboard.general.string = details
                        } label: {
                            Label("Copiar diagnóstico", systemImage: "doc.on.doc")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Neon.gold)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(14)
                    .frame(maxWidth: min(w - 32, 430), alignment: .leading)
                    .background(.black.opacity(0.86),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14)
                        .stroke(Neon.red.opacity(0.91), lineWidth: 1.5))
                    .shadow(color: Neon.red.opacity(0.55), radius: 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 25)
                    .transition(.opacity)
                }
            }
            .frame(width: w, height: h)
            .background(alignment: .topLeading) {
                Group {
                    if let videoName = DRTAvatarBackdrop(rawValue: selectedBackdrop)?.videoName,
                       Bundle.main.url(forResource: videoName, withExtension: "mp4") != nil {
                        DRTLoopingBackdropView(
                            videoName: videoName,
                            isPlaying: scenePhase == .active
                        )
                    } else {
                        Image("XterminioPanelBear")
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                    }
                }
                .frame(width: fullScreenWidth, height: fullScreenHeight)
                .clipped()
                .overlay {
                    LinearGradient(
                        colors: [.black.opacity(0.35), .clear, .black.opacity(0.10)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .offset(x: -geo.safeAreaInsets.leading,
                        y: -geo.safeAreaInsets.top)
                .allowsHitTesting(false)
            }
            .background(Neon.ink.ignoresSafeArea())
        }
        .onAppear {
            Task.detached(priority: .utility) {
                do { try DRTBundledPatchService.ensureInstalled() }
                catch { }
                let activeSlot = DRTBundledPatchService.confirmedActiveSlot(in: .avatar)
                await MainActor.run {
                    if !patchBusy {
                        if let name = activeSlot?.rawValue, let target = Target(rawValue: name) {
                            activeTargets = [target]
                        } else {
                            activeTargets = []
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showingHologramWeapons) {
            DRTHologramWeaponsSheet()
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingCielosMod) {
            DRTCielosModSheet()
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingDiagnostics) {
            SettingsView()
                .environmentObject(appState)
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingLogs) {
            LogView()
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingOfflineWorkshop) {
            DRTOfflineWorkshopView()
                .presentationDragIndicator(.visible)
        }
        .onChange(of: showingHologramWeapons) { visible in
            guard !visible else { return }
            if let slot = DRTBundledPatchService.confirmedActiveSlot(in: .avatar),
               let target = Target(rawValue: slot.rawValue) {
                activeTargets = [target]
            } else {
                activeTargets = []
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
            case .targetMissing: return "No se encontró el archivo original del juego en la ruta esperada. Comprueba la versión del juego y sus datos descargados."
            }
        }
        if let packageError = error as? PatchPackageError {
            switch packageError {
            case .targetAppUnavailable:
                if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
                    return "iOS 27: no se pudo abrir el contenedor de Free Fire. Para preparar una copia sin ese acceso, usa el menu de tres puntos > Modo Archivos (iOS 27)."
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
            return "No se pudo completar la operación de archivos (\(nsError.domain), código \(nsError.code)). Revisa permisos, espacio libre y el diagnóstico de acceso."
        }
        return "No se pudo completar la operación. Comprueba la compatibilidad y vuelve a intentarlo."
    }

    private func arena(width w: CGFloat, height h: CGFloat) -> some View {
        let buttonWidth = min(159.0, max(116.0, w * 0.405))
        let extraWidth = min(164.0, max(132.0, w * 0.43))
        let headY = h * 0.36
        let neckY = h * 0.43
        let chestY = h * 0.54
        return ZStack {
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
                             Color(red: active ? 0.44 : 0.22, green: 0.015, blue: 0.045),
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
                                 Color(red: 0.23, green: 0.01, blue: 0.035),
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
                let confirmed = DRTBundledPatchService.confirmedActiveSlot(in: .avatar)
                await MainActor.run {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.74)) {
                        if let confirmedName = confirmed?.rawValue,
                           let confirmedTarget = Target(rawValue: confirmedName) {
                            activeTargets = [confirmedTarget]
                        } else {
                            activeTargets = enabled ? [target] : []
                        }
                    }
                    patchBusy = false
                    patchDiagnostic = nil
                    announcer.announce("\(target.spokenName) \(enabled ? target.activationWord : target.deactivationWord)")
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            } catch {
                let previous = DRTBundledPatchService.confirmedActiveSlot(in: .avatar)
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

private enum DRTHologramChoice: String, CaseIterable {
    case pabloEscobar = "HOLOGRAMA NARCOS P"
    case elMencho = "HOLOGRAMA NARCOS M"
    case neblusa = "HOLOGRAMA MULTICOLOR"
    case cuadros = "HOLOGRAMA NEGRO +BLANCO"
    case tocino = "HOLOGRAMA CARNE RARA"

    var symbol: String {
        switch self {
        case .pabloEscobar: return "scope"
        case .elMencho: return "bolt.shield.fill"
        case .neblusa: return "cloud.fill"
        case .cuadros: return "square.grid.2x2.fill"
        case .tocino: return "flame.fill"
        }
    }

    var index: String {
        switch self {
        case .pabloEscobar: return "01"
        case .elMencho: return "02"
        case .neblusa: return "03"
        case .cuadros: return "04"
        case .tocino: return "05"
        }
    }

    var slot: DRTBundledPatchSlot {
        switch self {
        case .pabloEscobar: return .pablo
        case .elMencho: return .mencho
        case .neblusa: return .neblusa
        case .cuadros: return .cuadros
        case .tocino: return .tocino
        }
    }
}

private struct DRTHologramWeaponsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var announcer = DRTAudioAnnouncer.shared
    @State private var activeHologram: DRTHologramChoice?
    @State private var isWorking = false
    @State private var patchError: String?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Image("XterminioHologramRunes")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .saturation(1.86)
                    .contrast(1.37)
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
                                Text("X-TERMINIO EXTERNAL")
                                    .font(.system(size: 12, weight: .black, design: .monospaced))
                                    .tracking(2.3)
                                    .foregroundStyle(Neon.gold)
                                Text("HOLOGRAMA\nARMAS")
                                    .font(.system(size: min(40, geo.size.width * 0.095),
                                                  weight: .black, design: .rounded))
                                    .tracking(0.4)
                                    .foregroundStyle(.white)
                                    .shadow(color: Neon.red.opacity(0.95), radius: 13)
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
                                    .overlay(DRTElectricFrame(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Cerrar holograma armas")
                        }
                        .padding(.top, 28)

                        HStack(spacing: 10) {
                            Image(systemName: "bolt.circle.fill")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(Neon.gold)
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
                        .overlay(DRTElectricFrame(cornerRadius: 18, prominence: 0.75))

                        VStack(spacing: 18) {
                            ForEach(DRTHologramChoice.allCases, id: \.self) { choice in
                                hologramCard(choice)
                            }
                        }

                        if let patchError {
                            HStack(alignment: .top, spacing: 9) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(Neon.red)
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
                    .foregroundStyle(selected ? Neon.gold : Neon.gold.opacity(0.84))
                    .frame(width: 57, height: 57)
                    .background(.black.opacity(0.72),
                                in: RoundedRectangle(cornerRadius: 15))
                    .overlay(RoundedRectangle(cornerRadius: 15)
                        .stroke(Neon.gold.opacity(selected ? 1 : 0.74), lineWidth: selected ? 2.1 : 1.6))
                    .shadow(color: Neon.gold.opacity(selected ? 0.90 : 0.52), radius: selected ? 15 : 10)

                VStack(alignment: .leading, spacing: 7) {
                    Text(choice.index + " · HOLOGRAMA")
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .tracking(1.5)
                        .foregroundStyle(Neon.gold)
                    Text(choice.rawValue)
                        .font(.system(size: 17, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(selected ? "ACTIVADO" : "TOCAR PARA ACTIVAR")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(selected ? Neon.gold : .white.opacity(0.70))
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "chevron.right")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(selected ? Neon.gold : Neon.gold.opacity(0.72))
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 99, alignment: .leading)
            .background {
                DRTElectricSurface(material: .gold)
                    .overlay(.black.opacity(0.46))
                    .clipShape(RoundedRectangle(cornerRadius: 21))
            }
            .overlay(DRTElectricFrame(cornerRadius: 21,
                                      prominence: selected ? 1.0 : 0.76,
                                      tint: Neon.gold))
            .shadow(color: Neon.gold.opacity(selected ? 0.82 : 0.42), radius: selected ? 22 : 14)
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
                let confirmedHologram = DRTBundledPatchService.confirmedActiveSlot(in: .hologram)
                await MainActor.run {
                    withAnimation(.easeOut(duration: 0.22)) {
                        activeHologram = DRTHologramChoice.allCases.first {
                            Optional($0.slot) == confirmedHologram
                        } ?? (enabled ? DRTHologramChoice.allCases.first { $0.slot == slot } : nil)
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
                    announcer.announce("No se pudo cambiar \(spokenName). Revisa el error en pantalla")
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
            }
        }
    }
}

private enum DRTSkyChoice: String, CaseIterable {
    case mia = "CIELO MIA KHALIFA"
    case scarface = "CIELO SCARFACE"
    case cartas = "CIELO CARTAS"

    var symbol: String {
        switch self {
        case .mia: return "sparkles"
        case .scarface: return "cloud.fill"
        case .cartas: return "suit.spade.fill"
        }
    }

    var index: String {
        switch self {
        case .mia: return "01"
        case .scarface: return "02"
        case .cartas: return "03"
        }
    }

    var slot: DRTBundledPatchSlot {
        switch self {
        case .mia: return .mia
        case .scarface: return .scarface
        case .cartas: return .cartas
        }
    }
}

private struct DRTCielosModSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var announcer = DRTAudioAnnouncer.shared
    @State private var activeSky: DRTSkyChoice?
    @State private var isWorking = false
    @State private var patchError: String?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Image("XterminioSkyTwoMen")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .saturation(1.86)
                    .contrast(1.37)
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
                                Text("X-TERMINIO EXTERNAL")
                                    .font(.system(size: 12, weight: .black, design: .monospaced))
                                    .tracking(2.3)
                                    .foregroundStyle(Neon.gold)
                                Text("CIELOS\nMOD")
                                    .font(.system(size: min(40, geo.size.width * 0.095),
                                                  weight: .black, design: .rounded))
                                    .tracking(0.4)
                                    .foregroundStyle(.white)
                                    .shadow(color: Neon.red.opacity(0.95), radius: 13)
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
                                    .overlay(DRTElectricFrame(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Cerrar cielos mod")
                        }
                        .padding(.top, 28)

                        HStack(spacing: 10) {
                            Image(systemName: "bolt.circle.fill")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(Neon.gold)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("SELECCIONA UN CIELO")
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
                        .overlay(DRTElectricFrame(cornerRadius: 18, prominence: 0.75))

                        VStack(spacing: 18) {
                            ForEach(DRTSkyChoice.allCases, id: \.self) { choice in
                                skyCard(choice)
                            }
                        }

                        if let patchError {
                            HStack(alignment: .top, spacing: 9) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(Neon.red)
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
            let currentSky = DRTBundledPatchService.confirmedActiveSlot(in: .sky)
            activeSky = DRTSkyChoice.allCases.first { Optional($0.slot) == currentSky }
        }
    }

    private func skyCard(_ choice: DRTSkyChoice) -> some View {
        let selected = activeSky == choice
        return Button {
            toggleSky(choice)
        } label: {
            HStack(spacing: 13) {
                Image(systemName: choice.symbol)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(selected ? Neon.gold : .white)
                    .frame(width: 57, height: 57)
                    .background(.black.opacity(0.72),
                                in: RoundedRectangle(cornerRadius: 15))
                    .overlay(RoundedRectangle(cornerRadius: 15)
                        .stroke(selected ? Neon.gold : Neon.red, lineWidth: 1.6))
                    .shadow(color: (selected ? Neon.gold : Neon.red).opacity(0.80), radius: 12)

                VStack(alignment: .leading, spacing: 7) {
                    Text(choice.index + " · CIELO")
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .tracking(1.5)
                        .foregroundStyle(Neon.gold)
                    Text(choice.rawValue.replacingOccurrences(of: "CIELO ", with: ""))
                        .font(.system(size: 17, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(selected ? "ACTIVADO" : "TOCAR PARA ACTIVAR")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.70))
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "chevron.right")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(selected ? Neon.gold : .white.opacity(0.75))
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 99, alignment: .leading)
            .background {
                DRTElectricSurface(material: .card)
                    .overlay(.black.opacity(0.46))
                    .clipShape(RoundedRectangle(cornerRadius: 21))
            }
            .overlay(DRTElectricFrame(cornerRadius: 21,
                                      prominence: selected ? 1.0 : 0.76,
                                      tint: selected ? Neon.gold : Neon.red))
            .shadow(color: (selected ? Neon.gold : Neon.red).opacity(0.65), radius: 22)
        }
        .buttonStyle(.plain)
        .disabled(isWorking)
        .opacity(isWorking ? 0.74 : 1)
        .accessibilityLabel(choice.rawValue)
        .accessibilityValue(selected ? "Activado" : "Desactivado")
    }

    private func toggleSky(_ choice: DRTSkyChoice) {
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
                let confirmedSky = DRTBundledPatchService.confirmedActiveSlot(in: .sky)
                await MainActor.run {
                    withAnimation(.easeOut(duration: 0.22)) {
                        activeSky = DRTSkyChoice.allCases.first {
                            Optional($0.slot) == confirmedSky
                        } ?? (enabled ? DRTSkyChoice.allCases.first { $0.slot == slot } : nil)
                    }
                    isWorking = false
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    announcer.announce("\(spokenName) \(enabled ? "ACTIVADO" : "DESACTIVADO")")
                }
            } catch {
                let currentSky = DRTBundledPatchService.confirmedActiveSlot(in: .sky)
                let explanation = DRTExternalPanel.patchFailureDescription(error)
                await MainActor.run {
                    isWorking = false
                    activeSky = DRTSkyChoice.allCases.first {
                        Optional($0.slot) == currentSky
                    }
                    patchError = "No se pudo cambiar \(spokenName). " + explanation
                    announcer.announce("No se pudo cambiar \(spokenName). Revisa el error en pantalla")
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
                        Color.clear.frame(width: 1, height: 14)
                        Spacer()
                        Text("● ONLINE")
                            .font(.system(size: 10, weight: .black, design: .rounded))
                            .tracking(1).foregroundStyle(Neon.green)
                    }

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
            .navigationTitle("X-TERMINIO · ID")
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


// MARK: - Preparacion local mediante Archivos, sin acceso al sandbox del juego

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

    private var selectedSlot: DRTBundledPatchSlot {
        DRTBundledPatchSlot(rawValue: selectedSlotName) ?? .head
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Neon.ink.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 19) {
                        Label("ALTERNATIVA PARA iOS 27", systemImage: "folder.badge.plus")
                            .font(.system(size: 18, weight: .black, design: .rounded))
                            .foregroundStyle(Neon.gold)
                        Text("Importa un archivo desde Archivos, prepara una copia con el paquete incluido en X-TERMINIO y guarda el resultado. No requiere acceso al contenedor privado de Free Fire.")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.88))

                        VStack(alignment: .leading, spacing: 12) {
                            Text("1 · ELIGE LA OPCION")
                                .font(.caption.weight(.black))
                                .foregroundStyle(Neon.gold)
                            Picker("Efecto", selection: $selectedSlotName) {
                                Section("HEAD / NECK / CHEST") {
                                    ForEach([DRTBundledPatchSlot.head, .neck, .chest, .magic, .drag], id: \.rawValue) { slot in
                                        Text(slot.rawValue).tag(slot.rawValue)
                                    }
                                }
                                Section("HOLOGRAMAS") {
                                    ForEach([DRTBundledPatchSlot.pablo, .mencho, .neblusa, .cuadros, .tocino], id: \.rawValue) { slot in
                                        Text(slot.rawValue).tag(slot.rawValue)
                                    }
                                }
                                Section("CIELOS MOD") {
                                    ForEach([DRTBundledPatchSlot.mia, .scarface, .cartas], id: \.rawValue) { slot in
                                        Text(slot.rawValue).tag(slot.rawValue)
                                    }
                                }
                            }
                            .tint(Neon.gold)
                            .disabled(isPreparing)
                            .onChange(of: selectedSlotName) { _ in
                                prepared = nil
                                feedback = nil
                            }

                            Text("2 · IMPORTA EL ARCHIVO ORIGINAL")
                                .font(.caption.weight(.black))
                                .foregroundStyle(Neon.gold)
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
                            .tint(Neon.red)
                            .disabled(isPreparing)
                        }
                        .padding(17)
                        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))

                        if isPreparing {
                            ProgressView("Preparando copias locales...")
                                .tint(Neon.gold)
                                .foregroundStyle(.white)
                        }

                        if let prepared {
                            VStack(alignment: .leading, spacing: 12) {
                                Label("3 · ARCHIVOS PREPARADOS", systemImage: "checkmark.shield.fill")
                                    .font(.caption.weight(.black))
                                    .foregroundStyle(Neon.gold)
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
                                .tint(Neon.gold)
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
                            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
                        }
                        if let feedback {
                            Text(feedback)
                                .font(.footnote)
                                .foregroundStyle(Neon.pink)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Label("IMPORTANTE", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.black))
                            .foregroundStyle(Neon.gold)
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
                        .tint(Neon.gold)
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
