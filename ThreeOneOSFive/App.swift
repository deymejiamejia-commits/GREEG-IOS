import Foundation
import AVKit
import AppIntents
import SwiftUI
import UIKit
import CoreLocation

@main
struct ThreeOneOSFiveApp: App {
    @StateObject private var appState = AppState()
    // Proveedor inyectable para recursos propios; independiente del motor de parches.
    @StateObject private var patchDraftCoordinator = PatchDraftCoordinator()
    @StateObject private var fileOperationCoordinator = FileOperationCoordinator()
    @StateObject private var patchStore = PatchProjectStore()
    @StateObject private var repositoryStore = PackageRepositoryStore()
    @AppStorage(AppLanguage.storageKey) private var languageCode = AppLanguage.english.rawValue
    @State private var showVMStoreStartup = false
    @State private var maintenanceStatus: ITunesVisualMaintenanceStatus?
    @State private var maintenanceConnectionFailed = false
    // Inicio directo: no mostrar asistente de versiones ni datos técnicos.
    @State private var gateOpened = false
    @State private var showAttribution = false
    @State private var updateOffer: AppUpdateChecker.Offer?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init() {
        setupLogCapture()
        log("app: 3105 launching — iOS \(AppInfo.osVersion) (\(AppInfo.osBuild)) \(AppInfo.machineName)")
    }

    private var language: AppLanguage {
        AppLanguage(rawValue: languageCode) ?? .english
    }

    private func checkForUpdate() {
        Task {
            guard let offer = await AppUpdateChecker.check() else { return }
            await MainActor.run { updateOffer = offer }
        }
    }


    @MainActor
    private func refreshMaintenanceStatus() async {
        do {
            let url = URL(string: "https://klyjjjebzsahehqrlenz.supabase.co/rest/v1/itunes_maintenance_status?id=eq.1&select=enabled,message")!
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
            request.setValue("sb_publishable_6LvHbp6JfrfU0TeOnJw0JQ_t6aNcqwf", forHTTPHeaderField: "apikey")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard !Task.isCancelled else { return }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let status = try JSONDecoder().decode([ITunesVisualMaintenanceStatus].self, from: data).first else {
                throw URLError(.badServerResponse)
            }
            maintenanceStatus = status
            maintenanceConnectionFailed = false
            if !status.enabled { showAttribution = false; updateOffer = nil }
        } catch {
            guard !Task.isCancelled else { return }
            maintenanceConnectionFailed = true
        }
    }

    var body: some Scene {
        WindowGroup {
            // No cargar servicios, visores 3D ni recursos de usuario
            // debajo del splash: reduce el trabajo de inicio en iPhone.
            Group {
                ZStack {
                        if maintenanceStatus?.enabled != true {
                            ITunesVisualMaintenanceView(
                                message: maintenanceStatus?.message,
                                connectionFailed: maintenanceConnectionFailed
                            )
                        } else if showVMStoreStartup {
                            VMStoreStartupView()
                                .transition(.opacity)
                        } else {
                            DRTExternalRootView(onAuthorized: {
                                gateOpened = true
                                appState.detectSupport()
                                checkForUpdate()
                            })
                                .environmentObject(appState)
                                .environmentObject(patchDraftCoordinator)
                                .environmentObject(fileOperationCoordinator)
                                .environmentObject(patchStore)
                                .environmentObject(repositoryStore)
                                .environment(\.appLanguage, language)
                                .environment(\.locale, language.locale)
                        }
                    }
            }
            .task {
                guard showVMStoreStartup else { return }
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                withAnimation(.easeOut(duration: 0.30)) {
                    showVMStoreStartup = false
                }
            }
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                while !Task.isCancelled {
                    await refreshMaintenanceStatus()
                    do { try await Task.sleep(nanoseconds: 10_000_000_000) }
                    catch { return }
                }
            }
            .displayIdentityAttribution(isPresented: $showAttribution, enabled: gateOpened && maintenanceStatus?.enabled == true)
            .sheet(isPresented: $showAttribution) {
                DisplayAttributionSheet()
            }
            .alert(item: $updateOffer) { offer in
                Alert(
                    title: Text(language.text("update.title")),
                    message: Text(language.text("update.message", offer.version)),
                    primaryButton: .default(Text(language.text("update.agree"))) {
                        UIApplication.shared.open(offer.url)
                    },
                    secondaryButton: .cancel(Text(language.text("update.dismiss"))) {
                        AppUpdateChecker.dismiss(version: offer.version)
                    }
                )
            }
            .onAppear {
                if gateOpened {
                    appState.detectSupport()
                    checkForUpdate()
                }
            }
            .onChange(of: scenePhase) { phase in
                guard phase == .active, gateOpened else { return }
                appState.detectSupport()
            }
            .onOpenURL { url in
                patchDraftCoordinator.presentImport(url)
            }
        }
    }
}

