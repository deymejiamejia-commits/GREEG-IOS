import Foundation
import SceneKit
import UIKit
import simd

// Personaje ESTÁTICO convertido desde ASD(1).fbx: seis submallas con UV.
// No usa UID, API, controles de cámara, pedestal ni animación.
final class VMFixedCharacterCoordinator {
    var sceneIdentity: ObjectIdentifier?
}

enum VMFixedCharacterRenderer {
    private static let characterName = "vm-fixed-character"
    private static let meshAsset = "GreggCharacterMesh"
    private static let vertexStride = 32

    static func install(in view: SCNView, coordinator: VMFixedCharacterCoordinator) {
        guard let scene = view.scene else { return }
        let identity = ObjectIdentifier(scene)
        if coordinator.sceneIdentity == identity,
           scene.rootNode.childNode(withName: characterName, recursively: false) != nil {
            return
        }
        scene.rootNode.childNode(withName: characterName, recursively: false)?
            .removeFromParentNode()

        guard let model = packagedCharacter() else {
            // Nunca mostrar el antiguo Alok ni un muñeco inventado.
            NSLog("Gregg FBX: falta o es inválido el recurso GreggCharacterMesh")
            return
        }
        model.name = characterName
        scene.rootNode.addChildNode(model)
        coordinator.sceneIdentity = identity
    }

    private struct BinaryReader {
        let bytes: Data
        var offset = 0

        mutating func readBytes(_ length: Int) -> Data? {
            guard length >= 0, offset <= bytes.count,
                  length <= bytes.count - offset else { return nil }
            let value = bytes.subdata(in: offset ..< offset + length)
            offset += length
            return value
        }

        mutating func readUInt8() -> UInt8? {
            guard let data = readBytes(1) else { return nil }
            return data[0]
        }

        mutating func readUInt32() -> UInt32? {
            guard let data = readBytes(4) else { return nil }
            return UInt32(data[0])
                | (UInt32(data[1]) << 8)
                | (UInt32(data[2]) << 16)
                | (UInt32(data[3]) << 24)
        }
    }

    private static func float32(_ bytes: Data, at offset: Int) -> Float {
        let bits = UInt32(bytes[offset])
            | UInt32(bytes[offset + 1]) << 8
            | UInt32(bytes[offset + 2]) << 16
            | UInt32(bytes[offset + 3]) << 24
        return Float(bitPattern: bits)
    }

    private static func textile(_ key: String) -> SCNMaterial {
        let m = SCNMaterial()
        m.name = "FBX-" + key
        m.lightingModel = .physicallyBased
        // Conserva UV originales del FBX. Sepatu no fue proporcionada,
        // por lo que el calzado reutiliza celana.jpg sin tintes artificiales.
        let preferred: String
        switch key {
        case "jacket": preferred = "20210528_115100"
        case "pants", "footwear": preferred = "celana"
        case "skin": preferred = "kulit"
        case "hair": preferred = "rambut"
        default: preferred = "kacamata"
        }
        if let url = Bundle.main.url(forResource: preferred, withExtension: "jpg",
                                     subdirectory: "AlokModel/Textures"),
           let texture = UIImage(contentsOfFile: url.path) {
            m.diffuse.contents = texture
        } else {
            m.diffuse.contents = UIColor(white: 0.56, alpha: 1)
        }
        m.diffuse.wrapS = .clamp
        m.diffuse.wrapT = .clamp
        m.roughness.contents = NSNumber(value: 0.86)
        m.metalness.contents = NSNumber(value: 0.04)
        m.isDoubleSided = true
        return m
    }

    private static func packagedCharacter() -> SCNNode? {
        guard let asset = NSDataAsset(name: meshAsset) else { return nil }
        var reader = BinaryReader(bytes: asset.data)
        guard reader.readBytes(4) == Data("G3D1".utf8),
              let count = reader.readUInt32(), count == 6
        else { return nil }

        let root = SCNNode()
        var minXYZ = SIMD3<Float>(repeating: Float.greatestFiniteMagnitude)
        var maxXYZ = SIMD3<Float>(repeating: -Float.greatestFiniteMagnitude)

        for _ in 0..<Int(count) {
            guard let labelSize = reader.readUInt8(),
                  let labelData = reader.readBytes(Int(labelSize)),
                  let label = String(data: labelData, encoding: .ascii),
                  let rawCount = reader.readUInt32()
            else { return nil }
            let vertexCount = Int(rawCount)
            guard vertexCount > 0, vertexCount < 100_000,
                  vertexCount % 3 == 0,
                  let bytes = reader.readBytes(vertexCount * vertexStride)
            else { return nil }

            let vertexSource = SCNGeometrySource(
                data: bytes, semantic: .vertex, vectorCount: vertexCount,
                usesFloatComponents: true, componentsPerVector: 3,
                bytesPerComponent: 4, dataOffset: 0, dataStride: vertexStride)
            let normalSource = SCNGeometrySource(
                data: bytes, semantic: .normal, vectorCount: vertexCount,
                usesFloatComponents: true, componentsPerVector: 3,
                bytesPerComponent: 4, dataOffset: 12, dataStride: vertexStride)
            let uvSource = SCNGeometrySource(
                data: bytes, semantic: .texcoord, vectorCount: vertexCount,
                usesFloatComponents: true, componentsPerVector: 2,
                bytesPerComponent: 4, dataOffset: 24, dataStride: vertexStride)
            let indices: [UInt32] = (0..<vertexCount).map { UInt32($0) }
            let indexData = indices.withUnsafeBytes { Data($0) }
            let triangles = SCNGeometryElement(
                data: indexData, primitiveType: .triangles,
                primitiveCount: vertexCount / 3, bytesPerIndex: 4)
            let geometry = SCNGeometry(
                sources: [vertexSource, normalSource, uvSource],
                elements: [triangles])
            geometry.materials = [textile(label)]
            let node = SCNNode(geometry: geometry)
            node.name = "Gregg-" + label
            root.addChildNode(node)

            // Bbox global sobre los vértices reales, no sobre la plataforma.
            for offset in stride(from: 0, to: bytes.count, by: vertexStride) {
                let v = SIMD3<Float>(
                    float32(bytes, at: offset),
                    float32(bytes, at: offset + 4),
                    float32(bytes, at: offset + 8))
                guard v.x.isFinite, v.y.isFinite, v.z.isFinite else { return nil }
                minXYZ = simd_min(minXYZ, v)
                maxXYZ = simd_max(maxXYZ, v)
            }
        }
        guard reader.offset == reader.bytes.count else { return nil }
        let span = max(maxXYZ.x - minXYZ.x,
                       max(maxXYZ.y - minXYZ.y, maxXYZ.z - minXYZ.z))
        guard span.isFinite, span > 0, span < 100_000 else { return nil }
        let scale = Float(2.75) / span
        root.scale = SCNVector3(scale, scale, scale)
        root.position = SCNVector3(
            -0.5 * (minXYZ.x + maxXYZ.x) * scale,
            -0.5 * (minXYZ.y + maxXYZ.y) * scale,
            -0.5 * (minXYZ.z + maxXYZ.z) * scale)
        return root
    }
}
