import SwiftUI
import SceneKit
import Metal

@MainActor
final class StudioStage {
    let stage = SceneStage()
    private var meshID: UUID?
    private var nodes: [String: SCNNode] = [:]
    private var maps: [String: UUID] = [:]
    private var channel = ""
    private var selected = ""
    private var colored = Set<String>()
    private var widthRatio = 1.0
    private var camera = StudioCamera()
    private(set) var scale: Float = 1

    func update(_ studio: MaterialStudio, variant: String, size: CGSize) {
        guard let project = studio.project else { return }
        let mesh = project.mesh
        if meshID != mesh.id {
            stage.object.childNodes.forEach { $0.removeFromParentNode() }
            maps = [:]; nodes = [:]; colored = []
            let size = mesh.bounds.maximum - mesh.bounds.minimum
            widthRatio = Double(min(1, max(size.x, size.z) / mesh.bounds.span))
            meshID = mesh.id
            scale = 2.35 / mesh.bounds.span
            stage.object.simdScale = SIMD3(repeating: scale)
            stage.object.simdPosition = -mesh.bounds.center * scale
            for surface in mesh.surfaces {
                let node = SCNNode(geometry: surface.geometry.copy() as? SCNGeometry)
                node.name = surface.id
                nodes[surface.id] = node
                stage.object.addChildNode(node)
            }
        }
        let images = studio.maps[variant] ?? [:]
        for part in project.kit.parts {
            guard let node = nodes[part.id] else { continue }
            node.isHidden = studio.isolated && part.id != studio.selected
            let original = studio.channel == "vertex" || images[part.id] == nil
            if original != colored.contains(part.id), let surface = mesh.surfaces.first(where: { $0.id == part.id }) {
                if original { colored.insert(part.id) } else { colored.remove(part.id) }
                node.geometry = ((original ? surface.vertexGeometry : nil) ?? surface.geometry).copy() as? SCNGeometry
                maps[part.id] = nil
            }
            if !original, let textures = images[part.id]?.textures {
                if maps[part.id] != textures.id || channel != studio.channel {
                    let material = SceneStage.material(textures, channel: studio.channel)
                    if studio.channel.hasPrefix("masks/") && (part.id != studio.selected || textures.images[studio.channel] == nil) {
                        material.diffuse.contents = NSColor.black
                    }
                    node.geometry?.materials = [material]
                    maps[part.id] = textures.id
                }
            } else if maps[part.id] != nil || channel != studio.channel || node.geometry?.firstMaterial?.name != "loading" {
                let material = SCNMaterial()
                material.name = "loading"
                material.lightingModel = .physicallyBased
                material.isDoubleSided = true
                if node.geometry?.sources(for: .color).isEmpty == false {
                    material.diffuse.contents = NSColor.white
                    material.lightingModel = .constant
                } else if let recipe = project.kit.material(part, variant)?.recipe {
                    material.diffuse.contents = NSColor(hex: recipe.color)
                    material.metalness.contents = recipe.metallic
                    material.roughness.contents = recipe.roughness
                }
                node.geometry?.materials = [material]
                maps[part.id] = nil
            }
        }
        if selected != studio.selected, !selected.isEmpty, !CaptureMode.enabled, let node = nodes[studio.selected] {
            // A short selection pulse identifies tiny pieces without permanently tinting the comparison.
            let surface = node.geometry?.copy() as? SCNGeometry
            let highlight = SCNMaterial()
            highlight.lightingModel = .constant
            highlight.diffuse.contents = NSColor(hex: "#5EE8D1")
            highlight.isDoubleSided = true
            highlight.writesToDepthBuffer = false
            surface?.materials = [highlight]
            let pulse = SCNNode(geometry: surface)
            pulse.name = studio.selected
            pulse.renderingOrder = 20
            pulse.opacity = 0.6
            node.addChildNode(pulse)
            pulse.runAction(.sequence([.fadeOut(duration: 0.38), .removeFromParentNode()]))
        }
        selected = studio.selected
        channel = studio.channel
        stage.light(exposure: studio.exposure, rig: studio.rig)
        camera = studio.camera
        fit(size)
    }