private struct ITunesVisualMaintenanceStatus: Decodable {
    let enabled: Bool
    let message: String
}

private struct ITunesVisualMaintenanceView: View {
    let message: String?
    let connectionFailed: Bool

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: message == nil ? "antenna.radiowaves.left.and.right" : "wrench.and.screwdriver.fill")
                    .font(.system(size: 48, weight: .semibold))
                    .foregroundStyle(.green)
                Text(message == nil ? (connectionFailed ? "ESTADO NO DISPONIBLE" : "COMPROBANDO ESTADO") : "IPA EN MANTENIMIENTO")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                Text(message ?? (connectionFailed ? "No se pudo comprobar la disponibilidad. Verifica tu conexión." : "Consultando la disponibilidad de ITUNES STORE."))
                    .foregroundStyle(.white.opacity(0.8))
                    .multilineTextAlignment(.center)
                if message == nil && !connectionFailed { ProgressView().tint(.green) }
                Text("Se volverá a comprobar automáticamente.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.55))
                    .multilineTextAlignment(.center)
            }
            .padding(30)
            .frame(maxWidth: 500)
        }
        .preferredColorScheme(.dark)
    }
}

class AppState: ObservableObject {
    @Published var exploitStatus: ExploitStatus = .notStarted
    @Published var unsupportedMessage: String?
    @Published var kernelExploitRunning = false


    var kernelExploitApplicable: Bool {
        KernelExploit.isApplicable(
            major: AppInfo.versionTuple.major,
            minor: AppInfo.versionTuple.minor,
            patch: AppInfo.versionTuple.patch,
            build: AppInfo.osBuild
        )
    }

    var isSupported: Bool { unsupportedMessage == nil }

    func detectSupport() {
        let v = AppInfo.versionTuple
        // La app se puede abrir sin permisos especiales en iOS 16 o posterior.
        // Los permisos avanzados se comprueban por separado para cada build.
        let appSupported = ExploitSupportPolicy.supportsApplication(major: v.major)
        unsupportedMessage = appSupported ? nil : "iOS \(AppInfo.osVersion) (\(AppInfo.osBuild))"
        if let unsupportedMessage {
            exploitStatus = .unsupported(unsupportedMessage)
            return
        }

#if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--simulate-access") {
            exploitStatus = .success(method: "Simulator preview")
            return
        }
#endif

        guard kernelExploitApplicable else {
            let notice = ExploitSupportPolicy.appIOS27Notice(
                major: v.major,
                minor: v.minor,
                patch: v.patch
            ) ?? "Acceso avanzado no verificado en iOS \(AppInfo.osVersion)"
            exploitStatus = .unsupported("\(notice) (\(AppInfo.osBuild))")
            log("app: \(notice) (\(AppInfo.osBuild)); no privileged access has been demonstrated")
            return
        }

        // No lanzar acceso avanzado al validar la key.
        // Se activará solo cuando el usuario solicite una función compatible.
    }

    private func refreshKernelExploitStatus() {
        guard !kernelExploitRunning else { return }

        // iOS < 26: kernel R/W success persists (no sandbox probe)
        // iOS >= 26: verify full sandbox escape is still active
        if KernelExploit.requiresSandboxEscape {
            if KernelExploit.hasSandboxAccess() {
                if !exploitStatus.isSuccess {
                    exploitStatus = .success(method: "kexploit")
                    log("app: existing sandbox access is still active; skipping kernel exploit")
                }
            } else if exploitStatus.isSuccess {
                exploitStatus = .notStarted
                log("app: sandbox access is no longer active")
            }
        }
    }

    func runKernelExploitIfNeeded() {
        // No ejecutar rutinas de bajo nivel en builds que no se han probado.
        guard kernelExploitApplicable else {
            exploitStatus = .unsupported("Acceso avanzado no verificado en iOS \(AppInfo.osVersion) (\(AppInfo.osBuild))")
            return
        }
        refreshKernelExploitStatus()
        guard !kernelExploitRunning,
              !exploitStatus.isSuccess,
              !exploitStatus.isFailed else { return }
        kernelExploitRunning = true
        exploitStatus = .notStarted
        log("app: running kernel exploit on background...")
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = KernelExploit.run()
            DispatchQueue.main.async {
                self.kernelExploitRunning = false
                if ok {
                    self.exploitStatus = .success(method: "kexploit")
                    if KernelExploit.requiresSandboxEscape {
                        log("app: kernel exploit success — sandbox access verified")
                    } else {
                        log("app: kernel exploit success — kernel access active")
                    }
                } else {
                    self.exploitStatus = .failed(method: "kexploit", code: -1)
                    log("app: kernel exploit failed — relaunch the app before retrying")
                }
            }
        }
    }
}


