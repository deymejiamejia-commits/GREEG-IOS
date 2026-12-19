import Foundation
import CryptoKit
import SceneKit
import GLTFKit2
import UIKit
import Compression

// El modelo base ROUK se muestra desde los recursos locales; el GLB equipado
// del catálogo privado lo sustituye en segundo plano cuando está disponible.
final class VMFixedCharacterCoordinator {
    var sceneIdentity: ObjectIdentifier?
    var retryCount = 0
    var modelURLString: String?
    var isLoading = false
    var loadToken = UUID()
}

enum VMFixedCharacterRenderer {
    private static let previewURL = URL(string: "https://itunes-store-private-api.onrender.com/api/v1/avatar3d/preview.glb")
    private static let characterName = "vm-fixed-character"
    private static let partCount = 18
    private static let textureFiles: [(asset: String, filename: String)] = [
        ("XTerminioCharacterTexture1", "1ad89bc7-5135-4a6b-a76f-ebb61da71c14.png"),
        ("XTerminioCharacterTexture2", "bca60fc9-309e-4ff5-812b-9dcdf4598933.png"),
        ("XTerminioCharacterTexture3", "2538eda4-0d95-41d5-8d5c-7d43bf3670e5.png"),
        ("XTerminioCharacterTexture4", "9eebecb0-e3c0-42cb-92ba-ef697483a410.png"),
        ("XTerminioCharacterTexture5", "938f0bd8-1573-4bf6-afa8-af6868ed94f8.png"),
        ("XTerminioCharacterTexture6", "rouk-texture-06.png")
    ]

    static func install(in view: SCNView, coordinator: VMFixedCharacterCoordinator,
                        remoteModelURL: URL? = nil,
                        remoteAssets: [String: DRTPrivatePatchMetadata.RemoteAsset] = [:],
                        usePreview: Bool = false,
                        onLoaded: @escaping () -> Void = {}) {
        guard let scene = view.scene else { return }
        let identity = ObjectIdentifier(scene)
        let remoteModelURL = usePreview ? (previewURL ?? remoteModelURL) : remoteModelURL
        let remoteID = remoteModelURL?.absoluteString ?? ""
        if coordinator.sceneIdentity == identity,
           coordinator.modelURLString == remoteID,
           (coordinator.isLoading || scene.rootNode.childNode(withName: characterName, recursively: false) != nil) {
            return
        }
        scene.rootNode.childNode(withName: characterName, recursively: false)?.removeFromParentNode()
        coordinator.sceneIdentity = identity
        coordinator.modelURLString = remoteID
        coordinator.isLoading = true
        let token = UUID()
        coordinator.loadToken = token

        modelQueue.async { [weak view, weak scene] in
            // Mostrar primero el personaje base incluido en la app. No espera a
            // que el catálogo privado ni el GLB remoto respondan.
            let baseModel = autoreleasepool { packagedCharacter() }
            DispatchQueue.main.async { [weak view, weak scene] in
                guard let scene, let view, view.scene === scene,
                      coordinator.loadToken == token else { return }
                if let baseModel {
                    baseModel.name = characterName
                    scene.rootNode.childNode(withName: characterName, recursively: false)?.removeFromParentNode()
                    scene.rootNode.addChildNode(baseModel)
                    view.setNeedsDisplay()
                    onLoaded()
                }
                guard let remoteModelURL else {
                    coordinator.isLoading = false
                    if baseModel == nil {
                        NSLog("NEXUS: no se pudo preparar el personaje base local")
                        coordinator.sceneIdentity = nil
                        coordinator.modelURLString = nil
                    }
                    return
                }
                // El personaje equipado se descarga y prepara sin bloquear el
                // primer render del modelo base.
                modelQueue.async { [weak view, weak scene] in
                    let remoteModel = autoreleasepool {
                        remoteCharacter(from: remoteModelURL, remoteAssets: remoteAssets)
                    }
                    DispatchQueue.main.async { [weak view, weak scene] in
                        guard let scene, let view, view.scene === scene,
                              coordinator.loadToken == token else { return }
                        coordinator.isLoading = false
                        guard let remoteModel else {
                            if baseModel == nil {
                                NSLog("NEXUS: no se pudo cargar el modelo 3D remoto ni el modelo base")
                                coordinator.sceneIdentity = nil
                                coordinator.modelURLString = nil
                            }
                            return
                        }
                        scene.rootNode.childNode(withName: characterName, recursively: false)?.removeFromParentNode()
                        remoteModel.name = characterName
                        scene.rootNode.addChildNode(remoteModel)
                        view.setNeedsDisplay()
                        onLoaded()
                    }
                }
            }
        }
    }

