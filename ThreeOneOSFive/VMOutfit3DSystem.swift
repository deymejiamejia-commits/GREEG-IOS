import Foundation
import SceneKit
import UIKit
import ImageIO

// MARK: - 1. Normalización de ranuras del perfil

enum VMClothingSlot: String, Codable, CaseIterable {
    case head, mask, top, pants, shoes, facepaint, accessory, backpack

    static func parse(_ value: String) -> VMClothingSlot? {
        let key = value.lowercased()
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
        switch key {
        case "head", "hair", "haircut", "helmet", "hat", "cabeza", "pelo":
            return .head
        case "mask", "facemask", "mascara", "mascarilla":
            return .mask
        case "top", "shirt", "jacket", "upper", "upperbody", "body", "camisa", "torso":
            return .top
        case "pants", "bottom", "lower", "trousers", "pantalon", "pantalones":
            return .pants
        case "shoes", "shoe", "boots", "foot", "feet", "zapatos", "botas":
            return .shoes
        case "facepaint", "face", "makeup", "facial", "pinturafacial":
            return .facepaint
        case "accessory", "accessories", "glasses", "eyewear", "accesorio":
            return .accessory
        case "backpack", "bag", "mochila":
            return .backpack
        default:
            return nil
        }
    }
}

enum VMOutfitProfileNormalizer {
    // Los proveedores pueden devolver un diccionario por ranura o una
    // lista de objetos con itemId + slot. No se adivina la ranura de una
    // lista de números sin esquema documentado: la resuelve el catálogo.
    static func slots(from payload: Any?) -> [String: String] {
        var found: [String: String] = [:]

        func itemID(_ value: Any?) -> String? {
            guard let value else { return nil }
            let raw: Any
            if let obj = value as? [String: Any] {
                guard let candidate = obj["itemId"] ?? obj["item_id"]
                    ?? obj["id"] ?? obj["itemID"] else { return nil }
                raw = candidate
            } else {
                raw = value
            }
            let id = (raw as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? (raw as? NSNumber)?.stringValue ?? ""
            guard (5...15).contains(id.count),
                  id.allSatisfy({ $0.isNumber }) else { return nil }
            return id
        }

        func visit(_ value: Any?, depth: Int) {
            guard depth < 5, let value else { return }
            if let list = value as? [Any] {
                for entry in list { visit(entry, depth: depth + 1) }
                return
            }
            guard let object = value as? [String: Any] else { return }

            // Representación: {"slot":"top","itemId":123456789}.
            if let rawSlot = (object["slot"] ?? object["category"]
                ?? object["part"] ?? object["type"]) as? String,
               let slot = VMClothingSlot.parse(rawSlot),
               let id = itemID(object) {
                found[slot.rawValue] = id
            }

            // Representación: {"head":12345,"top":{"id":67890}}.
            for (rawKey, entry) in object {
                if let slot = VMClothingSlot.parse(rawKey),
                   let id = itemID(entry) {
                    found[slot.rawValue] = id
                }
            }

            // Respuestas anidadas de proveedores habituales.
            for key in ["slots", "equipment", "equipped", "items", "clothes",
                        "ids", "wardrobe", "profileInfo", "inventory",
                        "data", "result"] {
                if let child = object[key] { visit(child, depth: depth + 1) }
            }
        }

        visit(payload, depth: 0)
        return found
    }
}

// MARK: - 2. Consulta Codable por UID, sin alterar los proveedores existentes

/// Admite JSON de perfil normalizado o las estructuras anidadas de las APIs
/// actuales. Se usa como normalizador adicional del URLSession ya existente.
/// Si se configura un endpoint propio, fetch() permite consultarlo directamente.
enum VMOutfitUIDService {
    struct Profile: Codable {
        let uid: String
        let nickname: String
        let region: String
        let clothingIDs: [String]
        let slotIDs: [String: String]
    }

    enum ServiceError: Error {
        case invalidUID, invalidResponse, mismatchedUID, httpStatus(Int)
    }

    private indirect enum JSONValue: Decodable {
        case object([String: JSONValue])
        case array([JSONValue])
        case string(String)
        case null

        init(from decoder: Decoder) throws {
            let single = try decoder.singleValueContainer()
            if single.decodeNil() {
                self = .null
            } else if let object = try? single.decode([String: JSONValue].self) {
                self = .object(object)
            } else if let array = try? single.decode([JSONValue].self) {
                self = .array(array)
            } else if let string = try? single.decode(String.self) {
                self = .string(string)
            } else if let integer = try? single.decode(Int64.self) {
                self = .string(String(integer))
            } else if let number = try? single.decode(Double.self) {
                self = .string(String(number))
            } else if let boolean = try? single.decode(Bool.self) {
                self = .string(String(boolean))
            } else {
                throw DecodingError.dataCorruptedError(
                    in: single, debugDescription: "Tipo JSON no reconocido")
            }
        }

        var object: [String: JSONValue]? {
            guard case let .object(value) = self else { return nil }
            return value
        }

        var string: String? {
            guard case let .string(value) = self else { return nil }
            return value
        }

        var foundationValue: Any {
            switch self {
            case .object(let value):
                return value.mapValues { $0.foundationValue }
            case .array(let value):
                return value.map { $0.foundationValue }
            case .string(let value):
                return value
            case .null:
                return NSNull()
            }
        }
    }

