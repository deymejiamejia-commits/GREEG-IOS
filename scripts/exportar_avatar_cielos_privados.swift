import Foundation
import CryptoKit

// Migracion UNICA de 5 paquetes Avatar + 3 Cielos + 3 vistas previas.
// No publicar ni commitear las salidas. Uso exclusivo por el administrador.
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let text = try String(contentsOf: root.appendingPathComponent("ThreeOneOSFive/DRTBundledPatchService.swift"), encoding: .utf8)
guard let line = text.split(separator: "\n").first(where: {$0.contains("private static let vaultKey = Data(base64Encoded:")}),
      let encoded = line.split(separator: "\"").dropFirst().first,
      let secret = Data(base64Encoded: String(encoded)), secret.count == 32
else { fatalError("La clave local anterior no está disponible para exportación.") }
let key = SymmetricKey(data: secret)
let assets = root.appendingPathComponent("ThreeOneOSFive/Assets.xcassets")
let out = root.appendingPathComponent("resources-private-migration", isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

struct Source {
    let slot: String
    let id: String
    let sha256: String
    let originalFile: String?
}
let sources = [
    Source(slot:"HEAD",id:"patch_head",sha256:"00da0c6314c914b94f870ec99731776c6283bebb0beb0c47ec37fddeb4ed7204",originalFile:nil),
    Source(slot:"NECK",id:"patch_neck",sha256:"e2527dfceb2ac7e5edfdce1d0e27bece7961555d2a7f4d578d10d26caf68087c",originalFile:nil),
    Source(slot:"CHEST",id:"patch_chest",sha256:"649fb189846e4a47e35c52ac96dec12e8c0649a710c9e582c5db936a1530f160",originalFile:nil),
    Source(slot:"MAGIC",id:"patch_magic",sha256:"2d2fdde8465ceb483bba14ac1bfcfcbbaaf173eb87611d68546c2a1e24b78cc0",originalFile:nil),
    Source(slot:"DRAG",id:"patch_drag",sha256:"955e32d69131bd727a87412ed2f1521dfd9fffbf18d84e705f509fed2650ad1d",originalFile:nil),
    Source(slot:"MIA",id:"patch_mia",sha256:"0e1cab4dd853b0365e9ecee54b70492e3e7edfd6e7d7af410ea41fade4250d56",originalFile:"Cielo Mod Mia Khalifa.3105"),
    Source(slot:"SCARFACE",id:"patch_scarface",sha256:"cfe32f2242e9f789ad836eaad763b65f31d1b47a517ba548117a0736d9eec938",originalFile:"Cielo Mod Scarface.3105"),
    Source(slot:"CARTAS",id:"patch_cartas",sha256:"33b150daaf7bf7577298a76bad6802f29625ba9928b68bc6127176b8f8a39afe",originalFile:"CIELO MOD CARTAS.3105")
]
func hexHash(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}
var manifest: [String: [String: String]] = [:]
func save(_ data: Data, id: String) throws {
    let name = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() + ".bin"
    try data.write(to: out.appendingPathComponent(name), options: .atomic)
    manifest[id] = ["path":"ARCHIVOS_PARA_SUBIR/" + name, "sha256":hexHash(data)]
    print("\(id): \(data.count) bytes verificados")
}
for item in sources {
    let plain: Data
    if let source = item.originalFile {
        plain = try Data(contentsOf: root.appendingPathComponent("ThreeOneOSFive/DRTPatches").appendingPathComponent(source))
    } else {
        let assetName = "DRTVault" + item.slot.capitalized
        let encrypted = try Data(contentsOf: assets.appendingPathComponent("\(assetName).dataset/contents.bin"))
        plain = try AES.GCM.open(
            AES.GCM.SealedBox(combined: encrypted),
            using: key,
            authenticating: Data("DRTAssetVault/\(item.slot)".utf8))
    }
    guard plain.starts(with: Data("3105PATCH\0".utf8)),
          hexHash(plain) == item.sha256 else {
        fatalError("Paquete dañado o hash desconocido: \(item.id)")
    }
    try save(plain, id: item.id)
}
let images = [
    ("preview_sky_mia", "LucioSkyMia.imageset/LucioSkyMia.jpeg"),
    ("preview_sky_scarface", "LucioSkyScarface.imageset/LucioSkyScarface.jpeg"),
    ("preview_sky_cartas", "LucioSkyCartas.imageset/LucioSkyCartas.jpeg")
]
for (id, name) in images {
    let data = try Data(contentsOf: assets.appendingPathComponent(name))
    guard data.count > 1000 && data.count < 4 * 1024 * 1024,
          data.starts(with: [0xff, 0xd8, 0xff]) else {
        fatalError("Vista previa inválida: \(id)")
    }
    try save(data, id: id)
}
let index = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
try index.write(to: out.appendingPathComponent("catalogo_11_adicionales.json"), options: .atomic)
guard manifest.count == 11 else {fatalError("Exportación incompleta")}
print("11 recursos listos para subir al bucket privado; no incluir el JSON como recurso.")
