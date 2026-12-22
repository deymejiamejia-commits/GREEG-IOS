import SwiftUI
import Charts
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

    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke(Color.white.opacity(trigger > 0 ? 0.58 : 0), lineWidth: 1.2)
            .allowsHitTesting(false)
    }
}


private struct NexusFireBorder<S: Shape>: View {
    let shape: S
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private let colors: [Color] = [
        Color(red: 1.0, green: 0.12, blue: 0.015),
        Color(red: 1.0, green: 0.34, blue: 0.015),
        Color(red: 1.0, green: 0.72, blue: 0.08),
        Color(red: 0.72, green: 0.08, blue: 0.015)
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

private struct NexusFireEmbersOverlay3105: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0,
                                paused: reduceMotion || scenePhase != .active)) { timeline in
            Canvas { context, size in
                let time = timeline.date.timeIntervalSinceReferenceDate
                guard size.width > 0, size.height > 0 else { return }
                for index in 0..<52 {
                    let seed = Double(index)
                    let progress = (time * (0.035 + Double(index % 9) * 0.009) + seed * 0.137).truncatingRemainder(dividingBy: 1)
                    let x = CGFloat((index * 67 + 13) % 100) / 100 * size.width + CGFloat(sin(time * 1.2 + seed)) * 10
                    let y = size.height - CGFloat(progress) * (size.height + 24)
                    let radius = CGFloat(1 + index % 3)
                    let rect = CGRect(x: x, y: y, width: radius * 2, height: radius * 2)
                    context.fill(Path(ellipseIn: rect), with: .color(index.isMultiple(of: 3) ? .yellow.opacity(0.85) : .orange.opacity(0.75)))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct VMFixedCharacterPanel: View {
    private let glow = Color(red: 0.78, green: 0.80, blue: 0.84)
    var body: some View {
        VStack(spacing: 10) {
            Text("PERSONAJE 3D").font(.system(size: 14, weight: .black, design: .rounded))
                .foregroundStyle(.white).shadow(color: glow, radius: 12)
            VMCharacterModelView()
                .frame(maxWidth: .infinity)
                .frame(height: 370)
                // El visor SceneKit y la escena ya son transparentes.
                // No dibujar una tarjeta, relleno negro ni borde detrás del modelo.
                .background(Color.clear)
                .accessibilityLabel("Personaje 3D fijo sin fondo")
            Text("ROUK ORIGINAL · GLB 3D").font(.system(size: 10, weight: .heavy, design: .rounded))
                .tracking(0.65).foregroundStyle(.white).shadow(color: glow.opacity(0.85), radius: 8)
                .multilineTextAlignment(.center)
        }.padding(.horizontal, 12)
    }
}

    private enum VMStoreTheme {
    static let gold = Color(red: 0.24, green: 0.86, blue: 1.0)
    static let goldLight = Color.white
    static let purple = Color(red: 0.24, green: 0.86, blue: 1.0)
    static let dark = Color(red: 0.004, green: 0.012, blue: 0.020)
    static let goldGradient = LinearGradient(
        colors: [.white, gold, .white],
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

/// Login nativo: fondo local y formulario SwiftUI con la validación existente.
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
                loginBackdrop(width: width, height: height)

                ScrollView {
                    VStack(spacing: 0) {
                        Color.clear
                            .frame(height: keyFocused
                                   ? 20 : max(20, min(height * 0.47, height - 310)))
                            .accessibilityHidden(true)
                        loginPanel(width: width)
                        Spacer(minLength: 28)
                    }
                    .frame(minHeight: height, alignment: .top)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
            }
            .frame(width: width, height: height)
        }
        .background(.black)
        .ignoresSafeArea(.container)
        .preferredColorScheme(.dark)
    }

    private func loginBackdrop(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            Color.black
            if width / max(height, 1) > 0.64 {
                Image("ITunesLoginBackdrop")
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
                    .blur(radius: 22)
                    .overlay(Color.black.opacity(0.48))
                Image("ITunesLoginBackdrop")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: width, height: height)
            } else {
                Image("ITunesLoginBackdrop")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func loginPanel(width: CGFloat) -> some View {
        let panel = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let red = Color(red: 0.88, green: 0.11, blue: 0.15)

        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Capsule()
                    .fill(red)
                    .frame(width: 38, height: 3)
                    .shadow(color: red.opacity(0.75), radius: 7)
                    .accessibilityHidden(true)
                Text("ITUNES STORE EXTERNAL")
                    .font(.system(size: 25, weight: .heavy))
                    .tracking(-0.6)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .accessibilityAddTraits(.isHeader)
                Text("INGRESA TU KEY")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .tracking(1.8)
                    .foregroundStyle(.white.opacity(0.72))
            }

            HStack(spacing: 12) {
                Image(systemName: "key.horizontal")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(red)
                    .accessibilityHidden(true)
                TextField("Escribe o pega tu key", text: $key)
                    .font(.system(size: 16, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white)
                    .tint(red)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .submitLabel(.go)
                    .focused($keyFocused)
                    .onSubmit { submitKey() }
                    .accessibilityLabel("Ingresa tu KEY")
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 52)
            .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 13))
            .overlay {
                RoundedRectangle(cornerRadius: 13)
                    .strokeBorder(keyFocused ? red : .white.opacity(0.19), lineWidth: 1)
            }

            Button(action: submitKey) {
                HStack(spacing: 10) {
                    if busy {
                        ProgressView().tint(.white)
                        Text("VERIFICANDO…")
                    } else {
                        Text("ENTRAR")
                        Image(systemName: "arrow.right")
                            .accessibilityHidden(true)
                    }
                }
                .font(.system(size: 15, weight: .bold))
                .tracking(1.5)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(
                    LinearGradient(colors: [red, Color(red: 0.38, green: 0.035, blue: 0.065)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 13)
                )
                .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.24)))
                .opacity(canEnter || busy ? 1 : 0.55)
            }
            .buttonStyle(.plain)
            .disabled(!canEnter)
            .accessibilityLabel(busy ? "Verificando KEY" : "Entrar")

            if let errorMessage, !errorMessage.isEmpty {
                Text(errorMessage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color(red: 1, green: 0.63, blue: 0.64))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Error: " + errorMessage)
            }
        }
        .padding(22)
        .frame(width: max(1, min(width - 40, 440)))
        .background {
            panel.fill(.ultraThinMaterial)
                .overlay { panel.fill(Color.black.opacity(0.70)) }
        }
        .overlay {
            panel.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.32), red.opacity(0.36),
                                        .white.opacity(0.09)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: 1
            )
        }
        .shadow(color: .black.opacity(0.65), radius: 22, y: 12)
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
/// The premium layer: a graphite base instead of pure black, surfaces with a
/// top highlight and a gradient border, champagne for the primary action and
/// mint for what is active. Every screen uses these tokens so the app reads
/// as one piece.
private enum Premium {
    static let base = Color(red: 0.030, green: 0.038, blue: 0.058)
    static let surface = Color(red: 0.058, green: 0.070, blue: 0.098)
    static let surfaceHigh = Color(red: 0.090, green: 0.106, blue: 0.146)
    static let accent = Color(red: 0.36, green: 0.78, blue: 1.00)
    static let accentDeep = Color(red: 0.11, green: 0.33, blue: 0.62)
    static let gold = Color(red: 0.98, green: 0.83, blue: 0.56)
    static let goldDeep = Color(red: 0.66, green: 0.47, blue: 0.22)
    static let goldInk = Color(red: 0.11, green: 0.08, blue: 0.04)
    static let mint = Color(red: 0.30, green: 0.95, blue: 0.68)
    static let text = Color.white
    static let textDim = Color.white.opacity(0.60)
    static let textFaint = Color.white.opacity(0.38)
}

/// A card with a top highlight, a gradient border and a soft shadow.
private struct PremiumCard: ViewModifier {
    var corner: CGFloat = 18
    var accent: Color?

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    Premium.surface
                    LinearGradient(colors: [.white.opacity(0.07), .clear],
                                   startPoint: .top, endPoint: .center)
                }
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            }
            .overlay {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [
                        (accent ?? .white).opacity(accent == nil ? 0.24 : 0.72),
                        .white.opacity(0.05)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
    }
}

extension View {
    func premiumCard(corner: CGFloat = 18, accent: Color? = nil) -> some View {
        modifier(PremiumCard(corner: corner, accent: accent))
    }
}

private enum Neon {
    // Paleta fija de luz hielo: blanco intenso, azul eléctrico y negro profundo.
    static let red = Color(red: 0.24, green: 0.86, blue: 1.00)
    static let pink = Color(red: 0.24, green: 0.86, blue: 1.00)
    static let cyan = Color(red: 0.24, green: 0.86, blue: 1.00)
    static let blue = Color(red: 0.08, green: 0.30, blue: 0.42)
    static let green = Color(red: 0.24, green: 0.86, blue: 1.00)
    static let electricBlue = Color(red: 0.24, green: 0.86, blue: 1.00)
    static let gold = Color.white
    static let purple = Color(red: 0.24, green: 0.86, blue: 1.00)
    static let ink = Color(red: 0.004, green: 0.012, blue: 0.020)
    static let panel = Color(red: 0.008, green: 0.025, blue: 0.038)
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
    private static let packageKeyService = "com.itunesstore.3105.package-key"
    private static let packageKeyAccount = "aes-256-gcm-v1"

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

    @discardableResult static func save(_ key: String, expiresAt: String?, packageKey: String?) -> Bool {
        if let expiry = parseExpiration(expiresAt), expiry <= Date() { return false }
        guard let packageKey, let decoded = Data(base64Encoded: packageKey), decoded.count == 32 else { return false }
        remove()
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrAccount as String: account,
                                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                                kSecValueData as String: Data(key.utf8)]
        let status = SecItemAdd(q as CFDictionary, nil)
        if status == errSecSuccess {
            guard savePackageKey(packageKey) else { remove(); return false }
            markValidated(expiresAt: expiresAt)
            return true
        }
        return false
    }

    @discardableResult static func savePackageKey(_ encoded: String?) -> Bool {
        guard let encoded, let bytes = Data(base64Encoded: encoded), bytes.count == 32 else { return false }
        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: packageKeyService,
            kSecAttrAccount as String: packageKeyAccount
        ]
        SecItemDelete(deleteQuery as CFDictionary)
        var insert = deleteQuery
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        insert[kSecValueData as String] = bytes
        return SecItemAdd(insert as CFDictionary, nil) == errSecSuccess
    }

    static func loadPackageKey() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: packageKeyService,
            kSecAttrAccount as String: packageKeyAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var value: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data, data.count == 32 else { return nil }
        return data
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
        let packageQuery: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                           kSecAttrService as String: packageKeyService,
                                           kSecAttrAccount as String: packageKeyAccount]
        SecItemDelete(packageQuery as CFDictionary)
        GREEGProtectedPatchDelivery.purgeLegacyPackageCache()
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
    let package_key: String?
    let package_key_version: Int?
}
private enum AccessAPI {
    enum ValidationError: Error { case licenseDenied }

