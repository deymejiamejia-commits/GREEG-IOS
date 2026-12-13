import SwiftUI
import WebKit
import SceneKit
import CryptoKit
import UIKit
import Security
import AVFoundation
import AVKit
import Vision
import CoreImage
import ImageIO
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


private struct NexusChristmasLights<S: Shape>: View {
    let shape: S
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private let colors: [Color] = [
        Color(red: 1, green: 0.31, blue: 0.37),
        Color(red: 1, green: 0.79, blue: 0.28),
        Color(red: 0.39, green: 0.81, blue: 1),
        Color(red: 0.45, green: 0.93, blue: 0.58)
    ]

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            if size.width > 12, size.height > 12 {
                let bounds = CGRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4)
                let wire = shape.path(in: bounds)
                let compact = size.height < 44
                let spacing: CGFloat = compact ? 17 : 23
                let count = max(colors.count, Int((bounds.width + bounds.height) * 2 / spacing))
                let points = (0..<count).compactMap { index in
                    let progress = (CGFloat(index) + 0.5) / CGFloat(count)
                    return wire.trimmedPath(from: 0, to: progress).currentPoint
                }
                let paused = reduceMotion || scenePhase != .active

                TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: paused)) { timeline in
                    let time = timeline.date.timeIntervalSinceReferenceDate
                    Canvas { context, _ in
                        context.stroke(wire, with: .color(.white.opacity(0.27)), lineWidth: 0.8)

                        for (index, point) in points.enumerated() {
                            // Cuatro grupos se encienden por turnos alrededor del marco.
                            let group = index % colors.count
                            let phase = time * (2 * Double.pi / 2.4) - Double(group) * (.pi / 2)
                            let wave = (1 + cos(phase)) / 2
                            let brightness = paused ? 0.85 : 0.24 + 0.76 * wave * wave
                            let color = colors[group]
                            let radius: CGFloat = compact ? 1.7 : 2.4
                            let bulb = CGRect(x: point.x - radius, y: point.y - radius,
                                              width: radius * 2, height: radius * 2)
                            let halo = bulb.insetBy(dx: -2.5, dy: -2.5)
                            context.fill(Path(ellipseIn: halo), with: .radialGradient(
                                Gradient(colors: [color.opacity(brightness * 0.8), color.opacity(0)]),
                                center: point, startRadius: radius / 2, endRadius: halo.width / 2
                            ))
                            context.fill(Path(ellipseIn: bulb), with: .color(color.opacity(brightness)))
                            let core = bulb.insetBy(dx: radius * 0.6, dy: radius * 0.6)
                            context.fill(Path(ellipseIn: core), with: .color(.white.opacity(brightness * 0.85)))
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct NexusChristmasOverlay3105: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { timeline in
            Canvas { context, size in
                let time = timeline.date.timeIntervalSinceReferenceDate
                guard size.width > 0, size.height > 0 else { return }

                // Copos grandes y pequeños que caen continuamente por toda la pantalla.
                for index in 0..<42 where index % 5 != 0 {
                    let seed = Double(index)
                    let speed = 0.075 + Double(index % 7) * 0.012
                    let progress = (time * speed + seed * 0.173).truncatingRemainder(dividingBy: 1)
                    let baseX = CGFloat((index * 47 + 11) % 100) / 100 * size.width
                    let sway = CGFloat(sin(time * (0.8 + seed * 0.025) + seed)) * (8 + CGFloat(index % 5) * 3)
                    let point = CGPoint(x: min(max(baseX + sway, 5), size.width - 5),
                                        y: CGFloat(progress) * (size.height + 28) - 14)
                    let glyph = Text("❄")
                        .font(.system(size: CGFloat(9 + index % 5 * 3), weight: .medium))
                        .foregroundColor(.white.opacity(0.72 + Double(index % 3) * 0.09))
                    context.draw(glyph, at: point)
                }

            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct VMFixedCharacterPanel: View {
    var body: some View {
        VStack(spacing: 8) {
            Text("PERSONAJE 3D")
                .font(.system(size: 14, weight: .black, design: .rounded))
                .foregroundStyle(VMStoreTheme.goldGradient)
                .shadow(color: VMStoreTheme.gold.opacity(0.65), radius: 7)
            VMCharacterModelView()
                .frame(maxWidth: .infinity)
                .frame(height: 370)
                .accessibilityLabel("Personaje 3D fijo sin plataforma")
            Text("ROUK ORIGINAL · GLB 3D")
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .tracking(0.65)
                .foregroundStyle(VMStoreTheme.goldGradient)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 12)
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

/// Botón premium oscuro con relieve plateado, luz acentuada y letra
/// condensada. Link deja el control de la navegación a iOS.
private struct VMOfficialPurchaseButton: View {
    let title: String
    let caption: String
    let symbol: String
    let accent: Color
    let destination: URL
    let accessibilityText: String

    var body: some View {
        Link(destination: destination) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 21, weight: .heavy))
                    .foregroundColor(.white)
                    .frame(width: 27, height: 30)
                    .shadow(color: accent.opacity(0.94), radius: 7)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.custom("AvenirNextCondensed-Heavy", size: 19, relativeTo: .headline))
                        .tracking(0.4)
                        .foregroundStyle(LinearGradient(
                            colors: [.white, Color(red: 0.72, green: 0.76, blue: 0.83), .white],
                            startPoint: .top, endPoint: .bottom))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(caption)
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .tracking(0.3)
                        .foregroundColor(accent)
                    .shadow(color: accent.opacity(0.50), radius: 5)
                        .lineLimit(1)
                        .minimumScaleFactor(0.68)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .frame(maxWidth: .infinity, minHeight: 63)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(
                        colors: [accent.opacity(0.35),
                                 Color(red: 0.065, green: 0.055, blue: 0.095),
                                 Color.black],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(LinearGradient(
                        colors: [.white.opacity(0.95), accent, accent.opacity(0.95),
                                 Color.white.opacity(0.78)],
                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2.2)
            }
            .overlay(alignment: .top) {
                Capsule()
                    .fill(LinearGradient(colors: [.clear, .white.opacity(0.62), .clear],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(height: 1.5)
                    .padding(.horizontal, 20)
                    .padding(.top, 3)
            }
            .shadow(color: accent.opacity(0.85), radius: 16, y: 5)
            .shadow(color: accent.opacity(0.28), radius: 24, y: 7)
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Abre el perfil o conversación en su aplicación o navegador")
    }
}

/// Tarjeta VIP de aspecto metálico, con cristal ahumado y detalles tallados.
/// Solo es una capa decorativa: los botones y el campo siguen siendo nativos.
private struct VMGoldVIPPanelBackground: View {
    private let corner: CGFloat = 26

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(LinearGradient(
                    colors: [
                        Color(red: 0.14, green: 0.12, blue: 0.16).opacity(0.88),
                        Color(red: 0.035, green: 0.035, blue: 0.055).opacity(0.83),
                        Color(red: 0.025, green: 0.03, blue: 0.05).opacity(0.91)
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))

            RadialGradient(
                colors: [VMStoreTheme.gold.opacity(0.24), .clear],
                center: .init(x: 0.48, y: 0.02),
                startRadius: 0, endRadius: 255
            )

            RadialGradient(
                colors: [VMStoreTheme.purple.opacity(0.20), .clear],
                center: .init(x: 0.02, y: 0.74),
                startRadius: 0, endRadius: 190
            )

            RadialGradient(
                colors: [Color(red: 0.08, green: 0.90, blue: 0.40).opacity(0.13), .clear],
                center: .init(x: 0.98, y: 0.80),
                startRadius: 0, endRadius: 190
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .stroke(LinearGradient(
                    colors: [
                        VMStoreTheme.goldLight.opacity(0.95),
                        VMStoreTheme.gold.opacity(0.78),
                        .white.opacity(0.22),
                        VMStoreTheme.gold.opacity(0.82)
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ), lineWidth: 1.9)
        }
        .overlay {
            RoundedRectangle(cornerRadius: corner - 5, style: .continuous)
                .inset(by: 5)
                .stroke(.white.opacity(0.11), lineWidth: 0.7)
        }
        .overlay(alignment: .top) {
            Capsule()
                .fill(VMStoreTheme.goldGradient)
                .frame(width: 148, height: 3)
                .shadow(color: VMStoreTheme.gold.opacity(0.85), radius: 9)
                .offset(y: -1)
        }
        .overlay(alignment: .topLeading) {
            Image(systemName: "sparkle")
                .font(.system(size: 16, weight: .light))
                .foregroundColor(VMStoreTheme.goldLight.opacity(0.67))
                .padding(.top, 19)
                .padding(.leading, 20)
        }
        .overlay(alignment: .topTrailing) {
            Image(systemName: "sparkle")
                .font(.system(size: 16, weight: .light))
                .foregroundColor(VMStoreTheme.goldLight.opacity(0.67))
                .padding(.top, 19)
                .padding(.trailing, 20)
        }
        .shadow(color: VMStoreTheme.gold.opacity(0.18), radius: 20, y: 8)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Login nativo: el león es el diseño; el campo KEY y ENTRAR funcionan por SwiftUI.
private struct VMExternalExactLoginView: View {
    @Binding var key: String
    let busy: Bool
    let errorMessage: String?
    let onEnter: () -> Void
    @FocusState private var keyFocused: Bool

    private var canEnter: Bool {
        !busy && !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submitKey() {
        guard canEnter else { return }
        keyFocused = false
        onEnter()
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            ZStack {
                Image("GreggChristmasLogin")
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)

                Color.clear
                    .frame(width: width * 0.68, height: height * 0.087)
                    .contentShape(Rectangle())
                    .onTapGesture { keyFocused = true }
                    .position(x: width * 0.495, y: height * 0.807)
                    .accessibilityHidden(true)

                TextField("", text: $key)
                    .textFieldStyle(.plain)
                    .font(.system(size: max(14, width * 0.035), weight: .semibold))
                    .foregroundStyle(.white)
                    .tint(.white)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .submitLabel(.go)
                    .focused($keyFocused)
                    .onSubmit { submitKey() }
                    .frame(width: width * 0.51, height: height * 0.054, alignment: .leading)
                    .background((keyFocused || !key.isEmpty) ? Color.black.opacity(0.92) : Color.clear)
                    .position(x: width * 0.542, y: height * 0.807)
                    .accessibilityLabel("Ingresa tu KEY")

                Button(action: submitKey) {
                    Color.clear
                        .frame(width: width * 0.31, height: max(44, height * 0.085))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canEnter)
                .position(x: width * 0.5, y: height * 0.9)
                .accessibilityLabel("Activar")

                VStack(spacing: 8) {
                    if busy {
                        ProgressView("Verificando KEY…")
                            .tint(.white)
                            .foregroundStyle(.white)
                            .padding(10)
                            .background(.black.opacity(0.86), in: RoundedRectangle(cornerRadius: 12))
                    }
                    if let errorMessage, !errorMessage.isEmpty {
                        Text(errorMessage)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .padding(12)
                            .background(.black.opacity(0.86), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .frame(maxWidth: min(width * 0.88, 500))
                .position(x: width * 0.5, y: height * 0.70)
                .allowsHitTesting(false)
            }
            .frame(width: width, height: height)
        }
        .background(Color.black)
        .ignoresSafeArea(.container)
        .preferredColorScheme(.dark)
    }

    private func loginArtwork(width: CGFloat) -> some View {
        // Coordenadas de la imagen original (1672 × 941). En iPhone solo
        // recortamos los rayos laterales para ampliar los dos controles.
        let visibleWidth = min(1672, max(1300, width * 3))
        let sx = width / visibleWidth
        let sy = max(sx, 44 / 156)
        let artWidth = 1672 * sx
        let artHeight = 941 * sy

        return ZStack {
            Image("GreggChristmasLogin")
                .resizable()
                .accessibilityHidden(true)
                .allowsHitTesting(false)

            // Toda la placa abre el teclado, incluido el icono de la llave.
            Color.clear
                .frame(width: 1180 * sx, height: max(44, 144 * sy))
                .contentShape(Rectangle())
                .onTapGesture { keyFocused = true }
                .position(x: 836 * sx, y: 646 * sy)
                .accessibilityHidden(true)

            TextField("", text: $key)
                .textFieldStyle(.plain)
                .font(.system(size: min(24, max(16, 48 * sy)), weight: .semibold, design: .rounded))
                .foregroundColor(.white)
                .tint(.yellow)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .submitLabel(.go)
                .focused($keyFocused)
                .onSubmit { submitKey() }
                .padding(.horizontal, 6)
                .frame(width: 690 * sx, height: 96 * sy)
                .background((keyFocused || !key.isEmpty) ? Color(red: 0.01, green: 0.03, blue: 0.08) : .clear)
                .position(x: 915 * sx, y: 645 * sy)
                .accessibilityLabel("Ingresa tu key")

            Button(action: submitKey) {
                Color.clear
                    .frame(width: 940 * sx, height: max(44, 148 * sy))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canEnter)
            .accessibilityLabel("Entrar")
            .position(x: 836 * sx, y: 802 * sy)
        }
        .frame(width: artWidth, height: artHeight)
        .frame(width: width, height: artHeight)
        .clipped()
    }

    private var officialLinks: some View {
        VStack(spacing: 14) {
            HStack(spacing: 9) {
                Rectangle()
                    .fill(LinearGradient(colors: [.clear, .white.opacity(0.65)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(maxWidth: .infinity)
                    .frame(height: 1)
                Text("COMPRAS EN MIS PERFILES OFICIALES")
                    .font(.custom("AvenirNextCondensed-Heavy", size: 17, relativeTo: .headline))
                    .tracking(0.8)
                    .foregroundStyle(LinearGradient(
                        colors: [.white, Color(red: 0.78, green: 0.80, blue: 0.86), .white],
                        startPoint: .top, endPoint: .bottom))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .shadow(color: .white.opacity(0.20), radius: 5)
                Rectangle()
                    .fill(LinearGradient(colors: [.white.opacity(0.65), .clear],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(maxWidth: .infinity)
                    .frame(height: 1)
            }

            HStack(spacing: 11) {
                VMOfficialPurchaseButton(
                    title: "TIKTOK",
                    caption: "@GREGG_TOP",
                    symbol: "music.note",
                    accent: Color(red: 1.0, green: 0.08, blue: 0.97),
                    destination: URL(string: "https://www.tiktok.com/@gregg_top")!,
                    accessibilityText: "Abrir perfil oficial de TikTok gregg_top"
                )
                VMOfficialPurchaseButton(
                    title: "WHATSAPP",
                    caption: "CONTACTO DIRECTO",
                    symbol: "message.fill",
                    accent: Color(red: 0.05, green: 1.0, blue: 0.39),
                    destination: URL(string: "https://wa.me/51918681029?text=Hola%2C%20quiero%20comprar%20una%20key%20de%20X%20TERMINIO")!,
                    accessibilityText: "Abrir WhatsApp para consultar por una key al más cincuenta y uno, nueve uno ocho seis ocho uno cero dos nueve"
                )
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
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

enum AccessKeyStore {
    private static let account = "gregg.hack.external.access-key"
    private static let validatedAtKey = "gregg.hack.external.last-validation"
    private static let expirationKey = "gregg.hack.external.key-expires-at"

    // El servidor usa datetime.isoformat() con zona horaria; admite ambos
    // formatos ISO-8601 con y sin fracciones de segundos.
    private static func parseExpiration(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: raw) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: raw)
    }

    static func hasExpired() -> Bool {
        guard let timestamp = UserDefaults.standard.object(forKey: expirationKey) as? TimeInterval
        else { return false }
        return Date().timeIntervalSince1970 >= timestamp
    }

    static func load() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrAccount as String: account,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var value: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { return nil }
        let key = String(data: data, encoding: .utf8)
        return key?.isEmpty == false ? key : nil
    }

    @discardableResult static func save(_ key: String, expiresAt: String?) -> Bool {
        if let expiry = parseExpiration(expiresAt), expiry <= Date() { return false }
        remove()
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrAccount as String: account,
                                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                                kSecValueData as String: Data(key.utf8)]
        let status = SecItemAdd(q as CFDictionary, nil)
        if status == errSecSuccess { markValidated(expiresAt: expiresAt) }
        return status == errSecSuccess
    }

    // Nunca inventar una fecha de vencimiento si el servidor no la envía.
    // La última fecha conocida se conserva durante fallos transitorios de red.
    static func markValidated(expiresAt: String?) {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: validatedAtKey)
        if let expiration = parseExpiration(expiresAt) {
            UserDefaults.standard.set(expiration.timeIntervalSince1970, forKey: expirationKey)
        }
    }

    static func remove() {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
        UserDefaults.standard.removeObject(forKey: validatedAtKey)
        UserDefaults.standard.removeObject(forKey: expirationKey)
    }
}

/// Identidad aleatoria de esta instalación, protegida por el Keychain del iPhone.
/// ThisDeviceOnly evita que se migre a otro teléfono mediante una copia de seguridad.
enum DeviceIdentityStore {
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
    enum ValidationError: Error { case licenseDenied }

    static func validate(_ key: String) async throws -> KeyResponse {
        #if DEBUG
        let configured = Bundle.main.object(forInfoDictionaryKey: "VM_STORE_LICENSE_URL") as? String
        guard let url = URL(string: configured ?? "") else { throw URLError(.badURL) }
        #else
        guard let url = URL(string: DRTObfuscatedEndpoints.$licenseValidationURL) else {
            throw URLError(.badURL)
        }
        #endif
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "key": key,
            "device_id": DeviceIdentityStore.identifier(),
            "app_id": "3105"
        ])
        guard let host = url.host, !host.isEmpty else { throw URLError(.badURL) }
        let pinningDelegate = DRTServerTrustPinningDelegate(expectedHost: host)
        let session = URLSession(
            configuration: .ephemeral,
            delegate: pinningDelegate,
            delegateQueue: nil
        )
        let (data, response) = try await session.data(for: request)
        session.finishTasksAndInvalidate()
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        // 401/403 son una denegación explícita: una key revocada o bloqueada
        // nunca debe confundirse con un fallo temporal de red.
        if http.statusCode == 401 || http.statusCode == 403 {
            throw ValidationError.licenseDenied
        }
        guard http.statusCode == 200 else {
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
    @State private var authorizationNotified = false
    @State private var validationInProgress = false

    init(onAuthorized: @escaping () -> Void) {
        self.onAuthorized = onAuthorized
        // No abrir una sesión solo porque exista una key en Keychain.
        // El panel aparece únicamente después de validar la key contra el servidor.
        _authorizedKey = State(initialValue: nil)
    }

    var body: some View {
        Group {
            if authorizedKey != nil {
                DRTExternalPanel()
            } else if restoring {
                ZStack {
                    Color.black.ignoresSafeArea()
                    ProgressView("Verificando acceso…").tint(Neon.red)
                }
            } else {
                DRTExternalLogin(onAccepted: { key, expiresAt in
                    guard AccessKeyStore.save(key, expiresAt: expiresAt) else { return false }
                    authorizedKey = key
                    return true
                })
            }
        }
        .preferredColorScheme(.dark)
        .task { await restore() }
        .onChange(of: authorizedKey) { newKey in
            if newKey != nil { notifyAuthorized() }
            else { authorizationNotified = false }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active && authorizedKey != nil {
                Task { await revalidate() }
            }
        }
        // Mientras la sesión está abierta, consultar periódicamente el servidor.
        // Así un ban desde el bot cierra también una app que quedó en primer plano.
        .task(id: authorizedKey) {
            guard authorizedKey != nil else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 300_000_000_000)
                guard !Task.isCancelled else { break }
                await revalidate()
            }
        }
    }

    @MainActor private func notifyAuthorized() {
        guard !authorizationNotified else { return }
        authorizationNotified = true
        onAuthorized()
    }

    @MainActor private func restore() async {
        defer { restoring = false }
        if AccessKeyStore.hasExpired() {
            logout()
            return
        }
        guard let key = AccessKeyStore.load() else { return }
        do {
            let response = try await AccessAPI.validate(key)
            guard response.valid, !AccessKeyStore.hasExpired() else {
                logout()
                return
            }
            AccessKeyStore.markValidated(expiresAt: response.expires_at)
            guard !AccessKeyStore.hasExpired() else {
                logout()
                return
            }
            authorizedKey = key
            notifyAuthorized()
        } catch is AccessAPI.ValidationError {
            // 401/403: revocación confirmada. Eliminar la credencial y pedir otra.
            logout()
        } catch {
            // Mostrar siempre el shell nativo ante una caída temporal del servidor.
            // Las acciones privadas siguen exigiendo licencia y atestación en backend.
            authorizedKey = key
            notifyAuthorized()
        }
    }

    @MainActor private func revalidate() async {
        guard !validationInProgress, let key = authorizedKey else { return }
        if AccessKeyStore.hasExpired() {
            logout()
            return
        }
        validationInProgress = true
        defer { validationInProgress = false }
        do {
            let response = try await AccessAPI.validate(key)
            guard authorizedKey == key else { return }
            if response.valid {
                AccessKeyStore.markValidated(expiresAt: response.expires_at)
                if AccessKeyStore.hasExpired() { logout() }
            } else {
                // Cualquier respuesta válida del servidor que niegue acceso
                // invalida la sesión local, aunque el estado no sea conocido.
                logout()
            }
        } catch is AccessAPI.ValidationError {
            // HTTP 401/403: revocación o bloqueo confirmado por el servidor.
            logout()
        } catch {
            // Un fallo transitorio de red/servidor no revoca una licencia.
            // Mantener el panel y la credencial; reintentar en la siguiente
            // comprobación. Solo 401/403 o valid:false cierran la sesión.
        }
    }

    @MainActor private func logout() {
        AccessKeyStore.remove()
        authorizedKey = nil
        authorizationNotified = false
    }
}

private enum NexusInterfaceTab: String, CaseIterable, Decodable {
    case home, status, holograms

    var title: String {
        switch self {
        case .home: return "INICIO"
        case .status: return "ESTADISTICAS"
        case .holograms: return "HOLOGRAMAS"
        }
    }

    var icon: String {
        switch self {
        case .home: return "scope"
        case .status: return "chart.bar"
        case .holograms: return "cube"
        }
    }
}

private struct NexusRemoteOption: Identifiable {
    let id: String
    let title: String
    let category: String
}

private struct NexusRemotePage: Decodable {
    let id: String
    let title: String
    let enabled: Bool
}

private struct NexusPreviewHologram: Decodable, Identifiable {
    let id: String
    let title: String
}

private final class NexusInterfaceAppearance: ObservableObject {
    private struct Manifest: Decodable {
        let version: Int
        let revision: String
        let labels: [String: String]
        let accent: String
        let artwork: [String: String]
        let tabs: [NexusInterfaceTab]?
        let previewHolograms: [NexusPreviewHologram]?
        let model3DURL: String?
        let backgroundURL: String?
        let components: [String: Double]?
        let remotePages: [NexusRemotePage]?
    }

    static let shared = NexusInterfaceAppearance()
    private static var baseURL: URL? {
        guard var components = URLComponents(url: NexusRemoteUIEndpoint.url(), resolvingAgainstBaseURL: false),
              components.scheme == "https", components.host != nil else { return nil }
        components.path = "/ui/v1/"
        components.query = nil
        components.fragment = nil
        return components.url
    }
    @Published private var manifest: Manifest?
    @Published private var remoteAssets: [String: DRTPrivatePatchMetadata.RemoteAsset] = [:]
    @Published private var catalogEntries: [String: DRTPrivatePatchMetadata.Entry] = [:]
    @Published private var generatedModelURL: URL?
    @Published private var generatedModelAsset: DRTPrivatePatchMetadata.RemoteAsset?
    private var refreshing = false

    private init() {}

    var isAvailable: Bool { manifest != nil }

    @MainActor func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        for attempt in 0..<2 {
            if Task.isCancelled { return }
            let remotePayload = await Task.detached(priority: .utility) { () -> (Data?, Data?, Data?) in
                do {
                    try DRTBundledPatchService.refreshRemoteCatalogIfNeeded()
                    return (DRTPrivatePatchMetadata.remoteUIConfigData(),
                            DRTPrivatePatchMetadata.remoteAssetsData(),
                            DRTPrivatePatchMetadata.entriesData())
                } catch {
                    return (nil, nil, nil)
                }
            }.value
            if let data = remotePayload.0, data.count <= 64_000,
               let updated = try? JSONDecoder().decode(Manifest.self, from: data),
               ([1, 2].contains(updated.version)), !updated.revision.isEmpty,
               updated.labels.count <= 100, updated.artwork.count <= 100 {
                guard !Task.isCancelled else { return }
                manifest = updated
                if let assetsData = remotePayload.1,
                   let assets = try? JSONDecoder().decode([String: DRTPrivatePatchMetadata.RemoteAsset].self, from: assetsData) {
                    remoteAssets = assets
                } else {
                    remoteAssets = [:]
                }
                if let entriesData = remotePayload.2,
                   let entries = try? JSONDecoder().decode([String: DRTPrivatePatchMetadata.Entry].self, from: entriesData) {
                    catalogEntries = entries
                } else {
                    catalogEntries = [:]
                }
                // Precalentar las miniaturas privadas en segundo plano para que
                // las tarjetas de texturas y hologramas ya estén listas al abrirse.
                let imageURLs = Array(updated.artwork.keys.prefix(48)).compactMap { self.artwork($0) }
                Task.detached(priority: .utility) {
                    for url in imageURLs {
                        if NexusArtworkDiskCache.image(for: url) != nil { continue }
                        var request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 12)
                        request.setValue("image/*, */*;q=0.8", forHTTPHeaderField: "Accept")
                        if let (data, response) = try? await URLSession.shared.data(for: request),
                           (response as? HTTPURLResponse)?.statusCode == 200,
                           UIImage(data: data) != nil {
                            NexusArtworkDiskCache.store(data, for: url)
                        }
                    }
                }
                return
            }
            if attempt == 0 { try? await Task.sleep(for: .seconds(2)) }
        }
        // Remote catalog failure must not block the native app. Keep any previously
        // loaded manifest in memory; on first launch the built-in SwiftUI defaults
        // remain usable while the 30-second refresh loop retries the server.
    }

    var tabs: [NexusInterfaceTab] {
        let defaults: [NexusInterfaceTab] = [.home, .holograms]
        let order: [NexusInterfaceTab]
        if let configured = manifest?.tabs, configured.count == defaults.count,
           Set(configured) == Set(defaults) {
            order = configured
        } else {
            order = defaults
        }
        let visible = order.filter { $0 == .home || pageEnabled($0.rawValue) }
        return visible.contains(.home) ? visible : [.home]
    }

    var remoteOptions: [NexusRemoteOption] {
        catalogEntries.compactMap { key, entry in
            guard let category = entry.category,
                  ["control", "hologram", "texture"].contains(category),
                  entry.enabled != false, entry.deleted != true,
                  let title = entry.displayName, !title.isEmpty else { return nil }
            // Los hologramas conservan su destino dentro del paquete .3105.
            // Controles y texturas remotos sí requieren target_path del catálogo.
            
            return NexusRemoteOption(id: key, title: title, category: category)
        }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    func catalogTitle(_ key: String, fallback: String) -> String {
        remoteOptions.first(where: { $0.id == key })?.title ?? fallback
    }

    func pageEnabled(_ id: String) -> Bool {
        guard let pages = manifest?.remotePages else { return true }
        return pages.first(where: { $0.id == id })?.enabled ?? false
    }

    func number(_ key: String, fallback: Double, minimum: Double, maximum: Double) -> Double {
        guard let value = manifest?.components?[key], value.isFinite else { return fallback }
        return min(maximum, max(minimum, value))
    }

    var previewHolograms: [NexusPreviewHologram] {
        guard let cards = manifest?.previewHolograms, cards.count <= 24,
              Set(cards.map(\.id)).count == cards.count else { return [] }
        return cards.filter {
            $0.id.hasPrefix("holo_") && !$0.title.isEmpty && $0.title.count <= 80 &&
                manifest?.artwork[$0.id] != nil && artwork($0.id) != nil
        }
    }

    func label(_ fallback: String) -> String {
        guard let value = manifest?.labels[fallback.uppercased()],
              !value.isEmpty, value.count <= 80 else { return fallback }
        return value
    }

    func tint(_ fallback: Color) -> Color {
        guard let hex = manifest?.accent, hex.count == 6,
              let value = UInt32(hex, radix: 16) else { return fallback }
        return Color(red: Double((value >> 16) & 255) / 255,
                     green: Double((value >> 8) & 255) / 255,
                     blue: Double(value & 255) / 255)
    }

    var remoteBackgroundURL: URL? {
        guard let key = manifest?.backgroundURL else { return nil }
        if let asset = remoteAssets[key], ["image", "video"].contains(asset.category),
           let url = URL(string: asset.url), url.scheme == "https" { return url }
        if let url = URL(string: key), url.scheme == "https", url.host != nil { return url }
        return nil
    }

    var remoteBackgroundIsVideo: Bool {
        guard let key = manifest?.backgroundURL else { return false }
        return remoteAssets[key]?.category == "video"
    }

    var remoteModel3DURL: URL? {
        if let generatedModelURL { return generatedModelURL }
        guard let key = manifest?.model3DURL else { return nil }
        if let asset = remoteAssets[key], asset.category == "model3d",
           let url = URL(string: asset.url), url.scheme == "https" { return url }
        if let url = URL(string: key), url.scheme == "https", url.host != nil { return url }
        return nil
    }
    var remoteAssetMap: [String: DRTPrivatePatchMetadata.RemoteAsset] {
        var assets = remoteAssets
        if let generatedModelAsset { assets["generated_uid_model"] = generatedModelAsset }
        return assets
    }

    @MainActor func setGeneratedModelURL(_ url: URL?) {
        guard let url, url.scheme == "https", url.host != nil,
              url.pathExtension.lowercased() == "glb" else {
            generatedModelURL = nil
            generatedModelAsset = nil
            return
        }
        generatedModelURL = url
        generatedModelAsset = DRTPrivatePatchMetadata.RemoteAsset(
            displayName: "Modelo de Free Fire",
            category: "model3d",
            url: url.absoluteString,
            contentType: "model/gltf-binary",
            fileName: url.lastPathComponent,
            materialAssetKey: nil,
            textureAssetKeys: nil
        )
    }

    func artwork(_ id: String) -> URL? {
        let configured = manifest?.artwork[id]
        if let configured, let remote = URL(string: configured),
           remote.scheme?.lowercased() == "https", remote.host != nil {
            return remote
        }
        // Prefer the canonical private PNG preview asset over legacy JPG paths.
        if id.hasPrefix("texture_") {
            let suffix = String(id.dropFirst("texture_".count))
            if let asset = remoteAssets["texture_image_" + suffix],
               ["image", "texture_image"].contains(asset.category),
               let url = URL(string: asset.url), url.scheme == "https", url.host != nil {
                return url
            }
        }
        if let configured, let asset = remoteAssets[configured],
           ["image", "texture_image"].contains(asset.category),
           let url = URL(string: asset.url), url.scheme == "https", url.host != nil {
            return url
        }
        // Las miniaturas de texturas se sirven desde el mismo catálogo privado
        // de imágenes; no depender de URLs firmadas que puedan caducar.
        if let configured {
            let staticFilename: String
            if configured.hasPrefix("texture_image_") {
                let suffix = String(configured.dropFirst("texture_image_".count))
                staticFilename = "texture_\(suffix).jpg"
            } else {
                staticFilename = configured
            }
            if staticFilename.range(of: "^[A-Za-z0-9_-]{1,64}\\.jpg$", options: .regularExpression) != nil,
               let url = Self.baseURL?.appendingPathComponent(staticFilename) {
                var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
                components?.queryItems = [URLQueryItem(name: "rev", value: manifest?.revision ?? "")]
                if let staticURL = components?.url { return staticURL }
            }
        }
        if let raw = catalogEntries[id]?.imageURL, let url = URL(string: raw),
           url.scheme?.lowercased() == "https", url.host != nil {
            return url
        }
        if let configured, let asset = remoteAssets[configured],
           ["image", "texture_image"].contains(asset.category),
           let remote = URL(string: asset.url), remote.scheme == "https" {
            return remote
        }
        return nil
    }
}

private let nexusRemoteArtworkCache = NSCache<NSURL, UIImage>()

private enum NexusArtworkDiskCache {
    static func fileURL(for url: URL) -> URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
              let host = url.host else { return nil }
        let identity = host + url.path
        let digest = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
        let directory = caches.appendingPathComponent("NexusArtwork-v1", isDirectory: true)
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        catch { return nil }
        return directory.appendingPathComponent(digest + ".img")
    }

    static func image(for url: URL) -> UIImage? {
        guard let file = fileURL(for: url),
              let values = try? file.resourceValues(forKeys: [.fileSizeKey]),
              let size = values.fileSize, size > 0, size <= 12_000_000,
              let image = UIImage(contentsOfFile: file.path) else { return nil }
        return image
    }

    static func store(_ data: Data, for url: URL) {
        guard !data.isEmpty, data.count <= 12_000_000,
              let file = fileURL(for: url) else { return }
        try? data.write(to: file, options: .atomic)
    }
}

private struct NexusRemoteArtwork<Content: View>: View {
    let url: URL?
    let content: (Image?) -> Content
    @State private var loadedURL: URL?
    @State private var artwork: UIImage?


    init(url: URL?, @ViewBuilder content: @escaping (Image?) -> Content) {
        self.url = url
        self.content = content
    }

    var body: some View {
        content(loadedURL == url ? artwork.map { Image(uiImage: $0) } : nil)
            .task(id: url) {
                guard let url else {
                    loadedURL = nil
                    artwork = nil
                    return
                }
                if let cached = nexusRemoteArtworkCache.object(forKey: url as NSURL) {
                    loadedURL = url
                    artwork = cached
                    return
                }
                if let cached = NexusArtworkDiskCache.image(for: url) {
                    nexusRemoteArtworkCache.setObject(cached, forKey: url as NSURL)
                    loadedURL = url
                    artwork = cached
                    return
                }
                var request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 18)
                request.setValue("image/*, */*;q=0.8", forHTTPHeaderField: "Accept")
                // Do not force no-cache: these private signed previews are immutable
                // for a catalog revision and should be reused from URLCache.
                for attempt in 0..<2 {
                    if Task.isCancelled { return }
                    do {
                        let (data, response) = try await URLSession.shared.data(for: request)
                        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                        // Storage/CDN gateways may label valid PNG/JPEG bytes as
                        // application/octet-stream. Decode the bytes instead of
                        // rejecting the image solely because of its MIME header.
                        if status == 200, !data.isEmpty, data.count <= 12_000_000,
                           let image = UIImage(data: data) {
                            guard !Task.isCancelled else { return }
                            nexusRemoteArtworkCache.setObject(image, forKey: url as NSURL)
                            NexusArtworkDiskCache.store(data, for: url)
                            loadedURL = url
                            artwork = image
                            return
                        }
                        NSLog("NEXUS artwork: HTTP %d mime=%@ bytes=%ld url=%@",
                              status, response.mimeType ?? "nil", data.count, url.host ?? "unknown")
                    } catch {
                        NSLog("NEXUS artwork download failed: %@", error.localizedDescription)
                    }
                    if attempt == 0 { try? await Task.sleep(for: .milliseconds(350)) }
                }
                guard !Task.isCancelled else { return }
                // Stop an endless loading state; the card can show its placeholder.
                loadedURL = url
                artwork = nil
            }
    }
}

private struct DRTExternalLogin: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var appearance = NexusInterfaceAppearance.shared
    let onAccepted: (String, String?) -> Bool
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
            errorMessage: message.isEmpty ? nil : message,
            onEnter: { Task { await checkKey() } }
        )
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await appearance.refresh()
        }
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
                announcer.announce("X TERMINIO, acceso autorizado")
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                if !onAccepted(cleaned, result.expires_at) {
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
        } catch is AccessAPI.ValidationError {
            message = "La KEY fue revocada, vencida o no está autorizada. Ingresa otra KEY."
        } catch {
            // Guardar la KEY para reintentar y abrir el shell nativo.
            // El backend seguirá rechazando cualquier operación hasta validarla.
            if onAccepted(cleaned, nil) {
                message = ""
                announcer.announce("X TERMINIO, interfaz disponible; verificando conexión")
            } else {
                message = "No se pudo guardar la KEY. Comprueba los permisos de iOS."
            }
        }
    }
}

private enum Target: String, Hashable {
    case head = "HEAD", neck = "NECK", chest = "BODY"
    case drag = "DRAG"
    var iconName: String {
        switch self {
        case .head: return "DRTTargetHead"
        case .neck: return "DRTTargetNeck"
        case .chest: return "DRTTargetChest"
        case .drag: return ""
        }
    }
    var spokenName: String {
        switch self {
        case .head: return "CABEZA"
        case .neck: return "CUELLO"
        case .chest: return "PECHO"
        case .drag: return "DRAG"
        }
    }
    var activationWord: String {
        "ACTIVADO"
    }
    var deactivationWord: String {
        "DESACTIVADO"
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
            videoName = newName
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
        view.isUserInteractionEnabled = true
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


// Modelo GLB ROUK enviado por el usuario, convertido a OBJ y texturas.
// SceneKit carga el OBJ reconstruido desde los recursos empaquetados; no importa GLB.
// Se conserva el personaje original y se evita el modelo Gregg/FBX anterior.
private struct VMCharacterModelView: UIViewRepresentable {
    @ObservedObject private var appearance = NexusInterfaceAppearance.shared
    var rotation: Double = 0
    var onCharacterLoaded: () -> Void = {}

    func makeCoordinator() -> VMFixedCharacterCoordinator {
        VMFixedCharacterCoordinator()
    }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.backgroundColor = .clear
        view.isOpaque = false
        view.allowsCameraControl = false
        view.isUserInteractionEnabled = false
        view.autoenablesDefaultLighting = false
        view.antialiasingMode = .multisampling4X
        view.contentScaleFactor = view.traitCollection.displayScale
        view.preferredFramesPerSecond = 30
        view.rendersContinuously = false

        let scene = SCNScene()
        scene.background.contents = UIColor.clear
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 37
        camera.camera?.zNear = 0.1
        camera.camera?.zFar = 60
        camera.position = SCNVector3(0, 0, 5.0)
        camera.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(camera)

        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .omni
        key.light?.intensity = 550
        key.position = SCNVector3(2.3, 3.0, 4.0)
        scene.rootNode.addChildNode(key)

        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .omni
        fill.light?.intensity = 180
        fill.position = SCNVector3(-2.0, 1.2, 2.5)
        scene.rootNode.addChildNode(fill)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 130
        ambient.light?.color = UIColor.white
        scene.rootNode.addChildNode(ambient)

        view.scene = scene
        view.pointOfView = camera
        view.isPlaying = true
        VMFixedCharacterRenderer.install(
            in: view, coordinator: context.coordinator,
            remoteModelURL: appearance.remoteModel3DURL,
            remoteAssets: appearance.remoteAssetMap,
            onLoaded: onCharacterLoaded
        )
        view.setNeedsDisplay()
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        if let screen = view.window?.windowScene?.screen {
            view.contentScaleFactor = screen.scale
        }
        VMFixedCharacterRenderer.install(
            in: view, coordinator: context.coordinator,
            remoteModelURL: appearance.remoteModel3DURL,
            remoteAssets: appearance.remoteAssetMap,
            onLoaded: onCharacterLoaded
        )
        view.isPlaying = true
        guard let camera = view.pointOfView else { return }
        camera.position = SCNVector3(Float(sin(rotation) * 5), 0, Float(cos(rotation) * 5))
        camera.look(at: SCNVector3Zero)
        // Redibuja solo cuando cambia el ángulo, no en cada ciclo de pantalla.
        view.setNeedsDisplay()
    }
}

private enum NexusHomePage: String { case holograms, textures, status }
private struct NexusFreeFireProfile {
    let uid: String
    let nickname: String
    let level: String
    let rank: String
    let rankPoints: String
    let csRank: String
    let csRankPoints: String
    let maxRank: String
    let csMaxRank: String
    let region: String
    let clanName: String
    let clanLevel: String
    let likes: String
    let seasonId: String
    let creditScore: String
    let banStatus: String
    let gameVersion: String
    let avatarImage: UIImage?
    let bannerImage: UIImage?
    let statistics: [(String, String)]
}

private struct NexusFreeFireClothingItem3105: Identifiable {
    let id: String
    let name: String
    let itemType: String
    let thumbnailURL: URL?
    let modelStatus: String
}


private final class NexusRemoteVideoLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

private struct NexusRemoteVideoBackdrop: UIViewRepresentable {
    let url: URL
    let isPlaying: Bool

    final class Coordinator {
        var player: AVQueuePlayer?
        var looper: AVPlayerLooper?
        var currentURL: URL?

        func configure(_ url: URL) {
            guard currentURL != url else { return }
            player?.pause()
            looper = nil
            let item = AVPlayerItem(url: url)
            let queue = AVQueuePlayer()
            queue.isMuted = true
            looper = AVPlayerLooper(player: queue, templateItem: item)
            player = queue
            currentURL = url
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> NexusRemoteVideoLayerView {
        let view = NexusRemoteVideoLayerView()
        view.isUserInteractionEnabled = false
        context.coordinator.configure(url)
        view.playerLayer.player = context.coordinator.player
        context.coordinator.player?.play()
        return view
    }

    func updateUIView(_ view: NexusRemoteVideoLayerView, context: Context) {
        context.coordinator.configure(url)
        view.playerLayer.player = context.coordinator.player
        if isPlaying { context.coordinator.player?.play() }
        else { context.coordinator.player?.pause() }
    }

    static func dismantleUIView(_ view: NexusRemoteVideoLayerView, coordinator: Coordinator) {
        coordinator.player?.pause()
        coordinator.player = nil
        coordinator.looper = nil
    }
}

private struct NexusSpaceBackdrop: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var appearance = NexusInterfaceAppearance.shared
    let dimming: Double
    var videoOnly: Bool = false
    var videoName: String = "NexusDimensionalStars"

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if videoOnly {
                    if appearance.remoteBackgroundIsVideo, let remoteURL = appearance.remoteBackgroundURL {
                        NexusRemoteVideoBackdrop(url: remoteURL, isPlaying: scenePhase == .active)
                    } else {
                        DRTLoopingBackdropView(videoName: videoName,
                                               isPlaying: scenePhase == .active)
                    }
                } else if let remoteURL = appearance.remoteBackgroundURL {
                    if appearance.remoteBackgroundIsVideo {
                        NexusRemoteVideoBackdrop(url: remoteURL, isPlaying: scenePhase == .active)
                    } else {
                        AsyncImage(url: remoteURL) { phase in
                            if let image = phase.image {
                                image.resizable().scaledToFill()
                            } else {
                                Color.black
                            }
                        }
                    }
                } else {
                    Image("NexusSpacePoster")
                        .resizable()
                        .scaledToFill()
                    DRTLoopingBackdropView(videoName: videoName,
                                           isPlaying: scenePhase == .active)
                }
                Color.black.opacity(dimming)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct NexusNativeHome: View {
    @ObservedObject private var appearance = NexusInterfaceAppearance.shared
    @Environment(\.scenePhase) private var scenePhase
    let selection: DRTBundledPatchSlot?
    let profile: NexusFreeFireProfile?
    let openPage: (NexusHomePage) -> Void
    let selectTarget: (String) -> Void
    let activeSlot: DRTBundledPatchSlot?
    let saveSelection: () -> Void
    let isSaving: Bool
    let editProfileID: () -> Void
    @State private var characterLoaded = false
    @State private var expandedMarker: String?
    @State private var antennaPreview: String?

    @State private var rotation = 0.0
    @GestureState private var dragOffset = 0.0

    private var blue: Color { appearance.tint(Color(red: 0.92, green: 0.16, blue: 0.23)) }
    private let panel = Color(red: 0.075, green: 0.012, blue: 0.025)

    private struct Marker {
        let title: String
        let label: String
        let slot: DRTBundledPatchSlot
        let button: CGPoint
        let anchor: CGPoint
        var antennaSlot: DRTBundledPatchSlot {
            switch slot {
            case .head: return .headAntenna
            case .neck: return .neckAntenna
            case .chest: return .chestAntenna
            case .drag: return .dragAntenna
            default: return slot
            }
        }
    }

    private var markers: [Marker] { [
        Marker(title: "HEAD", label: "CABEZA", slot: .head, button: CGPoint(x: appearance.number("home.markers.head.x", fallback: 0.18, minimum: 0.02, maximum: 0.98),
                                y: appearance.number("home.markers.head.y", fallback: 0.21, minimum: 0.02, maximum: 0.98)),
               anchor: CGPoint(x: appearance.number("home.anchors.head.x", fallback: 0.49, minimum: 0.02, maximum: 0.98),
                                y: appearance.number("home.anchors.head.y", fallback: 0.18, minimum: 0.02, maximum: 0.98))),
        Marker(title: "NECK", label: "CUELLO", slot: .neck, button: CGPoint(x: appearance.number("home.markers.neck.x", fallback: 0.82, minimum: 0.02, maximum: 0.98),
                                y: appearance.number("home.markers.neck.y", fallback: 0.36, minimum: 0.02, maximum: 0.98)),
               anchor: CGPoint(x: appearance.number("home.anchors.neck.x", fallback: 0.52, minimum: 0.02, maximum: 0.98),
                                y: appearance.number("home.anchors.neck.y", fallback: 0.26, minimum: 0.02, maximum: 0.98))),
        Marker(title: "CHEST", label: "PECHO", slot: .chest, button: CGPoint(x: appearance.number("home.markers.chest.x", fallback: 0.18, minimum: 0.02, maximum: 0.98),
                                y: appearance.number("home.markers.chest.y", fallback: 0.52, minimum: 0.02, maximum: 0.98)),
               anchor: CGPoint(x: appearance.number("home.anchors.chest.x", fallback: 0.49, minimum: 0.02, maximum: 0.98),
                                y: appearance.number("home.anchors.chest.y", fallback: 0.38, minimum: 0.02, maximum: 0.98))),
        Marker(title: "DRAG", label: "DRAG", slot: .drag, button: CGPoint(x: appearance.number("home.markers.drag.x", fallback: 0.82, minimum: 0.02, maximum: 0.98),
                                y: appearance.number("home.markers.drag.y", fallback: 0.09, minimum: 0.02, maximum: 0.98)),
               anchor: CGPoint(x: appearance.number("home.anchors.drag.x", fallback: 0.51, minimum: 0.02, maximum: 0.98),
                                y: appearance.number("home.anchors.drag.y", fallback: 0.14, minimum: 0.02, maximum: 0.98)))
    ]
    }

    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                VStack(spacing: 12) {
                    header
                    characterStage
                        .frame(height: min(720, max(430, min(viewport.size.height - 105,
                                                               (viewport.size.width - 24) * appearance.number("home.character.heightMultiplier", fallback: 1.48, minimum: 0.8, maximum: 2.4)))))
                    Button(isSaving ? "GUARDANDO…" : "GUARDAR PARA ATAJOS", action: saveSelection)
                        .font(.system(size: 14, weight: .black))
                        .tracking(1.4)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(LinearGradient(colors: [blue.opacity(0.27), .black.opacity(0.66)],
                                                   startPoint: .leading, endPoint: .trailing),
                                    in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(blue))
                        .disabled(isSaving)
                    HStack(spacing: 8) {
                        ForEach(appearance.tabs, id: \.self) { tab in
                            if tab == .home {
                                navigationLabel(tab.title, icon: tab.icon, active: true)
                                    .accessibilityAddTraits(.isSelected)
                            } else {
                                Button { openPage(tab == .status ? .status : .holograms) } label: {
                                    navigationLabel(tab.title, icon: tab.icon, active: false)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
        }
        .background { NexusSpaceBackdrop(dimming: 0.36).ignoresSafeArea() }
        .task {
            while !Task.isCancelled {
                if scenePhase == .active { await appearance.refresh() }
                do { try await Task.sleep(for: .seconds(30)) }
                catch { break }
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text("X TERMINIO").foregroundColor(.white)
                    .font(.system(size: 21, weight: .black))
                Text("GREGG")
                    .font(.system(size: 9, weight: .black))
                    .tracking(2.4)
                    .foregroundStyle(.white.opacity(0.72))
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer()
            Menu {
                Button("ID") { editProfileID() }
                Button("ESTADISTICAS") { openPage(.status) }
                Button("TEXTURAS") { openPage(.textures) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 19, weight: .semibold))
                    .frame(width: 48, height: 48)
                    .background(panel, in: RoundedRectangle(cornerRadius: 13))
            }
            .accessibilityLabel("Más secciones")
        }
        .foregroundStyle(.white)
    }

    private var characterStage: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                Color.black
                ZStack {
                    if !characterLoaded {
                        ProgressView().tint(.cyan)
                    }
                    VMCharacterModelView(rotation: rotation + dragOffset) {
                        characterLoaded = true
                    }
                }
                .frame(width: size.width * 0.82, height: size.height * 0.89)
                .position(x: size.width / 2, y: size.height * 0.54)
                .allowsHitTesting(false)
                .accessibilityLabel("Personaje GREGG")
                Rectangle()
                    .fill(.clear)
                    .contentShape(Rectangle())
                    .accessibilityHidden(true)
                    .gesture(DragGesture(minimumDistance: 8)
                        .updating($dragOffset) { value, angle, _ in
                            angle = Double(value.translation.width) * 0.012
                        }
                        .onEnded { value in
                            rotation = (rotation + Double(value.translation.width) * 0.012)
                                .truncatingRemainder(dividingBy: 2 * .pi)
                        })

                Canvas { context, canvasSize in
                    for marker in markers {
                        let target = CGPoint(x: marker.anchor.x * canvasSize.width,
                                             y: marker.anchor.y * canvasSize.height)
                        var line = Path()
                        line.move(to: CGPoint(x: marker.button.x * canvasSize.width,
                                              y: max(70, marker.button.y * canvasSize.height)))
                        line.addLine(to: target)
                        let color = (activeSlot == marker.slot || activeSlot == marker.antennaSlot) ? Color.green : blue
                        context.stroke(line, with: .color(color.opacity(0.8)), lineWidth: 1)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)

                ForEach(markers, id: \.title) { marker in
                    let selected = activeSlot == marker.slot || activeSlot == marker.antennaSlot || selection == marker.slot || selection == marker.antennaSlot
                    let expanded = expandedMarker == marker.title
                    let antennaSelected = activeSlot == marker.antennaSlot || selection == marker.antennaSlot
                    let x = marker.button.x * size.width
                    let y = max(70, marker.button.y * size.height)
                    let color = selected || antennaSelected ? Color.green : blue
                    Button {
                        if expanded {
                            // Cerrar las variantes no debe cambiar ni borrar la opción elegida.
                            expandedMarker = nil
                        } else {
                            expandedMarker = marker.title
                            // Al abrir el control se selecciona la variante SIN ANTENA.
                            selectTarget(marker.title)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: marker.title == "DRAG" ? "arrow.up" : "scope")
                                .foregroundStyle(color)
                            Text(verbatim: marker.label)
                            Image(systemName: expanded ? "chevron.up" : "chevron.right")
                                .foregroundStyle(color)
                        }
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .frame(height: 32)
                        .background(selected ? Color.green.opacity(0.24) : panel, in: Capsule())
                        .background(.black, in: Capsule())
                        .overlay(Capsule().strokeBorder(color, lineWidth: 1))
                        .overlay { NexusChristmasLights(shape: Capsule()) }
                        .shadow(color: color.opacity(0.65), radius: 6)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityValue(expanded ? "Variantes abiertas" : "")
                    .position(x: x, y: y)

                    if expanded {
                        Button {
                            selectTarget("\(marker.title)_ANTENA")
                        } label: {
                            Label("\(marker.label) ANTENA", systemImage: antennaSelected ? "checkmark" : "antenna.radiowaves.left.and.right")
                                .font(.system(size: 10, weight: .heavy))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .foregroundStyle(.white)
                                .frame(width: 116, height: 32)
                                .background(panel, in: Capsule())
                                .overlay(Capsule().strokeBorder(antennaSelected ? Color.green : blue))
                                .overlay { NexusChristmasLights(shape: Capsule()) }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(antennaSelected ? .isSelected : [])
                        .accessibilityHint("Selección visual")
                        .position(x: min(max(x, 62), size.width - 62), y: y - 44)
                        .zIndex(1)
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(blue.opacity(0.8), lineWidth: 1.4)
            .shadow(color: blue.opacity(0.45), radius: 14).allowsHitTesting(false))
        .overlay { NexusChristmasLights(shape: RoundedRectangle(cornerRadius: 22)) }
    }

    private var profileCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(appearance.label("FREE FIRE INFO")).font(.system(size: 11, weight: .black)).tracking(1.2)
                .accessibilityAddTraits(.isHeader)
            if let profile {
                Text(profile.nickname).font(.headline.weight(.black))
                let hasClan = profile.clanName != "Sin clan"
                Label(hasClan ? "Clan: \(profile.clanName)" : "Sin clan", systemImage: "person.3.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(blue)
                if hasClan {
                    Text("NIVEL DEL CLAN \(profile.clanLevel)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text("VERSIÓN DEL JUEGO \(profile.gameVersion)")
                    .font(.caption2.weight(.heavy))
            } else {
                Text("Vincula tu UID desde ESTADO para mostrar el perfil.")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.68))
            }
        }.padding(13).frame(maxWidth: .infinity, alignment: .leading)
         .background(Color.black, in: RoundedRectangle(cornerRadius: 16))
         .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(blue.opacity(0.75), lineWidth: 1.2))
         .overlay { NexusChristmasLights(shape: RoundedRectangle(cornerRadius: 16)) }
         .shadow(color: blue.opacity(0.18), radius: 10)
    }

    private func navigationLabel(_ title: String, icon: String, active: Bool) -> some View {
        VStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 18))
            Text(title).font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(active ? blue : .white.opacity(0.66))
        .frame(maxWidth: .infinity, minHeight: 60)
        .background(panel, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .strokeBorder(blue.opacity(active ? 0.65 : 0.22), lineWidth: 1))
        .overlay { NexusChristmasLights(shape: RoundedRectangle(cornerRadius: 12)) }
    }
}

private struct DRTExternalPanel: View {
    @ObservedObject private var appearance = NexusInterfaceAppearance.shared
    @State private var nativePage: NexusHomePage?
    @State private var backdropPlayer: AVQueuePlayer?
    @State private var backdropLooper: AVPlayerLooper?
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("lucio.backdrop.choice.v2") private var selectedBackdrop = DRTAvatarBackdrop.starfield.rawValue
    @EnvironmentObject private var appState: AppState
    @StateObject private var announcer = DRTAudioAnnouncer.shared
    @State private var activeTargets: Set<Target> = []
    @State private var activeAvatarSlot: DRTBundledPatchSlot?
    @State private var patchBusy = false
    @State private var patchDiagnostic: String?
    @State private var showingHologramWeapons = false
    @State private var showingDiagnostics = false
    @State private var showingLucioInfo = false
    @State private var showingOfflineWorkshop = false
    @State private var showingLogs = false
    @State private var showingLegacyTools = false
    @State private var showingTextureOptions = false
    @State private var activeTextureSlots: Set<String> = []
    @State private var characterFacingFrame = 0
    @State private var characterDragStartFrame = 0
    @State private var activeHologram: DRTHologramChoice?
    @State private var shortcutHologramSelection: DRTBundledPatchSlot?
    @State private var selectedHologramPreviewID: String?
    @State private var shortcutAimSelection: DRTBundledPatchSlot?
    @State private var shortcutTextureSelection: DRTBundledPatchSlot?
    @State private var weaponIndex = 0
    @State private var activationBoltName = ""
    @State private var activationBoltCount = 0
    @State private var freeFireUID = UserDefaults.standard.string(forKey: "nexus.freefire.uid.3105") ?? ""
    @State private var freeFireRegion = UserDefaults.standard.string(forKey: "nexus.freefire.region.3105") ?? "br"
    @State private var freeFireProfile: NexusFreeFireProfile?
    @State private var freeFireClothingItems: [NexusFreeFireClothingItem3105] = []
    @State private var showingProfileID = false
    @State private var draftProfileID = ""
    @State private var draftProfileRegion = "br"
    @State private var freeFireCareerMode = "ESCUADRA"
    @State private var expandedCareerStats = false
    @State private var freeFireBusy = false
    @State private var freeFireLoadPhase = 0
    @State private var freeFireError: String?

    // La pantalla reúne las tres familias de parches; el servicio original
    // sigue decidiendo qué recurso aplica y confirma el estado real.
    private let lucioViolet = Color(red: 0.92, green: 0.12, blue: 0.20)
    private let lucioDeepViolet = Color(red: 0.48, green: 0.015, blue: 0.055)

    private func setRemoteBackdrop(_ name: String) {
        guard name == "ESTRELLAS" else {
            backdropPlayer?.pause()
            backdropLooper = nil
            backdropPlayer = nil
            selectedBackdrop = DRTAvatarBackdrop.original.rawValue
            return
        }
        selectedBackdrop = DRTAvatarBackdrop.starfield.rawValue
        guard let data = NSDataAsset(name: "DRTBackdropEstrellas")?.data else {
            backdropPlayer = nil
            backdropLooper = nil
            return
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DRTBackdropEstrellas-3105.mp4")
        do {
            if !FileManager.default.fileExists(atPath: url.path) {
                try data.write(to: url, options: .atomic)
            }
        } catch {
            backdropPlayer = nil
            backdropLooper = nil
            return
        }
        let player = AVQueuePlayer()
        backdropLooper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        backdropPlayer = player
        player.play()
    }

    private var remoteAction: (String, String) -> Void {
        { action, name in
            switch action {
            case "toggle":
                if name.isEmpty {
                    shortcutAimSelection = nil
                    UserDefaults.standard.set(
                        "__NONE__",
                        forKey: "nexus.3105.shortcut.aim.selection.v1"
                    )
                    patchDiagnostic = nil
                } else {
                    selectShortcutAim(name)
                }
            case "hologram":
                if name.isEmpty { shortcutHologramSelection = nil; patchDiagnostic = nil }
                else { selectShortcutHologram(name) }
            case "save":
                saveShortcutSelection(name)
            case "texture":
                let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                let slot: DRTBundledPatchSlot?
                switch normalized {
                case "GOKU", "GOKU.3105": slot = .textureGoku
                case "GORDO", "GORDO.3105": slot = .textureGordo
                case "ZELIKA GORDO", "ZELIKA_GORDO", "ZELIKA GORDO.3105": slot = .textureZelikaGordo
                case "ZELIKA NORMAL", "ZELIKA_NORMAL", "ZELIKA NORMAL.3105": slot = .textureZelikaNormal
                case "JAVIER", "JAVIER MILLER", "JAVIER MILLER.3105": slot = .textureJavierMiller
                case "MADURO NIKE", "MADURO_NIKE", "MADURO NIKE.3105": slot = .textureMaduroNike
                case "MADURO NORMAL", "MADURO_NORMAL", "MADURO NORMAL.3105": slot = .textureMaduroNormal
                case "MADURO PRESO", "MADURO_PRESO", "MADURO PRESO-2", "MADURO PRESO-2.3105": slot = .textureMaduroPreso2
                case "PRESIDENTE DEL SALVADOR", "PRESIDENTE DEL SALVADOR.3105", "PRESIDENTE": slot = .texturePresidenteElSalvador
                default: slot = nil
                }
                if normalized.isEmpty { shortcutTextureSelection = nil; patchDiagnostic = nil }
                else if let slot {
                    // La textura queda seleccionada para el perfil de Atajos.
                    // No se aplica hasta ejecutar ACTIVAR desde el atajo.
                    shortcutTextureSelection = (shortcutTextureSelection == slot) ? nil : slot
                    patchDiagnostic = nil
                }
            case "stats":
                break
            case "textures":
                showingTextureOptions = true
            default:
                break
            }
        }
    }

    private func openNativePage(_ page: NexusHomePage) {
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { nativePage = page }
    }



    @MainActor private func pollGeneratedFreeFireModel3105(jobID: String, uid: String, region: String) async {
        guard let key = AccessKeyStore.load(), !key.isEmpty,
              let base = URL(string: NexusRemoteUIEndpoint.url().absoluteString),
              var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return }
        components.path = "/api/v1/freefire/model/status"
        guard let url = components.url, let host = url.host else { return }
        let session = URLSession(configuration: .ephemeral,
            delegate: DRTServerTrustPinningDelegate(expectedHost: host), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let deviceID = DeviceIdentityStore.identifier()
        for attempt in 0..<180 {
            if Task.isCancelled || freeFireUID.trimmingCharacters(in: .whitespacesAndNewlines) != uid { return }
            // Consultar de inmediato; después sondear cada segundo para que el
            // modelo equipado aparezca apenas termine la generación.
            if attempt > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled || freeFireUID.trimmingCharacters(in: .whitespacesAndNewlines) != uid { return }
            }
            do {
                let bodyData: Data = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
                    DispatchQueue.global(qos: .userInitiated).async {
                        do {
                            let payload = try DRTClientAttestation.attestedPayload(
                                endpoint: url, appID: "3105", license: key,
                                deviceID: deviceID, session: session
                            )
                            var complete = payload
                            complete["uid"] = uid
                            complete["region"] = region
                            complete["job_id"] = jobID
                            continuation.resume(returning: try JSONSerialization.data(withJSONObject: complete, options: [.sortedKeys]))
                        } catch { continuation.resume(throwing: error) }
                    }
                }
                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.timeoutInterval = 12
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
                request.httpBody = bodyData
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      let result = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                if let raw = result["modelURL"] as? String, let modelURL = URL(string: raw) {
                    appearance.setGeneratedModelURL(modelURL)
                    return
                }
                let status = result["status"] as? String ?? ""
                if status == "failed" || status == "unavailable" { return }
            } catch {
                // Reintento rápido: el proceso de generación puede seguir activo.
                continue
            }
        }
    }

    private func fetchFreeFireClothingCatalog3105(uid: String, region: String) async throws -> [NexusFreeFireClothingItem3105] {
        guard let key = AccessKeyStore.load(), !key.isEmpty else {
            throw NSError(domain: "NexusFreeFireCatalog3105", code: 401,
                          userInfo: [NSLocalizedDescriptionKey: "La sesión de NEXUS expiró."])
        }
        guard var components = URLComponents(url: NexusRemoteUIEndpoint.url(), resolvingAgainstBaseURL: false),
              components.scheme == "https" else { throw URLError(.badURL) }
        components.path = "/api/v1/freefire/catalog"
        guard let url = components.url, let host = url.host else { throw URLError(.badURL) }
        let session = URLSession(configuration: .ephemeral,
            delegate: DRTServerTrustPinningDelegate(expectedHost: host), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let deviceID = DeviceIdentityStore.identifier()
        let bodyData: Data = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let payload = try DRTClientAttestation.attestedPayload(
                        endpoint: url, appID: "3105", license: key,
                        deviceID: deviceID, session: session
                    )
                    var complete = payload
                    complete["uid"] = uid
                    complete["region"] = region
                    let encoded = try JSONSerialization.data(withJSONObject: complete, options: [.sortedKeys])
                    continuation.resume(returning: encoded)
                } catch { continuation.resume(throwing: error) }
            }
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 40
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        request.httpBody = bodyData
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"] as? String
            throw NSError(domain: "NexusFreeFireCatalog3105", code: code,
                          userInfo: [NSLocalizedDescriptionKey: detail ?? "La API no entregó el catálogo de ropa (HTTP \(code))."])
        }
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let rows = root["catalog"] as? [[String: Any]] ?? []
        return rows.compactMap { row in
            guard let itemID = row["item_id"] as? String, !itemID.isEmpty else { return nil }
            return NexusFreeFireClothingItem3105(
                id: itemID,
                name: row["item_name"] as? String ?? "Prenda \(itemID)",
                itemType: row["item_type"] as? String ?? "Prenda",
                thumbnailURL: (row["thumbnail_url"] as? String).flatMap { URL(string: $0) },
                modelStatus: row["model_status"] as? String ?? "pending"
            )
        }
    }

    @MainActor private func loadFreeFireProfile(silent: Bool = false) async {
        guard !freeFireBusy else { return }
        if !silent { freeFireLoadPhase = 0; freeFireBusy = true }
        freeFireError = nil
        let uid = freeFireUID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (5...15).contains(uid.count), uid.allSatisfy({ $0.isNumber }) else {
            freeFireError = "El UID debe contener entre 5 y 15 números."; return
        }
        guard let key = AccessKeyStore.load() else {
            freeFireError = "La sesión de GREGG expiró. Vuelve a iniciar sesión."; return
        }
        if !silent { appearance.setGeneratedModelURL(nil) }
        freeFireError = nil
        defer { if !silent { freeFireBusy = false } }
        do {
            guard var components = URLComponents(url: NexusRemoteUIEndpoint.url(), resolvingAgainstBaseURL: false),
                  components.scheme == "https" else { throw URLError(.badURL) }
            components.path = "/api/v1/freefire/profile"
            guard let url = components.url, let host = url.host else { throw URLError(.badURL) }
            var request = URLRequest(url: url); request.httpMethod = "POST"; request.timeoutInterval = 35
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let session = URLSession(configuration: .ephemeral,
                delegate: DRTServerTrustPinningDelegate(expectedHost: host), delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }
            let deviceID = DeviceIdentityStore.identifier()
            let bodyData: Data = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        let payload = try DRTClientAttestation.attestedPayload(
                            endpoint: url, appID: "3105", license: key,
                            deviceID: deviceID, session: session
                        )
                        var complete = payload
                        complete["uid"] = uid
                        complete["region"] = freeFireRegion
                        let encoded = try JSONSerialization.data(
                            withJSONObject: complete, options: [.sortedKeys]
                        )
                        continuation.resume(returning: encoded)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
            freeFireLoadPhase = 1
            request.httpBody = bodyData
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            guard http.statusCode == 200 else {
                let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"] as? String
                throw NSError(domain: "NexusFreeFireProfile", code: http.statusCode,
                              userInfo: [NSLocalizedDescriptionKey: detail ?? "El servidor respondió HTTP \(http.statusCode)."])
            }
            freeFireLoadPhase = 2
            await Task.yield()
            let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
            let statsRoot = root["stats"] as? [String: Any] ?? [:]
            func numberText(_ value: Any?) -> String {
                guard let value, !(value is NSNull) else { return "—" }
                if let string = value as? String { return string }
                if let number = value as? NSNumber { return number.stringValue }
                return String(describing: value)
            }
            var items: [(String, String)] = []
            func appendStatisticValues(_ value: Any, path: String) {
                if let object = value as? [String: Any] {
                    for key in object.keys.sorted() {
                        if let child = object[key], !(child is NSNull) {
                            appendStatisticValues(child, path: path.isEmpty ? key : path + " · " + key)
                        }
                    }
                } else if let array = value as? [Any] {
                    for (index, child) in array.enumerated() where !(child is NSNull) {
                        appendStatisticValues(child, path: path + " · " + String(index + 1))
                    }
                } else if !(value is NSNull) {
                    let label = path
                        .replacingOccurrences(of: "brCareer_solo", with: "BR · SOLO")
                        .replacingOccurrences(of: "brCareer_duo", with: "BR · DÚO")
                        .replacingOccurrences(of: "brCareer_squad", with: "BR · ESCUADRA")
                        .replacingOccurrences(of: "_", with: " ")
                        .uppercased()
                    let text = String(describing: value)
                    if value is NSNumber, text.contains("."), let number = Double(text), number.isFinite {
                        items.append((label, String(format: "%.2f", number)))
                    } else {
                        items.append((label, text))
                    }
                }
            }
            for key in statsRoot.keys.sorted() {
                if let value = statsRoot[key], !(value is NSNull) {
                    appendStatisticValues(value, path: key)
                }
            }
            freeFireLoadPhase = 3
            await Task.yield()
            let avatarImage = (root["avatarImageBase64"] as? String)
                .flatMap { Data(base64Encoded: $0) }
                .flatMap { UIImage(data: $0) }
            let bannerImage = (root["bannerImageBase64"] as? String)
                .flatMap { Data(base64Encoded: $0) }
                .flatMap { UIImage(data: $0) }
            let bannedNumber = (root["isBanned"] as? NSNumber)?.intValue
            let banStatus = bannedNumber == 1 ? "CUENTA SUSPENDIDA" :
                (bannedNumber == 0 ? "SIN SUSPENSIÓN REPORTADA" : "NO DISPONIBLE")
            // No consultar el descubrimiento/catálogo de prendas. El generador 3D usa el snapshot equipado del perfil.
            freeFireClothingItems = []
            freeFireProfile = NexusFreeFireProfile(
                uid: uid,
                nickname: root["nickname"] as? String ?? "Jugador",
                level: numberText(root["level"]),
                rank: numberText(root["rank"]),
                rankPoints: numberText(root["rankingPoints"]),
                csRank: numberText(root["csRank"]),
                csRankPoints: numberText(root["csRankingPoints"]),
                maxRank: numberText(root["maxRank"]),
                csMaxRank: numberText(root["csMaxRank"]),
                region: String(describing: root["region"] ?? freeFireRegion.uppercased()),
                clanName: root["clanName"] as? String ?? "Sin clan",
                clanLevel: numberText(root["clanLevel"]),
                likes: numberText(root["likes"]),
                seasonId: numberText(root["seasonId"]),
                creditScore: numberText(root["creditScore"]),
                banStatus: banStatus,
                gameVersion: root["gameVersion"] as? String ?? "—",
                avatarImage: avatarImage,
                bannerImage: bannerImage,
                statistics: items
            )
            UserDefaults.standard.set(uid, forKey: "nexus.freefire.uid.3105")
            UserDefaults.standard.set(freeFireRegion, forKey: "nexus.freefire.region.3105")
            // Render devuelve primero el Golden Sakura base mientras Blender genera
            // el atuendo. Cargar ese modelo no debe impedir el sondeo del trabajo.
            let modelJob = root["modelJob"] as? [String: Any]
            let modelStatus = modelJob?["status"] as? String ?? ""
            if let rawModelURL = root["modelURL"] as? String, let modelURL = URL(string: rawModelURL),
               !silent || !["queued", "processing"].contains(modelStatus) {
                appearance.setGeneratedModelURL(modelURL)
            }
            if let jobID = modelJob?["job_id"] as? String,
               ["queued", "processing"].contains(modelStatus),
               UserDefaults.standard.string(forKey: "nexus.freefire.activeModelJob.3105") != jobID {
                UserDefaults.standard.set(jobID, forKey: "nexus.freefire.activeModelJob.3105")
                Task { @MainActor in
                    await pollGeneratedFreeFireModel3105(jobID: jobID, uid: uid, region: freeFireRegion)
                    if UserDefaults.standard.string(forKey: "nexus.freefire.activeModelJob.3105") == jobID {
                        UserDefaults.standard.removeObject(forKey: "nexus.freefire.activeModelJob.3105")
                    }
                }
            }
        } catch {
            if !silent { freeFireError = error.localizedDescription }
        }
    }

    
    private var freeFireLoadingCard: some View {
        let stages = [
            ("Preparando la consulta", "checkmark.shield"),
            ("Obteniendo datos de la cuenta", "arrow.down.circle"),
            ("Organizando estadísticas", "chart.bar.xaxis"),
            ("Preparando el reporte", "rectangle.grid.2x2"),
        ]
        let cyan = Color(red: 0.28, green: 0.78, blue: 1)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16).fill(cyan.opacity(0.13))
                        .frame(width: 56, height: 56)
                    Image(systemName: "waveform.path")
                        .font(.title2.weight(.semibold)).foregroundStyle(cyan)
                }
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Cargando estadísticas").font(.headline)
                    Text("UID \(freeFireUID)").font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(stages.indices, id: \.self) { index in
                let current = index == freeFireLoadPhase
                let completed = index < freeFireLoadPhase
                HStack(spacing: 11) {
                    Image(systemName: stages[index].1)
                        .foregroundStyle(current || completed ? cyan : Color.secondary)
                        .frame(width: 22)
                    Text(stages[index].0).font(.subheadline.weight(current ? .semibold : .regular))
                    Spacer(minLength: 0)
                    if completed {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.mint)
                    } else if current {
                        ProgressView().tint(cyan)
                    }
                }
                .padding(11)
                .background(current ? cyan.opacity(0.15) : Color.white.opacity(0.045),
                            in: RoundedRectangle(cornerRadius: 12))
                .accessibilityElement(children: .combine)
                .accessibilityValue(completed ? "Completado" : current ? "En curso" : "Pendiente")
            }
        }
        .padding(16)
        .background(Color(red: 0.04, green: 0.07, blue: 0.12), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(cyan.opacity(0.45)))
    }

    private func freeFireStatusDashboard(_ profile: NexusFreeFireProfile) -> some View {
        let cyan = Color(red: 0.28, green: 0.78, blue: 1.0)
        let violet = Color(red: 0.73, green: 0.30, blue: 1.0)
        let green = Color(red: 0.24, green: 0.92, blue: 0.56)
        let accountTint: Color = profile.banStatus == "CUENTA SUSPENDIDA" ? .red :
            profile.banStatus == "SIN SUSPENSIÓN REPORTADA" ? green : .gray
        return VStack(alignment: .leading, spacing: 7) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Group {
                        if let avatar = profile.avatarImage {
                            Image(uiImage: avatar).resizable().scaledToFill()
                        } else {
                            Image(systemName: "person.crop.square.fill")
                                .resizable().scaledToFit().padding(12)
                                .foregroundStyle(cyan)
                        }
                    }
                    .frame(width: 42, height: 42)
                    .background(.black, in: RoundedRectangle(cornerRadius: 15))
                    .clipShape(RoundedRectangle(cornerRadius: 15))
                    .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(cyan, lineWidth: 1.4))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(profile.nickname).font(.system(size: 17, weight: .black)).lineLimit(1)
                        Text("UID \(profile.uid)  ·  NIVEL \(profile.level)")
                            .font(.system(size: 10, weight: .heavy)).foregroundStyle(cyan)
                        Text("REGIÓN \(profile.region.uppercased())  ·  \(profile.likes) LIKES")
                            .font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.78))
                    }
                    Spacer(minLength: 0)
                }.padding(12)
            }
            .frame(minHeight: 70, alignment: .bottomLeading)
            .background {
                GeometryReader { geometry in
                    if let banner = profile.bannerImage {
                        Image(uiImage: banner).resizable().interpolation(.high).saturation(1.10).scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .clipped()
                            .overlay {
                                LinearGradient(colors: [.clear, .black.opacity(0.84)],
                                               startPoint: .top, endPoint: .bottom)
                            }
                            .accessibilityHidden(true)
                    } else {
                        Color(red: 0.035, green: 0.07, blue: 0.12)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(cyan.opacity(0.65)))

            HStack(spacing: 9) {
                freeFireRankCard(title: "BR · CLASIFICATORIA", rank: profile.rank,
                                 points: profile.rankPoints, peak: profile.maxRank,
                                 tint: cyan, symbol: "trophy.fill")
                freeFireRankCard(title: "CS · CLASIFICATORIA", rank: profile.csRank,
                                 points: profile.csRankPoints, peak: profile.csMaxRank,
                                 tint: violet, symbol: "crown.fill")
            }

            freeFireCareerReport(profile, tint: cyan)

            VStack(alignment: .leading, spacing: 8) {
                Text("VISTA DEL PERSONAJE 3D")
                    .font(.system(size: 10, weight: .black)).foregroundStyle(cyan)
                VMCharacterModelView()
                    .frame(height: 250)
                    .background(Color.black, in: RoundedRectangle(cornerRadius: 12))
                Text("PRENDAS EQUIPADAS DETECTADAS POR LA API")
                    .font(.system(size: 10, weight: .black)).foregroundStyle(cyan)
                if freeFireClothingItems.isEmpty {
                    Text("La API no devolvió IDs de prendas para este UID.")
                        .font(.system(size: 9, weight: .medium)).foregroundStyle(.orange)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)], spacing: 8) {
                        ForEach(freeFireClothingItems) { item in
                            VStack(spacing: 4) {
                                Group {
                                    if let url = item.thumbnailURL {
                                        AsyncImage(url: url) { phase in
                                            if let image = phase.image { image.resizable().scaledToFit() }
                                            else if phase.error != nil { Image(systemName: "tshirt").foregroundStyle(.secondary) }
                                            else { ProgressView() }
                                        }
                                    } else {
                                        Image(systemName: "tshirt").resizable().scaledToFit().padding(12)
                                    }
                                }
                                .frame(height: 62)
                                Text(item.name).font(.system(size: 8, weight: .bold)).lineLimit(2)
                                Text(item.modelStatus == "verified" ? "3D VALIDADO" : "3D PENDIENTE")
                                    .font(.system(size: 6, weight: .heavy)).foregroundStyle(item.modelStatus == "verified" ? .mint : .orange)
                                Text("#\(item.id)").font(.system(size: 7, design: .monospaced)).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(6)
                            .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
                        }
                    }
                }
            }
            .padding(8)
            .background(Color.black, in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(cyan.opacity(0.45)))


            HStack(spacing: 8) {
                Image(systemName: profile.banStatus == "CUENTA SUSPENDIDA" ? "exclamationmark.shield.fill" : "checkmark.shield.fill")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(accountTint)
                VStack(alignment: .leading, spacing: 3) {
                    Text("ESTADO DE CUENTA").font(.system(size: 10, weight: .black)).tracking(0.8)
                    Text(profile.banStatus).font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(accountTint)
                    Text("PUNTUACIÓN DE CRÉDITO: \(profile.creditScore)")
                        .font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.76))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("TEMPORADA").font(.system(size: 8, weight: .heavy)).foregroundStyle(.white.opacity(0.55))
                    Text(profile.seasonId).font(.system(size: 13, weight: .black)).foregroundStyle(cyan)
                }
            }
            .padding(7)
            .background(Color.black, in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(green.opacity(0.45)))

            VStack(alignment: .leading, spacing: 6) {
                Text("INFORMACIÓN DEL PERFIL").font(.system(size: 10, weight: .black)).foregroundStyle(violet)
                HStack { Text("CLAN"); Spacer(); Text(profile.clanName).bold() }
                HStack { Text("NIVEL DEL CLAN"); Spacer(); Text(profile.clanLevel).bold() }
                HStack { Text("VERSIÓN"); Spacer(); Text(profile.gameVersion).bold() }
            }
            .font(.system(size: 9, weight: .semibold))
            .padding(7)
            .background(Color.black, in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(violet.opacity(0.45)))
        }
        .padding(10)
        .background(Color.black.opacity(0.96), in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(cyan.opacity(0.78), lineWidth: 1.2))
    }

    private func freeFireCareerReport(_ profile: NexusFreeFireProfile, tint: Color) -> some View {
        let modes = ["SOLO", "DÚO", "ESCUADRA"]
        let available = modes.filter { mode in
            profile.statistics.contains { $0.0.hasPrefix("BR · \(mode) · ") }
        }
        let selected = available.contains(freeFireCareerMode) ? freeFireCareerMode : available.first ?? ""
        let prefix = "BR · \(selected) · "
        let metrics = available.isEmpty ? profile.statistics : profile.statistics.compactMap { item -> (String, String)? in
            guard item.0.hasPrefix(prefix) else { return nil }
            return (String(item.0.dropFirst(prefix.count)), item.1)
        }
        let highlights: [(key: String, label: String, color: Color)] = [
            ("ELIMINACIONES DE CABEZA %", "BAJAS DE CABEZA", tint),
            ("VICTORIAS %", "VICTORIAS", .mint),
            ("DAÑO POR PARTIDA", "DAÑO PROMEDIO", .purple),
            ("K/D", "K/D", .orange),
        ]
        let hasHighlights = highlights.contains { metric in metrics.contains { $0.0 == metric.key } }

        return VStack(alignment: .leading, spacing: 10) {
            Text("BR · CARRERA")
                .font(.caption.weight(.heavy)).tracking(1).foregroundStyle(tint)
            if metrics.isEmpty {
                Text("Estadísticas detalladas no disponibles.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                if available.count > 1 {
                    Picker("Modo de carrera", selection: Binding(
                        get: { selected },
                        set: {
                            freeFireCareerMode = $0
                            expandedCareerStats = false
                        }
                    )) {
                        ForEach(available, id: \.self) { mode in
                            Text(mode).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                if hasHighlights {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 65))], spacing: 8) {
                        ForEach(Array(highlights.enumerated()), id: \.offset) { _, metric in
                            if let value = metrics.first(where: { $0.0 == metric.key })?.1 {
                                freeFireMetricCard(metric.label, value: value, tint: metric.color)
                            }
                        }
                    }
                }
                Text("REPORTE GENERAL").font(.caption.weight(.heavy)).foregroundStyle(tint)
                let core = ["PARTIDAS", "VICTORIAS", "ELIMINACIONES"]
                let summary = core.compactMap { key in metrics.first { $0.0 == key } }
                let additional = metrics.filter { item in
                    !core.contains(item.0) && !highlights.contains { $0.key == item.0 }
                }
                if !summary.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 80))], spacing: 5) {
                        ForEach(Array(summary.enumerated()), id: \.offset) { _, item in
                            freeFireMetricCard(item.0, value: item.1, tint: tint)
                        }
                    }
                }
                if !additional.isEmpty {
                    DisclosureGroup("Más estadísticas", isExpanded: $expandedCareerStats) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 5) {
                            ForEach(Array(additional.enumerated()), id: \.offset) { _, item in
                                freeFireMetricCard(item.0, value: item.1, tint: tint)
                            }
                        }
                    }
                    .font(.caption)
                }
            }
        }
        .padding(7)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(tint.opacity(0.55)))
    }

    private func freeFireMetricCard(_ label: String, value: String, tint: Color) -> some View {
        let progress = value.hasSuffix("%") ? Double(value.dropLast().replacingOccurrences(of: ",", with: ".")) : nil
        return VStack(spacing: 5) {
            Text(label).font(.caption2.weight(.bold))
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let progress, (0...100).contains(progress) {
                ZStack {
                    Circle().stroke(tint.opacity(0.2), lineWidth: 4)
                    Circle().trim(from: 0, to: CGFloat(progress / 100))
                        .stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(value).font(.caption.weight(.heavy)).monospacedDigit()
                }
                .frame(width: 40, height: 40)
            } else {
                Text(value).font(.headline.weight(.heavy)).monospacedDigit()
                    .foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 32)
        .padding(5)
        .background(Color(red: 0.025, green: 0.045, blue: 0.085), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(tint.opacity(0.3)))
        .accessibilityElement(children: .combine)
    }

    private static let freeFireRankNames = [
        "BRONCE I",
        "BRONCE II",
        "BRONCE III",
        "PLATA I",
        "PLATA II",
        "PLATA III",
        "ORO I",
        "ORO II",
        "ORO III",
        "ORO IV",
        "PLATINO I",
        "PLATINO II",
        "PLATINO III",
        "PLATINO IV",
        "PLATINO V",
        "DIAMANTE I",
        "DIAMANTE II",
        "DIAMANTE III",
        "DIAMANTE IV",
        "DIAMANTE V",
        "HEROICO 1 ESTRELLA",
        "HEROICO 2 ESTRELLAS",
        "HEROICO ÉLITE 3 ESTRELLAS",
        "HEROICO ÉLITE 4 ESTRELLAS",
        "HEROICO ÉLITE 5 ESTRELLAS",
        "MAESTRO 1 ESTRELLA",
        "MAESTRO 2 ESTRELLAS",
        "MAESTRO ÉLITE 3 ESTRELLAS",
        "MAESTRO ÉLITE 4 ESTRELLAS",
        "MAESTRO ÉLITE 5 ESTRELLAS",
        "GRAN MAESTRO I",
        "GRAN MAESTRO II",
        "GRAN MAESTRO III",
        "GRAN MAESTRO IV",
        "GRAN MAESTRO V",
        "GRAN MAESTRO VI"
    ]

    private func freeFireRankDetails(_ rank: String) -> (name: String, image: UIImage?) {
        guard let code = Int(rank), (301...336).contains(code) else {
            return (rank == "—" ? "Rango no disponible" : "Rango " + rank, nil)
        }
        let index = code - 301
        let name = Self.freeFireRankNames[index]
        let assetName = String(format: "NexusRank%02d", index + 1)
        guard let data = NSDataAsset(name: assetName),
              let source = CGImageSourceCreateWithData(data.data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 360,
              ] as CFDictionary) else { return (name, nil) }
        return (name, UIImage(cgImage: image))
    }

    private func freeFireRankCard(title: String, rank: String, points: String,
                                  peak: String, tint: Color, symbol: String) -> some View {
        let details = freeFireRankDetails(rank)
        let shape = RoundedRectangle(cornerRadius: 17)
        return VStack(spacing: 7) {
            Text(title).font(.caption2.weight(.heavy)).tracking(0.6)
                .foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.7)
            Text(details.name).font(.subheadline.weight(.heavy))
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            Group {
                if let insignia = details.image {
                    Image(uiImage: insignia).resizable().interpolation(.high).scaledToFit()
                } else {
                    Image(systemName: symbol).font(.title2.weight(.bold)).foregroundStyle(tint)
                }
            }
            .frame(width: 42, height: 42)
            .accessibilityHidden(true)
            Text(points == "—" ? points : points + " puntos / estrellas")
                .font(.caption.weight(.semibold)).monospacedDigit()
            Text("Mejor: " + peak).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 88)
        .padding(10)
        .background(LinearGradient(colors: [tint.opacity(0.22), .black],
                                   startPoint: .topLeading, endPoint: .bottomTrailing), in: shape)
        .overlay(shape.strokeBorder(tint.opacity(0.5)))
        .accessibilityElement(children: .combine)
    }

    private func editFreeFireID() {
        draftProfileID = freeFireUID
        draftProfileRegion = freeFireRegion
        showingProfileID = true
    }

    private var freeFireIDSheet: some View {
        NavigationStack {
            Form {
                TextField("UID de Free Fire", text: $draftProfileID)
                    .keyboardType(.numberPad)
                Picker("Región", selection: $draftProfileRegion) {
                    Text("BR / LATAM").tag("br")
                    Text("SG").tag("sg")
                    Text("IND").tag("ind")
                }
            }
            .navigationTitle("ID de Free Fire")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { showingProfileID = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Consultar") {
                        freeFireUID = draftProfileID
                        freeFireRegion = draftProfileRegion
                        freeFireProfile = nil
                        showingProfileID = false
                        openNativePage(.status)
                        Task { await loadFreeFireProfile() }
                    }
                    .disabled(freeFireBusy || !(5...15).contains(draftProfileID.count)
                              || !draftProfileID.utf8.allSatisfy({ (48...57).contains($0) }))
                }
            }
        }
    }

    @ViewBuilder private var compactStatusContent: some View {
        if freeFireBusy {
            freeFireLoadingCard
        } else if let freeFireError {
            Text(freeFireError).font(.footnote).foregroundStyle(.red)
            Button("Reintentar") { Task { await loadFreeFireProfile() } }
                .buttonStyle(.bordered)
        } else if let profile = freeFireProfile {
            freeFireStatusDashboard(profile)
                .task(id: profile.uid) {
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .seconds(15)) } catch { break }
                        guard !Task.isCancelled else { break }
                        if scenePhase == .active { await loadFreeFireProfile(silent: true) }
                    }
                }
        } else {
            Text("Abre ⋯ → ID para consultar tu cuenta.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var compactStatusPage: some View {
        VStack(spacing: 6) {
            HStack {
                Text(appearance.label("X TERMINIO") + " · " + appearance.label("ESTADO")).font(.headline.weight(.heavy))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Menu {
                    Button("ID") { editFreeFireID() }
                    Button("TEXTURAS") { openNativePage(.textures) }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title2).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Opciones de Estado")
            }
            ZStack {
                NexusSpaceBackdrop(dimming: 0.18, videoOnly: true)
                        .saturation(1.28)
                        .contrast(1.10)
                LinearGradient(colors: [.black.opacity(0.04), .black.opacity(0.52)],
                               startPoint: .top, endPoint: .bottom)
                VStack {
                    Spacer()
                    Text("VISTA PREVIA · ESTADISTICAS")
                        .font(.system(size: 11, weight: .black))
                        .tracking(1.2)
                        .foregroundStyle(.white)
                        .shadow(color: .cyan, radius: 8)
                }
                .padding(12)
            }
            .frame(height: 132)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            ViewThatFits(in: .vertical) {
                compactStatusContent.fixedSize(horizontal: false, vertical: true)
                ScrollView { compactStatusContent }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            interfaceTabs(selected: .status, compact: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
        .buttonStyle(.plain)
    }

    private func nativeSectionsPage(_ page: NexusHomePage) -> some View {
        let blue = appearance.tint(Color(red: 0.92, green: 0.16, blue: 0.23))
        let pageTitle: String
        switch page {
        case .holograms: pageTitle = "HOLOGRAMAS"
        case .textures: pageTitle = "TEXTURAS"
        case .status: pageTitle = "ESTADISTICAS"
        }
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("X TERMINIO").foregroundColor(.white)
                            .font(.system(size: 22, weight: .black))
                            .tracking(0.8)
                        Text("GREGG")
                            .font(.system(size: 9, weight: .black))
                            .tracking(2.4)
                            .foregroundStyle(.white.opacity(0.72))
                    }
                    Spacer()
                    Menu {
                        Button("ID") { editFreeFireID() }
                        Button("ESTADISTICAS") { openNativePage(.status) }
                        Button("TEXTURAS") { openNativePage(.textures) }
                    } label: {
                        Image(systemName: "ellipsis")
                            .frame(width: 48, height: 48)
                            .background(Color(red: 0.055, green: 0.07, blue: 0.13),
                                        in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.24)))
                    }
                    .accessibilityLabel("Más secciones")
                }
                .padding(.bottom, 12)

                Text(appearance.label(pageTitle))
                    .font(.system(size: 24, weight: .black))
                    .tracking(1.2)
                    .accessibilityAddTraits(.isHeader)

                Button(patchBusy ? "GUARDANDO…" : "GUARDAR PARA ATAJOS", action: saveShortcutSelection)
                    .font(.system(size: 14, weight: .black))
                    .tracking(1.4)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(LinearGradient(colors: [blue.opacity(0.27), .black.opacity(0.66)],
                                               startPoint: .leading, endPoint: .trailing),
                                in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(blue))
                    .disabled(patchBusy || (page == .holograms && selectedHologramPreviewID != nil))


                if page == .textures {
                    VStack(spacing: 6) {
                        Text("VISTA PREVIA DEL PERSONAJE")
                            .font(.system(size: 11, weight: .black))
                            .tracking(1)
                            .foregroundStyle(blue)
                        VMCharacterModelView()
                            .frame(height: 220)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(10)
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(blue.opacity(0.7)))
                }

                if page == .holograms, selectedHologramPreviewID != nil {
                    Text("Solo vista previa")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if page == .holograms {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: Int(appearance.number("holograms.columns", fallback: 2, minimum: 1, maximum: 4))), spacing: 10) {
                        hologramTile("SIN HOLO", slot: nil, artwork: nil)
                        hologramTile(appearance.catalogTitle("holo_calavera", fallback: "HOLO CALAVERA"), slot: .bubbles, artwork: "holo_calavera")
                        hologramTile(appearance.catalogTitle("holo_fuego", fallback: "HOLO FUEGO"), slot: .nexusLogo, artwork: "holo_fuego")
                        hologramTile(appearance.catalogTitle("holo_hallowen", fallback: "HOLO HALLOWEN"), slot: .holoPersonaje, artwork: "holo_hallowen")
                        hologramTile(appearance.catalogTitle("holo_sangre", fallback: "HOLO SANGRE"), slot: .pablo, artwork: "holo_sangre")
                        hologramTile(appearance.catalogTitle("holo_gregg", fallback: "HOLO GREGG LOGO"), slot: .holoGreggLogo, artwork: "holo_gregg")
                        hologramTile(appearance.catalogTitle("holo_morty", fallback: "HOLO MORTY"), slot: .holoMorty, artwork: "holo_morty")
                        hologramTile(appearance.catalogTitle("holo_bicho_verde", fallback: "HOLO BICHO VERDE"), slot: .holoBichoRaro, artwork: "holo_bicho_verde")
                        hologramTile(appearance.catalogTitle("holo_verde", fallback: "HOLO VERDE"), slot: .mencho, artwork: "holo_verde")
                    }
                } else if page == .textures {
                    textureRow("Goku", slot: .textureGoku, name: "GOKU")
                    textureRow("Gordo", slot: .textureGordo, name: "GORDO")
                    textureRow("Zelika Gordo", slot: .textureZelikaGordo, name: "ZELIKA GORDO")
                    textureRow("Javier Miller", slot: .textureJavierMiller, name: "JAVIER MILLER")
                    textureRow("Maduro Preso", slot: .textureMaduroPreso2, name: "MADURO PRESO-2")
                    textureRow("Maduro Normal", slot: .textureMaduroNormal, name: "MADURO NORMAL")
                    textureRow("Maduro Nike", slot: .textureMaduroNike, name: "MADURO NIKE")
                    textureRow("Presidente del Salvador", slot: .texturePresidenteElSalvador, name: "PRESIDENTE DEL SALVADOR")
                    textureRow("Zelika Normal", slot: .textureZelikaNormal, name: "ZELIKA NORMAL")
                    ForEach(appearance.remoteOptions.filter {
                        $0.category == "texture" &&
                        !["texture_goku", "texture_gordo", "texture_zelika_gordo",
                          "texture_javier_miller", "texture_maduro_preso",
                          "texture_maduro_normal", "texture_maduro_nike",
                          "texture_presidente_del_salvador", "texture_zelika_normal"].contains($0.id)
                    }) { option in
                        let selected = shortcutTextureSelection == .remoteTextureOption &&
                            DRTRemoteOptionSelectionStore.selectedKey(for: .textures) == option.id
                        Button {
                            if let active = DRTBundledPatchService.activeSlot(in: .textures), active.isRemoteCatalogOption {
                                patchDiagnostic = "Desactiva primero la opción remota activa desde Atajos antes de cambiarla."
                                return
                            }
                            let next = selected ? nil : option.id
                            DRTRemoteOptionSelectionStore.select(next, for: .textures)
                            shortcutTextureSelection = next == nil ? nil : .remoteTextureOption
                            UISelectionFeedbackGenerator().selectionChanged()
                        } label: {
                            HStack(spacing: 12) {
                                if let url = appearance.artwork(option.id) {
                                    AsyncImage(url: url) { phase in
                                        if let image = phase.image {
                                            image.resizable().scaledToFill()
                                        } else {
                                            Color.black.opacity(0.6)
                                        }
                                    }
                                    .frame(width: 66, height: 66)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                }
                                Text(option.title).font(.system(size: 13, weight: .black))
                                Spacer()
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected ? Color.green : blue)
                            }
                            .padding(10)
                            .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? Color.green : blue.opacity(0.55)))
                        }
                        .buttonStyle(.plain)
                    }


                }

                interfaceTabs(selected: page == .holograms ? .holograms : nil)
                .padding(.top, 2)
            }
            .padding(10)
            .padding(.vertical, 6)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .task { await appearance.refresh() }
    }

    private func interfaceTabs(selected: NexusInterfaceTab?, compact: Bool = false) -> some View {
        HStack(spacing: 8) {
            ForEach(appearance.tabs, id: \.self) { tab in
                if selected == tab {
                    hologramTab(tab.title, icon: tab.icon, selected: true, compact: compact)
                        .accessibilityAddTraits(.isSelected)
                } else {
                    Button {
                        switch tab {
                        case .home: nativePage = nil
                        case .status: openNativePage(.status)
                        case .holograms: openNativePage(.holograms)
                        }
                    } label: {
                        hologramTab(tab.title, icon: tab.icon, selected: false, compact: compact)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func hologramTab(_ title: String, icon: String, selected: Bool, compact: Bool = false) -> some View {
        let tint = selected ? appearance.tint(.cyan) : Color.gray
        return VStack(spacing: compact ? 4 : 8) {
            Image(systemName: icon).font(.system(size: compact ? 18 : 23))
            Text(appearance.label(title)).font((compact ? Font.caption2 : .subheadline).weight(.bold))
        }
        .foregroundStyle(tint)
        .frame(maxWidth: .infinity, minHeight: compact ? 49 : 74)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(tint.opacity(selected ? 1 : 0.35)))
        .overlay { NexusChristmasLights(shape: RoundedRectangle(cornerRadius: 16)) }
    }

    private func hologramTile(_ title: String, slot: DRTBundledPatchSlot?, artwork: String?) -> some View {
        let selected = selectedHologramPreviewID == nil && shortcutHologramSelection == slot
        return Button {
            selectedHologramPreviewID = nil
            shortcutHologramSelection = selected ? nil : slot
            patchDiagnostic = nil
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            hologramCardArtwork(title, artwork: artwork, selected: selected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func hologramCardArtwork(_ title: String, artwork: String?, selected: Bool) -> some View {
        let card = RoundedRectangle(cornerRadius: 15)
        let preview = RoundedRectangle(cornerRadius: 9)

        return VStack(alignment: .leading, spacing: 7) {
            Color(red: 0.025, green: 0.035, blue: 0.055)
                .aspectRatio(2.5, contentMode: .fit)
                .overlay {
                    if let artwork {
                        NexusRemoteArtwork(url: appearance.artwork(artwork)) { image in
                            if let image {
                                image.resizable().scaledToFit()
                            } else {
                                Image(systemName: "photo").foregroundStyle(.secondary)
                            }
                        }
                        .padding(4)
                    } else {
                        VStack(spacing: 4) {
                            Image(systemName: "circle.slash").font(.system(size: 20))
                            Text("SIN HOLO")
                                .font(.system(size: 9, weight: .heavy))
                                .tracking(1)
                        }
                        .foregroundStyle(.white.opacity(0.8))
                    }
                }
                .clipShape(preview)
                .overlay(preview.strokeBorder(.white.opacity(0.15)))
                .overlay(alignment: .topTrailing) {
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .black))
                            .foregroundStyle(.white)
                            .frame(width: 19, height: 19)
                            .background(.red, in: Circle())
                            .padding(4)
                    }
                }
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 11, weight: .black))
                .tracking(0.6)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(7)
        .background(selected ? Color(red: 0.22, green: 0.025, blue: 0.045) : Color(red: 0.055, green: 0.025, blue: 0.035), in: card)
        .overlay { NexusChristmasLights(shape: card) }
        .contentShape(card)
    }

    private func nativeHologramCard(_ title: String, slot: DRTBundledPatchSlot,
                                    asset: String? = nil, imageAspect: CGFloat = 1) -> some View {
        let selected = shortcutHologramSelection == slot
        let outline = selected ? Color.white : (asset == nil ? Color.red.opacity(0.55) : Color.red.opacity(0.88))
        let shape = RoundedRectangle(cornerRadius: 20)
        return Button {
            selectShortcutHologram(slot.rawValue)
        } label: {
            Group {
                if let asset {
                    HStack(spacing: 12) {
                        Group {
                            NexusRemoteArtwork(url: appearance.artwork(asset)) { image in
                                if let image {
                                    image.resizable().scaledToFit()
                                } else {
                                    Image(systemName: "photo").font(.title).foregroundStyle(.cyan)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .aspectRatio(imageAspect, contentMode: .fit)
                        .background(.black, in: RoundedRectangle(cornerRadius: 10))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .accessibilityHidden(true)

                        Text(appearance.label(title))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(12)
                } else {
                    Text(appearance.label(title))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 74)
                        .padding(.horizontal, 12)
                }
            }
            .font(.system(size: 13, weight: .black))
            .tracking(0.8)
            .background(asset == nil ? Color.black : Color(red: 0.035, green: 0.065, blue: 0.12).opacity(0.82),
                        in: shape)
            .overlay(shape.fill(.red.opacity(selected ? 0.15 : 0.035)).allowsHitTesting(false))
            .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.11), .red.opacity(0.075), .white.opacity(0.025)], startPoint: .topLeading, endPoint: .bottomTrailing)).allowsHitTesting(false))
            .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.10), .red.opacity(0.07), .white.opacity(0.025)], startPoint: .topLeading, endPoint: .bottomTrailing)).allowsHitTesting(false))
            .overlay { NexusChristmasLights(shape: shape) }
            .contentShape(shape)
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func textureRow(_ title: String, slot: DRTBundledPatchSlot,
                            name: String) -> some View {
        let selected = shortcutTextureSelection == slot
        let shape = RoundedRectangle(cornerRadius: 20)
        return Button {
            remoteAction("texture", name)
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            HStack(spacing: 10) {
                Color.black
                    .overlay {
                        let previewID = "texture_" + title.lowercased().replacingOccurrences(of: " ", with: "_")
                        NexusRemoteArtwork(url: appearance.artwork(previewID)) { image in
                            if let image {
                                image.resizable().scaledToFit()
                            } else {
                                Image(systemName: "photo").foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(width: 50, height: 50)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                Text(appearance.label(title)).font(.system(size: 17, weight: .bold))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 13)
            .frame(minHeight: 85)
            .background(selected ? Color(red: 0.22, green: 0.025, blue: 0.045) : .black.opacity(0.94),
                        in: shape)
            .overlay { NexusChristmasLights(shape: shape) }
            .contentShape(shape)
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            if let nativePage {
                if nativePage != .holograms && nativePage != .status {
                    lucioAtmosphere.ignoresSafeArea()
                    NexusSpaceBackdrop(dimming: 0.36).ignoresSafeArea()
                }
                Group {
                    if nativePage == .status {
                        compactStatusPage
                    } else {
                        nativeSectionsPage(nativePage)
                    }
                }
                .id(nativePage)
                .transition(.opacity.combined(with: .move(edge: .trailing)))
            } else {
                NexusNativeHome(selection: shortcutAimSelection, profile: freeFireProfile,
                                openPage: openNativePage, selectTarget: selectHomeTarget,
                                activeSlot: activeAvatarSlot,
                                saveSelection: saveShortcutSelection, isSaving: patchBusy,
                                editProfileID: editFreeFireID)
                    .transition(.opacity)
            }
            NexusChristmasOverlay3105()
        }
        .alert("Atajos de X TERMINIO", isPresented: Binding(
            get: { patchDiagnostic != nil },
            set: { if !$0 { patchDiagnostic = nil } }
        )) {
            Button("Aceptar", role: .cancel) { patchDiagnostic = nil }
        } message: {
            Text(patchDiagnostic ?? "")
        }
        .preferredColorScheme(.dark)
        .onAppear {
            refreshPatchSelections()
            if !freeFireUID.isEmpty {
                Task { await loadFreeFireProfile() }
            }
            if let saved = DRTSavedPatchProfile.load() {
                shortcutHologramSelection = saved.hologramSlot
                shortcutAimSelection = saved.aimSlot
                shortcutTextureSelection = saved.textureSlot
            }
            // La selección de la pantalla INICIO es independiente del perfil
            // guardado para Atajos y no debe restablecerse al cambiar de sección.
            if let storedAim = UserDefaults.standard.string(
                forKey: "nexus.3105.shortcut.aim.selection.v1"
            ) {
                if storedAim == "__NONE__" {
                    shortcutAimSelection = nil
                } else if let slot = DRTBundledPatchSlot(rawValue: storedAim) {
                    shortcutAimSelection = slot
                }
            }
            Task.detached(priority: .utility) {
                do {
                    try DRTBundledPatchService.refreshRemoteCatalogNow()
                } catch { }
                await MainActor.run { if !patchBusy { refreshPatchSelections() } }
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active && !patchBusy { refreshPatchSelections() }
        }
        .sheet(isPresented: $showingProfileID) { freeFireIDSheet }
        .sheet(isPresented: $showingDiagnostics) {
            SettingsView().environmentObject(appState).presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingOfflineWorkshop) {
            DRTOfflineWorkshopView().presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingLogs) {
            LogView().presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingTextureOptions) {
            DRTTextureOptionsSheet(
                activeSlots: Set(shortcutTextureSelection.map { [$0.rawValue] } ?? []),
                isBusy: patchBusy
            ) { slot, _ in
                // Elegir textura no aplica el parche: solo prepara el perfil del atajo.
                shortcutTextureSelection = shortcutTextureSelection == slot ? nil : slot
                patchDiagnostic = nil
            }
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
        .alert("X TERMINIO", isPresented: $showingLucioInfo) {
            Button("Cerrar", role: .cancel) {}
        } message: {
            Text("X TERMINIO 3105. Solo se confirma una opción cuando la operación finaliza. iOS: \(AppInfo.osVersion).")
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
                Text("X TERMINIO")
                    .font(.system(size: 22, weight: .black, design: .serif))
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
            VStack(spacing: 12) {
                lucioSectionTitle("AIMBOTS", subtitle: "Personaje fijo y opciones debajo",
                                  symbol: "scope")
                VMCharacterModelView()
                    .frame(maxWidth: .infinity)
                    .frame(height: 320)
                    .allowsHitTesting(false)
                    .accessibilityLabel("Personaje 3D estático sin plataforma")
                GeometryReader { proxy in
                    let width = proxy.size.width
                    let third = max(85, (width - 16) / 3)
                    VStack(spacing: 10) {
                        HStack(spacing: 8) {
                            lucioTargetButton(.head, width: third)
                            lucioTargetButton(.neck, width: third)
                            lucioTargetButton(.chest, width: third)
                        }
                        HStack(spacing: 10) {
                            lucioTargetButton(.drag, width: max(85, width))
                        }
                    }
                }
                .frame(height: 128)
            }
            .padding(.bottom, 12)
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
        let symbol: String
        switch target {
        case .head: symbol = "scope"
        case .neck: symbol = "scope"
        case .chest: symbol = "shield.fill"
        case .drag: symbol = "hand.draw.fill"
        }
        return Button { pressTarget(target) } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .black))
                    .foregroundStyle(active ? Color.green : Color.white)
                    .frame(width: 24)
                Text(target.rawValue.uppercased())
                    .font(.system(size: 12, weight: .black, design: .rounded))
                    .foregroundStyle(VMStoreTheme.goldGradient)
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
                .stroke(VMStoreTheme.goldGradient, lineWidth: active ? 2.6 : 1.5))
            .shadow(color: VMStoreTheme.gold.opacity(active ? 0.72 : 0.38), radius: 12)
        }
        .buttonStyle(.plain)
        .overlay { VMActivationLightning(trigger: activationBoltName == target.rawValue ? activationBoltCount : 0) }
        .disabled(patchBusy)
        .accessibilityValue(active ? "Activado" : "Desactivado")
    }

    private var weaponsSection: some View {
        let all = DRTHologramChoice.allCases
        let choice = all[min(max(weaponIndex, 0), all.count - 1)]
        let active = shortcutHologramSelection == choice.slot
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
                    selectShortcutHologram(choice.rawValue)
                } label: {
                    Label(active ? "SELECCIONADO" : "SELECCIONAR PARA ATAJO",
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

            if choice == .bubbles, let photo = choice.previewAssetName {
                Image(photo).resizable().interpolation(.high).scaledToFit()
                    .padding(4)
            } else {
                Image(systemName: choice.symbol)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(lucioHologramTint(choice))
                    .shadow(color: lucioHologramTint(choice).opacity(0.56), radius: 13)
                    .padding(24)
            }
        }
        .accessibilityLabel("Vista previa ilustrativa de \(choice.rawValue)")
    }

    private func lucioHologramTint(_ choice: DRTHologramChoice) -> Color {
        switch choice {
        case .bubbles: return Color(red: 0.20, green: 0.78, blue: 1.0)
        case .nexusLogo: return Color(red: 1.0, green: 0.42, blue: 0.12)
        case .holoPersonaje: return Color(red: 0.95, green: 0.78, blue: 0.18)
        case .pablo: return Color(red: 0.95, green: 0.12, blue: 0.18)
        case .mencho: return Color(red: 0.18, green: 0.90, blue: 0.34)
        case .holoMorty: return Color(red: 0.25, green: 0.86, blue: 0.82)
        case .holoBichoVerde: return Color(red: 0.42, green: 0.95, blue: 0.22)
        case .gregg: return Color(red: 0.92, green: 0.92, blue: 1.0)
        }
    }

    private var hologramsSection: some View {
        lucioCard {
            VStack(alignment: .leading, spacing: 8) {
                lucioSectionTitle("HOLOGRAMAS", subtitle: "Selecciona y guarda para Atajos",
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
        let selected = shortcutHologramSelection == choice.slot
        let tint = lucioHologramTint(choice)
        return Button {
            selectShortcutHologram(choice.rawValue)
        } label: {
            VStack(spacing: 5) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.black)
                    Group {
                        if let asset = choice.previewAssetName {
                            Image(asset)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .saturation(1.55)
                                .contrast(1.18)
                        } else {
                            Image(systemName: choice.symbol)
                                .resizable()
                                .scaledToFit()
                                .foregroundStyle(tint)
                                .padding(18)
                        }
                    }
                    .shadow(color: tint.opacity(0.55), radius: 8)
                    .padding(4)
                }
                .frame(height: 88)
                Text(choice.rawValue)
                    .font(.system(size: 11, weight: .black, design: .rounded))
                    .foregroundStyle(VMStoreTheme.goldGradient)
                    .lineLimit(2)
                    .minimumScaleFactor(0.72)
                    .frame(width: 139, height: 30)
                    .multilineTextAlignment(.center)
                HStack(spacing: 4) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "power")
                    Text(selected ? "SELECCIONADO" : "ELEGIR PARA ATAJO")
                }
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(selected ? .green : tint)
            }
            .padding(7)
            .frame(width: 166, height: 168)
            .background(.black, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16)
                .stroke(VMStoreTheme.goldGradient, lineWidth: selected ? 2.6 : 1.5))
            .shadow(color: VMStoreTheme.gold.opacity(selected ? 0.72 : 0.38), radius: 13)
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

    // INICIO solo modifica la selección que se guardará para Atajos.
    // La aplicación real del paquete ocurre exclusivamente desde ACTIVAR.
    private func selectHomeTarget(_ name: String) {
        guard !patchBusy else { return }
        selectShortcutAim(name)
    }

    private func selectShortcutAim(_ name: String) {
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let antennaSlot: DRTBundledPatchSlot?
        switch normalized {
        case "CABEZA_ANTENA", "HEAD_ANTENA", "HEAD ANTENA": antennaSlot = .headAntenna
        case "CUELLO_ANTENA", "NECK_ANTENA", "NECK ANTENA": antennaSlot = .neckAntenna
        case "PECHO_ANTENA", "CHEST_ANTENA", "BODY_ANTENA", "CHEST ANTENA", "BODY ANTENA": antennaSlot = .chestAntenna
        case "DRAG_ANTENA", "DRAG ANTENA": antennaSlot = .dragAntenna
        default: antennaSlot = nil
        }
        let slot: DRTBundledPatchSlot
        if let antennaSlot { slot = antennaSlot }
        else {
            let targetName: String
            switch normalized {
            case "CABEZA", "HEAD": targetName = "HEAD"
            case "CUELLO", "NECK": targetName = "NECK"
            case "PECHO", "CHEST", "BODY": targetName = "BODY"
            case "DRAG": targetName = "DRAG"
            default: targetName = normalized
            }
            guard let target = Target(rawValue: targetName) else { return }
            slot = slotForTarget(target, useAntenna: false)
        }
        shortcutAimSelection = shortcutAimSelection == slot ? nil : slot
        UserDefaults.standard.set(
            shortcutAimSelection?.rawValue ?? "__NONE__",
            forKey: "nexus.3105.shortcut.aim.selection.v1"
        )
        patchDiagnostic = nil
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func selectShortcutHologram(_ name: String) {
        let slot: DRTBundledPatchSlot?
        switch name.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        // App-facing names and private source filenames resolve to the same canonical API slots.
        case "NEXUS LOGO", "HOLO FUEGO", "HOLOGRAMA NEXUS LOGO", "HOLOGRAMA LOGO NEXUS", "NEXUS_LOGO", "HOLO_FUEGO": slot = .nexusLogo
        case "HOLOGRAMA PERSONAJE", "HOLO HALLOWEN", "HOLO_PERSONAJE", "HOLO_HALLOWEN": slot = .holoPersonaje
        case "BURBUJAS", "HOLO CALAVERA", "HOLOGRAMA BURBUJAS", "BUBBLES", "HOLO_CALAVERA": slot = .bubbles
        case "PABLO", "HOLO SANGRE", "HOLO_SANGRE": slot = .pablo
        case "MENCHO", "HOLO VERDE", "HOLO_VERDE": slot = .mencho
        case "MORTY", "HOLO MORTY", "HOLOGRAMA MORTY", "HOLO_MORTY": slot = .holoMorty
        case "BICHO VERDE", "HOLO BICHO VERDE", "HOLO BICHO RARO", "HOLOGRAMA BICHO RARO", "BICHO RARO", "HOLO_BICHO_RARO", "HOLO_BICHO_VERDE": slot = .holoBichoRaro
        case "GREGG", "LOGO GREGG", "HOLO GREGG", "HOLO GREGG LOGO", "HOLOGRAMA GREGG LOGO", "GREGG LOGO", "HOLO_GREGG_LOGO", "HOLO_GREGG": slot = .holoGreggLogo
        default: slot = nil
        }
        guard let slot else { return }
        shortcutHologramSelection = shortcutHologramSelection == slot ? nil : slot
        patchDiagnostic = nil
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private static func shortcutVisibleName(for slot: DRTBundledPatchSlot) -> String {
        if slot == .nexusLogo { return "GREGG LOGO" }
        if let catalogName = DRTPrivatePatchMetadata.displayName(for: slot),
           !catalogName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return catalogName
        }
        switch slot {
        case .nexusLogo: return "HOLO FUEGO"
        case .holoPersonaje: return "Holograma Personaje"
        case .bubbles: return "HOLO CALAVERA"
        case .pablo: return "HOLO SANGRE"
        case .mencho: return "HOLO VERDE"
        case .holoMorty: return "HOLO MORTY"
        case .holoBichoRaro: return "HOLO BICHO RARO"
        case .holoGreggLogo: return "HOLO GREGG LOGO"
        case .head, .headAntenna: return "CABEZA"
        case .neck, .neckAntenna: return "CUELLO"
        case .chest, .chestAntenna: return "PECHO"
        case .drag, .dragAntenna: return "DRAG"
        case .textureGoku: return "GOKU"
        case .textureGordo: return "GORDO"
        case .textureZelikaGordo: return "ZELIKA GORDO"
        case .textureZelikaNormal: return "ZELIKA NORMAL"
        case .textureJavierMiller: return "JAVIER MILLER"
        case .textureMaduroNike: return "MADURO NIKE"
        case .textureMaduroNormal: return "MADURO NORMAL"
        case .textureMaduroPreso2: return "MADURO PRESO"
        case .texturePresidenteElSalvador: return "PRESIDENTE DEL SALVADOR"
        default: return slot.rawValue.replacingOccurrences(of: "_", with: " ").uppercased()
        }
    }

    private func saveShortcutSelection() {
        saveShortcutSelection(nil)
    }

    // La UI remota envía primero eventos compatibles con IPA antiguas y,
    // además, una selección JSON compacta para que el guardado no dependa
    // del orden/timing de varios mensajes WKWebView.
    private func saveShortcutSelection(_ payload: String?) {
        // Cuando la interfaz envía el JSON, esa selección representa exactamente
        // las categorías marcadas; no arrastrar categorías de un guardado anterior.
        if let payload, let data = payload.data(using: .utf8),
           let selection = (try? JSONSerialization.jsonObject(with: data)) as? [String: String] {
            shortcutAimSelection = nil
            shortcutHologramSelection = nil
            shortcutTextureSelection = nil
            if let aim = selection["a"], !aim.isEmpty { selectShortcutAim(aim) }
            if let hologram = selection["h"], !hologram.isEmpty { selectShortcutHologram(hologram) }
            if let texture = selection["t"], !texture.isEmpty { remoteAction("texture", texture) }
        }
        guard !patchBusy else { return }
        let selections: [(label: String, slot: DRTBundledPatchSlot)] = [
            shortcutHologramSelection.map { ("Holograma", $0) },
            shortcutAimSelection.map { ("AIM", $0) },
            shortcutTextureSelection.map { ("Textura", $0) }
        ].compactMap { $0 }
        guard !selections.isEmpty else {
            patchDiagnostic = "Selecciona al menos una opción (AIM, holograma o textura) antes de guardar."
            return
        }
        let selectedHologram = shortcutHologramSelection
        let selectedAim = shortcutAimSelection
        let selectedTexture = shortcutTextureSelection
        patchBusy = true
        Task.detached(priority: .userInitiated) {
            let outcome = Result<String, Error> {
                try DRTBundledPatchService.refreshRemoteCatalogIfNeeded()
                let selectionSummary = selections.map {
                    "\($0.label): \(Self.shortcutVisibleName(for: $0.slot))"
                }.joined(separator: " · ")
                let unavailable = selections
                    .filter { !DRTPrivatePatchMetadata.isEnabled($0.slot) }
                    .map { "\($0.label) (\($0.slot.rawValue))" }
                guard unavailable.isEmpty else {
                    throw NSError(domain: "NexusShortcutSave", code: 1,
                                  userInfo: [NSLocalizedDescriptionKey: "Opciones no disponibles en el catálogo privado:\n" + unavailable.joined(separator: "\n")])
                }
                let slots = selections.map(\.slot)
                try DRTBundledPatchService.prepareShortcutPackages(slots)
                guard DRTSavedPatchProfile.save(
                    hologram: selectedHologram,
                    aim: selectedAim,
                    texture: selectedTexture
                ) else {
                    throw NSError(domain: "NexusShortcutSave", code: 2,
                                  userInfo: [NSLocalizedDescriptionKey: "No se pudo guardar la selección para Atajos."])
                }
                return "Guardado para Atajos: " + selectionSummary + "."
            }
            await MainActor.run {
                patchBusy = false
                switch outcome {
                case .success(let message):
                    patchDiagnostic = message
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    announcer.announce("Selección guardada para Atajos")
                case .failure(let error):
                    patchDiagnostic = error.localizedDescription
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
            }
        }
    }

    private func refreshPatchSelections() {
        let avatar = DRTBundledPatchService.confirmedActiveSlot(in: .avatar)
        activeAvatarSlot = avatar
        let hologram = DRTBundledPatchService.confirmedActiveSlot(in: .hologram)
        if let avatar, let target = visibleTarget(for: avatar) {
            activeTargets = [target]
        } else {
            activeTargets = []
        }
        activeHologram = DRTHologramChoice.allCases.first { $0.slot == hologram }
        activeTextureSlots = Set(
            DRTBundledPatchService.confirmedActiveSlot(in: .textures).map { [$0.rawValue] } ?? []
        )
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
            case .optionUnavailable: return "Esta opción fue eliminada del catálogo. Actualiza el catálogo y selecciona otra opción antes de activar desde Atajos."
            }
        }
        if let packageError = error as? PatchPackageError {
            switch packageError {
            case .targetAppUnavailable:
                if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
                    return "iOS 27: no se pudo abrir el contenedor de Free Fire. X TERMINIO no tiene verificado el acceso a archivos de otras aplicaciones. Revisa el registro MHA-C2; cambiar la lista de versiones no concede permisos."
                }
                return "No se pudo abrir el contenedor de Free Fire. Reconocer la versión de iOS no concede acceso a los archivos de otra app. Revisa el registro MHA-C2 y confirma que el juego esté instalado."
            case .unsafeDestination, .invalidProject:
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
        case .head, .headAntenna: return .head
        case .neck, .neckAntenna: return .neck
        case .chest, .chestAntenna: return .chest
        case .drag, .dragAntenna: return .drag
        default: return nil
        }
    }

    private func pressTarget(_ target: Target) {
        guard !patchBusy else { return }
        selectShortcutAim(target.rawValue)
    }

    private func slotForTarget(_ target: Target, useAntenna: Bool) -> DRTBundledPatchSlot {
        switch target {
        case .head: return useAntenna ? .headAntenna : .head
        case .neck: return useAntenna ? .neckAntenna : .neck
        case .chest: return useAntenna ? .chestAntenna : .chest
        case .drag: return useAntenna ? .dragAntenna : .drag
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

/// Menú de parches. Los indicadores cambian solo cuando el motor 3105
/// confirma la aplicación o restauración del archivo correspondiente.
private enum DRTHologramChoice: String, CaseIterable {
    case bubbles = "Burbujas"
    case nexusLogo = "Nexus Logo"
    case holoPersonaje = "Holograma Personaje"
    case pablo = "Pablo"
    case mencho = "Mencho"
    case holoMorty = "Morty"
    case holoBichoVerde = "Bicho Verde"
    case gregg = "Gregg"

    var previewAssetName: String? {
        self == .bubbles ? "HologramaBurbujas" : nil
    }

    var symbol: String {
        switch self {
        case .bubbles: return "circle.hexagongrid.fill"
        case .nexusLogo: return "n.square.fill"
        case .holoPersonaje: return "person.crop.rectangle.fill"
        case .pablo: return "drop.fill"
        case .mencho: return "leaf.fill"
        case .holoMorty: return "person.fill"
        case .holoBichoVerde: return "leaf.circle.fill"
        case .gregg: return "g.square.fill"
        }
    }

    var index: String {
        switch self {
        case .bubbles: return "01"
        case .nexusLogo: return "02"
        case .holoPersonaje: return "03"
        case .pablo: return "04"
        case .mencho: return "05"
        case .holoMorty: return "06"
        case .holoBichoVerde: return "07"
        case .gregg: return "08"
        }
    }

    var slot: DRTBundledPatchSlot {
        switch self {
        case .bubbles: return .bubbles
        case .nexusLogo: return .nexusLogo
        case .holoPersonaje: return .holoPersonaje
        case .pablo: return .pablo
        case .mencho: return .mencho
        case .holoMorty: return .holoMorty
        case .holoBichoVerde: return .holoBichoRaro
        case .gregg: return .holoGreggLogo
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
                                Text("X TERMINIO")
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
                                Text("Selecciona una opción y guárdala para Atajos")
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

                        Text("HEAD, NECK, BODY y DRAG están en el panel principal.")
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
                    Text(selected ? "SELECCIONADO" : "SELECCIONAR PARA ATAJO")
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
            .overlay { NexusChristmasLights(shape: RoundedRectangle(cornerRadius: 21)) }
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
        activeHologram = choice
        UISelectionFeedbackGenerator().selectionChanged()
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

#if DEBUG
struct DRTExternalUIPreviews: PreviewProvider {
    static var previews: some View {
        Group {
            DRTExternalLogin(onAccepted: { _, _ in true })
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
                        Text("Importa un archivo desde Archivos, prepara una copia con el paquete incluido en X TERMINIO y guarda el resultado. No requiere acceso al contenedor privado de Free Fire.")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.88))

                        VStack(alignment: .leading, spacing: 12) {
                            Text("1 · ELIGE LA OPCION")
                                .font(.caption.weight(.black))
                                .foregroundStyle(violet)
                            Picker("Efecto", selection: $selectedSlotName) {
                                Section("HEAD / NECK / BODY") {
                                    ForEach([DRTBundledPatchSlot.head, .neck, .chest, .drag], id: \.rawValue) { slot in
                                        Text(slot.rawValue).tag(slot.rawValue)
                                    }
                                }
                                Section("HOLOGRAMAS") {
                                    ForEach([DRTBundledPatchSlot.neblusa, .cuadros], id: \.rawValue) { slot in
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
        case .textures: return "archivo de textura .3105"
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


/// Puente mínimo: la interfaz visual se descarga desde el servicio privado.
private struct NexusRemoteWebView: UIViewRepresentable {
    let appID: String
    let url: URL
    let requestedPage: NexusHomePage?
    let onAction: (String, String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(appID: appID, host: url.host ?? "", onAction: onAction)
    }

    func makeUIView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "nexus")
        // Use the actual WKWebView viewport on both iPhone and iPad.
        // Keep the page's other viewport preferences intact.
        controller.addUserScript(WKUserScript(source: """
        (() => {
            if (!document.head) return;
            let meta = document.querySelector('meta[name="viewport"]');
            if (!meta) {
                meta = document.createElement('meta');
                meta.name = 'viewport';
                document.head.appendChild(meta);
            }
            document.querySelectorAll('[data-page="stats"]').forEach(button => button.remove());
            const preferences = (meta.content || '').split(',')
                .map(item => item.trim())
                .filter(item => item && !/^(width|initial-scale)\\s*=/i.test(item));
            const value = ['width=device-width', 'initial-scale=1', ...preferences].join(', ');
            if (meta.content !== value) meta.content = value;
        })();
        """, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        if Bundle.main.url(forResource: "NexusSectionsBackground", withExtension: "mp4") != nil {
            controller.addUserScript(WKUserScript(source: """
            document.documentElement.style.background = 'transparent';
            document.body.style.background = 'rgba(3, 8, 17, 0.55)';
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        let configuration = WKWebViewConfiguration()
        configuration.userContentController = controller
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData,
                                timeoutInterval: 30))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onAction = onAction
        context.coordinator.requestedPage = requestedPage
        context.coordinator.openRequestedPage(in: webView)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "nexus")
        webView.navigationDelegate = nil
        webView.stopLoading()
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        let appID: String
        let host: String
        var onAction: (String, String) -> Void
        var requestedPage: NexusHomePage?
        private var ready = false
        private var sentPage: NexusHomePage?

        init(appID: String, host: String, onAction: @escaping (String, String) -> Void) {
            self.appID = appID
            self.host = host
            self.onAction = onAction
        }

        func openRequestedPage(in webView: WKWebView) {
            guard ready, requestedPage != sentPage else { return }
            sentPage = requestedPage
            guard let page = requestedPage else { return }
            webView.evaluateJavaScript("document.querySelector('[data-page=\(page.rawValue)]')?.click()",
                                       completionHandler: nil)
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            ready = false
            sentPage = nil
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
                  ["login", "section", "toggle", "hologram", "texture", "stats", "textures", "save"].contains(action),
                  name.count <= 512 else { return }
            onAction(action, name)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            ready = true
            openRequestedPage(in: webView)
            // El catálogo se refresca antes de publicar URLs firmadas de imágenes.
            // Las URLs solo duran una hora y proceden del bucket privado 3105.
            DispatchQueue.global(qos: .utility).async { [weak webView] in
                try? DRTBundledPatchService.refreshRemoteCatalogNow()
                var images: [String: String] = [:]
                for slot in DRTBundledPatchSlot.allCases {
                    if let url = DRTPrivatePatchMetadata.imageURL(for: slot) {
                        images[slot.rawValue.lowercased()] = url.absoluteString
                    }
                }
                // Bundled visual fallbacks keep the UI illustrated when a slot has no private preview.
                let fallbackAssets: [String: String] = [
                    "bubbles": "GreggWarriorHologram",
                    "nexus_logo": "GreggWarriorHologram",
                    "holo_personaje": "GreggWarriorHologram",
                    "pablo": "GreggWarriorHologram",
                    "mencho": "GreggWarriorHologram",
                ]
                for (slot, assetName) in fallbackAssets where images[slot] == nil {
                    guard let image = UIImage(named: assetName),
                          let data = image.jpegData(compressionQuality: 0.82) else { continue }
                    images[slot] = "data:image/jpeg;base64,\(data.base64EncodedString())"
                }
                let background = DRTPrivatePatchMetadata.backgroundImageURL()?.absoluteString ?? ""
                guard let imageData = try? JSONSerialization.data(withJSONObject: images, options: [.sortedKeys]),
                      let imageJSON = String(data: imageData, encoding: .utf8),
                      let bgData = try? JSONSerialization.data(withJSONObject: background, options: [.fragmentsAllowed]),
                      let bgJSON = String(data: bgData, encoding: .utf8) else { return }
                DispatchQueue.main.async {
                    guard let webView else { return }
                    webView.evaluateJavaScript(
                        "window.NEXUS_PATCH_IMAGES = \(imageJSON); window.NEXUS_BACKGROUND_IMAGE = \(bgJSON); window.dispatchEvent(new Event('nexus-patch-images-ready'));",
                        completionHandler: nil
                    )
                }
            }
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


private enum NexusRemoteUIEndpoint {
    static func url(mode: String? = nil) -> URL {
        let protected = DRTObfuscatedEndpoints.patchAPIURL
        let debugKey = ["GREEG_3105_", "PATCH_API_URL"].joined()
        let configured = protected.isEmpty
            ? (Bundle.main.object(forInfoDictionaryKey: debugKey) as? String ?? "")
            : protected
        let base = configured.hasSuffix("/") ? String(configured.dropLast()) : configured
        let suffix = mode == "login" ? "/nexus-ui?mode=login" : "/nexus-ui"
        return URL(string: base + suffix) ?? URL(fileURLWithPath: "/")
    }
}


private struct DRTTextureOption: Identifiable {
    let slot: DRTBundledPatchSlot
    let title: String
    var id: String { slot.rawValue }
}

private struct DRTTextureOptionsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let activeSlots: Set<String>
    let isBusy: Bool
    let onSelect: (DRTBundledPatchSlot, String) -> Void
    private let options: [DRTTextureOption] = [
        DRTTextureOption(slot: .textureGoku, title: "Goku.3105"),
        DRTTextureOption(slot: .textureGordo, title: "Gordo.3105"),
        DRTTextureOption(slot: .textureZelikaGordo, title: "Zelika Gordo.3105"),
        DRTTextureOption(slot: .textureJavierMiller, title: "Javier Miller.3105"),
        DRTTextureOption(slot: .textureMaduroPreso2, title: "Maduro Preso-2.3105")
    ]

    private func textureOptionRow(_ option: DRTTextureOption, active: Bool) -> some View {
        Button {
            onSelect(option.slot, option.title)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(active ? Color.black : VMStoreTheme.gold)
                Text(option.title)
                    .font(.system(size: 15, weight: .black, design: .rounded))
                    .foregroundStyle(Color.white)
                Spacer()
                Text(active ? "SELECCIONADA" : "SELECCIONAR")
                    .font(.system(size: 10, weight: .black))
                    .foregroundStyle(active ? Color.black : VMStoreTheme.gold)
            }
            .padding(16)
            .background(
                active ? VMStoreTheme.gold : Color.black.opacity(0.8),
                in: RoundedRectangle(cornerRadius: 14)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(VMStoreTheme.gold.opacity(0.85), lineWidth: 1.2)
            )
            .overlay { NexusChristmasLights(shape: RoundedRectangle(cornerRadius: 14)) }
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(options.filter { DRTPrivatePatchMetadata.isEnabled($0.slot) }) { option in
                        textureOptionRow(option, active: activeSlots.contains(option.slot.rawValue))
                    }
                }
                .padding(18)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("TEXTURAS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { dismiss() }
                        .foregroundStyle(VMStoreTheme.gold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}


// Interfaz NEXUS local con puente limitado a acciones nativas autorizadas.
private struct NexusLocalInterface: UIViewRepresentable {
    let appID: String
    let onAction: (String, String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(appID: appID, onAction: onAction)
    }

    func makeUIView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "nexus")
        let configuration = WKWebViewConfiguration()
        configuration.userContentController = controller
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = context.coordinator
        if let url = Bundle.main.url(forResource: "NexusInterface", withExtension: "html") {
            context.coordinator.resourceURL = url
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            webView.loadHTMLString("<html><body style='background:#000;color:white'>NEXUS: recurso no disponible.</body></html>", baseURL: nil)
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "nexus")
        webView.navigationDelegate = nil
        webView.stopLoading()
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        let appID: String
        var onAction: (String, String) -> Void
        var resourceURL: URL?

        init(appID: String, onAction: @escaping (String, String) -> Void) {
            self.appID = appID
            self.onAction = onAction
        }

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.name == "nexus",
                  message.frameInfo.isMainFrame,
                  let body = message.body as? [String: Any],
                  body["app_id"] as? String == appID,
                  let action = body["action"] as? String,
                  let name = body["name"] as? String,
                  ["login", "section", "toggle", "hologram", "texture", "stats", "textures", "save"].contains(action),
                  name.count <= 512 else { return }
            onAction(action, name)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let target = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            if target.isFileURL || target.absoluteString == "about:blank" {
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
            }
        }
    }
}