    private static let modelQueue = DispatchQueue(label: "Nexus.Remote3DModel", qos: .userInitiated)
    private static let parsedSceneCache = NSCache<NSString, SCNScene>()

    private static func remoteCharacter(
        from modelURL: URL,
        remoteAssets: [String: DRTPrivatePatchMetadata.RemoteAsset]
    ) -> SCNNode? {
        if modelURL == previewURL { return previewCharacter(from: modelURL) }
        guard modelURL.scheme?.lowercased() == "https",
              let modelAsset = remoteAssets.values.first(where: {
                  $0.category == "model3d" && $0.url == modelURL.absoluteString
              }) else { return nil }

        let manager = FileManager.default
        guard let caches = manager.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let directory = caches.appendingPathComponent("NexusRemote3D-v1", isDirectory: true)
        do { try manager.createDirectory(at: directory, withIntermediateDirectories: true) }
        catch { return nil }

        // El GLB es inmutable por nombre de catálogo. Conservarlo en Caches evita
        // volver a descargarlo y volver a parsearlo en cada apertura de la pantalla.
        guard let modelFile = downloadRemoteAsset(modelAsset, into: directory) else { return nil }
        let ext = modelFile.pathExtension.lowercased()
        guard ["obj", "usdz", "dae", "scn", "glb"].contains(ext) else {
            NSLog("NEXUS: formato 3D remoto no compatible; usa OBJ, USDZ, DAE, SCN o GLB")
            return nil
        }

        if ext == "obj" {
            guard let materialKey = modelAsset.materialAssetKey,
                  let materialAsset = remoteAssets[materialKey],
                  downloadRemoteAsset(materialAsset, into: directory) != nil else { return nil }
            for key in modelAsset.textureAssetKeys ?? [] {
                guard let texture = remoteAssets[key],
                      ["image", "texture_image"].contains(texture.category),
                      downloadRemoteAsset(texture, into: directory) != nil else { return nil }
            }
        }

        let cacheKey = modelURL.absoluteString as NSString
        let loadedScene: SCNScene
        if let cachedScene = parsedSceneCache.object(forKey: cacheKey) {
            loadedScene = cachedScene
        } else if ext == "glb" {
            guard let gltfScene = loadGLTFScene(from: modelFile) else { return nil }
            parsedSceneCache.setObject(gltfScene, forKey: cacheKey)
            loadedScene = gltfScene
        } else {
            guard let source = SCNSceneSource(url: modelFile, options: nil),
                  let scene = try? source.scene(options: nil) else {
                return nil
            }
            parsedSceneCache.setObject(scene, forKey: cacheKey)
            loadedScene = scene
        }
        let model = loadedScene.rootNode.clone()
        model.name = "nexus-remote-character"
        let bounds = model.boundingBox
        let minimum = bounds.min
        let maximum = bounds.max
        let span = max(maximum.x - minimum.x, max(maximum.y - minimum.y, maximum.z - minimum.z))
        guard span.isFinite, span > 0, span < 100_000 else { return nil }
        let scale = Float(2.75) / span
        model.scale = SCNVector3(scale, scale, scale)
        model.position = SCNVector3(
            -0.5 * (minimum.x + maximum.x) * scale,
            -0.5 * (minimum.y + maximum.y) * scale,
            -0.5 * (minimum.z + maximum.z) * scale
        )
        return model
    }

