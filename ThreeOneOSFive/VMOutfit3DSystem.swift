import Foundation
import SceneKit
import UIKit

// Visor FIJO: sin UID, API, slots, IDs de prendas ni referencias a Alok.
// Sustituir CharacterModel/PersonajePersonalizado.scn (o .dae/.obj)
// cuando llegue el nuevo personaje. No es necesario editar HEAD/NECK/CHEST.
final class VMFixedCharacterCoordinator {
    var sceneIdentity: ObjectIdentifier?
}

enum VMFixedCharacterRenderer {
    private static let characterName = "vm-fixed-character"
    private static let turntableName = "vm-character-turntable"

    static func install(in view: SCNView, coordinator: VMFixedCharacterCoordinator) {
        guard let scene = view.scene,
              let turntable = scene.rootNode.childNode(
                withName: turntableName, recursively: false)
        else { return }
        let identity = ObjectIdentifier(scene)
        if coordinator.sceneIdentity == identity,
           turntable.childNode(withName: characterName, recursively: false) != nil {
            return
        }
        turntable.childNode(withName: characterName,
                            recursively: false)?.removeFromParentNode()
        let character = packagedCharacter() ?? neutralPreview()
        character.name = characterName
        turntable.addChildNode(character)
        coordinator.sceneIdentity = identity
    }

    private static func packagedCharacter() -> SCNNode? {
        // Se utiliza una sola malla estática futura: nunca un inventario por UID.
        for ext in ["scn", "dae", "obj"] {
            guard let url = Bundle.main.url(
                forResource: "PersonajePersonalizado", withExtension: ext,
                subdirectory: "CharacterModel"),
                  let source = try? SCNScene(url: url, options: nil),
                  !source.rootNode.childNodes.isEmpty
            else { continue }

            let root = SCNNode()
            for child in Array(source.rootNode.childNodes) {
                child.removeFromParentNode()
                root.addChildNode(child)
            }
            let bounds = root.boundingBox
            let height = bounds.max.y - bounds.min.y
            let width = bounds.max.x - bounds.min.x
            let depth = bounds.max.z - bounds.min.z
            let span = max(height, max(width, depth))
            guard span.isFinite, span > 0, span < 100_000 else { continue }
            let scale = Float(2.8) / span
            root.scale = SCNVector3(scale, scale, scale)
            root.position = SCNVector3(
                -(bounds.min.x + bounds.max.x) / 2 * scale,
                -1.42 - bounds.min.y * scale,
                -(bounds.min.z + bounds.max.z) / 2 * scale)
            return root
        }
        return nil
    }

    private static func neutralPreview() -> SCNNode {
        // Maniquí temporal neutro. NO es Alok ni pretende ser el modelo final.
        let root = SCNNode()
        let matte = SCNMaterial()
        matte.name = "maniqui-temporal"
        matte.lightingModel = .physicallyBased
        matte.diffuse.contents = UIColor(white: 0.23, alpha: 1)
        matte.metalness.contents = NSNumber(value: 0.20)
        matte.roughness.contents = NSNumber(value: 0.88)

        func add(_ name: String, _ geometry: SCNGeometry,
                 _ position: SCNVector3) {
            geometry.materials = [matte]
            let node = SCNNode(geometry: geometry)
            node.name = name
            node.position = position
            root.addChildNode(node)
        }
        add("cabeza", SCNSphere(radius: 0.25), SCNVector3(0, 1.06, 0))
        add("cuello", SCNCylinder(radius: 0.11, height: 0.22),
            SCNVector3(0, 0.77, 0))
        add("torso", SCNCapsule(capRadius: 0.33, height: 0.96),
            SCNVector3(0, 0.28, 0))
        for side: Float in [-1, 1] {
            add("brazo", SCNCapsule(capRadius: 0.12, height: 0.87),
                SCNVector3(side * 0.46, 0.20, 0))
            add("pierna", SCNCapsule(capRadius: 0.17, height: 1.11),
                SCNVector3(side * 0.18, -0.77, 0))
            add("pie", SCNBox(width: 0.31, height: 0.14, length: 0.47,
                              chamferRadius: 0.04),
                SCNVector3(side * 0.18, -1.36, 0.12))
        }
        return root
    }
}