    private static func validatedID(_ value: JSONValue?) -> String? {
        guard let id = value?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              (5...15).contains(id.count),
              id.allSatisfy({ $0.isNumber }) else { return nil }
        return id
    }

    private static func itemIDs(in value: JSONValue?) -> [String] {
        guard let value else { return [] }
        switch value {
        case .array(let array):
            return array.flatMap { itemIDs(in: $0) }
        case .object(let object):
            if let direct = object["itemId"] ?? object["item_id"]
                ?? object["itemID"] ?? object["id"] {
                return itemIDs(in: direct)
            }
            for name in ["ids", "items", "equipped", "clothes"] {
                if let nested = object[name] {
                    let values = itemIDs(in: nested)
                    if !values.isEmpty { return values }
                }
            }
            return []
        case .string:
            return validatedID(value).map { [$0] } ?? []
        case .null:
            return []
        }
    }

    static func decode(_ data: Data, expectedUID: String) throws -> Profile {
        let tree = try JSONDecoder().decode(JSONValue.self, from: data)
        guard let root = tree.object else { throw ServiceError.invalidResponse }
        let outer = root["result"]?.object ?? root["data"]?.object ?? root
        let result = outer["result"]?.object ?? outer
        let info = result["basicInfo"]?.object
            ?? result["accountBasicInfo"]?.object ?? [:]
        let accountID = validatedID(info["accountId"] ?? info["account_id"]
            ?? result["accountId"] ?? result["uid"])
        guard let accountID else { throw ServiceError.invalidResponse }
        guard accountID == expectedUID else { throw ServiceError.mismatchedUID }

        let inventory = result["inventory"]?.object ?? [:]
        let playerProfile = result["profileInfo"]?.object ?? [:]
        let candidates: [JSONValue?] = [
            inventory["clothes"], playerProfile["clothes"], result["clothes"],
            result["slots"], result["equipment"],
            .object(inventory), .object(playerProfile)
        ]
        var clothes: [String] = []
        var slots: [String: String] = [:]
        for value in candidates {
            if let value {
                for (slot, id) in VMOutfitProfileNormalizer.slots(
                    from: value.foundationValue) where slots[slot] == nil {
                    slots[slot] = id
                }
            }
            if clothes.isEmpty { clothes = itemIDs(in: value) }
        }
        if clothes.isEmpty {
            clothes = VMClothingSlot.allCases.compactMap { slots[$0.rawValue] }
        }
        var seen = Set<String>()
        clothes = clothes.filter { seen.insert($0).inserted }
        return Profile(
            uid: accountID,
            nickname: info["nickname"]?.string ?? info["accountName"]?.string
                ?? "Jugador de Free Fire",
            region: info["region"]?.string ?? result["region"]?.string ?? "",
            clothingIDs: clothes,
            slotIDs: slots
        )
    }

    /// Para una API propia: GET endpoint?uid=123456789
    /// No sustituir ni publicar aquí claves privadas de proveedores.
    static func fetch(uid: String, endpoint: URL,
                      session: URLSession = .shared) async throws -> Profile {
        guard (5...15).contains(uid.count),
              uid.allSatisfy({ $0.isNumber }) else {
            throw ServiceError.invalidUID
        }
        guard var components = URLComponents(url: endpoint,
                                             resolvingAgainstBaseURL: false)
        else { throw ServiceError.invalidResponse }
        var params = components.queryItems ?? []
        params.removeAll { $0.name == "uid" }
        params.append(URLQueryItem(name: "uid", value: uid))
        components.queryItems = params
        guard let url = components.url else { throw ServiceError.invalidResponse }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ServiceError.invalidResponse
        }
        guard http.statusCode == 200 else {
            throw ServiceError.httpStatus(http.statusCode)
        }
        guard !data.isEmpty, data.count < 3_000_000 else {
            throw ServiceError.invalidResponse
        }
        return try decode(data, expectedUID: uid)
    }
}

// MARK: - 3. Catálogo local de ID numérico -> recurso SceneKit

