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

// MARK: - 2. Catálogo local empaquetado dentro de Assets.xcassets

private struct VMOutfitAsset: Decodable {
    let slot: VMClothingSlot
    let scene: String?          // AlokModel/Outfits/nombre.scn o .dae
    let node: String?           // Nodo de atuendo incluido en el modelo
    let baseNode: String?       // Nodo base a ocultar solo si existe la pieza
    let texture: String?        // Imagen opcional en Assets.xcassets
}

private struct VMOutfitManifest: Decodable {
    let version: Int
    let items: [String: VMOutfitAsset]
    let defaults: [String: VMOutfitAsset]
}

private enum VMOutfitLocalCatalog {
    static let current: VMOutfitManifest = {
        guard let bytes = NSDataAsset(name: "VMOutfitCatalog")?.data,
              let catalog = try? JSONDecoder().decode(
                  VMOutfitManifest.self, from: bytes),
              catalog.version == 1 else {
            return VMOutfitManifest(version: 1, items: [:], defaults: [:])
        }
        return catalog
    }()

    static func outfit(for slot: VMClothingSlot, ids: [String],
                       explicit: [String: String]) -> VMOutfitAsset? {
        if let id = explicit[slot.rawValue],
           let match = current.items[id], match.slot == slot {
            return match
        }
        // Cuando la respuesta solo incluye IDs, buscar la ranura por catálogo.
        if explicit[slot.rawValue] == nil {
            for id in ids {
                if let match = current.items[id], match.slot == slot {
                    return match
                }
            }
        }
        // ID desconocido: mantener la ropa base de Alok, o pieza de
        // respaldo configurada en el manifiesto para esta ranura.
        guard let fallback = current.defaults[slot.rawValue],
              fallback.slot == slot else { return nil }
        return fallback
    }

    static func sceneURL(named file: String) -> URL? {
        let name = file as NSString
        let ext = name.pathExtension.lowercased()
        let stem = name.deletingPathExtension
        guard ["scn", "dae"].contains(ext), !stem.isEmpty,
              stem.allSatisfy({
                  $0.isASCII && ($0.isLetter || $0.isNumber ||
                                 $0 == "_" || $0 == "-")
              }) else { return nil }
        return Bundle.main.url(forResource: stem, withExtension: ext,
                               subdirectory: "AlokModel/Outfits")
    }
}

// MARK: - 3. Aplicador SceneKit: no reinicia cámara, pose ni plataforma

final class VMOutfit3DCoordinator {
    var appliedSignature = ""
    var sceneIdentity: ObjectIdentifier?
    var previouslyHidden: [SCNNode: Bool] = [:]
}

enum VMOutfitSceneRenderer {
    static func update(_ view: SCNView,
                       coordinator: VMOutfit3DCoordinator,
                       uid: String,
                       clothingIDs: [String],
                       explicitSlots: [String: String]) {
        guard let scene = view.scene,
              let turntable = scene.rootNode.childNode(
                  withName: "vm-alok-turntable", recursively: false),
              let character = turntable.childNode(
                  withName: "vm-alok-base", recursively: false) else { return }

        let cleanSlots = explicitSlots.keys.sorted()
            .map { "\($0)=\(explicitSlots[$0] ?? "")" }.joined(separator: ",")
        let signature = uid + "|" + clothingIDs.joined(separator: ",") +
            "|" + cleanSlots
        let sceneID = ObjectIdentifier(scene)
        guard coordinator.appliedSignature != signature ||
              coordinator.sceneIdentity != sceneID else { return }

        if coordinator.sceneIdentity != sceneID {
            coordinator.previouslyHidden.removeAll()
        }
        coordinator.sceneIdentity = sceneID
        coordinator.appliedSignature = signature

        // Restaurar visibilidad original de partes retocadas por el refresh
        // anterior. No se toca el esqueleto ni el nodo giratorio.
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        for (node, previous) in coordinator.previouslyHidden {
            node.isHidden = previous
        }
        coordinator.previouslyHidden.removeAll()
        for node in Array(character.childNodes)
            where node.name?.hasPrefix("vm-outfit-slot-") == true {
            node.removeFromParentNode()
        }

        let catalog = VMOutfitLocalCatalog.current
        // Solo se ocultan subobjetos *explícitamente* catalogados como
        // prendas intercambiables. Las partes originales no registradas
        // permanecen intactas.
        let templateNames = Set(catalog.items.values.compactMap(\.node))
        for nodeName in templateNames {
            if let source = character.childNode(withName: nodeName,
                                                recursively: true) {
                remember(source, in: coordinator)
                source.isHidden = true
            }
        }

        for slot in VMClothingSlot.allCases {
            guard let asset = VMOutfitLocalCatalog.outfit(
                for: slot, ids: clothingIDs, explicit: explicitSlots) else {
                continue
            }
            var wasApplied = false
            if let nodeName = asset.node,
               let node = character.childNode(withName: nodeName,
                                               recursively: true) {
                remember(node, in: coordinator)
                node.isHidden = false
                wasApplied = true
            } else if let file = asset.scene,
                      let url = VMOutfitLocalCatalog.sceneURL(named: file),
                      let garment = try? SCNScene(url: url, options: nil),
                      !garment.rootNode.childNodes.isEmpty {
                let overlay = SCNNode()
                overlay.name = "vm-outfit-slot-" + slot.rawValue
                for child in garment.rootNode.childNodes {
                    overlay.addChildNode(child.clone())
                }
                if let textureName = asset.texture,
                   let image = UIImage(named: textureName) {
                    overlay.enumerateChildNodes { node, _ in
                        guard let original = node.geometry,
                              let geometry = original.copy() as? SCNGeometry else {
                            return
                        }
                        geometry.materials = original.materials.map { material in
                            let copy = material.copy() as? SCNMaterial ?? SCNMaterial()
                            copy.diffuse.contents = image
                            return copy
                        }
                        node.geometry = geometry
                    }
                }
                character.addChildNode(overlay)
                wasApplied = true
            }

            // Nunca ocultar el cuerpo base si la malla falta o falla al cargar.
            if wasApplied, let baseName = asset.baseNode,
               let base = character.childNode(withName: baseName,
                                              recursively: true) {
                remember(base, in: coordinator)
                base.isHidden = true
            }
        }
        SCNTransaction.commit()
    }

    private static func remember(_ node: SCNNode,
                                 in coordinator: VMOutfit3DCoordinator) {
        if coordinator.previouslyHidden[node] == nil {
            coordinator.previouslyHidden[node] = node.isHidden
        }
    }
}