import Foundation
import SceneKit
import UIKit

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
            for key in ["slots", "equipment", "equipped", "equipedItems",
                        "equippedItems", "outfit", "avatar", "items",
                        "clothes", "ids", "wardrobe", "profileInfo", "inventory",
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
            for name in ["ids", "items", "equipped", "clothes", "outfit",
                         "equippedItems", "equipedItems", "avatar"] {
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
            result["outfit"], playerProfile["outfit"],
            inventory["outfit"], result["equippedItems"],
            result["equipedItems"], result["avatar"],
            result["slots"], result["equipment"],
            .object(inventory), .object(playerProfile)
        ]
        var clothes: [String] = []
        var slots: [String: String] = [:]
        var seenClothes = Set<String>()
        for value in candidates {
            if let value {
                for (slot, id) in VMOutfitProfileNormalizer.slots(
                    from: value.foundationValue) where slots[slot] == nil {
                    slots[slot] = id
                }
            }
            for item in itemIDs(in: value) where seenClothes.insert(item).inserted {
                clothes.append(item)
            }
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

    // No dibujar un atuendo si solo tenemos IDs/nombres: no constituyen
    // una malla real del juego. Solo usar recursos 3D explícitos y presentes.
    static func outfit(for slot: VMClothingSlot, ids: [String],
                       explicit: [String: String]) -> VMOutfitAsset? {
        let candidates: [String] = {
            if let id = explicit[slot.rawValue] { return [id] + ids }
            return ids
        }()
        for id in candidates {
            guard let item = current.items[id], item.slot == slot else { continue }
            let hasGeometry = item.node != nil || item.scene != nil
            let hasTexture = item.texture != nil && item.baseNode != nil
            if hasGeometry || hasTexture { return item }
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

// Mapa comprobable: ID de prenda -> ranura del catálogo incluido.
// No se asignan ranuras por patrones numéricos ni se generan mallas.
enum VMVerifiedOutfitSlots {
    static func slot(for itemID: String) -> VMClothingSlot? {
        VMOutfitLocalCatalog.current.items[itemID]?.slot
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

        var appliedSlots = Set<VMClothingSlot>()
        for slot in VMClothingSlot.allCases {
            guard let asset = VMOutfitLocalCatalog.outfit(
                for: slot, ids: clothingIDs, explicit: explicitSlots)
            else { continue }

            var applied = false
            var selectedNode: SCNNode?
            if let nodeName = asset.node,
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
            if applied { appliedSlots.insert(slot) }
        }
        // Sin piezas 3D para ese ID: colorear materiales de la malla base.
        VMAlokMaterialVariants.apply(
            to: character, coordinator: coordinator,
            clothes: clothingIDs, slots: explicitSlots, applied: appliedSlots)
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


// MARK: - 5. Variantes visuales de materiales vinculadas a la ropa del UID

/// Usa SOLAMENTE superficies que ya existen en el modelo Alok importado.
/// Si no existen mallas de prendas, conserva las texturas del OBJ y aplica
/// tintes estables derivados de los IDs. No afirma recrear prendas originales.
private enum VMAlokMaterialVariants {
    private struct Surface {
        let node: SCNNode
        let index: Int
        let label: String
    }

    static func apply(to character: SCNNode,
                      coordinator: VMOutfit3DCoordinator,
                      clothes: [String], slots: [String: String],
                      applied: Set<VMClothingSlot>) {
        let available = Set(clothes.filter {
            (5...15).contains($0.count)
                && $0.allSatisfy { $0.isASCII && $0.isNumber }
        })
        let selected: [(slot: VMClothingSlot, id: String)] =
            VMClothingSlot.allCases.compactMap { slot in
                guard !applied.contains(slot) else { return nil }
                let id = slots[slot.rawValue] ?? clothes.first(where: {
                    VMVerifiedOutfitSlots.slot(for: $0) == slot
                })
                guard let id, available.contains(id) else { return nil }
                return (slot: slot, id: id)
            }
        guard !selected.isEmpty else { return }

        var surfaces: [Surface] = []
        character.enumerateChildNodes { node, _ in
            guard node.skinner == nil, let geometry = node.geometry else { return }
            var current: SCNNode? = node
            while let ancestor = current, ancestor !== character {
                if ancestor.isHidden
                    || ancestor.name?.hasPrefix("vm-outfit-slot-") == true {
                    return
                }
                current = ancestor.parent
            }
            for index in 0..<max(1, geometry.materials.count) {
                let name = index < geometry.materials.count
                    ? (geometry.materials[index].name ?? "") : ""
                surfaces.append(Surface(
                    node: node, index: index,
                    label: [node.name ?? "", geometry.name ?? "", name]
                        .joined(separator: " ").lowercased()))
            }
        }
        guard !surfaces.isEmpty else { return }

        let combined = selected.map { $0.slot.rawValue + ":" + $0.id }
            .joined(separator: "|")
        var changes: [SCNNode: [Int: UIColor]] = [:]
        var covered = Set<VMClothingSlot>()

        if surfaces.count > 1 {
            // Primero las mallas o materiales cuyos nombres indican la parte.
            for entry in selected {
                for surface in surfaces
                    where changes[surface.node]?[surface.index] == nil {
                    if hints(for: entry.slot).contains(where: {
                        surface.label.contains($0)
                    }) {
                        changes[surface.node, default: [:]][surface.index] =
                            tint(for: entry.id)
                        covered.insert(entry.slot)
                    }
                }
            }
        }
        let pending = selected.filter { !covered.contains($0.slot) }
        let palette = pending.isEmpty ? selected : pending
        var cursor = 0
        for surface in surfaces
            where changes[surface.node]?[surface.index] == nil {
            // Cuando hay un único material, TODOS los slots afectan su tono.
            let key = surfaces.count == 1
                ? combined : palette[cursor % palette.count].id
            changes[surface.node, default: [:]][surface.index] = tint(for: key)
            cursor += 1
        }
        if surfaces.count < selected.count, let first = surfaces.first {
            changes[first.node, default: [:]][first.index] = tint(for: combined)
        }

        for (node, replacements) in changes {
            guard let original = node.geometry,
                  let modified = original.copy() as? SCNGeometry else { continue }
            var materials = original.materials.isEmpty
                ? [SCNMaterial()] : original.materials
            for (index, color) in replacements where materials.indices.contains(index) {
                let material = materials[index].copy() as? SCNMaterial
                    ?? SCNMaterial()
                // Conserva UV y diffuse original; colorea la superficie real.
                material.multiply.contents = color
                material.multiply.intensity = 0.80
                material.emission.contents = color
                material.emission.intensity = 0.09
                materials[index] = material
            }
            modified.materials = materials
            if coordinator.originalGeometries[node] == nil {
                coordinator.originalGeometries[node] = original
            }
            node.geometry = modified
        }
    }

    private static func hints(for slot: VMClothingSlot) -> [String] {
        switch slot {
        case .head: return ["head", "hair", "hat", "helmet"]
        case .mask: return ["mask", "bandana", "mouth"]
        case .top: return ["shirt", "torso", "top", "coat", "upper", "jacket"]
        case .pants: return ["pants", "leg", "trouser", "bottom"]
        case .shoes: return ["shoe", "boot", "foot", "sock"]
        case .facepaint: return ["facepaint", "makeup", "eyelid"]
        case .accessory: return ["glasses", "eyewear", "accessory"]
        case .backpack: return ["backpack", "rucksack", "bag"]
        }
    }

    private static func tint(for id: String) -> UIColor {
        // FNV-1a: mismo conjunto de prendas => mismo color tras reiniciar.
        var hash: UInt32 = 2_166_136_261
        for byte in id.utf8 { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
        return UIColor(hue: CGFloat(hash % 360) / 360,
                       saturation: 0.74, brightness: 0.96, alpha: 1)
    }
}