private struct VMOutfitAsset: Decodable {
    let slot: VMClothingSlot
    let name: String?
    let scene: String?          // AlokModel/Outfits/archivo.scn, .dae, .obj o .usdz
    let node: String?           // Nodo de prenda ya presente en vm-alok-base
    let baseNode: String?       // Parte base que se oculta solo al cargar otra malla
    let texture: String?        // Assets.xcassets o AlokModel/Outfits/imagen.png
    let material: String?       // Nombre opcional del SCNMaterial a reemplazar
    let procedural: Bool?       // true: geometría 3D original generada en la app
    let style: Int?             // índice de paleta/formato 0...5
    let iconName: String?       // identificador del icono documentado
    let iconURL: String?        // solo proveedor de imágenes autorizado
}

private struct VMOutfitManifest: Decodable {
    let version: Int
    let items: [String: VMOutfitAsset]
    let defaults: [String: VMOutfitAsset]
}

private enum VMOutfitLocalCatalog {
    static let current: VMOutfitManifest = {
        // AlokModel es un folder reference incluido en Copy Bundle Resources.
        // El asset de datos anterior permanece como respaldo de compatibilidad.
        let direct = Bundle.main.url(forResource: "catalogo_ropa",
                                     withExtension: "json",
                                     subdirectory: "AlokModel")
        let bytes = direct.flatMap { try? Data(contentsOf: $0) }
            ?? NSDataAsset(name: "VMOutfitCatalog")?.data
        guard let data = bytes,
              let manifest = try? JSONDecoder().decode(VMOutfitManifest.self,
                                                       from: data),
              manifest.version == 1 else {
            return VMOutfitManifest(version: 1, items: [:], defaults: [:])
        }
        return manifest
    }()

    private static func inferredSlot(for id: String) -> VMClothingSlot? {
        // PATRONES OBSERVADOS en catálogos públicos de ítems Free Fire.
        // No son una especificación oficial y pueden cambiar entre versiones.
        // Los IDs exactos del JSON tienen siempre prioridad.
        switch String(id.prefix(3)) {
        case "203": return .top
        case "204": return .pants
        case "205": return .shoes
        case "904": return .backpack
        case "214": return .facepaint
        case "211":
            // El prefijo 211 corresponde tanto a cabeza como a máscara.
            // Sin metadatos, elegir una categoría SOLO PARA EL PREVIEW.
            let last = Int(id.suffix(1)) ?? 0
            return last.isMultiple(of: 2) ? .head : .mask
        default: return nil
        }
    }

    private static func generated(slot: VMClothingSlot, id: String) -> VMOutfitAsset {
        // Hash de FNV-1a estable entre ejecuciones, a diferencia de hashValue.
        var hash: UInt32 = 2_166_136_261
        for byte in (slot.rawValue + ":" + id).utf8 {
            hash = (hash ^ UInt32(byte)) &* 16_777_619
        }
        return VMOutfitAsset(
            slot: slot, name: "Previsualización 3D aproximada",
            scene: nil, node: nil, baseNode: nil,
            texture: nil, material: nil, procedural: true,
            style: Int(hash % 6), iconName: nil, iconURL: nil
        )
    }

    static func outfit(for slot: VMClothingSlot, ids: [String],
                       explicit: [String: String]) -> VMOutfitAsset? {
        // No inventar ropa si el proveedor no ha devuelto ningún ID.
        if let id = explicit[slot.rawValue] {
            if let known = current.items[id], known.slot == slot {
                return known
            }
            return generated(slot: slot, id: id)
        }
        // Primero IDs identificados exactamente y con tipo verificado.
        for id in ids {
            if let known = current.items[id], known.slot == slot {
                return known
            }
        }
        // Categoría por prefijo: solo preview estilizado, jamás réplica exacta.
        for id in ids where inferredSlot(for: id) == slot {
            return generated(slot: slot, id: id)
        }
        return nil
    }

    static func sceneURL(named file: String) -> URL? {
        let name = file as NSString
        let ext = name.pathExtension.lowercased()
        let stem = name.deletingPathExtension
        guard ["scn", "dae", "obj", "usdz"].contains(ext), !stem.isEmpty,
              stem.allSatisfy({
                  $0.isASCII && ($0.isLetter || $0.isNumber
                                || $0 == "_" || $0 == "-")
              }) else { return nil }
        return Bundle.main.url(forResource: stem, withExtension: ext,
                               subdirectory: "AlokModel/Outfits")
    }

