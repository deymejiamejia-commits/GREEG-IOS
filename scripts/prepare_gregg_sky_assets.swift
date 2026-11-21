import Foundation
import CryptoKit

struct SkyPackage {
    let filename: String
    let assetName: String
    let slot: String
    let sha256: String
}

let packages: [SkyPackage] = [
    .init(filename: "Cielo Mod Mia Khalifa.3105", assetName: "CieloModMia",
          slot: "MIA", sha256: "0e1cab4dd853b0365e9ecee54b70492e3e7edfd6e7d7af410ea41fade4250d56"),
    .init(filename: "Cielo Mod Scarface.3105", assetName: "CieloModScarface",
          slot: "SCARFACE", sha256: "cfe32f2242e9f789ad836eaad763b65f31d1b47a517ba548117a0736d9eec938"),
    .init(filename: "CIELO MOD CARTAS.3105", assetName: "CieloModCartas",
          slot: "CARTAS", sha256: "33b150daaf7bf7577298a76bad6802f29625ba9928b68bc6127176b8f8a39afe")
]

guard CommandLine.arguments.count == 2 else {
    fatalError("Uso: swift prepare_gregg_sky_assets.swift <raiz del proyecto>")
}

let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let sourceFolder = root.appendingPathComponent("ThreeOneOSFive/DRTPatches", isDirectory: true)
let assetCatalog = root.appendingPathComponent("ThreeOneOSFive/Assets.xcassets", isDirectory: true)
guard let keyData = Data(base64Encoded: "LyCj47IHO2GDEtMIhDi2nDBOHzSrD0+bJkUU5KHysYk=") else {
    fatalError("Clave de recursos inválida")
}
let key = SymmetricKey(data: keyData)

for package in packages {
    let source = sourceFolder.appendingPathComponent(package.filename)
    let original = try Data(contentsOf: source)
    let digest = SHA256.hash(data: original)
        .map { String(format: "%02x", $0) }.joined()
    guard digest == package.sha256 else {
        fatalError("SHA-256 no coincide: \(package.filename)")
    }

    let aad = Data("DRTAssetSky/\(package.slot)".utf8)
    let sealed = try AES.GCM.seal(original, using: key, authenticating: aad)
    guard let encrypted = sealed.combined else {
        fatalError("No se pudo preparar \(package.assetName)")
    }

    let folder = assetCatalog.appendingPathComponent("\(package.assetName).dataset", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try encrypted.write(to: folder.appendingPathComponent("contents.bin"), options: .atomic)
    let metadata = """
    {
      "data": [{ "filename": "contents.bin", "idiom": "universal" }],
      "info": { "author": "xcode", "version": 1 }
    }
    """
    try Data(metadata.utf8).write(to: folder.appendingPathComponent("Contents.json"), options: .atomic)
    print("Recurso preparado: \(package.assetName)")
}
