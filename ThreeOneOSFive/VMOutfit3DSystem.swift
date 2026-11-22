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

// MARK: - 4. Personaje modular con seis grupos de mallas 3D

/// Conserva intactos el pivote del pedestal, la cámara y las acciones SceneKit.
/// Construye todo localmente; no necesita archivos de ropa importados.
final class VMOutfit3DCoordinator {
    var appliedSignature = ""
    var sceneIdentity: ObjectIdentifier?
}

enum VMOutfitSceneRenderer {
    private static let garmentSlots: [VMClothingSlot] = [
        .head, .mask, .top, .pants, .shoes, .facepaint
    ]

    static func update(_ view: SCNView,
                       coordinator: VMOutfit3DCoordinator,
                       uid: String,
                       clothingIDs: [String],
                       explicitSlots: [String: String]) {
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
                  withName: "vm-alok-turntable", recursively: false)
        else { return }

        var resolved: [VMClothingSlot: String] = [:]
        for (key, rawID) in explicitSlots {
            let id = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
            if let slot = VMClothingSlot.parse(key),
               garmentSlots.contains(slot), validID(id) {
                resolved[slot] = id
            }
        }
        // Solo asignar IDs sin "slot" si el catálogo verifica su ranura.
        // Los IDs desconocidos de clothes no se asocian arbitrariamente.
        for id in clothingIDs where validID(id) {
            if let slot = VMVerifiedOutfitSlots.slot(for: id),
               garmentSlots.contains(slot), resolved[slot] == nil {
                resolved[slot] = id
            }
        }

        let signature = uid + "|" + clothingIDs.sorted().joined(separator: ",")
            + "|" + garmentSlots.map {
                $0.rawValue + ":" + (resolved[$0] ?? "")
            }.joined(separator: ",")
        let sceneID = ObjectIdentifier(scene)
        if coordinator.sceneIdentity == sceneID,
           coordinator.appliedSignature == signature,
           turntable.childNode(withName: "vm-modular-character",
                               recursively: false) != nil { return }

        // Primero preparar todos los seis conjuntos. Luego sustituirlos en
        // una sola transacción para evitar combinaciones de UIDs anteriores.
        let replacement = SCNNode()
        replacement.name = "vm-modular-equipped"
        for slot in garmentSlots {
            let id = resolved[slot] ?? "default-" + slot.rawValue
            replacement.addChildNode(
                VMModularWardrobeFactory.garment(slot: slot, id: id))
        }

        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        let modular: SCNNode
        if let existing = turntable.childNode(
            withName: "vm-modular-character", recursively: false) {
            modular = existing
        } else {
            modular = VMModularWardrobeFactory.body()
            turntable.addChildNode(modular)
        }
        modular.childNode(withName: "vm-modular-equipped",
                          recursively: false)?.removeFromParentNode()
        modular.addChildNode(replacement)

        // El OBJ Alok original no se pinta: se conserva como recurso, pero
        // se oculta para que no atraviese las seis piezas de ropa modulares.
        turntable.childNode(withName: "vm-alok-base",
                            recursively: false)?.isHidden = true
        SCNTransaction.commit()

        coordinator.sceneIdentity = sceneID
        coordinator.appliedSignature = signature
    }

    private static func validID(_ id: String) -> Bool {
        (5...15).contains(id.count) &&
            id.allSatisfy { $0.isASCII && $0.isNumber }
    }
}

// MARK: - 5. Generación local de geometría, UV y tejidos procedurales

/// Variantes artísticas reproducibles, NO reconstrucciones de los atuendos
/// oficiales de Free Fire. El backend entrega IDs/ranuras, no mallas 3D.
private enum VMModularWardrobeFactory {
    private static func object(_ name: String, _ geometry: SCNGeometry,
                               _ material: SCNMaterial,
                               _ position: SCNVector3,
                               into parent: SCNNode) -> SCNNode {
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        node.name = name
        node.position = position
        parent.addChildNode(node)
        return node
    }