    static func texture(named value: String) -> UIImage? {
        if let asset = UIImage(named: value) { return asset }
        let name = value as NSString
        let ext = name.pathExtension.isEmpty ? "png" : name.pathExtension.lowercased()
        let stem = name.pathExtension.isEmpty ? value : name.deletingPathExtension
        guard ["png", "jpg", "jpeg"].contains(ext), !stem.isEmpty,
              stem.allSatisfy({
                  $0.isASCII && ($0.isLetter || $0.isNumber
                                || $0 == "_" || $0 == "-")
              }),
              let url = Bundle.main.url(forResource: stem, withExtension: ext,
                                        subdirectory: "AlokModel/Outfits")
        else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}

// MARK: - 4. Aplicador SceneKit: ranuras excluyentes, cámara y rig intactos

final class VMOutfit3DCoordinator {
    var appliedSignature = ""
    var sceneIdentity: ObjectIdentifier?
    var previouslyHidden: [SCNNode: Bool] = [:]
    var originalGeometries: [SCNNode: SCNGeometry] = [:]
}

enum VMOutfitSceneRenderer {
    static func update(_ view: SCNView,
                       coordinator: VMOutfit3DCoordinator,
                       uid: String,
                       clothingIDs: [String],
                       explicitSlots: [String: String]) {
        // SwiftUI realiza updateUIView en main. El guard protege llamadas
        // adicionales realizadas desde código de aplicación.
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak view] in
                guard let view else { return }
                update(view, coordinator: coordinator, uid: uid,
                       clothingIDs: clothingIDs, explicitSlots: explicitSlots)
            }
            return
        }
        guard let scene = view.scene,
              let turntable = scene.rootNode.childNode(
                  withName: "vm-alok-turntable", recursively: false),
              let character = turntable.childNode(
                  withName: "vm-alok-base", recursively: false) else { return }

        let orderedSlots = explicitSlots.keys.sorted()
            .map { $0 + "=" + (explicitSlots[$0] ?? "") }
            .joined(separator: ",")
        let signature = uid + "|" + clothingIDs.joined(separator: ",")
            + "|" + orderedSlots
        let sceneID = ObjectIdentifier(scene)
        guard coordinator.sceneIdentity != sceneID
            || coordinator.appliedSignature != signature else { return }

        if coordinator.sceneIdentity != sceneID {
            coordinator.previouslyHidden.removeAll()
            coordinator.originalGeometries.removeAll()
        }
        coordinator.sceneIdentity = sceneID
        coordinator.appliedSignature = signature

        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        // Restaurar el estado exacto que tenía la escena antes del atuendo.
        for (node, original) in coordinator.originalGeometries {
            node.geometry = original
        }
        coordinator.originalGeometries.removeAll()
        for (node, wasHidden) in coordinator.previouslyHidden {
            node.isHidden = wasHidden
        }
        coordinator.previouslyHidden.removeAll()

        for child in Array(turntable.childNodes)
            where child.name?.hasPrefix("vm-outfit-slot-") == true {
            child.removeFromParentNode()
        }
        for child in Array(character.childNodes)
            where child.name?.hasPrefix("vm-outfit-slot-") == true {
            child.removeFromParentNode()
        }

        let catalog = VMOutfitLocalCatalog.current
        let templateNames = Set(
            catalog.items.values.compactMap { $0.node }
            + catalog.defaults.values.compactMap { $0.node })
        // Nunca se oculta el personaje ni el pedestal, solo mallas
        // catalogadas expresamente como prendas alternativas.
        for name in templateNames {
            if let template = character.childNode(withName: name,
                                                  recursively: true) {
                remember(template, coordinator: coordinator)
                template.isHidden = true
            }
        }

        for slot in VMClothingSlot.allCases {
            guard let asset = VMOutfitLocalCatalog.outfit(
                for: slot, ids: clothingIDs, explicit: explicitSlots)
            else { continue }

            var applied = false
            var selectedNode: SCNNode?
            if asset.procedural == true {
                // La malla 3D es nueva y visible, pero NO es una réplica
                // de la prenda real del juego: es una vista estilizada.
                let garment = VMStylizedGarmentFactory.create(
                    slot: slot, style: asset.style ?? 0,
                    character: character, turntable: turntable)
                turntable.addChildNode(garment)
                selectedNode = garment
                applied = true
            } else if let nodeName = asset.node,
               let node = character.childNode(withName: nodeName,
                                               recursively: true) {
                remember(node, coordinator: coordinator)
                node.isHidden = false
                selectedNode = node
                applied = true
                if let texture = asset.texture {
                    _ = paint(texture: texture, material: asset.material,
                              in: node, coordinator: coordinator)
                }
            } else if let filename = asset.scene,
                      let url = VMOutfitLocalCatalog.sceneURL(named: filename),
                      let imported = try? SCNScene(url: url, options: nil),
                      !imported.rootNode.childNodes.isEmpty {
                // Los recursos nuevos deben estar alineados al mismo
                // espacio de coordenadas que el Alok OBJ. No se toca el rig.
                let overlay = SCNNode()
                overlay.name = "vm-outfit-slot-" + slot.rawValue
                for child in imported.rootNode.childNodes {
                    overlay.addChildNode(child.clone())
                }
                if let texture = asset.texture {
                    _ = paint(texture: texture, material: asset.material,
                              in: overlay, coordinator: coordinator)
                }
                character.addChildNode(overlay)
                selectedNode = overlay
                applied = true
            } else if let texture = asset.texture,
                      let baseName = asset.baseNode,
                      let target = character.childNode(withName: baseName,
                                                       recursively: true) {
                // Modo textura únicamente: se modifica una copia de la
                // geometría, sin ocultar ni desprender la parte original.
                applied = paint(texture: texture, material: asset.material,
                                in: target, coordinator: coordinator)
                selectedNode = target
            }

            if applied, let baseName = asset.baseNode,
               let base = character.childNode(withName: baseName,
                                              recursively: true),
               base !== selectedNode {
                remember(base, coordinator: coordinator)
                base.isHidden = true
            }
        }
        SCNTransaction.commit()
    }

    private static func remember(_ node: SCNNode,
                                 coordinator: VMOutfit3DCoordinator) {
        if coordinator.previouslyHidden[node] == nil {
            coordinator.previouslyHidden[node] = node.isHidden
        }
    }

    @discardableResult
    private static func paint(texture name: String, material filter: String?,
                              in root: SCNNode,
                              coordinator: VMOutfit3DCoordinator) -> Bool {
        guard let image = VMOutfitLocalCatalog.texture(named: name) else {
            return false
        }
        var wasChanged = false

        func replaceGeometry(on node: SCNNode) {
            // No reconfigurar SCNSkinner/baseGeometry: las mallas animadas
            // deben estar previamente adaptadas a su esqueleto en el asset.
            guard node.skinner == nil, let geometry = node.geometry,
                  let modified = geometry.copy() as? SCNGeometry else { return }
            var changedHere = false
            modified.materials = geometry.materials.map { original in
                guard filter == nil || original.name == filter else {
                    return original
                }
                let copy = original.copy() as? SCNMaterial ?? SCNMaterial()
                copy.diffuse.contents = image
                changedHere = true
                return copy
            }
            if changedHere {
                if coordinator.originalGeometries[node] == nil {
                    coordinator.originalGeometries[node] = geometry
                }
                node.geometry = modified
                wasChanged = true
            }
        }

        replaceGeometry(on: root)
        root.enumerateChildNodes { node, _ in
            replaceGeometry(on: node)
        }
        return wasChanged
    }
}


