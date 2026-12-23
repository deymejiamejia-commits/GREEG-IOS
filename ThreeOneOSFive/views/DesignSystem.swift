import SwiftUI

// MARK: - Color primitives

private extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

private func adaptive(dark: UInt32, light: UInt32, darkAlpha: CGFloat = 1, lightAlpha: CGFloat = 1) -> Color {
    Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(hex: dark, alpha: darkAlpha)
            : UIColor(hex: light, alpha: lightAlpha)
    })
}

// MARK: - Palette

enum AppPalette {
    static let base = adaptive(dark: 0x0A0B10, light: 0xF6F7FA)
    static let sunken = adaptive(dark: 0x070810, light: 0xEDEFF5)
    static let surface = adaptive(dark: 0x12141B, light: 0xFFFFFF)
    static let elevated = adaptive(dark: 0x181B24, light: 0xFFFFFF)
    static let raised = adaptive(dark: 0x1F2330, light: 0xF1F3F8)
    static let hairline = adaptive(dark: 0xFFFFFF, light: 0x0D1017, darkAlpha: 0.10, lightAlpha: 0.08)
    static let hairlineStrong = adaptive(dark: 0xFFFFFF, light: 0x0D1017, darkAlpha: 0.18, lightAlpha: 0.14)

    static let textPrimary = adaptive(dark: 0xF2F4F8, light: 0x0D1017)
    static let textSecondary = adaptive(dark: 0x9AA3B2, light: 0x5A6472)
    static let textTertiary = adaptive(dark: 0x6B7484, light: 0x8A93A2)

    static let accent = adaptive(dark: 0xFF252F, light: 0xC90018)
    static let accentSecondary = adaptive(dark: 0xB90024, light: 0x8F0018)
    static let accentSoft = adaptive(dark: 0xFF252F, light: 0xC90018, darkAlpha: 0.18, lightAlpha: 0.12)

    static let success = adaptive(dark: 0x4ADE80, light: 0x128A4B)
    static let warning = adaptive(dark: 0xFBBF24, light: 0xB47405)
    static let danger = adaptive(dark: 0xFF6B6B, light: 0xC81E1E)

    static let brandGradient = LinearGradient(
        colors: [Color(red: 1.0, green: 0.08, blue: 0.12), Color(red: 0.48, green: 0.0, blue: 0.035)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let scrim = LinearGradient(
        stops: [
            .init(color: .clear, location: 0.0),
            .init(color: .black.opacity(0.20), location: 0.52),
            .init(color: .black.opacity(0.82), location: 1.0)
        ],
        startPoint: .top,
        endPoint: .bottom
    )
}

// MARK: - Metrics

enum AppRadius {
    static let chip: CGFloat = 8
    static let control: CGFloat = 12
    static let cardSmall: CGFloat = 16
    static let card: CGFloat = 22
    static let sheet: CGFloat = 28
}

enum AppSpacing {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 24
    static let section: CGFloat = 32
}

enum AppType {
    static let display = Font.system(size: 32, weight: .bold)
    static let title = Font.system(size: 24, weight: .bold)
    static let sectionTitle = Font.system(size: 19, weight: .semibold)
    static let bodyStrong = Font.system(size: 16, weight: .semibold)
    static let body = Font.system(size: 16, weight: .regular)
    static let callout = Font.system(size: 15, weight: .medium)
    static let caption = Font.system(size: 13, weight: .regular)
    static let captionStrong = Font.system(size: 13, weight: .semibold)
    static let eyebrow = Font.system(size: 11, weight: .bold)
    static let mono = Font.system(size: 13, weight: .medium, design: .monospaced)
}

// MARK: - Legacy surface (kept for existing call sites)

enum AppTheme {
    static let accent = AppPalette.accent
    static let pageBackground = AppPalette.base
    static let consoleBackground = AppPalette.sunken
    static let pageInset: CGFloat = 16
    static let rowIconSize: CGFloat = 17
    static let rowIconFrame: CGFloat = 28
    static let fileRowIconSize: CGFloat = 17
    static let fileRowIconFrame: CGFloat = 30
    static let fileRowHeight: CGFloat = 60
    static let appIconSize: CGFloat = 32
    static let emptyIconSize: CGFloat = 30
    static let selectionIconSize: CGFloat = 18
    static let contentCardCornerRadius: CGFloat = AppRadius.card
    static let contentCardInset: CGFloat = 16
    static let contentCardPadding: CGFloat = 16
}

// MARK: - Elevation

struct AppCardBorder: View {
    var cornerRadius: CGFloat = AppRadius.card
    var strong: Bool = false

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(
                LinearGradient(
                    colors: [
                        strong ? AppPalette.hairlineStrong : AppPalette.hairline,
                        (strong ? AppPalette.hairlineStrong : AppPalette.hairline).opacity(0.35)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 1
            )
            .accessibilityHidden(true)
    }
}

extension View {
    func appCardSurface(
        cornerRadius: CGFloat = AppRadius.card,
        elevated: Bool = true
    ) -> some View {
        self
            .background(
                AppPalette.surface,
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .overlay { AppCardBorder(cornerRadius: cornerRadius, strong: elevated) }
            .compositingGroup()
            .shadow(
                color: .black.opacity(elevated ? 0.34 : 0.18),
                radius: elevated ? 18 : 8,
                x: 0,
                y: elevated ? 10 : 4
            )
    }

    func appPageBackground() -> some View {
        self.background(AppPalette.base.ignoresSafeArea())
    }
}

// MARK: - Components

struct AppRowIcon: View {
    let systemName: String
    var tint: Color = AppPalette.accent
    var symbolSize: CGFloat = AppTheme.rowIconSize
    var frameSize: CGFloat = AppTheme.rowIconFrame

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: AppRadius.chip, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [tint.opacity(0.22), tint.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            RoundedRectangle(cornerRadius: AppRadius.chip, style: .continuous)
                .strokeBorder(tint.opacity(0.24), lineWidth: 1)
            Image(systemName: systemName)
                .font(.system(size: symbolSize, weight: .semibold))
                .foregroundStyle(tint)
        }
        .frame(width: frameSize, height: frameSize)
        .accessibilityHidden(true)
    }
}

struct AppSearchField: View {
    @Binding var text: String
    let prompt: String
    let clearLabel: String
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: AppSpacing.s) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isFocused ? AppPalette.accent : AppPalette.textTertiary)
                .accessibilityHidden(true)

            TextField(prompt, text: $text)
                .font(AppType.body)
                .foregroundStyle(AppPalette.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($isFocused)

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(AppPalette.textTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(clearLabel)
            }
        }
        .padding(.horizontal, AppSpacing.m)
        .frame(minHeight: 40)
        .background(
            AppPalette.raised,
            in: RoundedRectangle(cornerRadius: AppRadius.control, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.control, style: .continuous)
                .strokeBorder(
                    isFocused ? AppPalette.accent.opacity(0.65) : AppPalette.hairline,
                    lineWidth: 1
                )
        }
        .animation(.easeOut(duration: 0.16), value: isFocused)
        .padding(.horizontal, AppTheme.pageInset)
        .padding(.vertical, AppSpacing.s)
        .background(AppPalette.base)
    }
}