    private static func ball(_ radius: CGFloat, _ material: SCNMaterial,
                             _ name: String, _ x: Float, _ y: Float, _ z: Float,
                             into parent: SCNNode) -> SCNNode {
        let sphere = SCNSphere(radius: radius)
        sphere.segmentCount = 24
        return object(name, sphere, material, SCNVector3(x, y, z),
                      into: parent)
    }

    private static func box(_ w: CGFloat, _ h: CGFloat, _ d: CGFloat,
                            _ bevel: CGFloat, _ material: SCNMaterial,
                            _ name: String, _ x: Float, _ y: Float, _ z: Float,
                            into parent: SCNNode) -> SCNNode {
        let shape = SCNBox(width: w, height: h, length: d,
                           chamferRadius: bevel)
        return object(name, shape, material, SCNVector3(x, y, z),
                      into: parent)
    }

    /// Superficie cilíndrica entallada real con malla triangular y UV.
    /// Las caras exteriores toman la textura procedimental, no un tinte.
    private static func tailoredMesh(top: Float, bottom: Float,
                                     height: Float) -> SCNGeometry {
        let sides = 32
        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var uvs: [CGPoint] = []
        var faces: [Int32] = []
        for row in 0...1 {
            let radius = row == 0 ? bottom : top
            let yy = row == 0 ? -height / 2 : height / 2
            for col in 0...sides {
                let angle = Float(col) * 2 * Float.pi / Float(sides)
                let c = cos(angle)
                let s = sin(angle)
                vertices.append(SCNVector3(radius * c, yy, radius * s))
                normals.append(SCNVector3(c, 0, s))
                uvs.append(CGPoint(x: CGFloat(col) / CGFloat(sides),
                                  y: CGFloat(row)))
            }
        }
        let stride = Int32(sides + 1)
        for col in 0..<sides {
            let n = Int32(col)
            faces.append(contentsOf: [
                n, n + stride, n + 1,
                n + 1, n + stride, n + stride + 1
            ])
        }
        return SCNGeometry(sources: [
            SCNGeometrySource(vertices: vertices),
            SCNGeometrySource(normals: normals),
            SCNGeometrySource(textureCoordinates: uvs)
        ], elements: [
            SCNGeometryElement(indices: faces, primitiveType: .triangles)
        ])
    }

    private static func textile(_ id: String, _ slot: VMClothingSlot,
                                _ layer: Int = 0) -> SCNMaterial {
        let material = SCNMaterial()
        material.name = "procedural-" + slot.rawValue + "-" + id
        material.lightingModel = .physicallyBased
        material.diffuse.contents = VMModularTextiles.image(
            id: id, slot: slot, layer: layer)
        material.roughness.contents = NSNumber(value: layer == 2 ? 0.45 : 0.82)
        material.metalness.contents = NSNumber(value: layer == 2 ? 0.22 : 0.04)
        material.isDoubleSided = true
        return material
    }

    static func body() -> SCNNode {
        let avatar = SCNNode()
        avatar.name = "vm-modular-character"
        let skin = VMModularTextiles.skinMaterial()
        let dark = VMModularTextiles.eyeMaterial()
        ball(0.252, skin, "anatomy-head", 0, 1.09, 0, into: avatar)
            .scale = SCNVector3(0.94, 1.07, 0.91)
        object("anatomy-neck", SCNCylinder(radius: 0.115, height: 0.20),
               skin, SCNVector3(0, 0.78, 0), into: avatar)
        for direction: Float in [-1, 1] {
            let x = direction * 0.49
            ball(0.105, skin, "anatomy-hand", x, -0.22, 0,
                 into: avatar).scale = SCNVector3(0.85, 1.25, 0.92)
            ball(0.031, dark, "anatomy-eye", direction * 0.098,
                 1.12, 0.215, into: avatar)
            box(0.105, 0.018, 0.018, 0.007, dark, "anatomy-brow",
                direction * 0.098, 1.185, 0.214, into: avatar)
        }
        ball(0.039, skin, "anatomy-nose", 0, 1.03, 0.247,
             into: avatar)
        box(0.095, 0.012, 0.012, 0.006, dark, "anatomy-mouth",
            0, 0.962, 0.228, into: avatar)
        return avatar
    }

