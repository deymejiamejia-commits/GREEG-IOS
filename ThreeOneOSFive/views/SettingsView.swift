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
    @State private var expandedIOSVersion: String? = "iOS 16"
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
                            Text("BLAZED X").font(.headline.weight(.black))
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
                    NavigationLink {
                        IOSVersionCatalogView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "square.stack.3d.up.fill")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(AppTheme.accent)
                                .frame(width: 42, height: 42)
                                .background(AppTheme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("CATÁLOGO DE VERSIONES iOS")
                                    .font(.system(size: 13, weight: .black))
                                    .foregroundStyle(.primary)
                                Text("iOS 16 · 17 · 18 · 26 · 27")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("ABRIR")
                                .font(.system(size: 10, weight: .black, design: .monospaced))
                                .foregroundStyle(AppTheme.accent)
                        }
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                } header: {
                    Text("COMPATIBILIDAD")
                } footer: {
                    Text("Consulta las versiones catalogadas y sus rangos de compatibilidad.")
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
                    Text("Diagnóstico BLAZED X")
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
            "BLAZED X — diagnóstico local",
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
            let expected = Data("BLAZED X local probe".utf8)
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


private struct IOSVersionCatalogView: View {
    @State private var expandedIOSVersion: String? = "iOS 17"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("CATÁLOGO iOS")
                        .font(.system(size: 25, weight: .black, design: .rounded))
                    Text("Selecciona una versión principal para consultar las versiones menores admitidas y su estado.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                catalogContent
                VStack(alignment: .leading, spacing: 6) {
                    Text("BUILD DEL DISPOSITIVO")
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .foregroundStyle(AppTheme.accent)
                    Text("\(AppInfo.osVersion) · \(AppInfo.osBuild)")
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                    Text("El identificador Build mostrado corresponde al iPhone actual. No se asignan Build inventados a otras versiones.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
            }
            .padding(18)
        }
        .background(AppTheme.pageBackground.ignoresSafeArea())
        .navigationTitle("Versiones iOS")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var catalogContent: some View {
        let versions: [(name: String, range: String, status: String, detail: String, symbol: String)] = [
            ("iOS 16", "Versión mínima de la interfaz", "BASE COMPATIBLE",
             "La app declara iOS 16 como versión mínima. La política actual no especifica identificadores de compilación avanzada para esta versión.",
             "iphone"),
            ("iOS 17", ExploitSupportPolicy.verifiedIOS17Range, "RANGO VERIFICADO",
             "Rango de versión registrado en la política de compatibilidad: iOS 17.0 a 17.7.x. Los identificadores Build individuales no están enumerados en el catálogo.",
             "checkmark.seal.fill"),
            ("iOS 18", ExploitSupportPolicy.verifiedIOS18Range, "RANGO VERIFICADO",
             "Rango de versión registrado en la política de compatibilidad: iOS 18.0 a 18.7.1. Los identificadores Build individuales no están enumerados en el catálogo.",
             "checkmark.seal.fill"),
            ("iOS 26", "\(ExploitSupportPolicy.verifiedIOS26BadQueryRange) · \(ExploitSupportPolicy.verifiedIOS26WorseQueryRange)", "RANGOS CATALOGADOS",
             "La política separa iOS 26.0–26.6.1 y 26.7–26.7.2 en dos rutas de diagnóstico distintas. La ficha no contiene los códigos Build individuales.",
             "square.stack.3d.up.fill"),
            ("iOS 27", ExploitSupportPolicy.ios27PublicTestVersions.joined(separator: " · "), "PRUEBAS PÚBLICAS",
             "Versiones públicas listadas: iOS 27.0, 27.1, 27.2 y 27.3. La política contempla la ruta worse_query hasta 27.3; los identificadores Build individuales no están enumerados.",
             "flask.fill")
        ]
        return VStack(spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(AppTheme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("COMPATIBILIDAD DEL SISTEMA")
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                        .tracking(1.1)
                    Text("Selecciona una versión para ver su ficha")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Text("\(versions.count) FICHAS")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(AppTheme.accent)
            }
            .padding(.bottom, 3)

            ForEach(Array(versions.enumerated()), id: \.offset) { entry in
                let item = entry.element
                let expanded = expandedIOSVersion == item.name
                VStack(spacing: 0) {
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.82)) {
                            expandedIOSVersion = expanded ? nil : item.name
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 42, height: 42)
                                .background(AppTheme.accent.opacity(0.18), in: RoundedRectangle(cornerRadius: 13))
                                .overlay(RoundedRectangle(cornerRadius: 13)
                                    .strokeBorder(AppTheme.accent.opacity(0.42), lineWidth: 1))
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 7) {
                                    Text(item.name)
                                        .font(.system(size: 16, weight: .black))
                                        .foregroundStyle(.primary)
                                    Text(item.status)
                                        .font(.system(size: 8, weight: .heavy, design: .monospaced))
                                        .tracking(0.4)
                                        .foregroundStyle(AppTheme.accent)
                                }
                                Text(item.range)
                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 12, weight: .black))
                                .foregroundStyle(AppTheme.accent)
                                .frame(width: 28, height: 28)
                                .background(AppTheme.accent.opacity(0.10), in: Circle())
                        }
                        .padding(12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if expanded {
                        VStack(alignment: .leading, spacing: 9) {
                            Text(item.detail)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Divider().overlay(AppTheme.accent.opacity(0.25))
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "number")
                                    .foregroundStyle(AppTheme.accent)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("BUILD INSTALADA EN ESTE IPHONE")
                                        .font(.system(size: 8, weight: .black, design: .monospaced))
                                        .tracking(0.7)
                                        .foregroundStyle(.secondary)
                                    Text("\(AppInfo.osVersion) · \(AppInfo.osBuild)")
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .foregroundStyle(.primary)
                                }
                                Spacer(minLength: 0)
                            }
                            Text("No se muestran códigos Build de otras versiones cuando no están definidos en la política del proyecto.")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 13)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .background {
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .fill(LinearGradient(colors: [
                            AppTheme.accent.opacity(expanded ? 0.13 : 0.075),
                            Color.primary.opacity(0.025)
                        ], startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .strokeBorder(AppTheme.accent.opacity(expanded ? 0.48 : 0.20), lineWidth: 1))
                .shadow(color: AppTheme.accent.opacity(expanded ? 0.13 : 0.04), radius: expanded ? 12 : 4, y: 3)
            }
        }
        .padding(.vertical, 6)
    }

}