    func fit(_ size: CGSize) {
        let orbit = camera.orbit
        let ratio = max(1, (camera.focusScale == 1 ? widthRatio : 1) * size.height / max(size.width, 1))
        let distance = Float(orbit.distance * camera.focusScale * ratio * 0.925)
        let cp = cos(orbit.pitch)
        let direction = SIMD3<Float>(Float(sin(orbit.yaw) * cp), Float(sin(orbit.pitch)), Float(cos(orbit.yaw) * cp))
        stage.camera.camera?.zNear = max(0.00005, Double(distance) * 0.002)
        stage.camera.camera?.zFar = Double(distance) + 10
        stage.camera.simdPosition = camera.target + direction * distance
        stage.camera.simdLook(at: camera.target)
    }

    func snapshot(_ size: CGSize) -> NSImage? {
        guard size.width > 1, size.height > 1 else { return nil }
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = stage.scene
        renderer.pointOfView = stage.camera
        stage.scene.background.contents = NSColor.clear
        return renderer.snapshot(atTime: 0, with: CGSize(width: size.width * 2, height: size.height * 2),
                                 antialiasingMode: .multisampling4X)
    }
}

final class StudioSceneView: SCNView {
    struct Sample {
        var part: String
        var point: StudioPoint
        var radius: CGFloat
    }

    let studioStage = StudioStage()
    weak var studio: MaterialStudio?
    var readOnly = false
    private var tracking: NSTrackingArea?
    private var painting = false, navigating = false, moved = false
    private var start: NSPoint = .zero
    private var surface = ""
    private var segments: [[StudioPoint]] = []
    private var broken = false
    private let outline = CAShapeLayer(), trace = CAShapeLayer()
    private var path = CGMutablePath()

    func configure() {
        scene = studioStage.stage.scene
        pointOfView = studioStage.stage.camera
        backgroundColor = .clear
        antialiasingMode = .multisampling4X
        preferredFramesPerSecond = 60
        autoenablesDefaultLighting = false
        wantsLayer = true
        for overlay in [trace, outline] {
            overlay.fillColor = nil
            overlay.lineCap = .round
            overlay.lineJoin = .round
            overlay.actions = ["path": NSNull(), "strokeColor": NSNull(), "lineWidth": NSNull()]
            layer?.addSublayer(overlay)
        }
        outline.strokeColor = NSColor.white.cgColor
        outline.lineWidth = 1.5
        outline.shadowColor = NSColor.black.cgColor
        outline.shadowOpacity = 0.8
        outline.shadowRadius = 1.5
        outline.shadowOffset = .zero
    }

    override func layout() {
        super.layout()
        studioStage.fit(bounds.size)
        trace.frame = bounds; outline.frame = bounds
    }

    override var acceptsFirstResponder: Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    func sample(at location: NSPoint) -> Sample? {
        // A ray exactly on a shared edge can miss both front triangles in SceneKit.
        // Sample just inside the pixel, off both the symmetry axes and diagonal.
        let ray = NSPoint(x: location.x + 1.0 / 128, y: location.y + 1.0 / 256)
        guard bounds.contains(location), let hit = hitTest(ray, options: [
            .backFaceCulling: false, .ignoreHiddenNodes: true,
            .searchMode: SCNHitTestSearchMode.closest.rawValue
        ]).first, let id = hit.node.name else { return nil }
        let p = hit.localCoordinates, n = hit.localNormal
        let center = SIMD3<Float>(hit.worldCoordinates)
        let r = Float(studio?.editing?.radius ?? 0) * studioStage.scale
        let offset = center + studioStage.stage.camera.simdWorldRight * r
        let radius = abs(projectPoint(SCNVector3(offset)).x - projectPoint(hit.worldCoordinates).x)
        return Sample(part: id, point: StudioPoint(x: p.x, y: p.y, z: p.z, nx: n.x, ny: n.y, nz: n.z),
                      radius: max(1.5, min(8192, radius)))
    }

    private var drawing: Bool {
        guard let studio, !readOnly else { return false }
        return studio.tool != .pick || studio.movingDecal
    }

    private func guide(_ at: NSPoint, sample: Sample) {
        guard let tool = studio?.editing else { return }
        let h = sample.radius, w = tool.kind == "decal" ? h * tool.aspect : h
        let bounds = CGRect(x: -w, y: -h, width: 2 * w, height: 2 * h)
        var transform = CGAffineTransform(translationX: at.x, y: at.y).rotated(by: tool.angle * .pi / 180)
        outline.path = tool.kind == "decal" ? CGPath(rect: bounds, transform: &transform) : CGPath(ellipseIn: bounds, transform: &transform)
    }

    override func mouseMoved(with event: NSEvent) {
        let at = convert(event.locationInWindow, from: nil)
        if drawing, let hit = sample(at: at) { guide(at, sample: hit) }
        else { outline.path = nil }
    }
    override func mouseExited(with event: NSEvent) { outline.path = nil }