    // Fixed public preview only; private catalog handling remains unchanged.
    private static func previewCharacter(from url: URL) -> SCNNode? {
        let manager = FileManager.default
        guard let caches = manager.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let directory = caches.appendingPathComponent("NexusAvatarPreview-v1", isDirectory: true)
        do { try manager.createDirectory(at: directory, withIntermediateDirectories: true) }
        catch { return nil }
        let file = directory.appendingPathComponent("preview-11807385.glb")
        func valid(_ data: Data) -> Bool {
            guard data.count >= 12, data.count <= 32 * 1024 * 1024,
                  data.starts(with: Data("glTF".utf8)) else { return false }
            let bytes = Array(data.prefix(12))
            let version = UInt32(bytes[4]) | (UInt32(bytes[5]) << 8) | (UInt32(bytes[6]) << 16) | (UInt32(bytes[7]) << 24)
            let length = UInt32(bytes[8]) | (UInt32(bytes[9]) << 8) | (UInt32(bytes[10]) << 16) | (UInt32(bytes[11]) << 24)
            return version == 2 && Int(length) == data.count
        }
        let cached = try? Data(contentsOf: file)
        if cached.map(valid) != true {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
            request.setValue("model/gltf-binary", forHTTPHeaderField: "Accept")
            let session = URLSession(configuration: .ephemeral)
            let semaphore = DispatchSemaphore(value: 0)
            let task = session.dataTask(with: request) { data, response, _ in
                defer { semaphore.signal() }
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      response?.url == url, let data, valid(data) else { return }
                try? data.write(to: file, options: .atomic)
            }
            task.resume()
            guard semaphore.wait(timeout: .now() + 30) == .success else {
                task.cancel()
                session.invalidateAndCancel()
                return nil
            }
            session.finishTasksAndInvalidate()
        }
        guard let data = try? Data(contentsOf: file), valid(data) else { return nil }
        let key = url.absoluteString as NSString
        let scene: SCNScene
        if let cachedScene = parsedSceneCache.object(forKey: key) {
            scene = cachedScene
        } else {
            guard let loaded = loadGLTFScene(from: file) else {
                try? manager.removeItem(at: file)
                return nil
            }
            parsedSceneCache.setObject(loaded, forKey: key)
            scene = loaded
        }
        let model = scene.rootNode.clone()
        let bounds = model.boundingBox
        let minimum = bounds.min
        let maximum = bounds.max
        let span = max(maximum.x - minimum.x, max(maximum.y - minimum.y, maximum.z - minimum.z))
        guard span.isFinite, span > 0, span < 100_000 else { return nil }
        let scale = Float(2.75) / span
        model.scale = SCNVector3(scale, scale, scale)
        model.position = SCNVector3(-0.5 * (minimum.x + maximum.x) * scale,
                                    -0.5 * (minimum.y + maximum.y) * scale,
                                    -0.5 * (minimum.z + maximum.z) * scale)
        return model
    }

    private static func loadGLTFScene(from url: URL) -> SCNScene? {
        let semaphore = DispatchSemaphore(value: 0)
        var result: SCNScene?
        var finished = false
        GLTFAsset.load(with: url, options: [:]) { _, status, asset, error, _ in
            guard !finished else { return }
            if let asset {
                result = SCNScene(gltfAsset: asset)
                finished = true
                semaphore.signal()
            } else if let error {
                NSLog("NEXUS: error al abrir Golden Sakura GLB: %@", error.localizedDescription)
                finished = true
                semaphore.signal()
            } else if status == .error || status == .complete {
                finished = true
                semaphore.signal()
            }
        }
        guard semaphore.wait(timeout: .now() + 60) == .success else {
            NSLog("NEXUS: timeout cargando Golden Sakura GLB")
            return nil
        }
        return result
    }