struct AppSectionHeader: View {
    let title: String
    var eyebrow: String? = nil
    var trailing: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: AppSpacing.xxs) {
                if let eyebrow {
                    Text(eyebrow.uppercased())
                        .font(AppType.eyebrow)
                        .tracking(1.1)
                        .foregroundStyle(AppPalette.accent)
                }
                Text(title)
                    .font(AppType.sectionTitle)
                    .foregroundStyle(AppPalette.textPrimary)
            }
            Spacer(minLength: AppSpacing.s)
            if let trailing {
                Text(trailing)
                    .font(AppType.captionStrong)
                    .foregroundStyle(AppPalette.textTertiary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct AppChip: View {
    let text: String
    var tint: Color = AppPalette.accent

    var body: some View {
        Text(text)
            .font(AppType.eyebrow)
            .tracking(0.6)
            .foregroundStyle(tint)
            .padding(.horizontal, AppSpacing.s)
            .padding(.vertical, AppSpacing.xs)
            .background(tint.opacity(0.14), in: Capsule())
            .overlay { Capsule().strokeBorder(tint.opacity(0.26), lineWidth: 1) }
    }
}

struct AppLogo: View {
    var size: CGFloat = 44

    private var icon: UIImage? {
        UIImage(named: "AppIcon1024")
            ?? UIImage(named: "AppIcon")
            ?? UIImage(named: "AppIcon60x60@3x")
            ?? Bundle.main.path(forResource: "AppIcon60x60@3x", ofType: "png")
                .flatMap(UIImage.init(contentsOfFile:))
            ?? Bundle.main.path(forResource: "AppIcon60x60@2x", ofType: "png")
                .flatMap(UIImage.init(contentsOfFile:))
    }

    var body: some View {
        Group {
            if let icon {
                Image(uiImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                ZStack {
                    AppPalette.brandGradient
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: size * 0.42, weight: .bold))
                        .foregroundStyle(.black.opacity(0.82))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .strokeBorder(AppPalette.hairlineStrong, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
        .accessibilityHidden(true)
    }
}

// MARK: - Interaction

struct AppPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(
                reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.72),
                value: configuration.isPressed
            )
    }
}

struct AppPrimaryButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppType.bodyStrong)
            .foregroundStyle(LinearGradient(colors: [.white, Color(red: 1.0, green: 0.58, blue: 0.60)], startPoint: .top, endPoint: .bottom))
            .padding(.horizontal, AppSpacing.xl)
            .frame(minHeight: 50)
            .background {
                Capsule().fill(LinearGradient(
                    colors: [Color(red: 0.32, green: 0.015, blue: 0.035), Color(red: 0.055, green: 0.0, blue: 0.008)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))
            }
            .overlay {
                Capsule().strokeBorder(LinearGradient(
                    colors: [Color.white.opacity(0.88), AppPalette.accent, AppPalette.accentSecondary.opacity(0.85)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ), lineWidth: 1.5)
            }
            .shadow(color: AppPalette.accent.opacity(configuration.isPressed ? 0.18 : 0.32), radius: configuration.isPressed ? 5 : 12, y: 4)
            .opacity(configuration.isPressed ? 0.90 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct AppSkeleton: View {
    var cornerRadius: CGFloat = AppRadius.card
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(AppPalette.raised)
            .opacity(dim ? 0.55 : 1)
            .animation(
                reduceMotion ? nil : .easeInOut(duration: 1.05).repeatForever(autoreverses: true),
                value: dim
            )
            .onAppear { dim = true }
            .accessibilityHidden(true)
    }
}