// MARK: - 5. Mallas de prendas 3D generadas localmente (sin assets externos)

/// Modelos 3D originales y estilizados. No son los modelos 3D de Garena.
/// Se ubican con las dimensiones REALES del OBJ importado y se agregan al
/// mismo turntable que Alok, para conservar cámara, pivot, rig y giro de 360°.
private enum VMStylizedGarmentFactory {
    private struct BodyBounds {
        var minX: Float = -0.55
        var minY: Float = -1.5
        var minZ: Float = -0.30
        var maxX: Float = 0.55
        var maxY: Float = 1.5
        var maxZ: Float = 0.30

        var height: Float { max(1.4, maxY - minY) }
        var centerX: Float { (minX + maxX) * 0.5 }
        var centerZ: Float { (minZ + maxZ) * 0.5 }
    }

    private static func bounds(for character: SCNNode,
                               in turntable: SCNNode) -> BodyBounds {
        var result = BodyBounds()
        var anyGeometry = false
        character.enumerateChildNodes { node, _ in
            guard node.geometry != nil else { return }
            let box = node.boundingBox
            for x in [box.min.x, box.max.x] {
                for y in [box.min.y, box.max.y] {
                    for z in [box.min.z, box.max.z] {
                        let point = node.convertPosition(SCNVector3(x, y, z),
                                                         to: turntable)
                        guard point.x.isFinite, point.y.isFinite,
                              point.z.isFinite else { continue }
                        if !anyGeometry {
                            result = BodyBounds(
                                minX: point.x, minY: point.y, minZ: point.z,
                                maxX: point.x, maxY: point.y, maxZ: point.z)
                            anyGeometry = true
                        } else {
                            result.minX = min(result.minX, point.x)
                            result.minY = min(result.minY, point.y)
                            result.minZ = min(result.minZ, point.z)
                            result.maxX = max(result.maxX, point.x)
                            result.maxY = max(result.maxY, point.y)
                            result.maxZ = max(result.maxZ, point.z)
                        }
                    }
                }
            }
        }
        return result
    }