    private func extend(_ at: NSPoint) {
        guard let hit = sample(at: at), hit.part == surface else { broken = true; outline.path = nil; return }
        guide(at, sample: hit)
        if segments.isEmpty || broken || (segments.last?.count ?? 0) >= 8192 {
            segments.append([])
            path.move(to: at)
            path.addLine(to: CGPoint(x: at.x + 0.01, y: at.y))
            broken = false
        }
        segments[segments.count - 1].append(hit.point)
        if studio?.tool == .paint {
            path.addLine(to: at)
            trace.path = path
            trace.lineWidth = 2 * hit.radius
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        start = convert(event.locationInWindow, from: nil)
        moved = false
        navigating = event.modifierFlags.contains(.option)
        guard drawing, !navigating, let hit = sample(at: start), let studio else { return }
        if !studio.movingDecal { studio.select(hit.part) }
        surface = hit.part
        painting = true
        trace.strokeColor = NSColor(hex: studio.editing?.color ?? "#FFFFFF")
            .withAlphaComponent(max(0.24, (studio.editing?.opacity ?? 1) * 0.65)).cgColor
        extend(start)
    }

    override func mouseDragged(with event: NSEvent) {
        let at = convert(event.locationInWindow, from: nil)
        moved = moved || hypot(at.x - start.x, at.y - start.y) > 2
        if painting { extend(at) }
        else if moved { orbit(event) }
    }

    override func mouseUp(with event: NSEvent) {
        if painting { studio?.draw(on: surface, segments: segments) }
        else if !navigating, !moved, let hit = sample(at: start) {
            studio?.select(hit.part)
            if event.clickCount == 2 { studio?.focus() }
        }
        clearStroke()
    }

    private func clearStroke() {
        painting = false; broken = false
        segments = []
        path = CGMutablePath()
        trace.path = nil
        outline.path = nil
    }

    func refresh() { if !drawing { clearStroke() } }
    override func cancelOperation(_ sender: Any?) { clearStroke(); studio?.chooseTool(.pick) }

    private func orbit(_ event: NSEvent) {
        guard var camera = studio?.camera else { return }
        outline.path = nil
        if event.modifierFlags.contains(.shift) {
            let factor = Float(camera.orbit.distance * camera.focusScale * 0.65 / max(1, min(bounds.width, bounds.height)))
            let node = studioStage.stage.camera
            camera.target += factor * (-Float(event.deltaX) * node.simdWorldRight + Float(event.deltaY) * node.simdWorldUp)
        } else {
            camera.orbit.yaw -= event.deltaX * 0.009
            camera.orbit.pitch = min(1.5, max(-1.5, camera.orbit.pitch + event.deltaY * 0.009))
        }
        studio?.camera = camera
    }
    override func rightMouseDragged(with event: NSEvent) { orbit(event) }
    private func zoom(_ factor: Double) {
        guard !painting, let studio else { return }
        outline.path = nil
        studio.camera.orbit.distance = min(30, max(0.2, studio.camera.orbit.distance * factor))
    }
    override func scrollWheel(with event: NSEvent) { zoom(exp(-event.scrollingDeltaY * 0.018)) }
    override func magnify(with event: NSEvent) { zoom(exp(-event.magnification)) }
}

private struct InteractiveStudioCanvas: NSViewRepresentable {
    @ObservedObject var studio: MaterialStudio
    var variant: String
    func makeNSView(context: Context) -> StudioSceneView {
        let view = StudioSceneView()
        view.configure()
        return view
    }
    func updateNSView(_ view: StudioSceneView, context: Context) {
        view.studio = studio
        view.readOnly = variant != studio.variant
        view.studioStage.update(studio, variant: variant, size: view.bounds.size)
        view.refresh()
    }
}

struct StudioCanvas: View {
    @EnvironmentObject private var studio: MaterialStudio
    let variant: String

    var body: some View {
        if CaptureMode.enabled {
            GeometryReader { geo in
                if let shot = snapshot(geo.size) { Image(nsImage: shot).resizable().interpolation(.high) }
            }
        } else {
            InteractiveStudioCanvas(studio: studio, variant: variant)
        }
    }

    private func snapshot(_ size: CGSize) -> NSImage? {
        let stage = StudioStage()
        stage.update(studio, variant: variant, size: size)
        return stage.snapshot(size)
    }
}
