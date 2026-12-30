import AppKit
import SceneKit
import Metal
import SwiftUI

struct TextureMaps: @unchecked Sendable {
    var id = UUID()
    var images: [String: CGImage]
    var backend = ""
}

enum SurfaceRenderer {
    static func backend(_ dir: URL) -> String {
        FileManager.default.fileExists(atPath: dir.appendingPathComponent("metal.json").path) ? "Metal" : "CPU"
    }
    static func load(directory: URL) -> TextureMaps {
        var images: [String: CGImage] = [:]
        for name in ["basecolor", "normal", "roughness", "metallic", "height", "ao", "emission", "opacity", "smoothness", "metallic_smoothness", "cavity", "curvature", "mask", "thickness", "subsurface", "anisotropy", "flow", "strand"] {
            let url = directory.appendingPathComponent(name + ".png")
            if let data = try? Data(contentsOf: url), let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                images[name] = image
            }
        }
        return TextureMaps(images: images, backend: backend(directory))
    }
}

final class SceneStage {
    let scene = SCNScene()
    let object = SCNNode()
    let camera = SCNNode()
    let key = SCNNode()
    let fill = SCNNode()
    let rim = SCNNode()
    let ambient = SCNNode()
    var surface: Surface = .sphere
    var imported: SCNNode?
    var loadedURL: URL?
    var failedURL: URL?
    var lastMapID: UUID?
    var lastChannel: Channel?
    var lastExposure: Double?
    var lastRig: Int?
    init() {
        let cameraObject = SCNCamera()
        cameraObject.fieldOfView = 36
        cameraObject.wantsHDR = true
        cameraObject.exposureOffset = 0
        camera.camera = cameraObject
        camera.position = SCNVector3(0, 0.15, 5.5)
        camera.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(camera)
        scene.rootNode.addChildNode(object)
        func light(_ node: SCNNode, _ type: SCNLight.LightType, _ color: NSColor, _ intensity: CGFloat, _ position: SCNVector3) {
            let l = SCNLight()
            l.type = type; l.color = color; l.intensity = intensity
            l.attenuationStartDistance = 8; l.attenuationEndDistance = 30
            node.light = l; node.position = position
            node.look(at: SCNVector3Zero)
            scene.rootNode.addChildNode(node)
        }
        light(key, .omni, NSColor(hex: "#FFF1DF"), 110, SCNVector3(-3, 4, 4))
        light(fill, .omni, NSColor(hex: "#CADFFF"), 30, SCNVector3(3, 1, 2))
        light(rim, .omni, NSColor(hex: "#FFBD80"), 55, SCNVector3(0, 3, -3))
        light(ambient, .ambient, NSColor(hex: "#D4E1EA"), 30, SCNVector3(0, 0, 0))
        scene.lightingEnvironment.contents = Self.studioEnvironment()
        scene.lightingEnvironment.intensity = 0.8
        setSurface(.sphere)
    }
    static func studioEnvironment() -> NSImage? {
        let w = 512, h = 256
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        func smoothBox(_ u: Double, _ v: Double, _ x: Double, _ y: Double, _ sx: Double, _ sy: Double) -> Double {
            let dx = min(abs(u - x), 1 - abs(u - x)) / sx
            let dy = abs(v - y) / sy
            return max(0, min(1, (1 - max(dx, dy)) * 14))
        }
        for y in 0..<h {
            for x in 0..<w {
                let u = Double(x) / Double(w), v = Double(y) / Double(h)
                let soft = smoothBox(u, v, 0.22, 0.38, 0.10, 0.20)
                let strip = smoothBox(u, v, 0.67, 0.43, 0.035, 0.24)
                let back = smoothBox(u, v, 0.91, 0.35, 0.13, 0.09)
                let base = 35 + 42 * max(0, 1 - v * 1.5)
                let values = [base * 0.86 + soft * 180 + strip * 140 + back * 105,
                              base * 0.98 + soft * 167 + strip * 158 + back * 90,
                              base * 1.12 + soft * 148 + strip * 175 + back * 75]
                let index = (y * w + x) * 4
                for c in 0..<3 { bytes[index + c] = UInt8(max(0, min(255, Int(values[c])))) }
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: w, height: h))
    }
    func setSurface(_ shape: Surface) {
        surface = shape
        object.childNodes.forEach { $0.removeFromParentNode() }
        let geometry: SCNGeometry
        switch shape {
        case .sphere:
            let g = SCNSphere(radius: 1.22); g.segmentCount = 128; geometry = g
        case .plane:
            let g = SCNPlane(width: 2.45, height: 2.45); g.cornerRadius = 0.06; geometry = g
        case .cube:
            let g = SCNBox(width: 1.8, height: 1.8, length: 1.8, chamferRadius: 0.10); geometry = g
        case .cylinder:
            let g = SCNCylinder(radius: 0.95, height: 2.05); g.radialSegmentCount = 96; geometry = g
        case .model:
            if let imported = imported {
                object.addChildNode(imported.clone()); return
            }
            let g = SCNBox(width: 1.8, height: 1.8, length: 1.8, chamferRadius: 0.1); geometry = g
        }
        let node = SCNNode(geometry: geometry)
        if shape == .sphere { node.eulerAngles = SCNVector3(0.12, -0.5, 0) }
        if shape == .cube { node.eulerAngles = SCNVector3(0.25, -0.55, 0) }
        if shape == .cylinder { node.eulerAngles = SCNVector3(0.25, -0.3, 0) }
        object.addChildNode(node)
    }
    func loadModel(_ url: URL) throws {
        let loaded = try SCNScene(url: url, options: [.checkConsistency: true])
        let node = SCNNode()
        for child in loaded.rootNode.childNodes { node.addChildNode(child.clone()) }
        let (minP, maxP) = node.boundingBox
        let span = max(maxP.x - minP.x, max(maxP.y - minP.y, maxP.z - minP.z))
        guard span > 0 else { throw CocoaError(.fileReadCorruptFile) }
        let wrapper = SCNNode()
        node.position = SCNVector3(-(minP.x + maxP.x) / 2, -(minP.y + maxP.y) / 2, -(minP.z + maxP.z) / 2)
        wrapper.addChildNode(node)
        let scaled = SCNNode(); scaled.addChildNode(wrapper)
        let f = CGFloat(2.35) / span
        scaled.scale = SCNVector3(f, f, f)
        imported = scaled; loadedURL = url; failedURL = nil; setSurface(.model)
    }
    func setOrbit(_ orbit: Orbit) {
        let d = orbit.distance, cp = cos(orbit.pitch)
        camera.position = SCNVector3(d * sin(orbit.yaw) * cp, d * sin(orbit.pitch), d * cos(orbit.yaw) * cp)
        camera.look(at: SCNVector3Zero)
    }
    static func material(_ maps: TextureMaps, channel: String) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.isDoubleSided = true
        func texture(_ key: String) -> NSImage? {
            guard let image = maps.images[key] else { return nil }
            return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        }
        let colorKey = channel == "material" ? "basecolor" : channel
        if let image = texture(colorKey) { material.diffuse.contents = image }
        else { material.diffuse.contents = NSColor(hex: "#687D83") }
        if channel == "material" {
            if let image = texture("normal") { material.normal.contents = image }
            material.normal.intensity = 0.85
            if let image = texture("roughness") { material.roughness.contents = image }
            else { material.roughness.contents = 0.4 }
            if let image = texture("metallic") { material.metalness.contents = image }
            else { material.metalness.contents = 0.9 }
            if let image = texture("ao") { material.ambientOcclusion.contents = image }
            if let image = texture("emission") { material.emission.contents = image }
            // The base-color PNG carries the same opacity in its alpha channel.
            if let image = texture("basecolor"), maps.images["opacity"] != nil {
                material.transparent.contents = image
                material.transparencyMode = .aOne
            }
        } else {
            // Display the channel values without studio lighting changing their appearance.
            material.lightingModel = .constant
            material.roughness.contents = 0.8
            material.metalness.contents = 0
        }
        return material
    }

    func apply(_ maps: TextureMaps, channel: Channel, exposure: Double, rig: Int) {
        let material = Self.material(maps, channel: channel == .material ? "material" : channel.key)
        object.enumerateChildNodes { node, _ in
            if let g = node.geometry { g.materials = [material] }
        }
        light(exposure: exposure, rig: rig)
    }

    func light(exposure: Double, rig: Int) {
        key.light?.intensity = CGFloat(110 * exposure)
        fill.light?.intensity = CGFloat(30 * exposure)
        rim.light?.intensity = CGFloat(55 * exposure)
        key.position = rig == 1 ? SCNVector3(3, 4, 4) : rig == 2 ? SCNVector3(-1, 4, 1) : SCNVector3(-3, 4, 4)
        key.light?.color = NSColor(hex: rig == 1 ? "#B8D9FF" : rig == 2 ? "#FFFFFF" : "#FFF1D8")
    }

}

