import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appLanguage) private var language
    @EnvironmentObject private var appState: AppState
    @AppStorage(AppLanguage.storageKey) private var languageCode = AppLanguage.english.rawValue
    @AppStorage(FeatureVisibility.cleanerStorageKey) private var cleanerEnabled = true
    @AppStorage(FeatureVisibility.developerModeStorageKey)
    private var developerModeEnabled = false
    @State private var workspaceProbeResult = "Sin ejecutar"
    @State private var settingsDidAppear = false
    @State private var logoGlow = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        AppLogo(size: 54)
                            .overlay {
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .stroke(AppTheme.accent.opacity(logoGlow ? 0.85 : 0.18), lineWidth: 1.5)
                                    .shadow(color: AppTheme.accent.opacity(logoGlow ? 0.55 : 0.08),
                                            radius: logoGlow ? 13 : 2)
                            }
                            .scaleEffect(settingsDidAppear && !reduceMotion ? 1.035 : 1)

                        VStack(alignment: .leading, spacing: 3) {
                            Text("X TERMINIO IOS").font(.headline)
                            Text(language.text("common.version", appVersion))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 8)
                    .opacity(settingsDidAppear ? 1 : 0)
                    .offset(y: settingsDidAppear || reduceMotion ? 0 : 12)
                }

                Section(language.text("settings.language")) {
                    Picker(language.text("settings.language"), selection: $languageCode) {
                        ForEach(AppLanguage.allCases) { option in
                            Text(option.displayName).tag(option.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                Section {
                    Toggle(isOn: $cleanerEnabled) {
                        Label(language.text("tab.cleaner"), systemImage: "sparkles")
                    }
                    Toggle(isOn: $developerModeEnabled) {
                        Label(
                            language.text("settings.developer_mode"),
                            systemImage: "hammer.fill"
                        )
                    }
                } header: {
                    Text(language.text("dashboard.features"))
                } footer: {
                    Text(language.text("settings.developer_mode_footer"))
                }

                Section {
                    NavigationLink {
                        WallpaperResetSettingsView()
                    } label: {
                        Label(
                            language.text("wallpaper.reset"),
                            systemImage: "arrow.counterclockwise"
                        )
                    }
                } header: {
                    Text(language.text("tab.wallpapers"))
                } footer: {
                    Text(language.text("wallpaper.reset_settings_footer"))
                }

                Section(language.text("common.device")) {
                    LabeledContent(language.text("dashboard.hardware_model"), value: AppInfo.displayMachineName)
                    LabeledContent(language.text("settings.ios_version"), value: "\(AppInfo.osVersion) (\(AppInfo.osBuild))")
                }

                Section("LICENCIA Y SESIÓN") {
                    TimelineView(.periodic(from: .now, by: 60)) { timeline in
                        let expiration = AccessKeyStore.expirationDate()
                        let remainingDays = expiration.map {
                            max(0, Int(ceil($0.timeIntervalSince(timeline.date) / 86_400)))
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Image(systemName: AccessKeyStore.hasSavedKey && !AccessKeyStore.hasExpired() ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                                    .foregroundStyle(AccessKeyStore.hasSavedKey && !AccessKeyStore.hasExpired() ? AppPalette.success : AppPalette.warning)
                                Text(AccessKeyStore.localSessionStatus)
                                    .font(.subheadline.weight(.semibold))
                            }
                            if let remainingDays {
                                LabeledContent("Tiempo restante", value: "\(remainingDays) días")
                                if let expiration {
                                    LabeledContent("Fecha de vencimiento", value: expiration.formatted(date: .abbreviated, time: .shortened))
                                }
                            } else {
                                LabeledContent("Vencimiento", value: "No disponible desde el servidor")
                            }
                            if let lastValidated = AccessKeyStore.lastValidatedDate() {
                                LabeledContent("Última validación", value: lastValidated.formatted(date: .abbreviated, time: .shortened))
                            } else {
                                LabeledContent("Última validación", value: "Pendiente")
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section {
                    LabeledContent("Interfaz X TERMINIO IOS", value: "Disponible en iOS compatibles")
                    LabeledContent("Acceso a archivos externos", value: "Requiere permisos verificados")
                    LabeledContent("Versiones públicas para diagnóstico", value:
                        ExploitSupportPolicy.ios27PublicTestVersions.joined(separator: ", "))
                    Text("Estas compilaciones están catalogadas; no implican permisos adicionales sobre otras aplicaciones.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    DisclosureGroup("Versiones iOS 27 catalogadas") {
                        ForEach(ExploitSupportPolicy.ios27PublicTestVersions, id: \.self) { version in
                            Text(version)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent("iOS 17", value: ExploitSupportPolicy.verifiedIOS17Range)
                    LabeledContent("iOS 18", value: ExploitSupportPolicy.verifiedIOS18Range)
                    LabeledContent("iOS 26 · bad_query", value: ExploitSupportPolicy.verifiedIOS26BadQueryRange)
                    LabeledContent("iOS 26 · worse_query", value: ExploitSupportPolicy.verifiedIOS26WorseQueryRange)
                } header: {
                    Text(language.text("settings.verified_versions"))
                } footer: {
                    Text(language.text("settings.supported_versions_footer"))
                }

                Section {
                    LabeledContent("Compilación instalada", value: AppInfo.osBuild)
                    LabeledContent("Escritura local", value: workspaceProbeResult)
                    Button {
                        workspaceProbeResult = probeOwnWorkspace()
                    } label: {
                        Label("Probar escritura en archivos propios",
                              systemImage: "checkmark.shield")
                    }
                    ShareLink(item: diagnosticSummary) {
                        Label("Compartir resumen de diagnóstico",
                              systemImage: "square.and.arrow.up")
                    }
                } header: {
                    Text("Diagnóstico X TERMINIO IOS")
                } footer: {
                    Text("Diagnóstico del dispositivo y de los permisos disponibles.")
                }

                Section(language.text("settings.social_media")) {
                    creditsRow(
                        name: "GitHub",
                        role: language.text("social.github_role"),
                        url: "https://github.com/YangJiiii/3105"
                    )
                    creditsRow(
                        name: "Cộng Đồng IOSVN",
                        role: language.text("social.iosvn_role"),
                        url: "https://t.me/ioscrackvn"
                    )
                }

                Section(language.text("settings.credits")) {
                    creditsRow(
                        name: "QuinnTang74 / 3106",
                        role: "Referencia de diagnóstico y compatibilidad iOS 27",
                        url: "https://github.com/QuinnTang74/3106"
                    )
                    creditsRow(
                        name: "YangJiii",
                        role: language.text("credit.yangjiii"),
                        url: "https://x.com/duongduong0908"
                    )
                    creditsRow(
                        name: "0xjohnnydev",
                        role: language.text("credit.filzaslop"),
                        url: "https://github.com/0xjohnnydev/FilzaSlop"
                    )
                    creditsRow(
                        name: "LeminLimez",
                        role: language.text("credit.pocket_poster"),
                        url: "https://github.com/leminlimez/Pocket-Poster"
                    )
                    creditsRow(
                        name: "CrazyMind90",
                        role: language.text("credit.sandbox_escape"),
                        url: "https://github.com/CrazyMind90"
                    )
                    creditsRow(
                        name: "forcequitOS",
                        role: language.text("credit.forcequit"),
                        url: "https://github.com/forcequitOS"
                    )
                }
            }
            .tint(AppTheme.accent)
            .scrollContentBackground(.hidden)
            .background(AppTheme.pageBackground)
            .opacity(settingsDidAppear || reduceMotion ? 1 : 0)
            .offset(y: settingsDidAppear || reduceMotion ? 0 : 16)
            .animation(reduceMotion ? nil : .spring(response: 0.52, dampingFraction: 0.86),
                       value: settingsDidAppear)
            .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.78),
                       value: cleanerEnabled)
            .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.78),
                       value: developerModeEnabled)
            .onAppear {
                withAnimation(reduceMotion ? nil : .spring(response: 0.58, dampingFraction: 0.78).delay(0.08)) {
                    settingsDidAppear = true
                }
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.35).repeatForever(autoreverses: true)) {
                    logoGlow = true
                }
            }
            .navigationTitle(language.text("settings.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(language.text("common.done")) { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private var diagnosticSummary: String {
        [
            "X TERMINIO IOS — diagnóstico local",
            "iOS: \(AppInfo.osVersion)",
            "Build: \(AppInfo.osBuild)",
            "Modelo: \(AppInfo.machineName)",
            "Interfaz: disponible",
            "Acceso avanzado: activo",
            "Escritura en archivos propios: \(workspaceProbeResult)",
            "App Groups: habilitado"
        ].joined(separator: "\n")
    }

    private func probeOwnWorkspace() -> String {
        guard let folder = FileManager.default.urls(for: .cachesDirectory,
                                                    in: .userDomainMask).first else {
            return "Falló: no se encontró Caches propio"
        }
        let temporaryFile = folder.appendingPathComponent(
            "xterminio-probe-\(UUID().uuidString).tmp"
        )
        defer { try? FileManager.default.removeItem(at: temporaryFile) }
        do {
            let expected = Data("X TERMINIO IOS local probe".utf8)
            try expected.write(to: temporaryFile, options: .atomic)
            let received = try Data(contentsOf: temporaryFile)
            return received == expected ? "Correcta" : "Falló: verificación"
        } catch {
            let diagnostic = error as NSError
            return "Falló: \(diagnostic.domain) / \(diagnostic.code)"
        }
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "AppReleaseDisplayVersion") as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? "1.0"
    }

    private func versionLabel(
        _ version: (beta: Int, publicBeta: Int?, build: String)
    ) -> String {
        if let publicBeta = version.publicBeta {
            return language.text(
                "settings.developer_public_beta_build",
                Int64(version.beta),
                Int64(publicBeta),
                version.build
            )
        }
        return language.text(
            "settings.developer_beta_build",
            Int64(version.beta),
            version.build
        )
    }

    @ViewBuilder
    private func creditsRow(name: String, role: String, url: String) -> some View {
        if let destination = URL(string: url) {
            Link(destination: destination) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name)
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text(role)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(AppTheme.accent)
                        .frame(width: 28, height: 28)
                }
                .contentShape(Rectangle())
            }
            .accessibilityLabel(language.text("accessibility.open_profile", name))
        }
    }
}