    private static func palette(_ style: Int) -> (UIColor, UIColor, UIColor) {
        switch ((style % 6) + 6) % 6 {
        case 0: return (UIColor(red: 0.06, green: 0.78, blue: 0.98, alpha: 1),
                        UIColor(red: 0.04, green: 0.12, blue: 0.25, alpha: 1),
                        UIColor(red: 0.98, green: 0.87, blue: 0.25, alpha: 1))
        case 1: return (UIColor(red: 0.97, green: 0.15, blue: 0.26, alpha: 1),
                        UIColor(red: 0.19, green: 0.07, blue: 0.15, alpha: 1),
                        UIColor(red: 1, green: 0.68, blue: 0.12, alpha: 1))
        case 2: return (UIColor(red: 0.67, green: 0.16, blue: 1, alpha: 1),
                        UIColor(red: 0.10, green: 0.04, blue: 0.25, alpha: 1),
                        UIColor(red: 0.99, green: 0.35, blue: 0.91, alpha: 1))
        case 3: return (UIColor(red: 0.32, green: 0.96, blue: 0.30, alpha: 1),
                        UIColor(red: 0.03, green: 0.23, blue: 0.16, alpha: 1),
                        UIColor(red: 0.93, green: 1, blue: 0.31, alpha: 1))
        case 4: return (UIColor(red: 0.16, green: 0.37, blue: 1, alpha: 1),
                        UIColor(red: 0.05, green: 0.08, blue: 0.23, alpha: 1),
                        UIColor(red: 0.79, green: 0.93, blue: 1, alpha: 1))
        default: return (UIColor(red: 1, green: 0.42, blue: 0.04, alpha: 1),
                        UIColor(red: 0.27, green: 0.09, blue: 0.05, alpha: 1),
                        UIColor(red: 0.08, green: 0.98, blue: 0.91, alpha: 1))
        }
    }

    private static func material(_ color: UIColor,
                                 emissive: Bool = false) -> SCNMaterial {
        let result = SCNMaterial()
        result.lightingModel = .physicallyBased
        result.diffuse.contents = color
        result.metalness.contents = emissive ? 0.68 : 0.32
        result.roughness.contents = emissive ? 0.22 : 0.48
        if emissive { result.emission.contents = color.withAlphaComponent(0.50) }
        result.isDoubleSided = true
        return result
    }

    private static func cube(_ parent: SCNNode, _ name: String,
                             at position: SCNVector3,
                             width: Float, height: Float, length: Float,
                             material: SCNMaterial,
                             corner: Float = 0.03) {
        let shape = SCNBox(
            width: CGFloat(max(0.025, width)),
            height: CGFloat(max(0.025, height)),
            length: CGFloat(max(0.025, length)),
            chamferRadius: CGFloat(max(0, min(corner, min(width, min(height, length)) * 0.30))))
        shape.firstMaterial = material
        let node = SCNNode(geometry: shape)
        node.name = name
        node.position = position
        parent.addChildNode(node)
    }

    private static func capsule(_ parent: SCNNode, _ name: String,
                                at position: SCNVector3,
                                radius: Float, height: Float,
                                material: SCNMaterial) {
        let shape = SCNCapsule(capRadius: CGFloat(radius),
                               height: CGFloat(max(height, radius * 2.05)))
        shape.firstMaterial = material
        let node = SCNNode(geometry: shape)
        node.name = name
        node.position = position
        parent.addChildNode(node)
    }

    private static func sphere(_ parent: SCNNode, _ name: String,
                               at position: SCNVector3,
                               radius: Float, scale: SCNVector3,
                               material: SCNMaterial) {
        let shape = SCNSphere(radius: CGFloat(radius))
        shape.segmentCount = 24
        shape.firstMaterial = material
        let node = SCNNode(geometry: shape)
        node.name = name
        node.position = position
        node.scale = scale
        parent.addChildNode(node)
    }