    static func garment(slot: VMClothingSlot, id: String) -> SCNNode {
        let node = SCNNode()
        node.name = "vm-outfit-slot-" + slot.rawValue
        let fabric = textile(id, slot)
        let trim = textile(id, slot, 1)
        let hardware = textile(id, slot, 2)
        var style = VMModularSeed(id + "/" + slot.rawValue)
        let variant = style.integer(4)
        switch slot {
        case .top:
            object("shirt-tailored-uv",
                   tailoredMesh(top: variant == 0 ? 0.395 : 0.365,
                                bottom: 0.31 + Float(variant) * 0.007,
                                height: 0.82),
                   fabric, SCNVector3(0, 0.285, 0), into: node)
            for sign: Float in [-1, 1] {
                let x = sign * 0.48
                let sleeve = object(
                    "jacket-sleeve-" + String(sign),
                    SCNCapsule(capRadius: variant == 2 ? 0.151 : 0.137,
                               height: 0.75), fabric,
                    SCNVector3(x, 0.265, 0), into: node)
                sleeve.eulerAngles.z = sign * 0.16
                box(0.23, 0.045, 0.22, 0.013, trim,
                    "sleeve-cuff", x * 1.07, -0.102, 0.01, into: node)
                box(0.15, 0.16, 0.028, 0.015, trim,
                    "chest-pocket", sign * 0.18, 0.37, 0.343,
                    into: node)
            }
            object("collar-stand", SCNCylinder(radius: 0.187,
                                              height: 0.095),
                   trim, SCNVector3(0, 0.708, 0), into: node)
            box(0.025, 0.54, 0.029, 0.005, hardware, "front-fastener",
                0, 0.26, 0.354, into: node)
            box(0.63, 0.065, 0.042, 0.008, trim, "hem",
                0, -0.11, 0.015, into: node)

        case .pants:
            box(0.67, 0.18, 0.46, 0.06, trim, "waistband",
                0, -0.15, 0, into: node)
            for sign: Float in [-1, 1] {
                let x = sign * 0.192
                object("pants-leg-uv-" + String(sign),
                       tailoredMesh(top: variant == 1 ? 0.202 : 0.178,
                                    bottom: variant == 3 ? 0.165 : 0.126,
                                    height: 1.155),
                       fabric, SCNVector3(x, -0.738, 0), into: node)
                object("pants-cuff", SCNCylinder(radius: 0.145,
                                                height: 0.068),
                       trim, SCNVector3(x, -1.327, 0), into: node)
                box(0.064, 0.39, 0.018, 0.004, hardware,
                    "seam-panel", x + sign * 0.13, -0.55, 0.103,
                    into: node)
            }

        case .shoes:
            for sign: Float in [-1, 1] {
                let x = sign * 0.192
                box(0.306, 0.19, variant == 2 ? 0.53 : 0.46,
                    0.065, fabric, "shoe-upper", x, -1.335, 0.118,
                    into: node)
                box(0.339, 0.046, 0.52, 0.018, trim, "shoe-sole",
                    x, -1.439, 0.12, into: node)
                for i in 0..<4 {
                    box(0.125, 0.013, 0.024, 0.006, hardware, "laces",
                        x, -1.246, 0.035 + Float(i) * 0.077,
                        into: node)
                }
            }

        case .head:
            let crown = ball(variant == 2 ? 0.282 : 0.268, fabric,
                             "head-cover", 0, 1.283, 0, into: node)
            crown.scale = SCNVector3(1, variant == 0 ? 0.40 : 0.51, 1)
            object("head-band", SCNCylinder(radius: 0.262,
                                           height: 0.059),
                   trim, SCNVector3(0, 1.229, 0), into: node)
            if variant == 0 || variant == 2 {
                box(0.50, 0.042, variant == 0 ? 0.35 : 0.16, 0.017,
                    hardware, "visor-brim", 0, 1.199, 0.188, into: node)
            } else {
                for i in -2...2 {
                    let tuft = box(0.083, 0.16, 0.105, 0.03, trim,
                                   "layered-lock", Float(i) * 0.092,
                                   1.257 + Float(abs(i) % 2) * 0.026,
                                   0.198, into: node)
                    tuft.eulerAngles.z = Float(i) * 0.12
                }
            }

        case .mask:
            box(variant == 1 ? 0.48 : 0.422, 0.183, 0.074, 0.058,
                fabric, "mask-contoured", 0, 0.997, 0.241, into: node)
            box(0.151, 0.105, 0.029, 0.024, hardware,
                "mask-filter", 0, 0.992, 0.289, into: node)
            for sign: Float in [-1, 1] {
                box(0.10, 0.026, 0.030, 0.009, trim,
                    "mask-band", sign * 0.241, 1.012, 0.201, into: node)
            }

        case .facepaint:
            // Placas mínimas con textura UV delante de las mejillas.
            // Nunca colorear en bloque el material original de la cabeza.
            for sign: Float in [-1, 1] {
                let decal = box(variant == 3 ? 0.155 : 0.125,
                                0.069, 0.008, 0.003, fabric,
                                "facepaint-decal", sign * 0.146,
                                1.058, 0.207, into: node)
                decal.eulerAngles.z = -sign * 0.22
            }
            box(0.13, 0.022, 0.009, 0.004, trim,
                "forehead-mark", 0, 1.227, 0.22, into: node)

        case .accessory, .backpack:
            // Solo las seis ranuras anteriores pertenecen al visor modular.
            break
        }
        return node
    }
}