    private static func request(_ key: String, activating: Bool) async throws -> KeyResponse {
        let normalizedKey = key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard normalizedKey.range(
            of: #"^ITUNES STORE EXTERNAL TMVM [ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{10}$"#,
            options: .regularExpression
        ) != nil else { throw ValidationError.licenseDenied }
        // El Release build inyecta la URL validada y ofuscada en este símbolo.
        // No leer Info.plist: minimize_release_surface.py elimina esa clave del IPA.
        let configured = DRTObfuscatedEndpoints.licenseValidationURL
        let endpoint = activating ? configured : configured.replacingOccurrences(
            of: "/activate", with: "/validate"
        )
        guard let url = URL(string: endpoint), url.scheme == "https",
              url.host == "itunes-store-keys-bot.onrender.com" else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "key": normalizedKey,
            "device_id": DeviceIdentityStore.identifier(),
            "app_id": "3105"
        ])
        let pinningDelegate = DRTServerTrustPinningDelegate(expectedHost: url.host!)
        let session = URLSession(configuration: .ephemeral, delegate: pinningDelegate, delegateQueue: nil)
        let (data, response) = try await session.data(for: request)
        session.finishTasksAndInvalidate()
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 401 || http.statusCode == 403 { throw ValidationError.licenseDenied }
        guard http.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(KeyResponse.self, from: data)
    }

    static func activate(_ key: String) async throws -> KeyResponse {
        try await request(key, activating: true)
    }

    static func validate(_ key: String) async throws -> KeyResponse {
        try await request(key, activating: false)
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
                DRTExternalLogin(onAccepted: { key, expiresAt, packageKey in
                    guard AccessKeyStore.save(key, expiresAt: expiresAt, packageKey: packageKey) else { return false }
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
            guard AccessKeyStore.savePackageKey(response.package_key) else { logout(); return }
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
            // Fallo transitorio: conservar la key y Mostrar siempre el shell nativo.
            // El backend/catálogo sigue cerrado hasta validar positivamente con el servidor.
            // La revalidación periódica volverá a comprobar la licencia; 401/403 sí revocan.
            authorizedKey = key
            notifyAuthorized()
            try? DRTBundledPatchService.refreshRemoteCatalogNow()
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
                guard AccessKeyStore.savePackageKey(response.package_key) else { logout(); return }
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
    case home, status, holograms, info

    var title: String {
        switch self {
        case .home: return "INICIO"
        case .status: return "ESTADISTICAS"
        case .holograms: return "HOLOGRAMAS"
        case .info: return "INFO"
        }
    }

    var icon: String {
        switch self {
        case .home: return "scope"
        case .status: return "chart.bar"
        case .holograms: return "cube"
        case .info: return "info.circle.fill"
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
                // Do not download EVERY private .3105 package when the catalog
                // refreshes. Each selected slot is prefetched individually.
                // Las nueve ilustraciones son recursos locales; no precargar imágenes remotas.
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
        // The Info page is local: the version catalogue travels with the
        // binary, so it is available whatever the server publishes.
        let withInfo = order.contains(.info) ? order : order + [.info]
        let visible = withInfo.filter { $0 == .home || $0 == .info || pageEnabled($0.rawValue) }
        return visible.contains(.home) ? visible : [.home]
    }

    var remoteOptions: [NexusRemoteOption] {
        catalogEntries.compactMap { key, entry in
            guard let category = entry.category,
                  ["control", "hologram"].contains(category),
                  entry.enabled != false, entry.deleted != true,
                  let title = entry.displayName, !title.isEmpty else { return nil }
            // Los destinos de los hologramas viajan dentro del paquete privado cifrado.
            // Los controles remotos requieren target_path del catálogo.
            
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
                artwork($0.id) != nil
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
           let url = URL(string: asset.url ?? ""), url.scheme == "https" { return url }
        if let url = URL(string: key), url.scheme == "https", url.host != nil { return url }
        return nil
    }

    var remoteBackgroundIsVideo: Bool {
        guard let key = manifest?.backgroundURL else { return false }
        return remoteAssets[key]?.category == "video"
    }

    // El personaje 3D nunca se toma del catálogo/manifest. Solo se muestra
    // el Golden Sakura base o el GLB vestido que devuelve el generador Free Fire.
    var remoteModel3DURL: URL? {
        generatedModelURL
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
        // Las imágenes viven como assets separados en nexus-hack-private.
        // Cada paquete .3105 declara preview_asset_key; resolver esa relación
        // aunque el manifiesto visual no tenga una entrada artwork para el holo.
        if id.hasPrefix("holo_") {
            let suffix = String(id.dropFirst("holo_".count))
            if let preview = remoteAssets["holo_image_" + suffix],
               ["image", "texture_image"].contains(preview.category),
               let url = URL(string: preview.url ?? ""),
               url.scheme?.lowercased() == "https", url.host != nil {
                return url
            }
        }
        let previewSlot: String
        if id.hasPrefix("holo_image_") {
            previewSlot = "holo_" + String(id.dropFirst("holo_image_".count))
        } else {
            previewSlot = id
        }
        if let entryURL = catalogEntries[previewSlot]?.imageURL,
           let url = URL(string: entryURL),
           url.scheme?.lowercased() == "https", url.host != nil {
            return url
        }
        if let imageAsset = remoteAssets[id],
           ["image", "texture_image"].contains(imageAsset.category),
           let url = URL(string: imageAsset.url ?? ""),
           url.scheme?.lowercased() == "https", url.host != nil {
            return url
        }
        let configured = manifest?.artwork[id]
        if let configured, let remote = URL(string: configured),
           remote.scheme?.lowercased() == "https", remote.host != nil {
            return remote
        }
        if let configured, let asset = remoteAssets[configured],
           asset.category == "image",
           let url = URL(string: asset.url ?? ""), url.scheme == "https", url.host != nil {
            return url
        }
        if let raw = catalogEntries[id]?.imageURL, let url = URL(string: raw),
           url.scheme?.lowercased() == "https", url.host != nil {
            return url
        }
        if let configured, let asset = remoteAssets[configured],
           asset.category == "image",
           let remote = URL(string: asset.url ?? ""), remote.scheme == "https" {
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
        let identity = url.absoluteString
        let digest = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
        let directory = caches.appendingPathComponent("NexusArtwork-v2", isDirectory: true)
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
    let urls: [URL]
    let content: (Image?, Bool) -> Content
    @State private var completedURLs: [URL] = []
    @State private var artwork: UIImage?


    init(url: URL?, @ViewBuilder content: @escaping (Image?) -> Content) {
        self.urls = url.map { [$0] } ?? []
        self.content = { image, _ in content(image) }
    }

    init(urls: [URL], @ViewBuilder content: @escaping (Image?, Bool) -> Content) {
        self.urls = urls
        self.content = content
    }

    var body: some View {
        let settled = completedURLs == urls
        content(settled ? artwork.map { Image(uiImage: $0) } : nil, !settled && !urls.isEmpty)
            .task(id: urls) {
                guard !urls.isEmpty else {
                    completedURLs = []
                    artwork = nil
                    return
                }
                for url in urls {
                    guard !Task.isCancelled else { return }
                    if let cached = nexusRemoteArtworkCache.object(forKey: url as NSURL) {
                        completedURLs = urls
                        artwork = cached
                        return
                    }
                    if let cached = NexusArtworkDiskCache.image(for: url) {
                        nexusRemoteArtworkCache.setObject(cached, forKey: url as NSURL)
                        completedURLs = urls
                        artwork = cached
                        return
                    }
                    var request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 8)
                    request.setValue("image/*, */*;q=0.8", forHTTPHeaderField: "Accept")
                    // Do not force no-cache: these private signed previews are immutable
                    // for a catalog revision and should be reused from URLCache.
                    for attempt in 0..<(urls.count > 1 ? 1 : 2) {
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
                                completedURLs = urls
                                artwork = image
                                return
                            }
                            NSLog("NEXUS artwork: HTTP %d mime=%@ bytes=%ld url=%@",
                                  status, response.mimeType ?? "nil", data.count, url.host ?? "unknown")
                        } catch {
                            NSLog("NEXUS artwork download failed: %@", String((error as NSError).code))
                        }
                        request.cachePolicy = .reloadIgnoringLocalCacheData
                        if attempt == 0 && urls.count == 1 { try? await Task.sleep(for: .milliseconds(350)) }
                    }
                }
                guard !Task.isCancelled else { return }
                completedURLs = urls
                artwork = nil
            }
    }
}

// Recursos visuales locales de ITUNES STORE. No realizan solicitudes de red.
private enum ITunesBundledArtwork {
    static func hologram(_ id: String) -> String? {
        switch id {
        case "holo_calavera": return "ITunesHoloCalavera"
        case "holo_fuego": return "ITunesHoloFuego"
        case "holo_hallowen": return "ITunesHoloHallowen"
        case "holo_sangre": return "ITunesHoloSangre"
        case "holo_neblusa": return "ITunesHoloNeblusa"
        case "holo_tocino": return "ITunesHoloTocino"
        case "holo_relieve": return "ITunesHoloRelieve"
        case "holo_electrico": return "ITunesHoloElectrico"
        case "holo_marihuana": return "ITunesHoloMarihuana"
        case "holo_fantasmas": return "ITunesHoloFantasmas"
        case "holo_plasmatic": return "ITunesHoloPlasmatic"
        case "holo_verde": return "ITunesHoloVerde"
        default: return nil
        }
    }
}

private struct NexusEditorialBackground: View {
    let slot: String
    let fallback: String?

    var body: some View {
        let name: String? = slot == "login" ? "ITunesLoginBackdrop" : fallback
        Group {
            if let name {
                Image(name).resizable().interpolation(.high).antialiased(true).scaledToFill()
            } else {
                Color.clear
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct DRTExternalLogin: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var appearance = NexusInterfaceAppearance.shared
    let onAccepted: (String, String?, String?) -> Bool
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
            let result = try await AccessAPI.activate(cleaned)
            if result.valid {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    granted = true
                    message = "" // Solo anuncio de voz; no se muestra texto bajo ENTER.
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                announcer.announce("ITUNES STORE, acceso autorizado")
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                if !onAccepted(cleaned, result.expires_at, result.package_key) {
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
            // No conceder acceso sin confirmación del bot ITUNES STORE.
            granted = false
            message = "No se pudo verificar la KEY con el bot ITUNES STORE. Inténtalo cuando haya conexión."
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
    case original
    var id: String { rawValue }
    var title: String { "ORIGINAL" }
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
        // SceneKit puede conservar el fondo opaco de su backing layer aunque
        // SwiftUI y scene.background sean transparentes. Hacer transparente
        // también la capa UIKit evita el rectángulo negro del área del visor.
        view.backgroundColor = .clear
        view.isOpaque = false
        view.layer.isOpaque = false
        view.layer.backgroundColor = UIColor.clear.cgColor
        view.layer.masksToBounds = false
        view.clipsToBounds = false
        view.allowsCameraControl = false
        view.isUserInteractionEnabled = false
        view.autoenablesDefaultLighting = false
        view.antialiasingMode = .multisampling4X
        view.contentScaleFactor = view.traitCollection.displayScale
        view.preferredFramesPerSecond = 60
        view.rendersContinuously = false

        let scene = SCNScene()
        scene.background.contents = UIColor.clear
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 37
        camera.camera?.wantsHDR = true
        camera.camera?.bloomIntensity = 1.25
        camera.camera?.bloomThreshold = 0.58
        camera.camera?.bloomBlurRadius = 9.0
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

        let cyanRim = SCNNode()
        cyanRim.light = SCNLight()
        cyanRim.light?.type = .omni
        cyanRim.light?.intensity = 420
        cyanRim.light?.color = UIColor.cyan
        cyanRim.position = SCNVector3(-2.8, 1.4, -2.2)
        scene.rootNode.addChildNode(cyanRim)

        let magentaRim = SCNNode()
        magentaRim.light = SCNLight()
        magentaRim.light?.type = .omni
        magentaRim.light?.intensity = 320
        magentaRim.light?.color = UIColor.magenta
        magentaRim.position = SCNVector3(2.6, 0.9, -2.0)
        scene.rootNode.addChildNode(magentaRim)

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
            remoteModelURL: nil,
            remoteAssets: [:],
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
            remoteModelURL: nil,
            remoteAssets: [:],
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


// Presentación de estadísticas: reutiliza el visor local de INICIO.
// No realiza peticiones ni modifica datos del perfil o del dispositivo.
private struct NexusCareerModeButton3105: View {
    let title: String
    let selected: Bool
    let tint: Color
    let action: () -> Void

    private var textColor: Color {
        selected ? Color.white : Color.white.opacity(0.6)
    }

    private var fillColor: Color {
        selected ? Color(red: 0.12, green: 0.16, blue: 0.19) : Color.clear
    }

    private var borderColor: Color {
        selected ? tint.opacity(0.38) : Color.clear
    }

    private var label: some View {
        let shape = RoundedRectangle(cornerRadius: 7)
        return Text(title)
            .font(Font.system(size: 12, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundColor(textColor)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background {
                shape.fill(fillColor)
            }
            .overlay {
                shape.strokeBorder(borderColor, lineWidth: 1)
            }
    }

    var body: some View {
        Button(action: action) {
            label
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : [])
    }
}

/// Headline numbers of the selected mode. This is the row that carries the
/// premium look: four big figures, gradient numerals and tabular digits.
private struct NexusCareerHero3105: View {
    private struct Tile: Identifiable {
        let id: String
        let caption: String
        let symbol: String
        let value: String
    }

    let metrics: [(String, String)]
    let tint: Color

    private var tiles: [Tile] {
        let wanted: [(String, String, String)] = [
            ("ELIMINACIONES", "BALAS", "scope"),
            ("K/D", "RATIO K/D", "chart.line.uptrend.xyaxis"),
            ("VICTORIAS %", "VICTORIAS", "chart.pie"),
            ("DAÑO POR PARTIDA", "DAÑO MEDIO", "bolt"),
        ]
        return wanted.compactMap { key, caption, symbol in
            guard let value = metrics.first(where: { $0.0.uppercased() == key })?.1,
                  !value.isEmpty else { return nil }
            return Tile(id: key, caption: caption, symbol: symbol, value: value)
        }
    }

    var body: some View {
        if !tiles.isEmpty {
            HStack(spacing: 8) {
                ForEach(tiles) { tile in
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 4) {
                            Image(systemName: tile.symbol)
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(tint)
                            Text(tile.caption)
                                .font(.system(size: 7, weight: .heavy))
                                .tracking(0.9)
                                .foregroundStyle(.white.opacity(0.5))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        Text(tile.value)
                            .font(.system(size: 19, weight: .black, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(LinearGradient(
                                colors: [.white, tint.opacity(0.88)],
                                startPoint: .top, endPoint: .bottom))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 11)
                    .background(
                        LinearGradient(
                            colors: [Color.white.opacity(0.085), Color.white.opacity(0.022)],
                            startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .strokeBorder(
                                LinearGradient(colors: [tint.opacity(0.34), .white.opacity(0.07)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                lineWidth: 1))
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(tile.caption + ": " + tile.value)
                }
            }
        }
    }
}

/// One metric compared across the available modes. Gives the panel a shape
/// instead of a plain list of numbers.
private struct NexusCareerModeCompare3105: View {
    struct Entry: Identifiable {
        let id: String
        let mode: String
        let value: Double
        let text: String
    }

    let entries: [Entry]
    let tint: Color

    private var peak: Double {
        max(entries.map { $0.value }.max() ?? 0, 1)
    }

    var body: some View {
        if entries.count > 1 {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(tint)
                    Text("COMPARATIVA POR MODO")
                        .font(.system(size: 9, weight: .heavy))
                        .tracking(1.2)
                        .foregroundStyle(.white.opacity(0.52))
                }
                ForEach(entries) { entry in
                    HStack(spacing: 10) {
                        Text(entry.mode)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white.opacity(0.82))
                            .frame(width: 58, alignment: .leading)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.white.opacity(0.06))
                                Capsule()
                                    .fill(LinearGradient(
                                        colors: [tint, tint.opacity(0.38)],
                                        startPoint: .leading, endPoint: .trailing))
                                    .frame(width: max(3, geo.size.width * (entry.value / peak)))
                            }
                        }
                        .frame(height: 8)
                        Text(entry.text)
                            .font(.system(size: 11, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .frame(width: 52, alignment: .trailing)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(entry.mode + ": " + entry.text)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(Color.white.opacity(0.03),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        }
    }
}

private struct NexusCareerHologram3105: View {
    private struct Metric: Identifiable {
        let id: Int
        let key: String
        // The provider labels arrive in mixed case ("Partidas"), the panel
        // works with uppercase keys. Matching has to ignore the case.
        let lookupKey: String
        let label: String
        let value: String
        let symbol: String
    }

    let metrics: [(String, String)]
    let mode: String
    let tint: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false
    @State private var modelReady = false
    @State private var rotation = 0.0
    @GestureState private var dragOffset = 0.0
    @State private var focused: Metric?
    @State private var showChart = false

    private let primaryKeys = ["PARTIDAS", "VICTORIAS", "ELIMINACIONES", "K/D",
                               "DAÑO POR PARTIDA", "ELIMINACIONES DE CABEZA %",
                               "VICTORIAS %", "MUERTES"]

    private func metricInfo(_ key: String) -> (String, String) {
        switch key.uppercased() {
        case "PARTIDAS": return ("PARTIDAS", "gamecontroller")
        case "VICTORIAS": return ("VICTORIAS", "trophy")
        case "ELIMINACIONES": return ("ELIMINACIONES", "scope")
        case "K/D": return ("RATIO K/D", "chart.line.uptrend.xyaxis")
        case "DAÑO POR PARTIDA": return ("DAÑO MEDIO", "bolt")
        case "ELIMINACIONES DE CABEZA %": return ("PRECISIÓN A LA CABEZA", "target")
        case "VICTORIAS %": return ("TASA DE VICTORIA", "chart.pie")
        case "MUERTES": return ("MUERTES", "heart.slash")
        case "DAÑO TOTAL": return ("DAÑO TOTAL", "waveform.path")
        case "ELIMINACIONES DE CABEZA": return ("BAJAS DE CABEZA", "scope")
        default: return (key, "chart.bar")
        }
    }

    private var items: [Metric] {
        metrics.enumerated().map { index, item in
            let info = metricInfo(item.0)
            return Metric(id: index, key: item.0, lookupKey: item.0.uppercased(),
                          label: info.0, value: item.1, symbol: info.1)
        }
    }

    private var primary: [Metric] {
        primaryKeys.compactMap { key in items.first { $0.lookupKey == key } }
    }

    private var extra: [Metric] {
        items.filter { item in !primary.contains { $0.id == item.id } }
    }

    private var chartValues: [(label: String, value: Double)] {
        ["PARTIDAS", "VICTORIAS", "ELIMINACIONES"].compactMap { key in
            guard let raw = items.first(where: { $0.lookupKey == key })?.value,
                  let value = Double(raw.replacingOccurrences(of: ",", with: "")
                      .replacingOccurrences(of: " ", with: "")),
                  value.isFinite, value >= 0 else { return nil }
            return (key, value)
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let cardWidth = max(74, w * 0.30)
                ZStack {
                    RoundedRectangle(cornerRadius: 20)
                        .fill(LinearGradient(colors: [Color(red: 0.025, green: 0.055, blue: 0.082),
                                                     Color(red: 0.009, green: 0.019, blue: 0.035)],
                                             startPoint: .top, endPoint: .bottom))
                    RadialGradient(colors: [tint.opacity(0.20), tint.opacity(0.045), .clear],
                                   center: .init(x: 0.5, y: 0.59),
                                   startRadius: 3, endRadius: h * 0.64)
                        .allowsHitTesting(false)
                    projectionTable
                        .scaleEffect(revealed ? 1 : 0.72, anchor: .bottom)
                        .opacity(revealed ? 1 : 0)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.20), value: revealed)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)

                    ZStack {
                        if !modelReady {
                            Image(systemName: "person.crop.rectangle")
                                .font(.system(size: 38, weight: .ultraLight))
                                .foregroundStyle(tint.opacity(0.45))
                        }
                        VMCharacterModelView(rotation: rotation + dragOffset) {
                            modelReady = true
                        }
                    }
                    .frame(width: w * 0.59, height: h * 0.88)
                    .position(x: w * 0.5, y: h * 0.445)
                    .offset(y: revealed ? 0 : 10)
                    .opacity(revealed ? 1 : 0)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: revealed)
                    .allowsHitTesting(false)
                    .accessibilityLabel("Personaje 3D de Inicio")

                    Color.clear
                        .contentShape(Rectangle())
                        .frame(width: w * 0.39, height: h * 0.76)
                        .position(x: w * 0.5, y: h * 0.43)
                        .gesture(DragGesture(minimumDistance: 8)
                            .updating($dragOffset) { value, angle, _ in
                                angle = Double(value.translation.width) * 0.012
                            }
                            .onEnded { value in
                                rotation = (rotation + Double(value.translation.width) * 0.012)
                                    .truncatingRemainder(dividingBy: 2 * .pi)
                            })
                        .accessibilityHidden(true)

                    HStack(alignment: .top, spacing: 0) {
                        column(Array(primary.prefix(4)), side: -1)
                            .frame(width: cardWidth)
                        Spacer(minLength: 0)
                        column(Array(primary.dropFirst(4)), side: 1)
                            .frame(width: cardWidth)
                    }
                    .padding(.horizontal, 8)
                    .padding(.top, 25)
                    .frame(maxHeight: .infinity, alignment: .top)
                }
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(tint.opacity(0.30), lineWidth: 1))
            }
            .frame(height: 456)

            HStack {
                Image(systemName: "arrow.left.and.right")
                Text("Desliza para girar el personaje")
                Spacer(minLength: 0)
                Button {
                    rotation = 0
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Restablecer giro del personaje")
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(tint.opacity(0.85))
            .padding(.horizontal, 5)

            if !extra.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(extra) { metric in
                        metricCard(metric, compact: false)
                    }
                }
            }

            if chartValues.count > 1 {
                DisclosureGroup("VOLUMEN DE PARTIDAS", isExpanded: $showChart) {
                    Chart(chartValues, id: \.label) { item in
                        BarMark(x: .value("Métrica", item.label),
                                y: .value("Total", item.value))
                            .foregroundStyle(tint.gradient)
                            .cornerRadius(4)
                    }
                    .chartXAxis {
                        AxisMarks { value in
                            AxisValueLabel {
                                if let label = value.as(String.self) {
                                    Text(label == "ELIMINACIONES" ? "BAJAS" : label)
                                        .font(.system(size: 9))
                                }
                            }
                        }
                    }
                    .chartLegend(.hidden)
                    .frame(height: 150)
                    .padding(.top, 10)
                }
                .font(.system(size: 11, weight: .bold))
                .tint(tint)
                .padding(12)
                .background(tint.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .onAppear { revealed = true }
        .sheet(item: $focused) { metric in
            VStack(spacing: 14) {
                Image(systemName: metric.symbol)
                    .font(.system(size: 35, weight: .light))
                    .foregroundStyle(tint)
                Text(metric.label).font(.headline.weight(.heavy))
                Text(metric.value)
                    .font(.system(size: 44, weight: .semibold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.45)
                    .lineLimit(1)
                    .foregroundStyle(tint)
                if !mode.isEmpty {
                    Text(mode).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                Button("Cerrar") { focused = nil }
                    .buttonStyle(.borderedProminent)
                    .tint(tint.opacity(0.8))
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .presentationDetents([.medium])
            .preferredColorScheme(.dark)
        }
    }

    private func column(_ metrics: [Metric], side: CGFloat) -> some View {
        VStack(spacing: 13) {
            ForEach(Array(metrics.enumerated()), id: \.element.id) { index, metric in
                projectedCard(metric, index: index, side: side)
            }
        }
        .padding(.top, side > 0 ? 24 : 8)
    }

    private func projectedCard(_ metric: Metric, index: Int, side: CGFloat) -> some View {
        let near = index.isMultiple(of: 2)
        let angle = reduceMotion ? 0 : Double(side) * (near ? -13 : -8)
        let shift = side * (near ? 1 : -1)
        let entrance = revealed ? shift : shift + side * 7
        let animation = Animation.easeOut(duration: 0.18).delay(Double(index) * 0.025)
        return metricCard(metric, compact: true)
            .frame(height: 76)
            .scaleEffect(near ? 1 : 0.98)
            .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.30)
            .offset(x: entrance)
            .opacity(revealed ? 1 : 0)
            .animation(reduceMotion ? nil : animation, value: revealed)
    }

    private func metricCard(_ metric: Metric, compact: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return Button {
            focused = metric
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 3) {
                    Image(systemName: metric.symbol)
                        .font(.system(size: compact ? 8 : 12, weight: .medium))
                        .foregroundStyle(tint.opacity(0.82))
                        .accessibilityHidden(true)
                    Text(metric.label)
                        .font(.system(size: compact ? 9 : 11, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.73))
                        .lineLimit(2)
                        .minimumScaleFactor(0.78)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                Text(metric.value)
                    .font(.system(size: compact ? 20 : 24, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: metric.value)
            }
            .padding(compact ? 8 : 12)
            .frame(maxWidth: .infinity, minHeight: compact ? 76 : 80, alignment: .leading)
            .background(LinearGradient(colors: [Color(red: 0.055, green: 0.12, blue: 0.17),
                                                 Color(red: 0.018, green: 0.047, blue: 0.077)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: shape)
            .overlay(shape.strokeBorder(LinearGradient(colors: [tint.opacity(0.75), tint.opacity(0.12), tint.opacity(0.42)],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
            .overlay(alignment: .bottomLeading) {
                Capsule().fill(tint.opacity(0.75))
                    .frame(width: 16, height: 2)
                    .padding(.leading, 8)
                    .padding(.bottom, 3)
                    .accessibilityHidden(true)
            }
            .shadow(color: Color.black.opacity(0.45), radius: 6, y: 4)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(metric.label)
        .accessibilityValue(metric.value)
        .accessibilityHint("Muestra el detalle de esta estadística")
    }

    private var projectionTable: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: w * x, y: h * y)
            }
            func polygon(_ points: [CGPoint]) -> Path {
                var path = Path()
                guard let first = points.first else { return path }
                path.move(to: first)
                for p in points.dropFirst() { path.addLine(to: p) }
                path.closeSubpath()
                return path
            }
            // Perspectiva de suelo holográfico: el horizonte se estrecha al fondo.
            let floor = polygon([point(0.26, 0.67), point(0.74, 0.67),
                                 point(1.0, 0.99), point(0.0, 0.99)])
            context.fill(floor, with: .color(Color(red: 0.045, green: 0.065, blue: 0.083)))
            context.stroke(floor, with: .color(tint.opacity(0.30)), lineWidth: 1)

            var grid = Path()
            for index in 0...12 {
                let t = CGFloat(index) / 12
                grid.move(to: point(0.26 + 0.48 * t, 0.67))
                grid.addLine(to: point(t, 0.99))
            }
            for index in 1..<10 {
                let t = CGFloat(index) / 10
                let depth = t * t
                grid.move(to: point(0.26 * (1 - depth), 0.67 + 0.32 * depth))
                grid.addLine(to: point(0.74 + 0.26 * depth, 0.67 + 0.32 * depth))
            }
            context.stroke(grid, with: .color(tint.opacity(0.25)), lineWidth: 0.7)

            // Conexiones tenues detrás del avatar; no interceptan toques.
            for side in [-1, 1] {
                let count = side < 0 ? min(primary.count, 4) : max(0, primary.count - 4)
                for index in 0..<count {
                    let y = (25 + (side < 0 ? 8.0 : 24.0) + 38 + CGFloat(index) * 89) / max(h, 1)
                    let x: CGFloat = side < 0 ? 0.31 : 0.69
                    let elbow: CGFloat = side < 0 ? 0.38 : 0.62
                    let anchor: CGFloat = side < 0 ? 0.44 : 0.56
                    var connection = Path()
                    connection.move(to: point(x, y))
                    connection.addLine(to: point(elbow, y))
                    connection.addLine(to: point(anchor, 0.40 + CGFloat(index) * 0.07))
                    context.stroke(connection, with: .color(tint.opacity(0.28)), lineWidth: 0.9)
                }
            }

            // Base de proyección mate, con una única línea luminosa.
            let base = Path(ellipseIn: CGRect(x: w * 0.28, y: h * 0.745,
                                             width: w * 0.44, height: h * 0.105))
            context.fill(base, with: .color(Color(red: 0.08, green: 0.105, blue: 0.135)))
            context.stroke(base, with: .color(Color.white.opacity(0.19)), lineWidth: 1)

            for index in 0..<4 {
                let fraction = CGFloat(index)
                let radiusX = w * (0.105 + fraction * 0.042)
                let radiusY = h * (0.016 + fraction * 0.009)
                let ring = Path(ellipseIn: CGRect(x: w * 0.5 - radiusX,
                                                   y: h * 0.79 - radiusY,
                                                   width: radiusX * 2, height: radiusY * 2))
                context.stroke(ring, with: .color(tint.opacity(0.57 - Double(index) * 0.12)),
                               style: StrokeStyle(lineWidth: index == 0 ? 2 : 1.0,
                                                  dash: index == 3 ? [4, 4] : []))
            }
            var light = Path()
            light.move(to: point(0.30, 0.99))
            light.addLine(to: point(0.70, 0.99))
            context.stroke(light, with: .color(tint.opacity(0.35)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
        }
    }
}

private enum NexusHomePage: String { case holograms, status, info }
private struct NexusFreeFireProfile {
    let uid: String
    let avatarID: String?
    let clothes: [String]?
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
    let dimming: Double
    var videoOnly: Bool = false

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.055, green: 0.058, blue: 0.064),
                        Color(red: 0.025, green: 0.027, blue: 0.031),
                        Color.black
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [Color.white.opacity(0.075), .clear],
                    center: .init(x: 0.50, y: 0.34),
                    startRadius: 8,
                    endRadius: max(geometry.size.width, geometry.size.height) * 0.72
                )
                Color.black.opacity(min(0.72, max(0, dimming)))
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
private struct NexusEquippedCharacterView: UIViewRepresentable {
    let baseURL: URL
    let uid: String
    let clothes: [String]

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.underPageBackgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { return }
        components.queryItems = [URLQueryItem(name: "v", value: "30"),
                                 URLQueryItem(name: "uid", value: uid),
                                 URLQueryItem(name: "clothes", value: clothes.joined(separator: ",")),
                                 URLQueryItem(name: "embed", value: "1")]
        guard let url = components.url, webView.url != url else { return }
        webView.load(URLRequest(url: url))
    }
}

private struct NexusNativeHome: View {
    @ObservedObject private var appearance = NexusInterfaceAppearance.shared
    @ObservedObject private var progress = PatchProgress.shared
    @Environment(\.scenePhase) private var scenePhase
    let selection: DRTBundledPatchSlot?
    let profile: NexusFreeFireProfile?
    let openPage: (NexusHomePage) -> Void
    let selectTarget: (String) -> Void
    let activeSlot: DRTBundledPatchSlot?
    let activeHologramSlot: DRTBundledPatchSlot?
    let canActivate: Bool
    let activateSelection: () -> Void
    let deactivateSelection: () -> Void
    let isWorking: Bool
    let editProfileID: () -> Void
    @State private var characterLoaded = false
    @State private var ambientPulse = false
    @State private var introVisible = false
    @State private var expandedMarker: String?
    @State private var antennaPreview: String?

    @State private var rotation = 0.0
    @GestureState private var dragOffset = 0.0

    private let blue = Color(red: 0.78, green: 0.80, blue: 0.84)
    private let panel = Color(red: 0.075, green: 0.078, blue: 0.084)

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
                VStack(spacing: 14) {
                    header
                        .offset(y: introVisible ? 0 : -12)
                        .opacity(introVisible ? 1 : 0)
                    characterStage
                        .frame(height: min(620, max(360, min(viewport.size.height - 200,
                                                               (viewport.size.width - 24) * 1.34))))
                        .scaleEffect(introVisible ? 1 : 0.96)
                        .opacity(introVisible ? 1 : 0)
                    if activeSlot != nil || activeHologramSlot != nil {
                        activeCombinationCard
                    }
                    homeActionDock
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            homeTabDock
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
                .background(.ultraThinMaterial)
        }
        .background {
            LinearGradient(colors: [Color(red: 0.035, green: 0.065, blue: 0.12), .black, Color(red: 0.012, green: 0.025, blue: 0.055)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
        }
        .onAppear {
            withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .easeOut(duration: 0.20)) {
                introVisible = true
            }
            if !UIAccessibility.isReduceMotionEnabled {
                ambientPulse = true
            }
        }
        .task {
            while !Task.isCancelled {
                if scenePhase == .active { await appearance.refresh() }
                do { try await Task.sleep(for: .seconds(30)) }
                catch { break }
            }
        }
    }

    private var homeActionDock: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LinearGradient(colors: [
                            Color(red: 0.20, green: 0.68, blue: 1.0).opacity(0.30),
                            Color(red: 0.08, green: 0.20, blue: 0.34).opacity(0.55)
                        ], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color(red: 0.58, green: 0.84, blue: 1.0))
                }
                .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text("PANEL DE CONTROL")
                        .font(.custom("AvenirNext-DemiBold", size: 14, relativeTo: .headline))
                        .tracking(1.8)
                        .foregroundStyle(.white)
                    Text("GESTIÓN DE CONFIGURACIÓN")
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .tracking(1.55)
                        .foregroundStyle(.white.opacity(0.48))
                }
                Spacer(minLength: 0)
                Circle()
                    .fill(canActivate ? Color(red: 0.24, green: 0.92, blue: 0.56) : .white.opacity(0.28))
                    .frame(width: 7, height: 7)
                    .shadow(color: canActivate ? .green.opacity(0.75) : .clear, radius: 7)
            }

            HStack(spacing: 10) {
                Button(action: activateSelection) {
                    HStack(spacing: 9) {
                        Image(systemName: isWorking ? "arrow.triangle.2.circlepath" : "bolt.fill")
                            .font(.system(size: 15, weight: .bold))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(isWorking ? "APLICANDO…" : "ACTIVAR")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .tracking(0.9)
                            Text(isWorking && !progress.phase.isEmpty
                                 ? progress.phase
                                 : "Aplicar selección")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Premium.goldInk.opacity(0.72))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Premium.goldInk)
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background(LinearGradient(colors: [Premium.gold, Premium.goldDeep],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(LinearGradient(colors: [.white.opacity(0.30), .clear],
                                                 startPoint: .top, endPoint: .center))
                    }
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.62), .white.opacity(0.08)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 1))
                    .shadow(color: Premium.gold.opacity(0.30), radius: 14, y: 6)
                }
                .buttonStyle(.plain)
                .opacity(canActivate ? 1 : 0.48)
                .disabled(isWorking || !canActivate)

                Button(action: deactivateSelection) {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 14, weight: .semibold))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(isWorking ? "RESTAURANDO…" : "DESACTIVAR")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .tracking(0.45)
                            Text("Restaurar estado")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.white.opacity(0.48))
                        }
                    }
                    .foregroundStyle(Premium.text.opacity(0.90))
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background {
                        ZStack {
                            Premium.surface
                            LinearGradient(colors: [.white.opacity(0.07), .clear],
                                           startPoint: .top, endPoint: .center)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.26), .white.opacity(0.05)],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing),
                                      lineWidth: 1))
                    .shadow(color: .black.opacity(0.40), radius: 10, y: 4)
                }
                .buttonStyle(.plain)
                .opacity(activeSlot == nil && activeHologramSlot == nil ? 0.48 : 1)
                .disabled(isWorking || (activeSlot == nil && activeHologramSlot == nil))
            }

            HStack(alignment: .top, spacing: 10) {
                Image(systemName: activeSlot == nil && activeHologramSlot == nil
                      ? "info.circle.fill" : "checkmark.seal.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(activeSlot == nil && activeHologramSlot == nil
                                     ? Color.white.opacity(0.52)
                                     : Color(red: 0.30, green: 0.94, blue: 0.62))
                VStack(alignment: .leading, spacing: 3) {
                    Text(activeSlot == nil && activeHologramSlot == nil
                         ? "LISTO PARA CONFIGURAR" : "CONFIGURACIÓN ACTIVA")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .tracking(0.9)
                        .foregroundStyle(.white.opacity(0.88))
                    Text(activeSlot == nil && activeHologramSlot == nil
                         ? "Selecciona una opción y pulsa ACTIVAR."
                         : "Puedes restaurar la configuración con DESACTIVAR.")
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(.white.opacity(0.55))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 2)
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 23, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 23, style: .continuous)
                        .fill(LinearGradient(colors: [
                            Color(red: 0.18, green: 0.34, blue: 0.48).opacity(0.24),
                            Color(red: 0.025, green: 0.055, blue: 0.09).opacity(0.34)
                        ], startPoint: .topLeading, endPoint: .bottomTrailing))
                }
        }
        .overlay(RoundedRectangle(cornerRadius: 23, style: .continuous)
            .strokeBorder(LinearGradient(colors: [
                Color(red: 0.58, green: 0.84, blue: 1.0).opacity(0.62),
                .white.opacity(0.20),
                Color(red: 0.30, green: 0.66, blue: 0.92).opacity(0.38)
            ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.30), radius: 18, y: 9)
    }

    private var activeCombinationCard: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Label("Combinación activa", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                if let slot = activeSlot {
                    Text(appearance.catalogTitle(slot.privateCatalogKey,
                                                 fallback: slot.rawValue.replacingOccurrences(of: "_", with: " ")))
                }
                if let hologram = activeHologramSlot {
                    Text(appearance.catalogTitle(hologram.privateCatalogKey,
                                                 fallback: hologram.privateCatalogKey.replacingOccurrences(of: "_", with: " ").capitalized))
                }
            }
            .font(.subheadline.weight(.semibold))
            Spacer(minLength: 0)
            Image(systemName: "waveform.path")
                .foregroundStyle(Color(red: 0.16, green: 0.98, blue: 0.43))
                .font(.system(size: 20, weight: .semibold))
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0.015, green: 0.11, blue: 0.06),
                    in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18)
            .strokeBorder(Color(red: 0.16, green: 0.98, blue: 0.43).opacity(0.44)))
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
        .accessibilityElement(children: .combine)
    }

    private var homeTabDock: some View {
        HStack(spacing: 9) {
            homeTabLabel("INICIO", icon: "house.fill", selected: true)
            Button { openPage(.holograms) } label: {
                homeTabLabel("HOLOGRAMAS", icon: "square.grid.2x2.fill", selected: false)
            }
            .buttonStyle(.plain)
            Button { openPage(.info) } label: {
                homeTabLabel("INFO", icon: "info.circle.fill", selected: false)
            }
            .buttonStyle(.plain)
        }
        .padding(7)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Color(red: 0.035, green: 0.075, blue: 0.12).opacity(0.48))
                }
        }
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
            .strokeBorder(LinearGradient(colors: [
                .white.opacity(0.34), Color(red: 0.35, green: 0.72, blue: 1.0).opacity(0.42),
                .white.opacity(0.12)
            ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
        .shadow(color: .black.opacity(0.28), radius: 20, y: 8)
    }

    private func homeTabLabel(_ title: String, icon: String, selected: Bool) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
            Text(title)
                .font(.custom("AvenirNext-DemiBold", size: 12, relativeTo: .subheadline))
                .tracking(1.35)
        }
        .foregroundStyle(selected ? Color.white : Color.white.opacity(0.62))
        .frame(maxWidth: .infinity, minHeight: 52)
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(LinearGradient(colors: [
                        Color(red: 0.20, green: 0.62, blue: 0.92).opacity(0.94),
                        Color(red: 0.055, green: 0.25, blue: 0.43).opacity(0.96)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(.white.opacity(0.42), lineWidth: 1))
                    .overlay(alignment: .top) {
                        Capsule().fill(.white.opacity(0.42)).frame(height: 1)
                            .padding(.horizontal, 18).padding(.top, 2)
                    }
                    .shadow(color: Color(red: 0.12, green: 0.55, blue: 0.95).opacity(0.32), radius: 14, y: 5)
            } else {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.025))
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var header: some View {
        HStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(LinearGradient(colors: [
                        Color(red: 0.18, green: 0.55, blue: 0.83).opacity(0.42),
                        Color(red: 0.055, green: 0.15, blue: 0.25).opacity(0.88)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing))
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(Color(red: 0.48, green: 0.78, blue: 1.0).opacity(0.48), lineWidth: 1)
                Image(systemName: "sparkles")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(LinearGradient(colors: [.white, Color(red: 0.52, green: 0.82, blue: 1.0)],
                                                    startPoint: .top, endPoint: .bottom))
                    .shadow(color: Color.blue.opacity(0.42), radius: 8)
            }
            .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 4) {
                Text("ITUNES STORE")
                    .font(.custom("AvenirNext-Heavy", size: 25, relativeTo: .title2))
                    .tracking(2.0)
                    .foregroundStyle(LinearGradient(colors: [
                        Color.white, Color(red: 0.78, green: 0.91, blue: 1.0),
                        Color(red: 0.48, green: 0.75, blue: 0.94)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .shadow(color: Color(red: 0.25, green: 0.68, blue: 1.0).opacity(0.32), radius: 14, y: 3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                HStack(spacing: 7) {
                    Capsule()
                        .fill(Color(red: 0.30, green: 0.78, blue: 1.0))
                        .frame(width: 17, height: 2)
                    Text("PRIVATE CONTROL CENTER")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .tracking(1.25)
                        .foregroundStyle(Color(red: 0.61, green: 0.76, blue: 0.89))
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 0)
            Menu {
                Button("ID") { editProfileID() }
                Button("ESTADISTICAS") { openPage(.status) }
                Divider()
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(.white.opacity(0.14), lineWidth: 1))
            }
            .accessibilityLabel("Más secciones")
        }
        .padding(.vertical, 3)
        .foregroundStyle(.white)
    }

    private var characterStage: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                Color(red: 0.025, green: 0.055, blue: 0.15)
                NexusEditorialBackground(slot: "home", fallback: "NexusCharacterStudioBG")
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .overlay {
                        LinearGradient(colors: [.black.opacity(0.22), .clear, .black.opacity(0.28)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                RadialGradient(
                    colors: [Color(red: 0.14, green: 0.56, blue: 1.0).opacity(ambientPulse ? 0.18 : 0.10),
                             Color(red: 0.025, green: 0.055, blue: 0.15).opacity(0.18), .clear],
                    center: .init(x: 0.50, y: 0.34),
                    startRadius: 8,
                    endRadius: size.width * (ambientPulse ? 0.96 : 0.68)
                )
                .animation(.easeInOut(duration: 2.7).repeatForever(autoreverses: true),
                           value: ambientPulse)
                RadialGradient(
                    colors: [Color.white.opacity(0.035), .clear],
                    center: .init(x: 0.08, y: 0.82),
                    startRadius: 0,
                    endRadius: size.width * 0.58
                )
                RadialGradient(
                    colors: [Color.white.opacity(0.025), .clear],
                    center: .init(x: 0.94, y: 0.78),
                    startRadius: 0,
                    endRadius: size.width * 0.54
                )
                // Character studio: cinematic blue lighting remains behind all
                // existing interactive AIM markers and the live 3D model.
                Ellipse()
                    .strokeBorder(Color(red: 0.26, green: 0.78, blue: 1.0).opacity(0.85),
                                  lineWidth: 2)
                    .frame(width: size.width * 0.74, height: 66)
                    .shadow(color: Color(red: 0.14, green: 0.56, blue: 1.0).opacity(0.25), radius: 8)
                    .position(x: size.width * 0.5, y: size.height * 0.89)
                    .allowsHitTesting(false)
                HStack {
                    Label("3D LIVE", systemImage: "cube.transparent")
                        .foregroundStyle(Color(red: 0.26, green: 0.78, blue: 1.0))
                    Spacer()
                    Label("CHARACTER", systemImage: "person.crop.rectangle")
                        .foregroundStyle(.white.opacity(0.83))
                }
                .font(.system(size: 9, weight: .heavy, design: .monospaced))
                .tracking(1.1)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color.black.opacity(0.15))
                .frame(maxHeight: .infinity, alignment: .top)
                .allowsHitTesting(false)
                let remoteViewerAvailable: Bool = {
                    guard let profile,
                          let clothes = profile.clothes, !clothes.isEmpty,
                          let viewer = Bundle.main.object(forInfoDictionaryKey: "GREEG_WARDROBE_VIEWER_URL") as? String,
                          let url = URL(string: viewer), url.scheme == "https" else { return false }
                    return true
                }()
                ZStack {
                    if !characterLoaded {
                        ProgressView().tint(blue)
                    }
                    if remoteViewerAvailable,
                       let profile,
                       let clothes = profile.clothes,
                       let viewer = Bundle.main.object(forInfoDictionaryKey: "GREEG_WARDROBE_VIEWER_URL") as? String,
                       let baseURL = URL(string: viewer), baseURL.scheme == "https" {
                        NexusEquippedCharacterView(baseURL: baseURL, uid: profile.uid, clothes: clothes)
                            .onAppear { characterLoaded = true }
                    } else {
                        VMCharacterModelView(rotation: rotation + dragOffset) {
                            characterLoaded = true
                        }
                    }
                }
                .frame(width: size.width * 0.78, height: size.height * 0.78)
                .position(x: size.width / 2, y: size.height * 0.46)
                .accessibilityLabel("Personaje GREGG")
                if !remoteViewerAvailable {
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
                }

                Canvas { context, canvasSize in
                    for marker in markers {
                        let target = CGPoint(x: marker.anchor.x * canvasSize.width,
                                             y: marker.anchor.y * canvasSize.height)
                        var line = Path()
                        line.move(to: CGPoint(x: marker.button.x * canvasSize.width,
                                              y: max(70, marker.button.y * canvasSize.height)))
                        line.addLine(to: target)
                        let selected = activeSlot == marker.slot || activeSlot == marker.antennaSlot ||
                            selection == marker.slot || selection == marker.antennaSlot
                        context.stroke(line, with: .color((selected ? Color(red: 0.22, green: 0.84, blue: 0.44).opacity(0.78) : Color.white.opacity(0.16))),
                                       lineWidth: selected ? 1.15 : 0.8)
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
                    let color = selected || antennaSelected ? Color(red: 0.22, green: 0.84, blue: 0.44) : Color.white.opacity(0.48)
                    Button {
                        if expanded {
                            // Cerrar las variantes no debe cambiar ni borrar la opción elegida.
                            expandedMarker = nil
                        } else {
                            // Mostrar variantes no cambia la selección pendiente.
                            // Antes se marcaba NORMAL al abrir, incluso cuando se quería ANTENA.
                            expandedMarker = marker.title
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: marker.title == "DRAG" ? "arrow.up" : "scope")
                                .foregroundStyle(color)
                            .frame(width: 17, height: 17)
                            .accessibilityHidden(true)
                            Text(verbatim: marker.label)
                            Image(systemName: expanded ? "chevron.up" : "chevron.right")
                                .foregroundStyle(color)
                        }
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .tracking(0.9)
                        .foregroundStyle(selected ? Premium.mint : Premium.text.opacity(0.92))
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background {
                            Capsule().fill(selected ? Premium.mint.opacity(0.15) : Premium.surface.opacity(0.94))
                            Capsule().fill(LinearGradient(colors: [.white.opacity(0.09), .clear],
                                                         startPoint: .top, endPoint: .center))
                        }
                        .overlay(Capsule().strokeBorder(LinearGradient(colors: [
                            (selected ? Premium.mint : .white).opacity(selected ? 0.75 : 0.26),
                            .white.opacity(0.05)
                        ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
                        .shadow(color: selected ? Premium.mint.opacity(0.42) : .black.opacity(0.42),
                                radius: selected ? 12 : 6, y: selected ? 2 : 3)
                        .animation(.spring(response: 0.32, dampingFraction: 0.65), value: selected)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityValue(expanded ? "Variantes abiertas" : "")
                    .position(x: x, y: y)

                    if expanded {
                        VStack(spacing: 3) {
                            Button {
                                selectTarget(marker.slot.rawValue)
                            } label: {
                                Label("\(marker.label) NORMAL", systemImage: selection == marker.slot ? "checkmark" : "circle")
                                    .font(.system(size: 10, weight: .heavy))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .foregroundStyle(selection == marker.slot ? Premium.goldInk : Premium.text.opacity(0.92))
                                    .frame(width: 136, height: 34)
                                    .background {
                                        Capsule().fill(selection == marker.slot
                                            ? AnyShapeStyle(LinearGradient(colors: [Premium.gold, Premium.goldDeep],
                                                                           startPoint: .topLeading, endPoint: .bottomTrailing))
                                            : AnyShapeStyle(Premium.surface.opacity(0.96)))
                                        Capsule().fill(LinearGradient(colors: [.white.opacity(0.10), .clear],
                                                                     startPoint: .top, endPoint: .center))
                                    }
                                    .overlay(Capsule().strokeBorder(LinearGradient(colors: [
                                        (selection == marker.slot ? Color.white : Color.white).opacity(selection == marker.slot ? 0.55 : 0.24),
                                        .white.opacity(0.05)
                                    ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
                                    .shadow(color: selection == marker.slot ? Premium.gold.opacity(0.35) : .black.opacity(0.40),
                                            radius: selection == marker.slot ? 10 : 6, y: 2)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(marker.label) normal")

                            Button {
                                // El enum contiene la identidad del paquete ANTENA.
                                // No reconstruir el nombre desde el título del marcador.
                                selectTarget(marker.antennaSlot.rawValue)
                            } label: {
                                Label("\(marker.label) ANTENA", systemImage: antennaSelected ? "checkmark" : "antenna.radiowaves.left.and.right")
                                    .font(.system(size: 10, weight: .heavy))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .foregroundStyle(antennaSelected ? Premium.goldInk : Premium.text.opacity(0.92))
                                    .frame(width: 136, height: 34)
                                    .background {
                                        Capsule().fill(antennaSelected
                                            ? AnyShapeStyle(LinearGradient(colors: [Premium.gold, Premium.goldDeep],
                                                                           startPoint: .topLeading, endPoint: .bottomTrailing))
                                            : AnyShapeStyle(Premium.surface.opacity(0.96)))
                                        Capsule().fill(LinearGradient(colors: [.white.opacity(0.10), .clear],
                                                                     startPoint: .top, endPoint: .center))
                                    }
                                    .overlay(Capsule().strokeBorder(LinearGradient(colors: [
                                        (antennaSelected ? Color.white : Color.white).opacity(antennaSelected ? 0.55 : 0.24),
                                        .white.opacity(0.05)
                                    ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
                                    .shadow(color: antennaSelected ? Premium.gold.opacity(0.35) : .black.opacity(0.40),
                                            radius: antennaSelected ? 10 : 6, y: 2)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(antennaSelected ? .isSelected : [])
                            .accessibilityLabel("\(marker.label) antena")
                        }
                        .position(x: min(max(x, 70), size.width - 70),
                                  y: y < 150 ? y + 92 : y - 92)
                        .zIndex(2)
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(
                    LinearGradient(colors: [Color(red: 0.26, green: 0.78, blue: 1.0).opacity(0.82), Color(red: 0.14, green: 0.56, blue: 1.0).opacity(0.48)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1.6
                )
                .allowsHitTesting(false)
        }
        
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
        
    }
}

private struct DRTExternalPanel: View {
    @ObservedObject private var appearance = NexusInterfaceAppearance.shared
    @Environment(\.accessibilityReduceMotion) private var navigationReduceMotion
    @State private var nativePage: NexusHomePage?
    @State private var expandedCatalogueMajors: Set<Int> = []
    @State private var catalogRevealed = false
    @State private var backdropPlayer: AVQueuePlayer?
    @State private var backdropLooper: AVPlayerLooper?
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("lucio.backdrop.choice.v2") private var selectedBackdrop = DRTAvatarBackdrop.original.rawValue
    @EnvironmentObject private var appState: AppState
    @StateObject private var announcer = DRTAudioAnnouncer.shared
    @State private var activeTargets: Set<Target> = []
    @State private var activeAvatarSlot: DRTBundledPatchSlot?
    @State private var patchBusy = false
    @State private var patchDiagnostic: String?
    @State private var showCarrierPicker = false
    @State private var carrierPicksFile = false
    @State private var carrierProbeCount = 0
    @State private var carrierPath: String?
    @State private var carrierError: String?
    @State private var showingHologramWeapons = false
    @State private var showingDiagnostics = false
    @State private var showingLucioInfo = false
    @State private var showingOfflineWorkshop = false
    @State private var showingLogs = false
    @State private var showingLegacyTools = false
    @State private var characterFacingFrame = 0
    @State private var characterDragStartFrame = 0
    @State private var activeHologram: DRTHologramChoice?
    @State private var shortcutHologramSelection: DRTBundledPatchSlot?
    @State private var selectedHologramPreviewID: String?
    @State private var shortcutAimSelection: DRTBundledPatchSlot?
    @AppStorage("greeg.3105.in-app-combination.v1") private var localCombination = ""

    private var localActiveSlots: [DRTBundledPatchSlot] {
        localCombination.split(separator: ",").compactMap {
            DRTBundledPatchSlot(rawValue: String($0))
        }
    }
    @State private var weaponIndex = 0
    @State private var activationBoltName = ""
    @State private var activationBoltCount = 0
    @State private var freeFireUID = UserDefaults.standard.string(forKey: "nexus.freefire.uid.3105") ?? ""
    @State private var freeFireRegion = UserDefaults.standard.string(forKey: "nexus.freefire.region.3105") ?? "br"
    @State private var freeFireProfile: NexusFreeFireProfile?
    @State private var showingProfileID = false
    @State private var draftProfileID = ""
    @State private var draftProfileRegion = "br"
    @State private var freeFireCareerMode = "ESCUADRA"
    @State private var expandedCareerStats = false
    @State private var freeFireBusy = false
    @State private var freeFireProfileRequestInFlight = false
    @State private var freeFireLoadPhase = 0
    @State private var freeFireError: String?

    // La pantalla reúne las tres familias de parches; el servicio original
    // sigue decidiendo qué recurso aplica y confirma el estado real.
    private let lucioViolet = Color(red: 0.24, green: 0.86, blue: 1.0)
    private let lucioDeepViolet = Color(red: 0.035, green: 0.18, blue: 0.26)

    private func setRemoteBackdrop(_ name: String) {
        backdropPlayer?.pause()
        backdropLooper = nil
        backdropPlayer = nil
        selectedBackdrop = DRTAvatarBackdrop.original.rawValue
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
            case "stats":
                break
            default:
                break
            }
        }
    }

    private func openNativePage(_ page: NexusHomePage) {
        guard nativePage != page else { return }
        withAnimation(navigationReduceMotion ? nil : .easeOut(duration: 0.20)) {
            nativePage = page
        }
    }

    private func closeNativePage() {
        withAnimation(navigationReduceMotion ? nil : .easeOut(duration: 0.20)) {
            nativePage = nil
        }
    }



    @MainActor private func loadFreeFireProfile(silent: Bool = false) async {
        guard !freeFireProfileRequestInFlight else { return }
        freeFireProfileRequestInFlight = true
        if !silent { freeFireLoadPhase = 0; freeFireBusy = true }
        defer {
            freeFireProfileRequestInFlight = false
            if !silent { freeFireBusy = false }
        }
        freeFireError = nil
        let uid = freeFireUID.trimmingCharacters(in: .whitespacesAndNewlines)
        let requestedRegion = freeFireRegion
        guard (5...15).contains(uid.count), uid.allSatisfy({ $0.isNumber }) else {
            freeFireError = "El UID debe contener entre 5 y 15 números."; return
        }
        guard let key = AccessKeyStore.load() else {
            freeFireError = "La sesión de GREGG expiró. Vuelve a iniciar sesión."; return
        }
        freeFireError = nil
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
                        complete["region"] = requestedRegion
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
            // Descarta respuestas tardías si el usuario cambió de UID o región durante la consulta.
            guard freeFireUID == uid, freeFireRegion == requestedRegion else { return }
            // Leer directamente los IDs entregados por /info; no consultar el catálogo.
            freeFireProfile = NexusFreeFireProfile(
                uid: uid,
                avatarID: root["avatarId"] as? String,
                clothes: root["clothes"] as? [String],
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
            UserDefaults.standard.set(requestedRegion, forKey: "nexus.freefire.region.3105")
        } catch {
            if !silent {
                if let urlError = error as? URLError, urlError.code == .timedOut {
                    freeFireError = "El servidor de estadísticas tardó demasiado. Intenta de nuevo en unos segundos."
                } else if (error as NSError).domain == NSURLErrorDomain,
                          (error as NSError).code == NSURLErrorTimedOut {
                    freeFireError = "El servidor de estadísticas tardó demasiado. Intenta de nuevo en unos segundos."
                } else {
                    freeFireError = error.localizedDescription
                }
            }
        }
    }

    
    private var freeFireLoadingCard: some View {
        let stages = [
            ("Validando sesión", "checkmark.shield"),
            ("Consultando perfil y rango", "person.crop.rectangle"),
            ("Recopilando métricas de carrera", "chart.bar.xaxis"),
            ("Preparando el panel", "rectangle.grid.2x2")
        ]
        let accent = Color(red: 0.22, green: 0.68, blue: 0.66)
        let progress = min(1.0, max(0.0, Double(freeFireLoadPhase + 1) / Double(stages.count)))
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 48, height: 48)
                    .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 4) {
                    Text("CENTRO DE ANÁLISIS")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .tracking(1.1)
                    Text("Consulta segura · UID \(freeFireUID)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.55))
                }
                Spacer(minLength: 0)
                Text("\(Int(progress * 100))%")
                    .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(accent)
            }
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("PROGRESO DE CONSULTA")
                    Spacer()
                    Text("SiamBhau + Free Fire Community")
                        .foregroundStyle(.white.opacity(0.48))
                }
                .font(.system(size: 9, weight: .bold))
                .tracking(0.65)
                .foregroundStyle(.white.opacity(0.72))
                ProgressView(value: progress)
                    .tint(accent)
                    .scaleEffect(x: 1, y: 1.35, anchor: .center)
            }
            VStack(spacing: 8) {
                ForEach(stages.indices, id: \.self) { index in
                    let current = index == freeFireLoadPhase
                    let completed = index < freeFireLoadPhase
                    HStack(spacing: 11) {
                        Image(systemName: completed ? "checkmark.circle.fill" :
                                (current ? "arrow.triangle.2.circlepath" : "circle"))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(completed ? Color.green : (current ? accent : .white.opacity(0.28)))
                            .frame(width: 20)
                        Text(stages[index].0)
                            .font(.system(size: 12, weight: current ? .semibold : .medium))
                            .foregroundStyle(current || completed ? .white : .white.opacity(0.48))
                        Spacer()
                        if current {
                            ProgressView().controlSize(.mini).tint(accent)
                        } else if completed {
                            Text("LISTO").font(.system(size: 8, weight: .bold)).tracking(0.8)
                                .foregroundStyle(.green)
                        } else {
                            Text("EN ESPERA").font(.system(size: 8, weight: .semibold)).tracking(0.6)
                                .foregroundStyle(.white.opacity(0.28))
                        }
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 10)
                    .background(current ? accent.opacity(0.10) : Color.white.opacity(0.025),
                                in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(current ? accent.opacity(0.38) : .white.opacity(0.06)))
                }
            }
            Text("Los datos se consultan desde los proveedores y se muestran cuando la respuesta queda validada.")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.42))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(15)
        .background(Color(red: 0.035, green: 0.045, blue: 0.065),
                    in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(.white.opacity(0.10)))
    }

    private func freeFireStatusDashboard(_ profile: NexusFreeFireProfile) -> some View {
        let cyan = Color(red: 0.43, green: 0.76, blue: 0.79)
        let violet = Color(red: 0.65, green: 0.70, blue: 0.78)
        let green = Color(red: 0.20, green: 0.68, blue: 0.47)
        let accountTint: Color = profile.banStatus == "CUENTA SUSPENDIDA" ? .red :
            profile.banStatus == "SIN SUSPENSIÓN REPORTADA" ? green : .gray
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("VESTUARIO EQUIPADO").font(.system(size: 11, weight: .bold))
                if let clothes = profile.clothes {
                    Text(clothes.isEmpty ? "La cuenta no lleva prendas registradas." : clothes.joined(separator: " · "))
                        .font(.system(size: 11, design: .monospaced))
                    if let avatarID = profile.avatarID {
                        Text("Avatar \(avatarID)").font(.caption)
                    }
                } else {
                    Text("El equipamiento no está disponible en esta consulta.").font(.caption)
                }
            }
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
                    .frame(width: 54, height: 54)
                    .background(.black, in: RoundedRectangle(cornerRadius: 15))
                    .clipShape(RoundedRectangle(cornerRadius: 15))
                    .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(profile.nickname).font(.system(size: 21, weight: .semibold)).lineLimit(1)
                        Text("UID \(profile.uid)  ·  NIVEL \(profile.level)")
                            .font(.system(size: 10, weight: .heavy)).foregroundStyle(cyan)
                        Text("REGIÓN \(profile.region.uppercased())  ·  \(profile.likes) LIKES")
                            .font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.78))
                    }
                    Spacer(minLength: 0)
                }.padding(12)
            }
            .frame(minHeight: 100, alignment: .bottomLeading)
            .background {
                GeometryReader { geometry in
                    if let banner = profile.bannerImage {
                        Image(uiImage: banner).resizable().interpolation(.high).saturation(0.72).scaledToFill()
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
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.white.opacity(0.12)))

            HStack(spacing: 9) {
                freeFireRankCard(title: "BR · CLASIFICATORIA", rank: profile.rank,
                                 points: profile.rankPoints, peak: profile.maxRank,
                                 tint: cyan, symbol: "trophy.fill")
                freeFireRankCard(title: "CS · CLASIFICATORIA", rank: profile.csRank,
                                 points: profile.csRankPoints, peak: profile.csMaxRank,
                                 tint: violet, symbol: "crown.fill")
            }

            freeFireCareerReport(profile, tint: cyan)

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
            .padding(12)
            .background(Color(red: 0.055, green: 0.074, blue: 0.105), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.10)))

            VStack(alignment: .leading, spacing: 6) {
                Text("INFORMACIÓN DEL PERFIL").font(.system(size: 10, weight: .black)).foregroundStyle(violet)
                HStack { Text("CLAN"); Spacer(); Text(profile.clanName).bold() }
                HStack { Text("NIVEL DEL CLAN"); Spacer(); Text(profile.clanLevel).bold() }
                HStack { Text("VERSIÓN"); Spacer(); Text(profile.gameVersion).bold() }
            }
            .font(.system(size: 11, weight: .medium))
            .padding(12)
            .background(Color(red: 0.055, green: 0.074, blue: 0.105), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.10)))
        }
        .padding(10)
        .background(Color.clear)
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
        // The same headline metric across every mode, for the comparison bars.
        let comparison: [NexusCareerModeCompare3105.Entry] = available.compactMap { mode in
            let modePrefix = "BR · \(mode) · "
            guard let raw = profile.statistics.first(where: { $0.0.hasPrefix(modePrefix) })?.1,
                  let number = Double(raw.replacingOccurrences(of: ",", with: "")
                      .replacingOccurrences(of: " ", with: "")),
                  number.isFinite, number >= 0 else { return nil }
            return NexusCareerModeCompare3105.Entry(id: mode, mode: mode, value: number, text: raw)
        }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "chart.xyaxis.line")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 38, height: 38)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 4) {
                    Text("RENDIMIENTO DE CARRERA")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                    Text("BR · SIAMBHAU + FREE FIRE COMMUNITY")
                        .font(.system(size: 9, weight: .regular))
                        .foregroundStyle(.white.opacity(0.56))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            if available.count > 1 {
                HStack(spacing: 5) {
                    ForEach(available, id: \.self) { mode in
                        NexusCareerModeButton3105(title: mode,
                                                  selected: mode == selected,
                                                  tint: tint) {
                            freeFireCareerMode = mode
                            expandedCareerStats = false
                        }
                    }
                }
                .padding(4)
                .background(Color.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            }
            if metrics.isEmpty {
                Text("El proveedor no entregó estadísticas detalladas para este modo.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .padding(12)
            } else {
                NexusCareerHero3105(metrics: metrics, tint: tint)
                if !comparison.isEmpty {
                    NexusCareerModeCompare3105(entries: comparison, tint: tint)
                }
                NexusCareerHologram3105(metrics: metrics, mode: selected, tint: tint)
            }
        }
        .padding(14)
        .background(Color(red: 0.055, green: 0.074, blue: 0.105),
                    in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.white.opacity(0.11)))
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
            Text(title).font(.caption2.weight(.medium)).tracking(0.3)
                .foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.7)
            Text(details.name).font(.subheadline.weight(.semibold))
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
        .background(LinearGradient(colors: [Color(red: 0.10, green: 0.12, blue: 0.15), Color(red: 0.045, green: 0.055, blue: 0.071)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing), in: shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.13)))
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
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "waveform.path.ecg.rectangle.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color(red: 0.43, green: 0.76, blue: 0.79))
                    .frame(width: 46, height: 46)
                    .background(Color(red: 0.43, green: 0.76, blue: 0.79).opacity(0.10),
                                in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 3) {
                    Text(appearance.label("ESTADO"))
                        .font(.system(size: 27, weight: .semibold))
                        .foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                    Text("ITUNES STORE · INFORMACIÓN DEL PERFIL")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .tracking(0.7)
                        .foregroundStyle(.white.opacity(0.55))
                }
                Spacer(minLength: 0)
                Menu {
                    Button("ID") { editFreeFireID() }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .background(Color.white.opacity(0.07),
                                    in: RoundedRectangle(cornerRadius: 13))
                }
                .accessibilityLabel("Opciones de Estado")
            }
            .padding(.vertical, 7)
            ScrollView {
                compactStatusContent
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            interfaceTabs(selected: .status, compact: true)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
        .buttonStyle(.plain)
        .background {
            RadialGradient(colors: [Color(red: 0.075, green: 0.10, blue: 0.15),
                                    Color.black], center: .topLeading,
                           startRadius: 10, endRadius: 500)
                .ignoresSafeArea()
        }
    }

    private func nativeSectionsPage(_ page: NexusHomePage) -> some View {
        let pageTitle: String
        switch page {
        case .holograms: pageTitle = "HOLOGRAMAS"
        case .status: pageTitle = "ESTADISTICAS"
        case .info: pageTitle = "INFO"
        }
        return ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 12) {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color(red: 0.56, green: 0.88, blue: 0.84))
                        .frame(width: 42, height: 42)
                        .background(Color.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 13))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("ITUNES STORE")
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                            .tracking(1.6)
                        Text("COLECCIÓN PRIVADA")
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .tracking(1.3)
                            .foregroundStyle(.white.opacity(0.48))
                    }
                    Spacer()
                    Menu {
                        Button("ID") { editFreeFireID() }
                        Button("ESTADISTICAS") { openNativePage(.status) }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 18, weight: .bold))
                            .frame(width: 42, height: 42)
                            .background(Color.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 13))
                            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.12)))
                    }
                    .accessibilityLabel("Más secciones")
                }
                .foregroundStyle(.white)
                .padding(.bottom, 9)

                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(appearance.label(pageTitle).capitalized)
                            .font(.system(size: 34, weight: .semibold))
                            .tracking(-1.2)
                            .accessibilityAddTraits(.isHeader)
                    }
                    Spacer(minLength: 0)
                    if page == .holograms {
                        Text("05 HOLOGRAMAS")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.78))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.white.opacity(0.07), in: Capsule())
                            .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
                    }
                }
                .foregroundStyle(.white)

                if page == .holograms {
                    HStack(spacing: 11) {
                        Image(systemName: shortcutHologramSelection == nil ? "hand.tap" : "checkmark.circle.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Color(red: 0.56, green: 0.88, blue: 0.84))
                            .frame(width: 36, height: 36)
                            .background(Color(red: 0.56, green: 0.88, blue: 0.84).opacity(0.11),
                                        in: RoundedRectangle(cornerRadius: 11))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(shortcutHologramSelection == nil ? "Elige un holograma" : "Selección preparada")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                            Text("Pulsa ACTIVAR en INICIO para aplicar el paquete privado.")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.56))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.40))
                    }
                    .padding(12)
                    .background(Color.white.opacity(0.045),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(.white.opacity(0.10)))
                    .padding(.vertical, 7)
                }

                if page == .holograms {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                        hologramTile("Sin holograma", slot: nil, artwork: nil)
                        hologramTile(appearance.catalogTitle("holo_relieve", fallback: "HOLO RELIEVE"), slot: .holoRelieve, artwork: "holo_relieve")
                        hologramTile(appearance.catalogTitle("holo_neblusa", fallback: "HOLO NEBLUSA"), slot: .neblusa, artwork: "holo_neblusa")
                        hologramTile(appearance.catalogTitle("holo_tocino", fallback: "HOLO TOCINO"), slot: .tocino, artwork: "holo_tocino")
                        hologramTile(appearance.catalogTitle("holo_marihuana", fallback: "HOLO MARIHUANA"), slot: .holoMarihuana, artwork: "holo_marihuana")
                        hologramTile(appearance.catalogTitle("holo_fantasmas", fallback: "HOLO FANTASMAS"), slot: .holoFantasmas, artwork: "holo_fantasmas")
                        hologramTile(appearance.catalogTitle("holo_electrico", fallback: "HOLO ELECTRICO"), slot: .holoElectrico, artwork: "holo_electrico")
                    }
                    .opacity(catalogRevealed ? 1 : 0)
                    .offset(y: catalogRevealed ? 0 : 22)
                    .animation(navigationReduceMotion ? nil : .easeOut(duration: 0.18), value: catalogRevealed)
                }

            }
            .padding(.horizontal, 18)
            .padding(.top, 18)
            .padding(.bottom, 25)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            interfaceTabs(selected: page == .holograms ? .holograms : nil, compact: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.98))
        }
        .buttonStyle(.plain)
        .background {
            GeometryReader { proxy in
                ZStack {
                    Color.black
                    if page == .holograms {
                        NexusEditorialBackground(slot: "holograms", fallback: "NexusHologramStudioBG")
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .clipped()
                            .overlay(Color.black.opacity(0.54))
                            .accessibilityHidden(true)
                    }
                    LinearGradient(
                        colors: [Color.black.opacity(0.28), Color.clear,
                                 Color.black.opacity(0.60)],
                        startPoint: .top, endPoint: .bottom
                    )
                }
                .ignoresSafeArea()
            }
        }
        .onAppear {
            withAnimation(navigationReduceMotion ? nil : .easeOut(duration: 0.18)) {
                catalogRevealed = true
            }
            // The carrier of a previous session has to be back before the
            // first grant: it is what the photos and inode routes need.
            carrierPath = Hotd0gCarrier.restore()
        }
        .onDisappear { catalogRevealed = false }
        .task { await appearance.refresh() }
    }

    // MARK: - Version catalogue

    /// The catalogue of the iOS versions the application covers: the device it
    /// runs on and, for every major release, the ranges and the builds where
    /// it works. The data comes from the generated version matrix, so this
    /// screen cannot drift from the policy the app actually applies.
    private var nativeInfoPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                infoPageHeader
                infoDeviceCard
                infoAccessCard
                Text("CATÁLOGO POR VERSIÓN")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.6)
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.top, 4)
                ForEach(catalogueGroups) { group in
                    infoCatalogueGroup(group)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            RadialGradient(colors: [Color(red: 0.075, green: 0.10, blue: 0.15),
                                    Color.black], center: .topLeading,
                           startRadius: 10, endRadius: 500)
                .ignoresSafeArea()
        }
        .onAppear {
            // The release the device runs on starts open: it is the one the
            // user came looking for.
            if expandedCatalogueMajors.isEmpty {
                expandedCatalogueMajors.insert(currentIOSMajor)
            }
            // The carrier probe blocks on the provider daemon, so it runs off
            // the main thread and the cached state it leaves is what the card
            // above reads.
            Task.detached(priority: .userInitiated) {
                _ = FFHotd0gCarrierReady()
                await MainActor.run { carrierProbeCount += 1 }
            }
        }
        .sheet(isPresented: $showCarrierPicker) {
            CarrierFolderPicker(picksFile: carrierPicksFile) { url in
                do {
                    carrierPath = try Hotd0gCarrier.save(url)
                    carrierError = nil
                    log("carrier: guardado en \(carrierPath ?? "?")")
                } catch {
                    carrierPath = nil
                    carrierError = error.localizedDescription
                    log("carrier: fallo al guardar: \(error.localizedDescription)")
                }
            }
            .ignoresSafeArea()
        }
    }

    private var infoPageHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color(red: 0.56, green: 0.88, blue: 0.84))
                .frame(width: 42, height: 42)
                .background(Color.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 4) {
                Text("ITUNES STORE")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .tracking(1.6)
                Text("CATÁLOGO DE VERSIONES")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .tracking(1.3)
                    .foregroundStyle(.white.opacity(0.48))
            }
            Spacer()
            Button { closeNativePage() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 42, height: 42)
                    .background(Color.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 13))
                    .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cerrar")
        }
        .foregroundStyle(.white)
    }

    private var infoDeviceCard: some View {
        let tuple = AppInfo.versionTuple
        let version = tuple.patch > 0
            ? "\(tuple.major).\(tuple.minor).\(tuple.patch)"
            : "\(tuple.major).\(tuple.minor)"
        let build = AppInfo.osBuild
        // The hardware identifier, the same one the settings panel shows.
        let machine = AppInfo.displayMachineName
        let model = UIDevice.current.model
        let supported = ExploitSupportPolicy.isSupported(
            major: tuple.major, minor: tuple.minor, patch: tuple.patch, build: build)
        let matched = ExploitSupportPolicy.matchingCatalogueEntry(
            major: tuple.major, minor: tuple.minor, patch: tuple.patch, build: build)
        let backend = SandboxAccess.backend.displayName
        let carrier = matched?.requiresCarrier
            ?? ExploitSupportPolicy.requiresFileProviderCarrier(
                major: tuple.major, minor: tuple.minor, patch: tuple.patch, build: build)
        let tint = supported
            ? Color(red: 0.16, green: 0.98, blue: 0.43)
            : Color(red: 1.0, green: 0.42, blue: 0.38)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "iphone.gen3")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color(red: 0.56, green: 0.88, blue: 0.84))
                Text("ESTE DISPOSITIVO")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.5)
                    .foregroundStyle(.white.opacity(0.55))
                Spacer(minLength: 0)
                Text(supported ? "SOPORTADA" : "FUERA DE RANGO")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(1.0)
                    .foregroundStyle(tint)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(tint.opacity(0.13), in: Capsule())
                    .overlay(Capsule().strokeBorder(tint.opacity(0.32)))
            }
            Text("iOS \(version)")
                .font(.system(size: 27, weight: .bold, design: .rounded))
                .tracking(-0.6)
                .foregroundStyle(.white)
            HStack(spacing: 6) {
                Text(model)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.82))
                Text(machine)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.5))
            }
            HStack(spacing: 6) {
                infoChip("BUILD \(build)", tint: .white.opacity(0.62))
                infoChip("BACKEND \(backend)", tint: Color(red: 0.24, green: 0.86, blue: 1.0))
                if carrier {
                    infoChip("CARRIER", tint: Color(red: 1.0, green: 0.72, blue: 0.30))
                }
            }
            if let matched {
                Text("RANGO \(matched.range)")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(1.1)
                    .foregroundStyle(.white.opacity(0.62))
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .premiumCard(corner: 18, accent: Premium.accent)
    }

    /// The state of the container access right now: the route in use, whether
    /// the carrier is there and why the last attempt failed. It is the same
    /// information the shim prints in the log, in a place that does not need
    /// a debugger.
    private var infoAccessCard: some View {
        // Everything here is the cached state: building the carrier can wait
        // for the provider daemon for seconds, and a view body must never
        // do that. The real probe runs in the background, on appear.
        let status = FFHotd0gStatusTextCached()
        let carrier = FFHotd0gCarrierCached()
        // The card shows the reason of the backend that is in use: on 26/27
        // without hotd0g it is worse_query, and its reason was invisible.
        let activeBackend = SandboxAccess.backend
        let failure = activeBackend == .worseQuery
            ? (FFWorseQueryFailureReason().isEmpty ? nil : FFWorseQueryFailureReason())
            : FFHotd0gFailureReason()
        let identity = hd_identity() as? [String: Any] ?? [:]
        let mismatch = identity["signatureMismatch"] as? String ?? ""
        let tint = failure == nil
            ? Color(red: 0.16, green: 0.98, blue: 0.43)
            : Color(red: 1.0, green: 0.72, blue: 0.30)
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color(red: 0.56, green: 0.88, blue: 0.84))
                Text("ESTADO DEL ACCESO")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1.5)
                    .foregroundStyle(.white.opacity(0.55))
                Spacer(minLength: 0)
                Text(SandboxAccess.backend.displayName.uppercased())
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(1.0)
                    .foregroundStyle(Color(red: 0.24, green: 0.86, blue: 1.0))
            }
            HStack(spacing: 6) {
                infoChip(status, tint: tint)
                infoChip(carrier ? "CARRIER LISTO" : "SIN CARRIER",
                         tint: carrier ? Color(red: 0.16, green: 0.98, blue: 0.43)
                                       : Color(red: 1.0, green: 0.72, blue: 0.30))
            }
            HStack(spacing: 8) {
                Button {
                    carrierPicksFile = false
                    log("carrier: boton CARPETA pulsado")
                    showCarrierPicker = true
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: carrierPath == nil ? "folder.badge.plus" : "folder.fill")
                            .font(.system(size: 11, weight: .bold))
                        Text(carrierPath == nil ? "CARPETA" : "CAMBIAR")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .tracking(1.0)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Premium.accent)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 9)
                    .background(Premium.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 11))
                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Premium.accent.opacity(0.28)))
                }
                .buttonStyle(.plain)

                Button {
                    carrierPicksFile = true
                    log("carrier: boton ARCHIVO pulsado")
                    showCarrierPicker = true
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "doc.badge.plus")
                            .font(.system(size: 11, weight: .bold))
                        Text("ARCHIVO")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .tracking(1.0)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Premium.gold)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 9)
                    .background(Premium.gold.opacity(0.10), in: RoundedRectangle(cornerRadius: 11))
                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Premium.gold.opacity(0.28)))
                }
                .buttonStyle(.plain)
            }
            Text("Elige una carpeta de En mi iPhone. Si al pulsar Abrir no pasa nada, la app está instalada por USB: usa ARCHIVO, o instálala con AltStore o SideStore.")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(Premium.textDim)
                .fixedSize(horizontal: false, vertical: true)
            if carrierProbeCount > 0, carrier == false, carrierPath == nil {
                Text("SIN CARRIER: elige una carpeta de En mi iPhone")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Color(red: 1.0, green: 0.72, blue: 0.30).opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let carrierPath {
                Text(carrierPath)
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if let carrierError {
                Text(carrierError)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Color(red: 1.0, green: 0.42, blue: 0.38).opacity(0.95))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if activeBackend == .worseQuery {
                let groups = identity["appGroups"] as? [String] ?? []
                Text(groups.isEmpty
                     ? "SIN APP GROUP EN LA FIRMA: worse_query no puede trabajar"
                     : "APP GROUPS: \(groups.joined(separator: ", "))")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(groups.isEmpty
                                     ? Color(red: 1.0, green: 0.42, blue: 0.38).opacity(0.95)
                                     : Premium.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !mismatch.isEmpty {
                Text(mismatch)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color(red: 1.0, green: 0.42, blue: 0.38).opacity(0.95))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let failure, !failure.isEmpty {
                Text(failure)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color(red: 1.0, green: 0.72, blue: 0.30).opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .premiumCard(corner: 18, accent: Premium.accent)
    }

    private func infoChip(_ title: String, tint: Color) -> some View {
        Text(title)
            .font(.system(size: 8, weight: .bold, design: .monospaced))
            .tracking(0.9)
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(tint.opacity(0.12), in: Capsule())
            .overlay(Capsule().strokeBorder(tint.opacity(0.28)))
    }

    private func infoCatalogueGroup(_ group: ExploitSupportPolicy.CatalogueGroup) -> some View {
        let entries = catalogueEntries(ids: group.entryIDs)
        let current = group.major == currentIOSMajor
        let expanded = expandedCatalogueMajors.contains(group.major)
        let countLabel = entries.count == 1 ? "RANGO" : "RANGOS"
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                if expanded {
                    expandedCatalogueMajors.remove(group.major)
                } else {
                    expandedCatalogueMajors.insert(group.major)
                }
            } label: {
                HStack(spacing: 9) {
                    Text("iOS \(group.major)")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    if current {
                        Text("ESTE DISPOSITIVO")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .tracking(1.0)
                            .foregroundStyle(Color(red: 0.16, green: 0.98, blue: 0.43))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color(red: 0.16, green: 0.98, blue: 0.43).opacity(0.13),
                                        in: Capsule())
                    }
                    Spacer(minLength: 0)
                    Text("\(entries.count) \(countLabel)")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .tracking(1.0)
                        .foregroundStyle(.white.opacity(0.48))
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("iOS \(group.major)")
            if expanded {
                VStack(spacing: 8) {
                    ForEach(entries) { entry in
                        infoCatalogueRow(entry)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
        .premiumCard(corner: 16, accent: current ? Premium.accent : nil)
    }

    private func infoCatalogueRow(_ entry: ExploitSupportPolicy.CatalogueEntry) -> some View {
        let verified = entry.tier == "verified"
        let tint = verified
            ? Color(red: 0.16, green: 0.98, blue: 0.43)
            : Color(red: 1.0, green: 0.72, blue: 0.30)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(entry.range)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                Spacer(minLength: 0)
                infoChip(verified ? "VERIFICADA" : "EXPERIMENTAL", tint: tint)
            }
            HStack(spacing: 6) {
                infoChip(infoBackendLabel(entry.backend),
                         tint: Color(red: 0.24, green: 0.86, blue: 1.0))
                ForEach(entry.alsoRuns, id: \.self) { alternative in
                    infoChip("TAMBIÉN \(infoBackendLabel(alternative))", tint: .white.opacity(0.5))
                }
            }
            if !entry.builds.isEmpty {
                HStack(spacing: 5) {
                    ForEach(entry.builds, id: \.self) { build in
                        Text(build)
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.72))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.07),
                                        in: RoundedRectangle(cornerRadius: 7))
                    }
                }
            }
            if entry.requiresCarrier {
                infoChip("REQUIERE EL CARRIER DE ICLOUD DRIVE", tint: tint)
            }
            if !verified {
                infoChip("SOLO CON VERSIONES NO VERIFICADAS ACTIVADAS", tint: tint)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Premium.surfaceHigh.opacity(0.72), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(.white.opacity(0.08), lineWidth: 1))
    }

    /// The folder picker of the carrier: any folder under "On My iPhone"
    /// works, because its bookmark already carries the FileProvider
    /// identifier the shim forges for every grant.
    private struct CarrierFolderPicker: UIViewControllerRepresentable {
        // The stored properties keep this order so the memberwise initializer
        // takes picksFile first and the trailing closure fills onPick.
        var picksFile = false
        let onPick: (URL) -> Void

        func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

        func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
            log("carrier: hoja del selector presentada (archivo=\(picksFile))")
            let types: [UTType] = picksFile ? [.item] : [.folder]
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false)
            picker.allowsMultipleSelection = false
            picker.delegate = context.coordinator
            return picker
        }

        func updateUIViewController(_ uiViewController: UIDocumentPickerViewController,
                                    context: Context) {}

        final class Coordinator: NSObject, UIDocumentPickerDelegate {
            private let onPick: (URL) -> Void
            private var completed = false

            init(onPick: @escaping (URL) -> Void) { self.onPick = onPick }

            func documentPicker(_ controller: UIDocumentPickerViewController,
                                didPickDocumentsAt urls: [URL]) {
                log("carrier: el selector devolvio \(urls.count) url(s)")
                guard !completed, let url = urls.first else {
                    log("carrier: sin url que usar")
                    return
                }
                completed = true
                log("carrier: elegido \(url.path)")
                onPick(url)
            }

            func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
                log("carrier: selector cancelado")
            }
        }
    }

    private var catalogueGroups: [ExploitSupportPolicy.CatalogueGroup] {
        ExploitSupportPolicy.catalogueGroups
    }

    private var currentIOSMajor: Int {
        AppInfo.versionTuple.major
    }

    private func catalogueEntries(ids: [String]) -> [ExploitSupportPolicy.CatalogueEntry] {
        let byID = Dictionary(
            uniqueKeysWithValues: ExploitSupportPolicy.catalogue.map { ($0.id, $0) })
        return ids.compactMap { byID[$0] }
    }

    private func infoBackendLabel(_ name: String) -> String {
        // The parameter is not called "backend": the backend switch checker
        // reads every switch over that name as a SandboxBackend switch.
        switch name {
        case "kernel": return "KERNEL"
        case "badQuery": return "BAD_QUERY"
        case "worseQuery": return "WORSE_QUERY"
        case "hotd0g": return "HOTD0G"
        default: return name.uppercased()
        }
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
                        case .home: closeNativePage()
                        case .status: openNativePage(.status)
                        case .holograms: openNativePage(.holograms)
                        case .info: openNativePage(.info)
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
        let accent = Color(red: 0.22, green: 0.84, blue: 0.44)
        return VStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: compact ? 17 : 19, weight: .semibold))
                .frame(height: 22)
            Text(appearance.label(title))
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(1)
                .lineLimit(1)
        }
        .foregroundStyle(selected ? accent : Color.white.opacity(0.52))
        .frame(maxWidth: .infinity, minHeight: compact ? 56 : 64)
        .background(selected ? accent.opacity(0.11) : Color.white.opacity(0.035),
                    in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous)
            .strokeBorder(selected ? accent.opacity(0.70) : Color.white.opacity(0.09),
                          lineWidth: 1))
    }

    private func hologramTile(_ title: String, slot: DRTBundledPatchSlot?, artwork: String?) -> some View {
        // La selección visual no depende de que el catálogo ya se haya descargado.
        // La disponibilidad real se vuelve a validar al preparar/activar el paquete.
        let available = true
        let selected = selectedHologramPreviewID == nil && shortcutHologramSelection == slot
        return Button {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.65)) {
                selectedHologramPreviewID = nil
                shortcutHologramSelection = selected ? nil : slot
            }
            UserDefaults.standard.set(shortcutHologramSelection?.rawValue ?? "__NONE__", forKey: "nexus.3105.shortcut.hologram.selection.v1")
            UserDefaults.standard.set([shortcutAimSelection?.rawValue, shortcutHologramSelection?.rawValue].compactMap { $0 }, forKey: "nexus.3105.voice.selection.v1")
            patchDiagnostic = nil
            if let chosen = shortcutHologramSelection {
                GREEGProtectedPatchDelivery.prefetchSelected(chosen)
            }
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            hologramCardArtwork(title, artwork: artwork, selected: selected, available: available)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint("Seleccionar holograma")
    }

    private func hologramCardArtwork(_ title: String, artwork: String?, selected: Bool, available: Bool) -> some View {
        let card = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let emerald = Color(red: 0.16, green: 0.98, blue: 0.43)

        return GeometryReader { geometry in
            ZStack(alignment: .bottomLeading) {
                Color.black

                if let artwork, let name = ITunesBundledArtwork.hologram(artwork) {
                    let image = Image(name)
                    ZStack {
                        // Full-bleed artwork extends beyond the edges before blurring,
                        // so the rounded card never exposes a separate letterbox band.
                        image.resizable()
                            .interpolation(.high)
                            .scaledToFill()
                            .frame(width: geometry.size.width * 1.16,
                                   height: geometry.size.height * 1.16)
                            .clipped()
                            .blur(radius: 9)
                            .saturation(1.10)
                            .overlay(Color.black.opacity(0.24))
                            .accessibilityHidden(true)

                        // Preserve the complete weapon silhouette on top of the
                        // full-bleed layer. Feather and lighten the dark source edges
                        // instead of showing a hard rectangular strip.
                        image.resizable()
                            .interpolation(.high)
                            .antialiased(true)
                            .scaledToFit()
                            .mask {
                                LinearGradient(stops: [
                                    .init(color: .clear, location: 0),
                                    .init(color: .white, location: 0.06),
                                    .init(color: .white, location: 0.94),
                                    .init(color: .clear, location: 1)
                                ], startPoint: .top, endPoint: .bottom)
                            }
                            .frame(width: geometry.size.width,
                                   height: geometry.size.height)
                            .saturation(1.08)
                            .contrast(1.03)
                            .blendMode(.lighten)
                    }
                    .compositingGroup()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                } else if artwork != nil {
                    Image(systemName: "photo")
                        .font(.system(size: 19, weight: .light))
                        .foregroundStyle(.white.opacity(0.36))
                        .accessibilityLabel("Imagen no disponible")
                } else {
                    Image(systemName: "circle.slash")
                        .font(.system(size: 27, weight: .light))
                        .foregroundStyle(.white.opacity(0.49))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                }

                LinearGradient(colors: [.clear, .black.opacity(0.12), .black.opacity(0.82)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 34)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)

                HStack(spacing: 5) {
                    Text(appearance.label(title).uppercased())
                        .font(.system(size: 12, weight: .semibold))
                        .tracking(0.55)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                    Spacer(minLength: 0)
                    if selected {
                        Circle().fill(emerald).frame(width: 7, height: 7)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .frame(height: 150)
        .clipShape(card)
        .overlay(alignment: .topTrailing) {
            if selected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(emerald)
                    .shadow(color: .black.opacity(0.5), radius: 4)
                    .padding(8)
            }
        }
        .background(selected ? Color(red: 0.025, green: 0.10, blue: 0.045) : Color(red: 0.045, green: 0.06, blue: 0.09), in: card)
        .overlay(card.strokeBorder(
            selected ? emerald : Color.white.opacity(0.22),
            lineWidth: selected ? 1.8 : 1
        ))

        .shadow(color: selected ? emerald.opacity(0.33) : .clear,
                radius: selected ? 6 : 0, y: 3)
        .scaleEffect(selected ? 0.98 : 1)
        .animation(.spring(response: 0.30, dampingFraction: 0.70), value: selected)
        .contentShape(card)
        .accessibilityValue(!available ? "No disponible" : (selected ? "Seleccionado" : "Sin seleccionar"))
    }

    private func nativeHologramCard(_ title: String, slot: DRTBundledPatchSlot,
                                    asset: String? = nil, imageAspect: CGFloat = 1) -> some View {
        let selected = shortcutHologramSelection == slot
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let glow = Color(red: 0.51, green: 0.84, blue: 0.80)
        return Button {
            selectShortcutHologram(slot.rawValue)
        } label: {
            Group {
                if let asset {
                    HStack(spacing: 12) {
                        Group {
                            if let name = ITunesBundledArtwork.hologram(asset) { Image(name).resizable().scaledToFit() }
                            else { Image(systemName: "sparkles").font(.title).foregroundStyle(glow) }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .aspectRatio(imageAspect, contentMode: .fit)
                        .background(.black, in: RoundedRectangle(cornerRadius: 10))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.12), lineWidth: 1))

                        Text(appearance.label(title)).frame(maxWidth: .infinity, alignment: .leading)
                    }.padding(12)
                } else {
                    Text(appearance.label(title)).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 74).padding(.horizontal, 12)
                }
            }
            .font(.system(size: 12, weight: .heavy, design: .rounded)).tracking(1.0).foregroundStyle(.white)
            .premiumCard(corner: 20, accent: selected ? Premium.gold : nil)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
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
                    } else if nativePage == .info {
                        nativeInfoPage
                    } else {
                        nativeSectionsPage(nativePage)
                    }
                }
                .transition(.opacity)
            } else {
                NexusNativeHome(selection: shortcutAimSelection, profile: freeFireProfile,
                                openPage: openNativePage, selectTarget: selectHomeTarget,
                                activeSlot: localActiveSlots.first { $0.group == .avatar },
                                activeHologramSlot: localActiveSlots.first { $0.group == .hologram },
                                canActivate: shortcutAimSelection != nil || shortcutHologramSelection != nil,
                                activateSelection: activateSelectedCombination,
                                deactivateSelection: deactivateAppliedCombination,
                                isWorking: patchBusy,
                                editProfileID: editFreeFireID)
                    .transition(.opacity)
            }

        }
        .alert("ITUNES STORE", isPresented: Binding(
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
            if let storedAim = UserDefaults.standard.string(
                forKey: "nexus.3105.shortcut.aim.selection.v1"
            ) {
                if storedAim == "__NONE__" {
                    shortcutAimSelection = nil
                } else if let slot = DRTBundledPatchSlot(rawValue: storedAim) {
                    shortcutAimSelection = slot
                }
            }
            // Resume prefetch for the saved AIM choice. Keep the package bytes
            // only in protected RAM, and never apply anything until ACTIVAR.
            if let selected = shortcutAimSelection {
                GREEGProtectedPatchDelivery.prefetchSelected(selected)
            }
            if let selected = shortcutHologramSelection {
                GREEGProtectedPatchDelivery.prefetchSelected(selected)
            }
            Task {
                // Al aparecer el panel tras validar la licencia, cargar el manifiesto
                // de configuración; las imágenes de HOLOGRAMAS ya están en la IPA.
                await appearance.refresh()
                refreshPatchSelections()
            }
         }
        .onChange(of: scenePhase) { phase in
            if phase == .active && !patchBusy {
                refreshPatchSelections()
                // Warm the private catalog off the main thread after returning
                // from background so ACTIVAR does not pay the cold-start cost.
                Task.detached(priority: .utility) {
                    try? DRTBundledPatchService.refreshRemoteCatalogIfNeeded()
                }
            }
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
        .alert("ITUNES STORE", isPresented: $showingLucioInfo) {
            Button("Cerrar", role: .cancel) {}
        } message: {
            Text("ITUNES STORE 3105. Solo se confirma una opción cuando la operación finaliza. iOS: \(AppInfo.osVersion).")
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

            }
            .buttonStyle(.plain)
            .accessibilityLabel("Ajustes")

            Spacer(minLength: 0)
            VStack(spacing: 0) {
                Image(systemName: "bolt.shield.fill")
                    .font(.system(size: 29, weight: .black))
                    .foregroundStyle(VMStoreTheme.goldGradient)
                    .frame(width: 33, height: 33)

                Text("ITUNES STORE")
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

    }

    private func lucioSectionTitle(
        _ title: String, subtitle: String, symbol: String
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .heavy))
                .foregroundStyle(lucioViolet)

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

        }
        .padding(.horizontal, 13)
        .padding(.top, 12)
    }

    private var aimbotsSection: some View {
        let glow = Color(red: 0.51, green: 0.84, blue: 0.80)
        return lucioCard {
            VStack(spacing: 12) {
                lucioSectionTitle("AIMBOTS", subtitle: "Personaje fijo y opciones debajo", symbol: "scope")
                VMCharacterModelView()
                    .frame(maxWidth: .infinity).frame(height: 320)
                    .background {
                        ZStack {
                            RoundedRectangle(cornerRadius: 22).fill(Color.black)
                            RadialGradient(colors: [.white.opacity(0.36), glow.opacity(0.34), .clear],
                                           center: .center, startRadius: 8, endRadius: 235)
                            RoundedRectangle(cornerRadius: 22)
                                .strokeBorder(LinearGradient(colors: [.white, glow, .white],
                                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2.8)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 22))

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
                        HStack(spacing: 10) { lucioTargetButton(.drag, width: max(85, width)) }
                    }
                }.frame(height: 128)
            }.padding(.bottom, 12)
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
        let glow = Color(red: 0.51, green: 0.84, blue: 0.80)
        return Button { pressTarget(target) } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 17, weight: .black))
                    .foregroundStyle(.white).frame(width: 24)
                Text(target.spokenName).font(.system(size: 12, weight: .black, design: .rounded))
                    .foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                Circle().fill(.white).frame(width: 7, height: 7)
            }
            .foregroundStyle(.white).padding(.horizontal, 10).frame(width: width, height: 58)
            .background(RoundedRectangle(cornerRadius: 16)
                .fill(LinearGradient(colors: [Color(red: 0.083, green: 0.091, blue: 0.106), .black],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(RoundedRectangle(cornerRadius: 16)
                .stroke(active ? glow.opacity(0.75) : Color.white.opacity(0.12), lineWidth: 1))

        }
        .buttonStyle(.plain)

        .disabled(patchBusy).accessibilityValue(active ? "Activado" : "Desactivado")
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
                    Label(active ? "SELECCIONADO" : "SELECCIONAR",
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

            if choice == .bubbles, let photo = choice.previewAssetName {
                Image(photo).resizable().interpolation(.high).scaledToFit()
                    .padding(4)
            } else {
                Image(systemName: choice.symbol)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(lucioHologramTint(choice))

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
        case .gregg: return Color(red: 0.92, green: 0.92, blue: 1.0)
        }
    }

    private var hologramsSection: some View {
        lucioCard {
            VStack(alignment: .leading, spacing: 8) {
                lucioSectionTitle("HOLOGRAMAS", subtitle: "Selecciona una opción",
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
        let glow = Color(red: 0.51, green: 0.84, blue: 0.80)
        return Button {
            selectShortcutHologram(choice.rawValue)
        } label: {
            VStack(spacing: 5) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(Color.black)
                    Group {
                        if let asset = choice.previewAssetName {
                            Image(asset).resizable().interpolation(.high).scaledToFit()
                                .saturation(1.35).contrast(1.12)
                        } else {
                            Image(systemName: choice.symbol).resizable().scaledToFit()
                                .foregroundStyle(.white).padding(18)
                        }
                    }
                    .padding(4)
                }
                .frame(height: 88)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.12), lineWidth: 1))

                Text(choice.rawValue).font(.system(size: 11, weight: .black, design: .rounded))
                    .foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.72)
                    .frame(width: 139, height: 30).multilineTextAlignment(.center)

                HStack(spacing: 4) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "power")
                    Text(selected ? "SELECCIONADO" : "SELECCIONAR")
                }
                .font(.system(size: 10, weight: .heavy)).foregroundStyle(.white)

            }
            .padding(7).frame(width: 166, height: 168)
            .background(Color(red: 0.083, green: 0.091, blue: 0.106),
                        in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16)
                .stroke(selected ? glow.opacity(0.75) : Color.white.opacity(0.12), lineWidth: 1))

        }
        .buttonStyle(.plain)

        .disabled(patchBusy)
        .accessibilityValue(selected ? "Seleccionado" : "Sin seleccionar")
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

    }

    // INICIO modifica únicamente la selección pendiente; ACTIVAR aplica los cambios.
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
        UserDefaults.standard.set([shortcutAimSelection?.rawValue, shortcutHologramSelection?.rawValue].compactMap { $0 }, forKey: "nexus.3105.voice.selection.v1")
        patchDiagnostic = nil
        if let chosen = shortcutAimSelection {
            GREEGProtectedPatchDelivery.prefetchSelected(chosen)
        }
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
        case "NEBLUSA", "HOLO NEBLUSA", "HOLO_NEBLUSA": slot = .neblusa
        case "TOCINO", "HOLO TOCINO", "HOLO_TOCINO": slot = .tocino
        case "HOLO ELECTRICO", "HOLO_ELECTRICO", "ELECTRICO": slot = .holoElectrico
        case "HOLO RELIEVE", "HOLO_RELIEVE": slot = .holoRelieve
        case "HOLO MARIHUANA", "HOLO_MARIHUANA": slot = .holoMarihuana
        case "HOLO FANTASMAS", "HOLO_FANTASMAS": slot = .holoFantasmas
        default: slot = nil
        }
        guard let slot else { return }
        if DRTPrivatePatchMetadata.recentlyUpdated(), !DRTPrivatePatchMetadata.isEnabled(slot) { return }
        shortcutHologramSelection = shortcutHologramSelection == slot ? nil : slot
        UserDefaults.standard.set(shortcutHologramSelection?.rawValue ?? "__NONE__", forKey: "nexus.3105.shortcut.hologram.selection.v1")
        UserDefaults.standard.set([shortcutAimSelection?.rawValue, shortcutHologramSelection?.rawValue].compactMap { $0 }, forKey: "nexus.3105.voice.selection.v1")
        patchDiagnostic = nil
        if let chosen = shortcutHologramSelection {
            GREEGProtectedPatchDelivery.prefetchSelected(chosen)
        }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private static let uiActivatedSlotsKey = "greeg.3105.ui-activated-slots.v1"

    private func activateSelectedCombination() {
        guard !patchBusy else { return }
        let slots = [shortcutAimSelection, shortcutHologramSelection].compactMap { $0 }
        guard !slots.isEmpty else {
            patchDiagnostic = "Selecciona al menos una opción antes de ACTIVAR."
            return
        }
        guard Set(slots.map { String(describing: $0.group) }).count == slots.count else {
            patchDiagnostic = "Solo puedes activar una opción por categoría."
            return
        }
        if DRTPrivatePatchMetadata.recentlyUpdated(),
           slots.contains(where: { !DRTPrivatePatchMetadata.isEnabled($0) }) {
            patchDiagnostic = "Una opción seleccionada ya no está disponible. Actualiza el catálogo y vuelve a seleccionarla."
            return
        }

        // Conserva los grupos ya activados y sustituye únicamente la categoría
        // que el usuario acaba de seleccionar. Así el diario siempre representa
        // la combinación completa que DESACTIVAR debe restaurar.
        let persistedIDs = UserDefaults.standard.stringArray(forKey: Self.uiActivatedSlotsKey)
            ?? localActiveSlots.map(\.rawValue)
        let retainedSlots = persistedIDs.compactMap { DRTBundledPatchSlot(rawValue: $0) }
            .filter { previous in !slots.contains(where: { $0.group == previous.group }) }
        let trackedSlots = retainedSlots + slots
        guard Set(trackedSlots.map { String(describing: $0.group) }).count == trackedSlots.count else {
            patchDiagnostic = "La combinación contiene más de una opción de la misma categoría."
            return
        }

        // El motor mantiene sus propios recibos transaccionales. No publicar
        // una combinación como ACTIVADA hasta confirmar que se aplicaron sus
        // archivos reales; una selección o descarga no es una activación.
        let trackedIDs = trackedSlots.map(\.rawValue)
        patchBusy = true
        patchDiagnostic = nil
        UISelectionFeedbackGenerator().selectionChanged()
        Task.detached(priority: .userInitiated) {
            let outcome = Result<Void, Error> {
                try DRTCombinedPatchCoordinator.apply(trackedSlots)
            }
            await MainActor.run {
                patchBusy = false
                PatchProgress.shared.clear()
                switch outcome {
                case .success:
                    UserDefaults.standard.set(trackedIDs, forKey: Self.uiActivatedSlotsKey)
                    localCombination = trackedIDs.joined(separator: ",")
                    refreshPatchSelections()
                    patchDiagnostic = "Configuración ACTIVADA y verificada."
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    announcer.announce("Combinación activada")
                case .failure(let error):
                    // Una operación interrumpida puede dejar recibos parciales.
                    // Registrar SOLO los archivos con recibo confirmado,
                    // nunca toda la selección pendiente.
                    let confirmedSlots: [DRTBundledPatchSlot] = [
                        DRTBundledPatchService.confirmedActiveSlot(in: .avatar),
                        DRTBundledPatchService.confirmedActiveSlot(in: .hologram)
                    ].compactMap { $0 }
                    let confirmedIDs = confirmedSlots.map(\.rawValue)
                    UserDefaults.standard.set(confirmedIDs, forKey: Self.uiActivatedSlotsKey)
                    localCombination = confirmedIDs.joined(separator: ",")
                    patchDiagnostic = error.localizedDescription
                    refreshPatchSelections()
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                    announcer.announce("No se pudo activar la combinación")
                }
            }
        }
    }

    private func deactivateAppliedCombination() {
        guard !patchBusy else { return }
        let persistedIDs = UserDefaults.standard.stringArray(forKey: Self.uiActivatedSlotsKey) ?? []
        let slots = persistedIDs.isEmpty
            ? localActiveSlots
            : persistedIDs.compactMap { DRTBundledPatchSlot(rawValue: $0) }
        guard !slots.isEmpty, slots.count == (persistedIDs.isEmpty ? slots.count : persistedIDs.count) else {
            patchDiagnostic = "No hay una combinación activada válida para restaurar."
            return
        }

        patchBusy = true
        patchDiagnostic = nil
        UISelectionFeedbackGenerator().selectionChanged()
        Task.detached(priority: .userInitiated) {
            let outcome = Result<Int, Error> {
                PatchProgress.shared.update("Restaurando los archivos originales…")
                return try DRTCombinedPatchCoordinator.deactivate(slots)
            }
            await MainActor.run {
                patchBusy = false
                PatchProgress.shared.clear()
                switch outcome {
                case .success(let restored):
                    UserDefaults.standard.removeObject(forKey: Self.uiActivatedSlotsKey)
                    localCombination = ""
                    refreshPatchSelections()
                    patchDiagnostic = "DESACTIVAR completado. Archivos restaurados: \(restored)."
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    announcer.announce("Combinación desactivada")
                case .failure(let error):
                    // No borrar el diario: DESACTIVAR debe poder reintentarse.
                    patchDiagnostic = error.localizedDescription
                    refreshPatchSelections()
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                    announcer.announce("No se pudo restaurar la combinación")
                }
            }
        }
    }

    private func refreshPatchSelections() {
        if DRTPrivatePatchMetadata.recentlyUpdated(),
           let pending = shortcutHologramSelection,
           !DRTPrivatePatchMetadata.isEnabled(pending) {
            shortcutHologramSelection = nil
            UserDefaults.standard.set("__NONE__", forKey: "nexus.3105.shortcut.hologram.selection.v1")
        }
        let avatar = DRTBundledPatchService.confirmedActiveSlot(in: .avatar)
        activeAvatarSlot = avatar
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
            case .unexpectedContents: return "El paquete remoto no coincide con el esperado."
            case .changedTarget: return "El archivo del juego cambió desde la última aplicación."
            case .targetMissing: return "No se encontró el archivo real del juego en la ruta esperada. No se aplicó ningún cambio; revisa la versión y los permisos de acceso."
            case .optionUnavailable: return "Esta opción fue eliminada del catálogo. Actualiza el catálogo y selecciona otra opción antes de activar."
            case .catalogRejected(let reason):
                return "El catalogo privado no es valido: \(reason)"
            case .packageDigestMismatch(let slot, let expected, let actual):
                return "El paquete de \(slot) no coincide con el catalogo (esperado \(expected), recibido \(actual))."
            case .ambiguousAntennaPackage: return "La variante ANTENA comparte el paquete de NORMAL en el catálogo privado. No se aplicó ninguna opción equivocada; revisa el paquete de ANTENA en el servidor."
            }
        }
        if let packageError = error as? PatchPackageError {
            switch packageError {
            case .targetAppUnavailable:
                if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
                    return "iOS 27: no se pudo abrir el contenedor de Free Fire. ITUNES STORE no tiene verificado el acceso a archivos de otras aplicaciones. Revisa el registro MHA-C2; cambiar la lista de versiones no concede permisos."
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
        if nsError.domain == NSURLErrorDomain {
            return "Falló la conexión con el servidor (código \(nsError.code)). Revisa tu conexión y vuelve a intentarlo."
        }
        return "No se pudo completar la operación (\(nsError.domain), código \(nsError.code))."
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
        let glow = Color(red: 0.24, green: 0.86, blue: 1.0)
        return Button {
            pressTarget(target)
        } label: {
            HStack(spacing: 7) {
                Image(target.iconName).resizable().interpolation(.high).scaledToFit()
                    .frame(width: 32, height: 32).padding(2)
                    .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white, lineWidth: 1.5))
                    .shadow(color: glow, radius: 12)
                Text(target.rawValue).font(.system(size: 13, weight: .black, design: .monospaced))
                    .tracking(0.6).lineLimit(1).minimumScaleFactor(0.74)
                Spacer(minLength: 0)
                Circle().fill(.white).frame(width: 7, height: 7).shadow(color: glow, radius: 8)
            }
            .foregroundStyle(.white).padding(.leading, 7).padding(.trailing, 10)
            .frame(width: width, height: 58)
            .background(RoundedRectangle(cornerRadius: 17, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.025, green: 0.07, blue: 0.09), .black],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous)
                .stroke(LinearGradient(colors: [.white, glow, .white],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: active ? 2.8 : 2.0))
            .overlay(alignment: .top) {
                Capsule().fill(.white).frame(height: 1.5).padding(.horizontal, 22).padding(.top, 3)
            }
            .shadow(color: glow.opacity(0.98), radius: active ? 23 : 17)
            .shadow(color: .white.opacity(0.46), radius: 8)
        }
        .buttonStyle(.plain)
        .overlay { VMActivationLightning(trigger: activationBoltName == target.rawValue ? activationBoltCount : 0) }
        .disabled(patchBusy).opacity(patchBusy ? 0.72 : 1)
        .accessibilityLabel(target.rawValue).accessibilityValue(active ? "Activado" : "Desactivado")
    }

    private func extraModeButton(_ target: Target, symbol: String, width: CGFloat) -> some View {
        let active = activeTargets.contains(target)
        let glow = Color(red: 0.24, green: 0.86, blue: 1.0)
        return Button { pressTarget(target) } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 19, weight: .heavy))
                    .foregroundStyle(.white).frame(width: 23).shadow(color: glow, radius: 10)
                Text(target.spokenName).font(.system(size: 11, weight: .black, design: .rounded))
                    .foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.82).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Circle().fill(.white).frame(width: 7, height: 7).shadow(color: glow, radius: 8)
            }
            .padding(.horizontal, 11).frame(width: width, height: 52)
            .background(RoundedRectangle(cornerRadius: 15)
                .fill(LinearGradient(colors: [Color(red: 0.025, green: 0.07, blue: 0.09), .black],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(RoundedRectangle(cornerRadius: 15)
                .stroke(LinearGradient(colors: [.white, glow, .white],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: active ? 2.7 : 1.9))
            .shadow(color: glow.opacity(0.96), radius: active ? 21 : 15)
            .shadow(color: .white.opacity(0.4), radius: 7)
        }
        .buttonStyle(.plain)
        .overlay { VMActivationLightning(trigger: activationBoltName == target.rawValue ? activationBoltCount : 0) }
        .disabled(patchBusy).opacity(patchBusy ? 0.72 : 1)
        .accessibilityLabel(target.spokenName).accessibilityValue(active ? "Activado" : "Desactivado")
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
        case .gregg: return "06"
        }
    }

    var slot: DRTBundledPatchSlot {
        switch self {
        case .bubbles: return .bubbles
        case .nexusLogo: return .nexusLogo
        case .holoPersonaje: return .holoPersonaje
        case .pablo: return .pablo
        case .mencho: return .mencho
        case .gregg: return .holoRelieve
        }
    }
}

private struct DRTHologramWeaponsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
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
                NexusSpaceBackdrop(dimming: 0.22)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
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
                                Text("ITUNES STORE")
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
                                Text("Selecciona una opción y pulsa ACTIVAR")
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
                    Text(selected ? "SELECCIONADO" : "SELECCIONAR")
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
            DRTExternalLogin(onAccepted: { _, _, _ in true })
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
                        Text("Importa un archivo desde Archivos, prepara una copia con el paquete incluido en ITUNES STORE y guarda el resultado. No requiere acceso al contenedor privado de Free Fire.")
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
        case .textures: return "archivo privado compatible"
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
                  ["login", "section", "toggle", "hologram", "stats", "save"].contains(action),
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
                        let imageURL = url.absoluteString
                        images[slot.rawValue.lowercased()] = imageURL
                        let catalogKey = slot.privateCatalogKey
                        if !catalogKey.isEmpty { images[catalogKey] = imageURL }
                    }
                }
                // Bundled visual fallbacks keep the UI illustrated when a slot has no private preview.
                let fallbackAssets: [String: String] = [
                    "holo_electrico": "ITunesHoloElectrico",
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
                  ["login", "section", "toggle", "hologram", "stats", "save"].contains(action),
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