    static func create(slot: VMClothingSlot, style: Int,
                       character: SCNNode, turntable: SCNNode) -> SCNNode {
        let b = bounds(for: character, in: turntable)
        let h = b.height
        let x = b.centerX
        let front = b.centerZ + h * 0.14
        let back = b.centerZ - h * 0.19
        let a = palette(style)
        let primary = material(a.0)
        let dark = material(a.1)
        let trim = material(a.2, emissive: true)
        let group = SCNNode()
        group.name = "vm-outfit-slot-" + slot.rawValue
        let offset = Float(style % 3) * h * 0.012

        switch slot {
        case .head:
            sphere(group, "casco-cabello-3d", at: SCNVector3(x, b.maxY - h * 0.070,
                b.centerZ), radius: h * 0.105,
                scale: SCNVector3(1.23, 0.70, 1.08), material: primary)
            cube(group, "visera-3d", at: SCNVector3(x, b.maxY - h * 0.097,
                front + h * 0.015), width: h * 0.24,
                height: h * 0.025, length: h * 0.085, material: dark)
            cube(group, "franja-casco-3d", at: SCNVector3(x, b.maxY - h * 0.045,
                front - h * 0.075), width: h * 0.20,
                height: h * 0.028, length: h * 0.028, material: trim)
        case .mask:
            cube(group, "mascara-3d", at: SCNVector3(x, b.maxY - h * 0.151,
                front + h * 0.035), width: h * 0.21, height: h * 0.089,
                length: h * 0.048, material: primary)
            for i in -1...1 {
                cube(group, "rejilla-mascara-\(i)", at: SCNVector3(
                    x + Float(i) * h * 0.043, b.maxY - h * 0.158,
                    front + h * 0.069), width: h * 0.017, height: h * 0.045,
                    length: h * 0.013, material: dark)
            }
            cube(group, "borde-mascara-3d", at: SCNVector3(x,
                b.maxY - h * 0.118, front + h * 0.068),
                width: h * 0.19, height: h * 0.014,
                length: h * 0.014, material: trim)
        case .top:
            cube(group, "chaqueta-torso-3d", at: SCNVector3(x,
                b.maxY - h * 0.348, front - h * 0.056),
                width: h * 0.325 + offset, height: h * 0.315,
                length: h * 0.145, material: primary, corner: h * 0.043)
            for sign: Float in [-1, 1] {
                capsule(group, "manga-3d-\(sign)", at: SCNVector3(
                    x + sign * h * 0.204, b.maxY - h * 0.345,
                    front - h * 0.078), radius: h * 0.055,
                    height: h * 0.245, material: dark)
                cube(group, "hombrera-\(sign)", at: SCNVector3(
                    x + sign * h * 0.185, b.maxY - h * 0.255,
                    front - h * 0.04), width: h * 0.096,
                    height: h * 0.055, length: h * 0.17, material: trim)
            }
            cube(group, "cremallera-3d", at: SCNVector3(x,
                b.maxY - h * 0.346, front + h * 0.024),
                width: h * 0.018, height: h * 0.266,
                length: h * 0.014, material: trim)
            cube(group, "cinturon-3d", at: SCNVector3(x,
                b.maxY - h * 0.492, front - h * 0.045),
                width: h * 0.332, height: h * 0.043,
                length: h * 0.16, material: dark)
        case .pants:
            cube(group, "pretina-pantalon", at: SCNVector3(x,
                b.maxY - h * 0.546, front - h * 0.075),
                width: h * 0.278, height: h * 0.075,
                length: h * 0.15, material: dark)
            for sign: Float in [-1, 1] {
                capsule(group, "pierna-pantalon-\(sign)", at: SCNVector3(
                    x + sign * h * 0.078, b.maxY - h * 0.744,
                    front - h * 0.065), radius: h * (0.065 + offset / h * 0.20),
                    height: h * 0.345, material: primary)
                cube(group, "refuerzo-rodilla-\(sign)", at: SCNVector3(
                    x + sign * h * 0.078, b.maxY - h * 0.770,
                    front + h * 0.018), width: h * 0.127, height: h * 0.070,
                    length: h * 0.047, material: trim)
            }
        case .shoes:
            for sign: Float in [-1, 1] {
                cube(group, "bota-3d-\(sign)", at: SCNVector3(
                    x + sign * h * 0.081, b.minY + h * 0.047,
                    front - h * 0.027),
                    width: h * 0.147, height: h * 0.085,
                    length: h * 0.244 + offset, material: primary,
                    corner: h * 0.022)
                cube(group, "suela-bota-\(sign)", at: SCNVector3(
                    x + sign * h * 0.081, b.minY + h * 0.010,
                    front - h * 0.004),
                    width: h * 0.154, height: h * 0.030,
                    length: h * 0.248 + offset, material: dark)
                cube(group, "puntera-bota-\(sign)", at: SCNVector3(
                    x + sign * h * 0.081, b.minY + h * 0.067,
                    front + h * 0.075),
                    width: h * 0.115, height: h * 0.018,
                    length: h * 0.060, material: trim)
            }
        case .backpack:
            cube(group, "mochila-rigida-3d", at: SCNVector3(x,
                b.maxY - h * 0.362, back),
                width: h * 0.285 + offset, height: h * 0.309,
                length: h * 0.150, material: primary, corner: h * 0.049)
            cube(group, "bolsillo-mochila", at: SCNVector3(x,
                b.maxY - h * 0.403, back - h * 0.090),
                width: h * 0.210, height: h * 0.125,
                length: h * 0.045, material: dark)
            for sign: Float in [-1, 1] {
                cube(group, "tirante-mochila-\(sign)", at: SCNVector3(
                    x + sign * h * 0.115, b.maxY - h * 0.344,
                    back + h * 0.087), width: h * 0.043, height: h * 0.255,
                    length: h * 0.036, material: trim)
            }
            cube(group, "logo-mochila-3d", at: SCNVector3(x,
                b.maxY - h * 0.305, back - h * 0.097),
                width: h * 0.097, height: h * 0.047,
                length: h * 0.012, material: trim)
        case .facepaint:
            for sign: Float in [-1, 1] {
                cube(group, "pintura-facial-\(sign)", at: SCNVector3(
                    x + sign * h * 0.062, b.maxY - h * 0.167,
                    front + h * 0.068),
                    width: h * 0.044, height: h * 0.015,
                    length: h * 0.016, material: trim)
            }
        case .accessory:
            sphere(group, "accesorio-3d", at: SCNVector3(
                x + h * 0.20, b.maxY - h * 0.24, front),
                radius: h * 0.046,
                scale: SCNVector3(1, 1.4, 0.6), material: trim)
        }
        return group
    }
}


