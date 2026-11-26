import Foundation

enum ExploitSupportPolicy {
    static func supportsApplication(major: Int) -> Bool {
        major >= 16
    }

    static let verifiedIOS17Range = "17.0–17.7.x"
    static let verifiedIOS18Range = "18.0–18.7.1"
    static let verifiedIOS26Range = "26.0–26.6.1"

    static let ios27PublicTestVersions = ["27.0", "27.0.1", "27.1", "27.2", "27.2.1", "27.3"]

    static func isIOS27PublicTestVersion(major: Int, minor: Int, patch: Int) -> Bool {
        guard major == 27 else { return false }
        let versionString = patch > 0 ? "\(major).\(minor).\(patch)" : "\(major).\(minor)"
        return ios27PublicTestVersions.contains(versionString) || minor <= 3
    }

    static func appIOS27Notice(major: Int, minor: Int, patch: Int) -> String? {
        guard major == 27 else { return nil }
        let formatted = patch > 0 ? "\(major).\(minor).\(patch)" : "\(major).\(minor)"
        return "iOS \(formatted): interfaz habilitada; requiere acceso de contenedor verificado"
    }

    static let recognizedIOS27Builds: [(major: Int, minor: Int, patch: Int, build: String, label: String)] = [
        // iOS 27.0
        (27, 0, 0, "24A5355q", "iOS 27.0"),
        (27, 0, 0, "24A5370h", "iOS 27.0"),
        (27, 0, 0, "24A5380h", "iOS 27.0"),
        (27, 0, 0, "24A5390f", "iOS 27.0"),
        (27, 0, 0, "24A5408d", "iOS 27.0"),
        (27, 0, 0, "24A5418b", "iOS 27.0"),
        (27, 0, 0, "24A5424a", "iOS 27.0"),
        (27, 0, 0, "24A5430a", "iOS 27.0"),
        (27, 0, 0, "24A343", "iOS 27.0"),
        (27, 0, 0, "24A349", "iOS 27.0"),
        (27, 0, 0, "24A388", "iOS 27.0"),
        (27, 0, 0, "24A391", "iOS 27.0"),
        (27, 0, 0, "24A400", "iOS 27.0"),
        (27, 0, 0, "24A425", "iOS 27.0"),
        (27, 0, 0, "24A427", "iOS 27.0"),
        (27, 0, 0, "24A435", "iOS 27.0"),
        (27, 0, 0, "24A437", "iOS 27.0"),
        (27, 0, 0, "24A8428", "iOS 27.0"),
        // iOS 27.0.1
        (27, 0, 1, "24A445", "iOS 27.0.1"),
        (27, 0, 1, "24A446", "iOS 27.0.1"),
        // iOS 27.1
        (27, 1, 0, "24A94229", "iOS 27.1"),
        (27, 1, 0, "24A94232", "iOS 27.1"),
        (27, 1, 0, "24A94425", "iOS 27.1"),
        // iOS 27.2
        (27, 2, 0, "24B115", "iOS 27.2"),
        (27, 2, 0, "24B119", "iOS 27.2"),
        (27, 2, 0, "24B120", "iOS 27.2"),
        (27, 2, 0, "24B5084k", "iOS 27.2"),
        (27, 2, 0, "24B5089g", "iOS 27.2"),
        (27, 2, 0, "24B5099f", "iOS 27.2"),
        (27, 2, 0, "24B5110a", "iOS 27.2"),
        (27, 2, 0, "24B91020", "iOS 27.2"),
        // iOS 27.2.1
        (27, 2, 1, "24B156", "iOS 27.2.1"),
        (27, 2, 1, "24B91034", "iOS 27.2.1"),
        // iOS 27.3
        (27, 3, 0, "24C5037i", "iOS 27.3")
    ]

    static func recognizesIOS27Build(major: Int, minor: Int, patch: Int, build: String) -> Bool {
        guard major == 27 else { return false }
        if recognizedIOS27Builds.contains(where: {
            $0.major == major && $0.minor == minor && $0.patch == patch && $0.build == build
        }) {
            return true
        }
        return isIOS27PublicTestVersion(major: major, minor: minor, patch: patch)
    }

    static func supportsAppBuild(major: Int, minor: Int, patch: Int, build: String) -> Bool {
        supportsApplication(major: major)
    }

    static func appBuildCompatibilityNotice(major: Int, minor: Int, patch: Int, build: String) -> String {
        if major == 27 {
            return "iOS 27 (\(build)): catalogada para diagnóstico"
        }
        return supportsAppBuild(major: major, minor: minor, patch: patch, build: build)
            ? "Compilación reconocida para la interfaz"
            : "Compilación no catalogada"
    }

    static let verifiedIOS27Builds: [(beta: Int, publicBeta: Int?, build: String)] = [
        (1, nil, "24A5355q"),
        (2, nil, "24A5370h"),
        (3, 1, "24A5380h"),
        (4, 2, "24A5390f")
    ]

    static func iOS27BetaNumber(for build: String) -> Int? {
        verifiedIOS27Builds.first { $0.build == build }?.beta ?? 1
    }

    static func iOS27PublicBetaNumber(for build: String) -> Int? {
        verifiedIOS27Builds.first { $0.build == build }?.publicBeta
    }

    static func supportsKernelExploit(major: Int, minor: Int, patch: Int) -> Bool {
        guard minor >= 0, patch >= 0 else { return false }
        if major == 17 { return minor <= 7 }
        if major == 18 { return minor < 7 || (minor == 7 && patch <= 1) }

        // offsets_init() in kexploit/offsets.m rejects every version >= 26.1.
        // Keep this chain limited to the actual 26.0.x offset table; iOS 27+
        // may still launch the app, but must not be reported as exploit-ready.
        if major == 26 { return minor == 0 }
        return false
    }

    static func isSupported(major: Int, minor: Int, patch: Int, build: String) -> Bool {
        supportsKernelExploit(major: major, minor: minor, patch: patch)
    }
}