// MARK: - ITUNES STORE IOS compass experience
// Visual navigation control. Coordinates are shown only with location permission.
// Brújula Lucio Cheats: rumbo físico del iPhone; servicios 3105 intactos.
final class CompassHeadingObserver: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var locationDescription = "Ubicación desactivada"
    @Published private(set) var coordinatesDescription = "Activa la ubicación para ver tu posición"
    @Published private(set) var altitudeDescription = ""
    @Published private(set) var headingDegrees: Double?
    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var lastGeocodedLocation: CLLocation?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 100
    }

    func start() {
        if CLLocationManager.headingAvailable() {
            manager.headingFilter = 1
            manager.startUpdatingHeading()
        }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            manager.startUpdatingLocation()
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .restricted, .denied:
            locationDescription = "Ubicación no disponible"
            coordinatesDescription = "Permiso de ubicación desactivado"
        @unknown default:
            locationDescription = "Ubicación no disponible"
        }
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        guard newHeading.headingAccuracy >= 0 else { return }
        let next = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        headingDegrees = next
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .authorizedWhenInUse ||
            manager.authorizationStatus == .authorizedAlways {
            manager.startUpdatingLocation()
        } else if manager.authorizationStatus == .denied ||
                    manager.authorizationStatus == .restricted {
            locationDescription = "Ubicación no disponible"
            coordinatesDescription = "Permiso de ubicación desactivado"
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last, location.horizontalAccuracy >= 0 else { return }
        let latitude = location.coordinate.latitude
        let longitude = location.coordinate.longitude
        coordinatesDescription = String(format: "%.5f° %@   %.5f° %@",
            abs(latitude), latitude >= 0 ? "N" : "S",
            abs(longitude), longitude >= 0 ? "E" : "O")
        altitudeDescription = String(format: "%.0f metros de altitud", location.altitude)
        if let previous = lastGeocodedLocation, location.distance(from: previous) < 500 {
            return
        }
        guard !geocoder.isGeocoding else { return }
        lastGeocodedLocation = location
        geocoder.reverseGeocodeLocation(location) { [weak self] placemarks, _ in
            let place = placemarks?.first
            let parts = [place?.locality, place?.administrativeArea, place?.country]
                .compactMap { $0 }
            DispatchQueue.main.async {
                self?.locationDescription = parts.isEmpty ? "Ubicación aproximada" : parts.joined(separator: ", ")
            }
        }
    }
}

struct CompassEntryGate: View {
    let onUnlocked: () -> Void
    @StateObject private var location = CompassHeadingObserver()
    @State private var dial: Double = 0
    @State private var gestureStart: Double?
    @State private var alreadyUnlocked = false
    @Environment(\.scenePhase) private var scenePhase

