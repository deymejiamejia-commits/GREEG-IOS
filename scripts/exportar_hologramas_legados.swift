import Foundation
import CryptoKit

// Migra una sola vez los cuatro hologramas antiguos al Storage PRIVADO.
// Ejecutar únicamente en un runner autorizado; jamás subir el resultado
// descifrado a Git. La clave existente se lee del fuente ya publicado
// porque este es un paso de transición que permitirá retirarla después.
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let source = root.appendingPathComponent("ThreeOneOSFive/DRTBundledPatchService.swift")
let raw = try String(contentsOf: source, encoding: .utf8)
guard let keyLine = raw.split(separator: "\n").first(where: {
    $0.contains("private static let vaultKey = Data(base64Encoded:")
}) else { fatalError("No se encontró la clave del bundle antiguo") }
let quoted = keyLine.split(separator: "\"")
guard quoted.count >= 2, let key = Data(base64Encoded: String(quoted[1])),
      key.count == 32 else { fatalError("Clave del bundle incorrecta") }
let output = root.appendingPathComponent("legacy-migration-artifact")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

struct Entry {
    let key: String
    let expected: String
}
let names = [
    Entry(key: "PABLO", expected: "89ea297e3556fcbf37e170472a0fd839113de19f3a615d2acfeee8efd7ac62ed"),
    Entry(key: "NEBLUSA", expected: "57c13e4b9335782089aa702c5925292e6ab5750e8d07f713935bb147469a0416"),
    Entry(key: "CUADROS", expected: "b3df8a3c740835fb2b71efa8eea426299d6a6549a38a460221d36fe34a323a6c"),
    Entry(key: "TOCINO", expected: "7ebdf3116399f27905193b4ac5f8975b6a7cb9249986d8a54c43767f00f1cad9")
]
let assets = root.appendingPathComponent("ThreeOneOSFive/Assets.xcassets")
var mapping: [String: [String: String]] = [:]

for entry in names {
    let ids = entry.key == "PABLO" ? ["DRTVaultPablo"] :
        (1...7).map { "DRTVault\(entry.key.capitalized)Part\($0)" }
    var sealed = Data()
    for id in ids {
        let part = assets.appendingPathComponent("\(id).dataset/contents.bin")
        sealed.append(try Data(contentsOf: part))
    }
    let box = try AES.GCM.SealedBox(combined: sealed)
    let plain = try AES.GCM.open(
        box, using: SymmetricKey(data: key),
        authenticating: Data("DRTAssetVault/\(entry.key)".utf8)
    )
    let actual = SHA256.hash(data: plain).map { String(format: "%02x", $0) }.joined()
    guard actual == entry.expected,
          plain.starts(with: Data("3105PATCH\0".utf8))
    else { fatalError("Validación falló: \(entry.key)") }

    let remoteName = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() + ".bin"
    let path = output.appendingPathComponent(remoteName)
    try plain.write(to: path, options: .atomic)
    mapping["patch_\(entry.key.lowercased())"] = [
        "filename": remoteName, "sha256": actual
    ]
    print("\(entry.key): validado \(plain.count) bytes")
}
let manifest = try JSONSerialization.data(withJSONObject: mapping, options: [.prettyPrinted, .sortedKeys])
try manifest.write(to: output.appendingPathComponent("catalogo_4_antiguos.json"), options: .atomic)
print("Listos 4 paquetes: sube los .bin a ARCHIVOS_PARA_SUBIR y NO hagas commit de estos archivos.")