final class OrbitView: SCNView {
    var onOrbit: ((Double, Double, Double) -> Void)?
    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self) }
    override var acceptsFirstResponder: Bool { true }
    override func mouseDragged(with event: NSEvent) {
        onOrbit?(-Double(event.deltaX) * 0.009, Double(event.deltaY) * 0.009, 1)
    }
    override func scrollWheel(with event: NSEvent) {
        onOrbit?(0, 0, exp(-Double(event.scrollingDeltaY) * 0.018))
    }
    override func magnify(with event: NSEvent) {
        onOrbit?(0, 0, exp(-Double(event.magnification)))
    }
}

struct ScenePreview: NSViewRepresentable {
    var maps: TextureMaps
    var shape: Surface
    var channel: Channel
    var exposure: Double
    var rig: Int
    @Binding var orbit: Orbit
    var importedURL: URL?
    func makeCoordinator() -> SceneStage { SceneStage() }
    func makeNSView(context: Context) -> OrbitView {
        let view = OrbitView()
        view.scene = context.coordinator.scene
        view.pointOfView = context.coordinator.camera
        view.backgroundColor = .clear
        view.allowsCameraControl = false
        view.autoenablesDefaultLighting = false
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 60
        return view
    }
    func updateNSView(_ view: OrbitView, context: Context) {
        let stage = context.coordinator
        var changed = false
        if let url = importedURL, stage.loadedURL != url, stage.failedURL != url {
            if (try? stage.loadModel(url)) != nil { changed = true }
            else { stage.failedURL = url }
        }
        if stage.surface != shape { stage.setSurface(shape); changed = true }
        if changed || stage.lastMapID != maps.id || stage.lastChannel != channel || stage.lastExposure != exposure || stage.lastRig != rig {
            stage.apply(maps, channel: channel, exposure: exposure, rig: rig)
            stage.lastMapID = maps.id; stage.lastChannel = channel
            stage.lastExposure = exposure; stage.lastRig = rig
        }
        stage.setOrbit(orbit)
        let binding = $orbit
        view.onOrbit = { yaw, pitch, zoom in
            var next = binding.wrappedValue
            next.yaw += yaw
            next.pitch = min(1.48, max(-1.48, next.pitch + pitch))
            next.distance = min(15, max(2.8, next.distance * zoom))
            binding.wrappedValue = next
        }
    }
}