// MARK: - 6. Iconos auténticos de prendas: metadatos del catálogo empaquetado

struct VMExactItemInfo {
    let name: String
    let slot: VMClothingSlot
    let iconName: String?
    let iconURL: URL?
}

enum VMExactOutfitCatalog {
    // La correspondencia de nombre/ranura está verificada por ID en JSON.
    // Los iconos son ilustraciones de ítems; no sustituyen las mallas 3D.
    static func info(for id: String) -> VMExactItemInfo? {
        guard let item = VMOutfitLocalCatalog.current.items[id],
              let name = item.name, !name.isEmpty else { return nil }
        let iconURL: URL?
        if let candidate = item.iconURL,
           let url = URL(string: candidate),
           url.scheme == "https", url.host == "cdn.jsdelivr.net",
           url.lastPathComponent == id + ".png" {
            iconURL = url
        } else {
            iconURL = nil
        }
        return VMExactItemInfo(
            name: name, slot: item.slot,
            iconName: item.iconName, iconURL: iconURL)
    }
}

// MARK: - 7. NSCache + FileManager: iconos por item ID, sin descargas repetidas

@MainActor
final class VMExactOutfitIconStore {
    static let shared = VMExactOutfitIconStore()

    private let images = NSCache<NSString, UIImage>()
    private var inflight: [String: Task<UIImage?, Never>] = [:]
    private var failedAt: [String: Date] = [:]
    private let folder: URL
    private let retryInterval: TimeInterval = 20 * 60

    private init() {
        images.countLimit = 100
        images.totalCostLimit = 30 * 1024 * 1024
        folder = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("VMWardrobeItemIcons", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true)
    }

    private func valid(_ id: String) -> Bool {
        (5...15).contains(id.count) && id.allSatisfy { $0.isASCII && $0.isNumber }
    }

    private func file(for id: String) -> URL {
        folder.appendingPathComponent(id + ".img", isDirectory: false)
    }

    private func decode(_ data: Data) -> UIImage? {
        if let image = UIImage(data: data) { return image }
        // Algunos servidores entregan un formato diferente de la extensión.
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }

    func image(for id: String) async -> UIImage? {
        guard valid(id) else { return nil }
        let key = id as NSString
        if let inMemory = images.object(forKey: key) { return inMemory }
        if let bytes = try? Data(contentsOf: file(for: id)),
           bytes.count <= 3_000_000, let cached = decode(bytes) {
            images.setObject(cached, forKey: key, cost: bytes.count)
            return cached
        }
        if let recent = failedAt[id],
           Date().timeIntervalSince(recent) < retryInterval {
            return nil
        }
        if let existing = inflight[id] { return await existing.value }

        // Dedupe: todas las tarjetas del mismo artículo comparten una descarga.
        let task = Task { [weak self] () -> UIImage? in
            guard let self else { return nil }
            return await self.downloadAndSave(id: id)
        }
        inflight[id] = task
        let result = await task.value
        inflight[id] = nil
        if result == nil { failedAt[id] = Date() }
        else { failedAt.removeValue(forKey: id) }
        return result
    }

    private func downloadAndSave(id: String) async -> UIImage? {
        // Rutas de iconos pertenecientes a un catálogo público de ítems.
        // Nunca se construyen URLs con UID del jugador ni rutas arbitrarias.
        let urls = [
            "https://cdn.jsdelivr.net/gh/Duenss/clothers@main/ROPA/imagenes/\(id).png",
            "https://raw.githubusercontent.com/Duenss/clothers/main/ROPA/imagenes/\(id).png"
        ]
        for string in urls {
            guard !Task.isCancelled, let url = URL(string: string) else { return nil }
            var request = URLRequest(
                url: url, cachePolicy: .returnCacheDataElseLoad)
            request.timeoutInterval = 9
            request.setValue("image/*", forHTTPHeaderField: "Accept")
            guard let (bytes, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse,
                  http.statusCode == 200, !bytes.isEmpty,
                  bytes.count <= 3_000_000,
                  let decoded = decode(bytes) else { continue }
            images.setObject(decoded, forKey: id as NSString,
                             cost: bytes.count)
            try? bytes.write(to: file(for: id), options: .atomic)
            return decoded
        }
        return nil
    }
}
