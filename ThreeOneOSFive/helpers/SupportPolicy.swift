import Foundation

enum ExploitSupportPolicy {
    // La compatibilidad de la interfaz no implica que existan permisos
    // privilegiados ni habilita acceso a contenedores de otras aplicaciones.
    static func supportsApplication(major: Int) -> Bool { major >= 16 }

    static let ios27PublicTestVersions = ["iOS 27.0", "iOS 27.1", "iOS 27.2", "iOS 27.3"]

    static func isIOS27PublicTestVersion(major: Int, minor: Int, patch: Int) -> Bool {
        major == 27 && (0...3).contains(minor) && patch >= 0
    }

    static func appIOS27Notice(major: Int, minor: Int, patch: Int) -> String? {
        guard major == 27 else { return nil }
        return "iOS 27.\(minor).\(patch): la interfaz está disponible; el acceso avanzado no está verificado"
    }
    static let verifiedIOS17Range = "17.0–17.7.x"
    static let verifiedIOS18Range = "18.0–18.7.1"
    static let verifiedIOS26BadQueryRange = "26.0–26.6.1"
    static let verifiedIOS26WorseQueryRange = "26.6.2–26.7.2"
    static let verifiedIOS27Range = "27.0–27.2.1"

    static func supportsKernelExploit(major: Int, minor: Int, patch: Int) -> Bool {
        guard minor >= 0, patch >= 0 else { return false }

        if major == 17 {
            return minor <= 7
        }

        if major == 18 {
            return minor < 7 || (minor == 7 && patch <= 1)
        }

        // iOS 26.0: los offsets de kernel ya estan en offsets.m (la tabla
        // llega hasta 26.1) y kexploit_opa334 tiene su rama para 26.x. Con
        // bad_query el contenedor de Free Fire se deniega, asi que la cadena
        // de kernel es la via que deja escribir en el juego.
        if major == 26 {
            return minor == 0
        }

        return false
    }

    /// bad_query still works on the builds it was verified for; it is kept as
    /// the primary backend there because it also reaches System Data.
    static func supportsBadQuery(major: Int, minor: Int, patch: Int) -> Bool {
        guard major == 26, minor >= 0, patch >= 0 else { return false }
        return minor < 6 || (minor == 6 && patch <= 1)
    }

    /// worse_query targets iOS 26.0–26.7.2 and 27.x through 27.3.
    /// iOS 27.3 beta 1 was verified working on hardware and is fully
    /// supported (operator-confirmed).
    static func supportsWorseQuery(major: Int, minor: Int, patch: Int) -> Bool {
        guard minor >= 0, patch >= 0 else { return false }
        if major == 26 {
            // 26.6.2 se quedaba sin backend: bad_query solo llega hasta 26.6.1
            // y worse_query arrancaba en 26.7. La tecnica del App Group
            // funciona igual, asi que 26.6.2 entra por worse_query.
            return (minor == 6 && patch >= 2) || (minor == 7 && patch <= 2)
        }
        if major == 27 {
            return minor <= 3
        }
        return false
    }

    /// Kept for the experimental-features gate; no release currently maps
    /// to an experimental tier.
    static func isExperimental(major: Int, minor: Int) -> Bool {
        false
    }

    static func isSupported(major: Int, minor: Int, patch: Int, build: String) -> Bool {
        if supportsKernelExploit(major: major, minor: minor, patch: patch) { return true }
        if supportsBadQuery(major: major, minor: minor, patch: patch) { return true }
        if supportsWorseQuery(major: major, minor: minor, patch: patch) { return true }
        return isExperimental(major: major, minor: minor)
    }
}