enum CaptureMode {
    static var enabled: Bool { ProcessInfo.processInfo.arguments.contains("--capture") }
}

struct SceneCanvas: View {
    var maps: TextureMaps
    var shape: Surface
    var channel: Channel
    var exposure: Double
    var rig: Int
    @Binding var orbit: Orbit
    var importedURL: URL?
    var body: some View {
        if CaptureMode.enabled {
            GeometryReader { geo in
                if let image = snapshot(geo.size) {
                    Image(nsImage: image).resizable().interpolation(.high)
                }
            }
        } else {
            ScenePreview(maps: maps, shape: shape, channel: channel, exposure: exposure, rig: rig, orbit: $orbit, importedURL: importedURL)
        }
    }
    func snapshot(_ size: CGSize) -> NSImage? {
        guard size.width > 1, size.height > 1 else { return nil }
        let stage = SceneStage()
        if let url = importedURL { try? stage.loadModel(url) }
        stage.setSurface(shape)
        stage.apply(maps, channel: channel, exposure: exposure, rig: rig)
        stage.setOrbit(orbit)
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = stage.scene
        renderer.pointOfView = stage.camera
        stage.scene.background.contents = NSColor.clear
        return renderer.snapshot(atTime: 0, with: CGSize(width: size.width * 2, height: size.height * 2), antialiasingMode: .none)
    }
}
