import Foundation
import SceneKit
import UIKit

// Recreación 3D ESTILIZADA basada en una fotografía de referencia.
// Es una malla SceneKit procedimental, NO el asset 3D original del juego.
// No utiliza UID, Games Kinbo, la ropa antigua ni Alok.
// El personaje es estático: sin plataforma, giro, acciones ni gestos.
final class VMFixedCharacterCoordinator {
    var sceneIdentity: ObjectIdentifier?
}

enum VMFixedCharacterRenderer {
    private static let characterName = "vm-fixed-character"

    static func install(in view: SCNView, coordinator: VMFixedCharacterCoordinator) {
        guard let scene = view.scene else { return }
        let identity = ObjectIdentifier(scene)
        if coordinator.sceneIdentity == identity,
           scene.rootNode.childNode(withName: characterName, recursively: false) != nil {
            return
        }
        scene.rootNode.childNode(withName: characterName,
                                 recursively: false)?.removeFromParentNode()
        let character = cowboyCharacter()
        character.name = characterName
        scene.rootNode.addChildNode(character)
        coordinator.sceneIdentity = identity
    }

    // TEXTILES: tramados reales mediante mapas de color UV generados localmente,
    // no colores grisáceos genéricos sobre el modelo anterior.
    private static func fabric(base: UIColor, accent: UIColor,
                               pattern: Int = 0,
                               metalness: Double = 0.02) -> SCNMaterial {
        let size = 256
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(
            size: CGSize(width: size, height: size), format: format
        ).image { output in
            let context = output.cgContext
            context.setFillColor(base.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: size, height: size))
            context.setStrokeColor(accent.withAlphaComponent(
                pattern == 2 ? 0.65 : 0.32).cgColor)
            context.setLineWidth(pattern == 2 ? 2.8 : 1)
            for n in stride(from: -256, to: 520, by: pattern == 2 ? 24 : 7) {
                let y = CGFloat(n)
                context.move(to: CGPoint(x: 0, y: y))
                context.addLine(to: CGPoint(x: size, y: y + (pattern == 2 ? 82 : 24)))
            }
            context.strokePath()
            if pattern == 1 {
                // Costura de tela y paneles reflectantes.
                context.setStrokeColor(accent.withAlphaComponent(0.50).cgColor)
                context.setLineWidth(4)
                for n in 0..<8 {
                    let x = CGFloat(n * 34)
                    context.move(to: CGPoint(x: x, y: 0))
                    context.addLine(to: CGPoint(x: x, y: 256))
                }
                context.strokePath()
            }
            if pattern == 3 {
                // Sombrero/cara: granulado discreto sobre la superficie.
                context.setFillColor(accent.withAlphaComponent(0.20).cgColor)
                for x in stride(from: 0, to: size, by: 13) {
                    for y in stride(from: 0, to: size, by: 17) {
                        context.fill(CGRect(x: x + (y % 9), y: y, width: 2, height: 2))
                    }
                }
            }
        }
        let result = SCNMaterial()
        result.lightingModel = .physicallyBased
        result.diffuse.contents = image
        result.diffuse.wrapS = .repeat
        result.diffuse.wrapT = .repeat
        result.roughness.contents = NSNumber(value: metalness > 0.1 ? 0.42 : 0.83)
        result.metalness.contents = NSNumber(value: metalness)
        result.isDoubleSided = true
        return result
    }

    private static func surface(_ color: UIColor,
                                metallic: Double = 0.0,
                                roughness: Double = 0.72) -> SCNMaterial {
        let result = SCNMaterial()
        result.lightingModel = .physicallyBased
        result.diffuse.contents = color
        result.metalness.contents = NSNumber(value: metallic)
        result.roughness.contents = NSNumber(value: roughness)
        result.isDoubleSided = true
        return result
    }

    @discardableResult
    private static func part(_ name: String, _ shape: SCNGeometry,
                             _ material: SCNMaterial, on parent: SCNNode,
                             at x: Float, _ y: Float, _ z: Float,
                             turn: Float = 0,
                             stretch: SCNVector3 = SCNVector3(1, 1, 1)) -> SCNNode {
        shape.materials = [material]
        let item = SCNNode(geometry: shape)
        item.name = name
        item.position = SCNVector3(x, y, z)
        item.eulerAngles.z = turn
        item.scale = stretch
        parent.addChildNode(item)
        return item
    }

    private static func box(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat,
                            bevel: CGFloat = 0.012) -> SCNGeometry {
        SCNBox(width: w, height: h, length: l, chamferRadius: bevel)
    }

    private static func cone(_ top: CGFloat, _ bottom: CGFloat,
                             _ height: CGFloat) -> SCNCylinder {
        let cylinder = SCNCylinder(radius: bottom, height: height)
        cylinder.topRadius = top
        cylinder.bottomRadius = bottom
        cylinder.radialSegmentCount = 28
        return cylinder
    }

    private static func capsule(_ radius: CGFloat, _ height: CGFloat) -> SCNCapsule {
        let capsule = SCNCapsule(capRadius: radius, height: height)
        capsule.radialSegmentCount = 20
        return capsule
    }

    private static func badge(_ text: String, on parent: SCNNode,
                              at x: Float, _ y: Float, _ z: Float,
                              scale: Float, material: SCNMaterial) {
        let geometry = SCNText(string: text, extrusionDepth: 0.001)
        geometry.font = UIFont.systemFont(ofSize: 1, weight: .black)
        geometry.flatness = 0.08
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        node.scale = SCNVector3(scale, scale, scale)
        node.position = SCNVector3(x, y, z)
        parent.addChildNode(node)
    }

    private static func cowboyCharacter() -> SCNNode {
        let root = SCNNode()
        // Proporciones del personaje estático: 2.95 m de altura escénica,
        // pies en Y=-1.42 y sombrero en Y=+1.50.
        let skin = fabric(base: UIColor(red: 0.70, green: 0.50, blue: 0.40, alpha: 1),
                          accent: UIColor(red: 0.96, green: 0.76, blue: 0.59, alpha: 1),
                          pattern: 3)
        let muscle = surface(UIColor(red: 0.79, green: 0.61, blue: 0.50, alpha: 1))
        let shadowSkin = surface(UIColor(red: 0.57, green: 0.37, blue: 0.31, alpha: 1))
        let ink = surface(UIColor(red: 0.09, green: 0.08, blue: 0.12, alpha: 1))
        let dark = fabric(base: UIColor(red: 0.067, green: 0.075, blue: 0.11, alpha: 1),
                          accent: UIColor(red: 0.22, green: 0.24, blue: 0.31, alpha: 1))
        let pants = fabric(base: UIColor(red: 0.10, green: 0.105, blue: 0.14, alpha: 1),
                           accent: UIColor(red: 0.35, green: 0.36, blue: 0.37, alpha: 1),
                           pattern: 1)
        let yellow = fabric(base: UIColor(red: 0.96, green: 0.67, blue: 0.09, alpha: 1),
                            accent: UIColor(red: 1.0, green: 0.92, blue: 0.38, alpha: 1),
                            pattern: 2)
        let gold = surface(UIColor(red: 1.0, green: 0.77, blue: 0.16, alpha: 1),
                           metallic: 0.35, roughness: 0.31)
        let royalBlue = surface(UIColor(red: 0.09, green: 0.33, blue: 0.92, alpha: 1),
                                metallic: 0.08)
        let whiteCloth = fabric(base: UIColor(red: 0.83, green: 0.83, blue: 0.79, alpha: 1),
                                accent: UIColor(red: 0.50, green: 0.54, blue: 0.60, alpha: 1),
                                pattern: 1)
        let hat = fabric(base: UIColor(red: 0.37, green: 0.34, blue: 0.31, alpha: 1),
                         accent: UIColor(red: 0.75, green: 0.71, blue: 0.64, alpha: 1),
                         pattern: 3)
        let brownHair = fabric(base: UIColor(red: 0.16, green: 0.11, blue: 0.09, alpha: 1),
                               accent: UIColor(red: 0.35, green: 0.24, blue: 0.19, alpha: 1))
        let leather = surface(UIColor(red: 0.24, green: 0.23, blue: 0.26, alpha: 1))
        let sandal = surface(UIColor(red: 0.51, green: 0.53, blue: 0.58, alpha: 1),
                             metallic: 0.08)

        // Cuerpo y abdomen descubierto.
        part("torso-pecho-3D", SCNSphere(radius: 0.38), skin,
             on: root, at: 0, 0.42, 0,
             stretch: SCNVector3(1.04, 1.24, 0.69))
        part("cintura", cone(0.27, 0.31, 0.26), skin,
             on: root, at: 0, -0.06, 0)
        for side: Float in [-1, 1] {
            part("pectoral", SCNSphere(radius: 0.168), muscle,
                 on: root, at: side * 0.175, 0.59, 0.217,
                 stretch: SCNVector3(1.07, 0.64, 0.39))
            for level in 0..<3 {
                part("abdominal", SCNSphere(radius: 0.099), muscle,
                     on: root, at: side * 0.113, 0.37 - Float(level) * 0.16, 0.235,
                     stretch: SCNVector3(0.95, 0.56, 0.25))
            }
            // Pintura/tatuaje lateral oscuro, típico de la referencia.
            part("tatuaje-lateral", box(0.038, 0.31, 0.018), ink,
                 on: root, at: side * 0.284, 0.20, 0.19,
                 turn: side * 0.27)
            part("costura-chaqueta", box(0.099, 0.70, 0.15), dark,
                 on: root, at: side * 0.345, 0.33, 0.075, turn: side * 0.09)
            part("franja-chaqueta", box(0.037, 0.58, 0.020), yellow,
                 on: root, at: side * 0.283, 0.38, 0.175, turn: side * 0.10)
        }
        part("cuello", SCNCylinder(radius: 0.115, height: 0.21), skin,
             on: root, at: 0, 0.83, 0)
        part("corbata-amarilla", box(0.081, 0.27, 0.025), yellow,
             on: root, at: 0, 0.59, 0.27)
        part("nudo-corbata", SCNPyramid(width: 0.14, height: 0.17, length: 0.045),
             gold, on: root, at: 0, 0.75, 0.28)
        badge("✦", on: root, at: 0.13, 0.67, 0.29, scale: 0.13, material: ink)

        // Mangas negras/amarillas, coderas oscuras, guantes y puños azul eléctrico.
        for side: Float in [-1, 1] {
            let x = side * 0.49
            part("hombrera-dorada", SCNSphere(radius: 0.24), yellow,
                 on: root, at: x, 0.73, 0,
                 stretch: SCNVector3(1.10, 0.62, 0.88))
            part("manga-azul-negro", capsule(0.142, 0.66), dark,
                 on: root, at: side * 0.53, 0.35, 0,
                 turn: side * 0.16)
            part("manga-panel-amarillo", box(0.085, 0.51, 0.052), yellow,
                 on: root, at: side * 0.548, 0.42, 0.135,
                 turn: side * 0.16)
            part("codo-negro", SCNSphere(radius: 0.15), dark,
                 on: root, at: side * 0.58, 0.115, 0.003)
            part("brazalete-azul", SCNCylinder(radius: 0.154, height: 0.095),
                 royalBlue, on: root, at: side * 0.625, 0.028, 0)
            part("guante", capsule(0.111, 0.23), leather,
                 on: root, at: side * 0.65, -0.14, 0.012,
                 turn: side * 0.10)
            part("punta-guante", box(0.14, 0.048, 0.09), dark,
                 on: root, at: side * 0.652, -0.24, 0.026)
        }

        // Pantalón negro largo con bandas amarillas asimétricas y tiras en la cintura.
        part("cadera", box(0.61, 0.31, 0.38, bevel: 0.08), pants,
             on: root, at: 0, -0.30, 0)
        part("cinturon", box(0.62, 0.077, 0.395), dark,
             on: root, at: 0, -0.205, 0.012)
        part("hebilla", box(0.112, 0.073, 0.032), gold,
             on: root, at: 0, -0.205, 0.217)
        for side: Float in [-1, 1] {
            let x = side * 0.18
            let leg = part("pierna-pantalon", capsule(0.181, 1.12), pants,
                           on: root, at: x, -0.905, 0, turn: -side * 0.038)
            leg.scale = SCNVector3(0.96, 1, 0.86)
            part("panel-rodilla", box(0.24, 0.23, 0.022), dark,
                 on: root, at: x, -0.87, 0.169)
            part("franja-amarilla", box(0.07, 0.91, 0.028), yellow,
                 on: root, at: x + side * 0.139, -0.94, 0.112,
                 turn: side * 0.03)
            part("correa-colgante", box(0.074, 0.42, 0.035), yellow,
                 on: root, at: x + side * 0.062, -0.43, 0.225,
                 turn: side * 0.13)
            part("aro-correa", SCNTorus(ringRadius: 0.046, pipeRadius: 0.012),
                 sandal, on: root, at: x + side * 0.065, -0.65, 0.242)
            part("tobillo", SCNCylinder(radius: 0.094, height: 0.16), skin,
                 on: root, at: x, -1.40, 0.02)
            part("pie-expuesto", box(0.235, 0.105, 0.36, bevel: 0.047), skin,
                 on: root, at: x, -1.47, 0.095)
            part("suela-sandalia", box(0.29, 0.041, 0.42, bevel: 0.032), sandal,
                 on: root, at: x, -1.532, 0.11)
            part("tira-sandalia", box(0.25, 0.035, 0.069), leather,
                 on: root, at: x, -1.412, 0.205)
            part("tira-cruzada", box(0.212, 0.029, 0.055), sandal,
                 on: root, at: x, -1.421, 0.11, turn: side * 0.25)
        }
        part("retazo-blanco-rodilla", SCNPyramid(width: 0.205,
                                                height: 0.29, length: 0.021),
             whiteCloth, on: root, at: -0.18, -1.014, 0.18)
        part("retazo-blanco-lateral", box(0.12, 0.40, 0.032), whiteCloth,
             on: root, at: -0.318, -1.10, 0.135,
             turn: -0.25)
        part("detalle-amarillo-pierna", box(0.071, 0.52, 0.028), gold,
             on: root, at: 0.343, -0.95, 0.116)

        // Cara parcialmente cubierta con máscara negra; sombrero vaquero gris
        // de ala ancha con copa alta y banda oscura.
        part("cabeza", SCNSphere(radius: 0.224), skin,
             on: root, at: 0, 1.035, 0,
             stretch: SCNVector3(0.93, 1.09, 0.87))
        for side: Float in [-1, 1] {
            part("cabello-lateral", capsule(0.073, 0.39), brownHair,
                 on: root, at: side * 0.18, 0.984, -0.049,
                 turn: side * 0.17)
            part("ojo", SCNSphere(radius: 0.036), ink,
                 on: root, at: side * 0.085, 1.065, 0.190)
            part("ceja", box(0.083, 0.026, 0.018), brownHair,
                 on: root, at: side * 0.089, 1.113, 0.194,
                 turn: -side * 0.14)
        }
        part("nariz", SCNSphere(radius: 0.047), skin,
             on: root, at: 0, 1.004, 0.204)
        part("mascara-negra", box(0.342, 0.165, 0.078, bevel: 0.055), dark,
             on: root, at: 0, 0.925, 0.181)
        part("mascara-pliegue", box(0.25, 0.012, 0.011), leather,
             on: root, at: 0, 0.937, 0.228)
        let brim = part("sombrero-ala-ancha", SCNCylinder(radius: 0.42, height: 0.035),
                        hat, on: root, at: 0, 1.244, 0.014,
                        stretch: SCNVector3(1.27, 1, 0.76))
        brim.eulerAngles.z = -0.035
        part("sombrero-copa", cone(0.183, 0.247, 0.325), hat,
             on: root, at: 0, 1.409, -0.038)
        part("sombrero-banda-oscura", SCNCylinder(radius: 0.253, height: 0.068),
             dark, on: root, at: 0, 1.308, -0.037)
        part("sombrero-distintivo", box(0.113, 0.046, 0.018), gold,
             on: root, at: 0, 1.305, 0.217)
        part("sombrero-cima", SCNSphere(radius: 0.19), hat,
             on: root, at: 0, 1.552, -0.04,
             stretch: SCNVector3(0.95, 0.28, 0.90))

        return root
    }
}