    private static func downloadRemoteAsset(
        _ asset: DRTPrivatePatchMetadata.RemoteAsset,
        into directory: URL
    ) -> URL? {
        guard let rawName = asset.fileName,
              rawName.range(of: "^[A-Za-z0-9][A-Za-z0-9 _().-]{0,127}$", options: .regularExpression) != nil,
              !rawName.contains(".."),
              let url = URL(string: asset.url),
              url.scheme?.lowercased() == "https", url.host != nil else { return nil }

        let destination = directory.appendingPathComponent(rawName)
        if FileManager.default.fileExists(atPath: destination.path),
           let cached = try? Data(contentsOf: destination),
           !cached.isEmpty, cached.count <= 32 * 1024 * 1024,
           (asset.category != "model3d" || cached.starts(with: Data("glTF".utf8))) {
            return destination
        }

        var request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 25)
        request.setValue("model/gltf-binary, application/octet-stream, */*;q=0.8", forHTTPHeaderField: "Accept")
        let session = URLSession(configuration: .ephemeral)
        let semaphore = DispatchSemaphore(value: 0)
        var resultData: Data?
        var statusCode = 0
        let task = session.dataTask(with: request) { data, response, _ in
            resultData = data
            statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            semaphore.signal()
        }
        task.resume()
        guard semaphore.wait(timeout: .now() + 65) == .success else {
            task.cancel()
            session.invalidateAndCancel()
            return nil
        }
        session.finishTasksAndInvalidate()
        guard statusCode == 200, let data = resultData,
              !data.isEmpty, data.count <= 32 * 1024 * 1024 else {
            NSLog("NEXUS GLB: descarga HTTP %d sin datos válidos", statusCode)
            return nil
        }
        if asset.category == "model3d", !data.starts(with: Data("glTF".utf8)) {
            NSLog("NEXUS GLB: el servidor no entregó un archivo GLB válido (%ld bytes)", data.count)
            return nil
        }
        do {
            try data.write(to: destination, options: .atomic)
            return destination
        } catch {
            return nil
        }
    }

    private static func packagedCharacter() -> SCNNode? {
        guard let directory = modelDirectory(),
              prepareModelFiles(in: directory) else { return nil }
        let objectURL = directory.appendingPathComponent("rouk-character.obj")
        guard let loadedScene = SCNSceneSource(url: objectURL, options: nil)?
            .scene(options: nil) else { return nil }

        var textures: [String: UIImage] = [:]
        for (index, texture) in textureFiles.enumerated() {
            let url = directory.appendingPathComponent(texture.filename)
            guard let image = UIImage(contentsOfFile: url.path) else {
                NSLog("Nexus Hub: no se pudo decodificar la textura ROUK %d", index + 1)
                return nil
            }
            textures["ROUK_\(index + 1)"] = image
        }

        let model = loadedScene.rootNode.clone()
        model.name = "rouk-user-glb"
        var appliedTextures = Set<String>()
        var hasUnmappedGeometry = false
        model.enumerateChildNodes { node, _ in
            guard let geometry = node.geometry else { return }
            let materials = geometry.materials.isEmpty ? [SCNMaterial()] : geometry.materials
            geometry.materials = materials.map { imported in
                let material = SCNMaterial()
                material.lightingModel = .constant
                material.isDoubleSided = true
                let names = [imported.name, geometry.name, node.name].compactMap { $0 }
                if let name = names.first(where: { textures[$0] != nil }),
                   let image = textures[name] {
                    material.diffuse.contents = image
                    appliedTextures.insert(name)
                } else {
                    hasUnmappedGeometry = true
                }
                material.diffuse.minificationFilter = .linear
                material.diffuse.magnificationFilter = .linear
                material.diffuse.mipFilter = .linear
                material.diffuse.maxAnisotropy = 8
                return material
            }
        }
        guard !hasUnmappedGeometry, appliedTextures.count == textureFiles.count else {
            NSLog("Nexus Hub: el modelo ROUK solo vinculó %d texturas", appliedTextures.count)
            return nil
        }

        let bounds = model.boundingBox
        let minimum = bounds.min
        let maximum = bounds.max
        let span = max(maximum.x - minimum.x,
                       max(maximum.y - minimum.y, maximum.z - minimum.z))
        guard span.isFinite, span > 0, span < 100_000 else { return nil }

        let scale = Float(2.75) / span
        model.scale = SCNVector3(scale, scale, scale)
        model.position = SCNVector3(
            -0.5 * (minimum.x + maximum.x) * scale,
            -0.5 * (minimum.y + maximum.y) * scale,
            -0.5 * (minimum.z + maximum.z) * scale
        )
        return model
    }

    private static func modelDirectory() -> URL? {
        guard let caches = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask
        ).first else { return nil }
        let directory = caches.appendingPathComponent("NexusHubROUKModel-v4", isDirectory: true)
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true
            )
            return directory
        } catch {
            return nil
        }
    }

    // Las piezas OBJ se comprimen únicamente en el checkout efímero de CI.
    // El prefijo permite conservar compatibilidad con recursos antiguos sin comprimir.
    private static func decodeModelPart(_ data: Data) -> Data? {
        let magic = Data("NOBJZ1".utf8)
        guard data.count >= magic.count + 4,
              data.prefix(magic.count) == magic else { return data }
        let header = data[magic.count..<(magic.count + 4)]
        let expected = header.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        guard expected > 0, expected <= 8 * 1024 * 1024 else { return nil }
        // CI uses zlib.compress, which wraps the raw DEFLATE stream in
        // a 2-byte header and a 4-byte Adler-32 trailer. Compression
        // expects the DEFLATE stream itself for COMPRESSION_ZLIB.
        let wrapped = data.dropFirst(magic.count + 4)
        guard wrapped.count > 6 else { return nil }
        let flags = wrapped[wrapped.startIndex + 1]
        let method = wrapped[wrapped.startIndex]
        guard method & 0x0F == 8, flags & 0x20 == 0,
              ((Int(method) << 8) | Int(flags)) % 31 == 0 else { return nil }
        let compressed = wrapped.dropFirst(2).dropLast(4)
        var output = Data(count: Int(expected))
        let decoded = output.withUnsafeMutableBytes { destination in
            compressed.withUnsafeBytes { source in
                guard let dst = destination.bindMemory(to: UInt8.self).baseAddress,
                      let src = source.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(
                    dst, Int(expected), src, compressed.count, nil, COMPRESSION_ZLIB
                )
            }
        }
        guard decoded == Int(expected) else { return nil }
        return output
    }

    private static func prepareModelFiles(in directory: URL) -> Bool {
        let objectURL = directory.appendingPathComponent("rouk-character.obj")
        let materialURL = directory.appendingPathComponent("model.mtl")
        let manager = FileManager.default
        if manager.fileExists(atPath: objectURL.path),
           manager.fileExists(atPath: materialURL.path),
           textureFiles.allSatisfy({
               manager.fileExists(atPath: directory.appendingPathComponent($0.filename).path)
           }) {
            return true
        }

        var objectData = Data()
        for index in 1...partCount {
            guard let part = NSDataAsset(name: "XTerminioCharacterModelPart\(index)") else {
                NSLog("Nexus Hub: falta la pieza OBJ ROUK %d", index)
                return false
            }
            guard let decodedPart = decodeModelPart(part.data) else {
                NSLog("Nexus Hub: no se pudo decodificar la pieza OBJ ROUK %d", index)
                return false
            }
            objectData.append(decodedPart)
        }
        guard let material = NSDataAsset(name: "XTerminioCharacterMaterial") else {
            NSLog("Nexus Hub: falta el material MTL ROUK")
            return false
        }

        do {
            try objectData.write(to: objectURL, options: .atomic)
            try material.data.write(to: materialURL, options: .atomic)
            for texture in textureFiles {
                guard let asset = NSDataAsset(name: texture.asset) else {
                    NSLog("Nexus Hub: falta la textura ROUK %@", texture.asset)
                    return false
                }
                try asset.data.write(
                    to: directory.appendingPathComponent(texture.filename),
                    options: .atomic
                )
            }
            return true
        } catch {
            NSLog("Nexus Hub: error preparando el modelo ROUK: %@", error.localizedDescription)
            return false
        }
    }
}