private struct VMModularSeed {
    private var state: UInt64 = 14_695_981_039_346_656_037

    init(_ value: String) {
        for byte in value.utf8 {
            state = (state ^ UInt64(byte)) &* 1_099_511_628_211
        }
    }

    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005
            &+ 1_442_695_040_888_963_407
        return state
    }

    mutating func integer(_ upper: Int) -> Int {
        Int(next() % UInt64(max(1, upper)))
    }

    mutating func unit() -> CGFloat {
        CGFloat(next() % 10_000) / 10_000
    }
}

/// El ID determina relieves, paneles, trama, costuras y paleta impresa.
/// Cada textura se aplica a mallas con UV, nunca por multiply/emission/tint.
private enum VMModularTextiles {
    private static let images = NSCache<NSString, UIImage>()

    static func image(id: String, slot: VMClothingSlot, layer: Int) -> UIImage {
        let key = (slot.rawValue + "/" + id + "/" + String(layer)) as NSString
        if let cached = images.object(forKey: key) { return cached }

        var random = VMModularSeed(key as String)
        let hue = random.unit()
        let base = UIColor(hue: hue, saturation: 0.28 + random.unit() * 0.44,
                           brightness: layer == 2 ? 0.32 : 0.47,
                           alpha: 1)
        let light = UIColor(hue: hue, saturation: 0.29,
                            brightness: 0.84, alpha: 1)
        let accent = UIColor(hue: (hue + 0.24).truncatingRemainder(dividingBy: 1),
                             saturation: 0.62, brightness: 0.75, alpha: 1)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let side = 256
        let image = UIGraphicsImageRenderer(
            size: CGSize(width: side, height: side), format: format
        ).image { renderer in
            let cg = renderer.cgContext
            cg.setFillColor(base.cgColor)
            cg.fill(CGRect(x: 0, y: 0, width: side, height: side))
            let pattern = random.integer(5)
            switch pattern {
            case 0:
                // Tejido cruzado, con franjas diagonales y remaches.
                cg.setStrokeColor(accent.withAlphaComponent(0.64).cgColor)
                cg.setLineWidth(9)
                for pos in stride(from: -256, through: 512, by: 29) {
                    cg.move(to: CGPoint(x: pos, y: 0))
                    cg.addLine(to: CGPoint(x: pos + 256, y: 256))
                }
                cg.strokePath()
            case 1:
                // Textura táctica en celdas de dos capas.
                for row in 0..<12 {
                    for col in 0..<12 where (row + col) % 3 != 0 {
                        cg.setFillColor(accent.withAlphaComponent(0.32).cgColor)
                        cg.fill(CGRect(x: CGFloat(col * 22),
                                     y: CGFloat(row * 22),
                                     width: 13, height: 17))
                    }
                }
            case 2:
                // Paneles de fabricación técnica.
                cg.setStrokeColor(light.withAlphaComponent(0.55).cgColor)
                cg.setLineWidth(2)
                for i in 0..<15 {
                    let offset = CGFloat(i * 19)
                    cg.move(to: CGPoint(x: offset, y: 0))
                    cg.addLine(to: CGPoint(x: offset + 64, y: 256))
                }
                cg.strokePath()
                for i in 0..<10 {
                    cg.setFillColor(accent.withAlphaComponent(0.6).cgColor)
                    cg.fill(CGRect(x: CGFloat((i * 47) % 256),
                                     y: CGFloat((i * 71) % 256),
                                     width: 32, height: 7))
                }
            case 3:
                // Piezas geométricas superpuestas; mismo ID, mismo estampado.
                for i in 0..<54 {
                    let x = random.unit() * 256
                    let y = random.unit() * 256
                    let w = 8 + random.unit() * 39
                    cg.setFillColor((i % 2 == 0 ? accent : light)
                        .withAlphaComponent(0.21).cgColor)
                    cg.fill(CGRect(x: x, y: y, width: w, height: w * 0.45))
                }
            default:
                // Pespunte tipo sarga en V y ribetes alternados.
                cg.setStrokeColor(accent.withAlphaComponent(0.58).cgColor)
                cg.setLineWidth(3)
                for i in 0..<22 {
                    let y = CGFloat(i * 12)
                    cg.move(to: CGPoint(x: 0, y: y))
                    cg.addLine(to: CGPoint(x: 128, y: y + 52))
                    cg.addLine(to: CGPoint(x: 256, y: y))
                }
                cg.strokePath()
            }

            // Microtrama textil visible a corta distancia, sin color plano.
            cg.setStrokeColor(light.withAlphaComponent(0.20).cgColor)
            cg.setLineWidth(0.8)
            for i in stride(from: 0, through: side, by: 7) {
                cg.move(to: CGPoint(x: i, y: 0))
                cg.addLine(to: CGPoint(x: i, y: side))
            }
            cg.strokePath()
            cg.setFillColor(light.withAlphaComponent(0.16).cgColor)
            for _ in 0..<340 {
                cg.fill(CGRect(x: random.unit() * 256,
                               y: random.unit() * 256,
                               width: 1.4, height: 1.4))
            }
            // Costuras cruzadas sobre el borde de cada panel UV.
            cg.setStrokeColor(light.withAlphaComponent(0.86).cgColor)
            cg.setLineWidth(2)
            cg.stroke(CGRect(x: 7, y: 7, width: 242, height: 242))
            for i in stride(from: 10, through: 240, by: 11) {
                cg.move(to: CGPoint(x: i, y: 7))
                cg.addLine(to: CGPoint(x: i + 5, y: 13))
                cg.move(to: CGPoint(x: i, y: 243))
                cg.addLine(to: CGPoint(x: i + 5, y: 249))
            }
            cg.strokePath()
        }
        images.setObject(image, forKey: key)
        return image
    }

    static func skinMaterial() -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(
            size: CGSize(width: 128, height: 128), format: format
        ).image { renderer in
            let cg = renderer.cgContext
            cg.setFillColor(UIColor(red: 0.62, green: 0.40,
                                    blue: 0.30, alpha: 1).cgColor)
            cg.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
            var random = VMModularSeed("natural-skin-texture")
            cg.setFillColor(UIColor(white: 1, alpha: 0.075).cgColor)
            for _ in 0..<850 {
                cg.fill(CGRect(x: random.unit() * 128,
                               y: random.unit() * 128,
                               width: 1.4, height: 1.4))
            }
        }
        material.diffuse.contents = image
        material.roughness.contents = NSNumber(value: 0.92)
        return material
    }

    static func eyeMaterial() -> SCNMaterial {
        let material = SCNMaterial()
        material.diffuse.contents = UIColor(red: 0.08, green: 0.09,
                                            blue: 0.13, alpha: 1)
        material.roughness.contents = NSNumber(value: 0.6)
        return material
    }
}