    private var degrees: Int {
        (Int(dial.rounded()) % 360 + 360) % 360
    }
    private var direction: String {
        switch degrees {
        case 23..<68: return "NE"
        case 68..<113: return "E"
        case 113..<158: return "SE"
        case 158..<203: return "S"
        case 203..<248: return "SO"
        case 248..<293: return "O"
        case 293..<338: return "NO"
        default: return "N"
        }
    }
    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 0) {
                    Spacer(minLength: 35)

                    compassFace
                        .frame(width: min(geo.size.width - 18, 380),
                               height: min(geo.size.width - 18, 380))

                    Spacer(minLength: 20)

                    Text("\(degrees)° \(direction)")
                        .font(.system(size: min(geo.size.width * 0.17, 76),
                                      weight: .ultraLight, design: .default))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())
                        .padding(.bottom, 40)

                    VStack(spacing: 9) {
                        Text(location.coordinatesDescription)
                            .font(.system(size: 15, weight: .medium, design: .rounded))
                        Text(location.locationDescription)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                        if !location.altitudeDescription.isEmpty {
                            Text(location.altitudeDescription)
                                .font(.system(size: 14, weight: .medium, design: .rounded))
                        }
                    }
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 45)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .overlay(alignment: .topTrailing) {
            Image("VMStoreBrand")
                .resizable()
                .scaledToFit()
                .frame(width: 55, height: 55)
                .padding(.top, 5)
                .padding(.trailing, 9)
                .accessibilityLabel("Logo ITUNES STORE")
        }
        .preferredColorScheme(.dark)
        .onAppear { location.start() }
        .onDisappear { location.stop() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { location.start() }
            else { location.stop() }
        }
        .onChange(of: location.headingDegrees) { next in
            guard let next else { return }
            dial = next
            let deviation = abs((next - 67 + 540).truncatingRemainder(dividingBy: 360) - 180)
            guard deviation <= 5, !alreadyUnlocked else { return }
            alreadyUnlocked = true
            location.stop()
            onUnlocked()
        }
    }

    private var compassFace: some View {
        GeometryReader { geo in
            let radius = min(geo.size.width, geo.size.height) / 2
            ZStack {
                ForEach(0..<180, id: \.self) { tick in
                    Rectangle()
                        .fill(Color.white.opacity(tick % 15 == 0 ? 1 : 0.76))
                        .frame(width: tick % 15 == 0 ? 2 : 1,
                               height: tick % 15 == 0 ? 17 : 10)
                        .offset(y: -(radius - 22))
                        .rotationEffect(.degrees(Double(tick * 2) - dial))
                }

                ForEach(0..<12, id: \.self) { number in
                    Text("\(number * 30)")
                        .font(.system(size: 14, weight: .regular, design: .rounded))
                        .foregroundStyle(.white)
                        .offset(y: -(radius - 2))
                        .rotationEffect(.degrees(Double(number * 30) - dial))
                }

                Circle()
                    .fill(Color(white: 0.13))
                    .frame(width: radius * 0.68, height: radius * 0.68)

                Rectangle()
                    .fill(Color.white.opacity(0.6))
                    .frame(width: 1, height: radius * 1.03)

                Rectangle()
                    .fill(Color.white.opacity(0.6))
                    .frame(width: radius * 1.03, height: 1)

                ForEach(0..<4, id: \.self) { number in
                    Text(["N", "E", "S", "O"][number])
                        .font(.system(size: 24, weight: .semibold, design: .rounded))
                        .foregroundColor(.white)
                        .offset(y: -radius * 0.66)
                        .rotationEffect(.degrees(Double(number * 90) - dial))
                }

                Image(systemName: "plus")
                    .font(.system(size: 25, weight: .ultraLight))
                    .foregroundStyle(Color.white.opacity(0.72))

                Image(systemName: "triangle.fill")
                    .font(.system(size: 16))
                    .rotationEffect(.degrees(90))
                    .foregroundStyle(.red)
                    .offset(x: -radius + 5, y: 0)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Circle())

        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Brújula interactiva")
        .accessibilityValue("\(degrees) grados")
        .accessibilityHint("Gira físicamente el iPhone para mover la brújula")
    }
}



// Pantalla breve de arranque de VM STORE. Es una animación visual, no
// una verificación ficticia de permisos ni de versión de iOS.
private struct VMStoreStartupView: View {
    @State private var animating = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            RadialGradient(
                colors: [Color(red: 0.17, green: 0.03, blue: 0.22), .black],
                center: .center, startRadius: 16, endRadius: 440
            )
            .ignoresSafeArea()

            VStack(spacing: 24) {
                Spacer()
                Image(systemName: "apple.logo")
                    .font(.system(size: 46, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .shadow(color: .white.opacity(0.4), radius: 13)

                Text("ITUNES STORE")
                    .font(.system(size: 36, weight: .black, design: .rounded))
                    .tracking(2.6)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color(red: 1, green: 0.94, blue: 0.65),
                                     Color(red: 0.95, green: 0.68, blue: 0.12),
                                     Color(red: 0.57, green: 0.27, blue: 0.03)],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                    .shadow(color: .purple.opacity(0.9), radius: 15)

                Text("INICIANDO")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .tracking(3)
                    .foregroundStyle(.white.opacity(0.72))

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.12))
                        .frame(width: 220, height: 5)
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [.purple, .pink, Color(red: 1, green: 0.78, blue: 0.31)],
                                startPoint: .leading, endPoint: .trailing
                            )
                        )
                        .frame(width: animating ? 220 : 8, height: 5)
                        .shadow(color: .purple.opacity(0.9), radius: 10)
                }
                .animation(.easeInOut(duration: 2.15), value: animating)
                Spacer()
                Text("ITUNES STORE  •  iOS")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(.white.opacity(0.40))
                    .padding(.bottom, 35)
            }
        }
        .onAppear { animating = true }
        .accessibilityLabel("ITUNES STORE iniciando")
    }
}


@available(iOS 16.0, *)
struct ITunesStoreActivateVoiceIntent: AppIntent {
    static var title: LocalizedStringResource = "Activar ITUNES STORE"
    static var description = IntentDescription("Aplica las opciones que dejaste seleccionadas en ITUNES STORE.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let ids = UserDefaults.standard.stringArray(forKey: "nexus.3105.voice.selection.v1") ?? [
            UserDefaults.standard.string(forKey: "nexus.3105.shortcut.aim.selection.v1"),
            UserDefaults.standard.string(forKey: "nexus.3105.shortcut.hologram.selection.v1")
        ].compactMap { $0 }.filter { $0 != "__NONE__" }
        let slots = ids.compactMap { DRTBundledPatchSlot(rawValue: $0) }
        guard !slots.isEmpty, slots.count == ids.count,
              Set(slots.map { String(describing: $0.group) }).count == slots.count else {
            return .result(dialog: "Abre ITUNES STORE y selecciona primero tus opciones. Después di: activar ITUNES STORE.")
        }
        do {
            let previousIDs = UserDefaults.standard.stringArray(forKey: "greeg.3105.ui-activated-slots.v1") ?? []
            let selectedGroups = Set(slots.map { String(describing: $0.group) })
            let retained = previousIDs.compactMap { DRTBundledPatchSlot(rawValue: $0) }
                .filter { !selectedGroups.contains(String(describing: $0.group)) }
            try DRTCombinedPatchCoordinator.apply(slots)
            UserDefaults.standard.set((retained + slots).map(\.rawValue), forKey: "greeg.3105.ui-activated-slots.v1")
            return .result(dialog: "ITUNES STORE activado correctamente.")
        } catch {
            return .result(dialog: "No se pudo activar ITUNES STORE: \(error.localizedDescription)")
        }
    }
}

@available(iOS 16.0, *)
struct ITunesStoreDeactivateVoiceIntent: AppIntent {
    static var title: LocalizedStringResource = "Desactivar ITUNES STORE"
    static var description = IntentDescription("Restaura los archivos originales de la última combinación activada.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let ids = UserDefaults.standard.stringArray(forKey: "greeg.3105.ui-activated-slots.v1") ?? []
        let slots = ids.compactMap { DRTBundledPatchSlot(rawValue: $0) }
        guard !slots.isEmpty, slots.count == ids.count else {
            return .result(dialog: "No hay una combinación de ITUNES STORE registrada como activada.")
        }
        do {
            let restored = try DRTCombinedPatchCoordinator.deactivate(slots)
            UserDefaults.standard.removeObject(forKey: "greeg.3105.ui-activated-slots.v1")
            return .result(dialog: "ITUNES STORE desactivado. Elementos restaurados: \(restored).")
        } catch {
            return .result(dialog: "No se pudo desactivar ITUNES STORE: \(error.localizedDescription)")
        }
    }
}

@available(iOS 16.0, *)
struct ITunesStoreVoiceShortcuts: AppShortcutsProvider {
    @AppShortcutsBuilder
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ITunesStoreActivateVoiceIntent(),
            phrases: ["Activar \(.applicationName)"],
            shortTitle: "Activar",
            systemImageName: "bolt.fill"
        )
        AppShortcut(
            intent: ITunesStoreDeactivateVoiceIntent(),
            phrases: ["Desactivar \(.applicationName)"],
            shortTitle: "Desactivar",
            systemImageName: "power"
        )
    }
}
