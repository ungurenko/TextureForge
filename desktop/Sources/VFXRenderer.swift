import AppKit
import Metal
import simd

enum VFXLayer: String, CaseIterable {
    case core, shards, mist, particles, trails
    var title: String {
        switch self {
        case .core: return "Ядро"
        case .shards: return "Осколки"
        case .mist: return "Дымка"
        case .particles: return "Частицы"
        case .trails: return "Следы"
        }
    }
}

struct VFXCamera: Equatable {
    var layers = Set(VFXLayer.allCases)
    var yaw: Float = 0
    var pitch: Float = 0.227
    var zoom: Float = 1
    var path = false
    var composing = false
    var grid = true
    var light = false
    var diameter: Float = 0.21
    var lift: Float = 0.17

    mutating func fit(_ recipe: VFXRecipe) {
        yaw = 0
        pitch = [.vortex, .aura, .impact].contains(recipe.generator) ? 0.48 : 0.227
        zoom = 1
        diameter = Float(recipe.diameter)
        lift = Float(recipe.lift)
    }
    mutating func rotate(dx: CGFloat, dy: CGFloat) {
        yaw += Float(dx) * 0.009
        pitch = max(-1.37, min(1.47, pitch - Float(dy) * 0.009))
    }
    mutating func magnify(_ delta: CGFloat) {
        zoom = min(5, max(0.06, zoom * exp(Float(delta))))
    }
}

// Metal and Swift both use a sequence of float4 uniforms with a 16-byte stride.
private struct VFXUniforms {
    typealias V = SIMD4<Float>
    var viewport, color, core, accent, frame, motion, scene, seed: V
    var eye, right, up, forward, center, origin, options, layers: V

    init(width: Int, height: Int, effect: VFXRecipe, clock: Double, camera: VFXCamera, sample: VFXFrame) {
        func rgb(_ hex: String, _ w: Double) -> V {
            let code = UInt32(hex.dropFirst(), radix: 16) ?? 0
            return V(Float(code >> 16) / 255, Float((code >> 8) & 255) / 255, Float(code & 255) / 255, Float(w))
        }
        let kind = effect.generator
        let t = Float(clock)
        viewport = V(Float(width), Float(height), t, Float(kind.index))
        color = rgb(effect.color, effect.opacity)
        core = rgb(effect.core, effect.intensity)
        accent = rgb(effect.accent, effect.pulse)
        frame = V(sample.size, sample.energy, sample.travel, sample.scatter)
        motion = V(Float(effect.spin) * .pi / 180, Float(effect.speed), Float(effect.spread), Float(effect.turbulence))
        let d = camera.diameter
        let scale = Float(effect.diameter) / d
        let lift = Float(effect.lift) / d
        scene = V(scale, lift, camera.layers.contains(.mist) ? Float(effect.mist) : 0, Float(effect.lightRadius) / d)
        seed = V(Float(effect.seed % 65521) / 65521, Float(effect.quality.index), Float(sample.stage), sample.progress)
        let flight = !camera.composing && effect.timeline.flight > 0
        let point = SIMD3<Float>(0, lift - camera.lift / d, 0)
        let delta = SIMD3<Float>(flight ? 3.65 : 0, flight ? 0.09 - point.y : 0, 0)
        let current = point + delta * sample.travel
        let full = flight && camera.path
        // Working in reference diameters keeps the object stable while changing
        // size, offset and phase. A moving close-up and a fixed wide camera share
        // the same path, floor, illumination and particle positions.
        var aim = SIMD3<Float>(full ? delta.x / 2 : current.x, 0, 0)
        if kind == .fire || kind == .smoke { aim.y += 0.29 }
        if kind == .aura || kind == .frost { aim.y += 0.14 }
        if camera.composing { aim = .zero }
        let framing: Float
        switch kind {
        case .fire, .smoke: framing = 4.0
        case .impact: framing = 5.95
        case .aura, .vortex: framing = 3.62
        case .portal, .frost, .lightning: framing = 3.38
        default: framing = 3.0
        }
        let aspect = Float(width) / Float(max(1, height))
        let lens = Float(2.94) * min(1, aspect) * camera.zoom
        let distance: Float = camera.composing ? 9 : 2.0 * (full ? max(framing, 8.45 / min(1.8, max(1, aspect))) : framing)
        let (sy, cy) = (sin(camera.yaw), cos(camera.yaw))
        let (sp, cp) = (sin(camera.pitch), cos(camera.pitch))
        let dir = SIMD3<Float>(sy * cp, -sp, cy * cp)
        eye = V(aim - dir * distance, lens)
        right = V(cy, 0, -sy, 0)
        up = V(sy * sp, cp, cy * sp, 0)
        forward = V(dir, 0)
        center = V(current, max(0.00001, scale * sample.size))
        origin = V(point, -max(0.77, camera.lift / d))
        func visible(_ layer: VFXLayer) -> Float { camera.layers.contains(layer) ? 1 : 0 }
        options = V(camera.light ? 1 : 0, camera.composing ? -1 : camera.grid ? 1 : 0, flight ? 1 : 0, visible(.trails))
        layers = V(visible(.core), visible(.shards), visible(.mist), visible(.particles))
    }
}

private struct VFXGPUSeed {
    let point: SIMD4<Float>, motion: SIMD4<Float>
    init(_ seed: VFXSeed, shard: Bool) {
        point = SIMD4(seed.phase, seed.radius, seed.height, seed.size)
        motion = SIMD4(seed.rate, seed.tilt, shard ? 1 : 0, 0)
    }
}

// The same passes drive the live viewport, catalogue thumbnails and
// headless captures. Decode and upload the field once per simulation.
final class VFXRenderer {
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let volume: MTLRenderPipelineState
    private let sparks, crystals, ribbons, atmosphere: MTLRenderPipelineState
    private var last: VFXPackage?
    private var field: MTLTexture?
    private var seeds: MTLBuffer?

    init(shader: URL) throws {
        guard let gpu = MTLCreateSystemDefaultDevice(), let queue = gpu.makeCommandQueue() else { throw VFXIssue.metal }
        self.device = gpu
        self.queue = queue
        let source = try String(contentsOf: shader, encoding: .utf8)
        let library = try gpu.makeLibrary(source: source, options: nil)
        func pipeline(_ vertex: String, _ fragment: String, blend: Bool) throws -> MTLRenderPipelineState {
            let p = MTLRenderPipelineDescriptor()
            p.vertexFunction = library.makeFunction(name: vertex)
            p.fragmentFunction = library.makeFunction(name: fragment)
            let attachment = p.colorAttachments[0]!
            attachment.pixelFormat = .bgra8Unorm_srgb
            if blend {
                attachment.isBlendingEnabled = true
                attachment.sourceRGBBlendFactor = .one
                attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
                attachment.sourceAlphaBlendFactor = .one
                attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try gpu.makeRenderPipelineState(descriptor: p)
        }
        volume = try pipeline("vfxFullScreen", "vfxScene", blend: false)
        sparks = try pipeline("vfxParticle", "vfxStar", blend: true)
        crystals = try pipeline("vfxShard", "vfxFacet", blend: true)
        ribbons = try pipeline("vfxRing", "vfxRibbon", blend: true)
        atmosphere = try pipeline("vfxAtmosphere", "vfxVapour", blend: true)
    }

    private func upload(_ package: VFXPackage) throws {
        guard last !== package else { return }
        let image = package.field
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: image.width,
                                                            height: image.width, mipmapped: false)
        desc.usage = .shaderRead
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc) else { throw VFXIssue.metal }
        image.pixels.withUnsafeBytes { bytes in
            tex.replace(region: MTLRegionMake2D(0, 0, image.width, image.width), mipmapLevel: 0,
                        withBytes: bytes.baseAddress!, bytesPerRow: image.bytesPerRow)
        }
        let particles = package.seeds.particles.map { VFXGPUSeed($0, shard: false) }
        let shards = package.seeds.shards.map { VFXGPUSeed($0, shard: true) }
        let all = shards + particles
        if all.isEmpty {
            seeds = nil
        } else {
            guard let buffer = device.makeBuffer(bytes: all, length: all.count * MemoryLayout<VFXGPUSeed>.stride, options: .storageModeShared) else {
                throw VFXIssue.metal
            }
            seeds = buffer
        }
        field = tex
        last = package
    }

    func draw(_ package: VFXPackage, effect: VFXRecipe, clock: Double, camera: VFXCamera,
              target: MTLTexture, drawable: MTLDrawable? = nil) throws {
        try upload(package)
        let sampled = package.timeline.sample(clock, timing: package.recipe.timeline)
        var uniforms = VFXUniforms(width: target.width, height: target.height, effect: effect, clock: clock,
                                   camera: camera, sample: sampled)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let cmd = queue.makeCommandBuffer(), let encoder = cmd.makeRenderCommandEncoder(descriptor: pass)
        else { throw VFXIssue.metal }
        let bytes = MemoryLayout<VFXUniforms>.stride
        encoder.setFragmentBytes(&uniforms, length: bytes, index: 0)
        encoder.setFragmentTexture(field, index: 0)
        encoder.setRenderPipelineState(volume)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if sampled.energy > 0 && sampled.size > 0 && effect.opacity > 0 && effect.intensity > 0 {
            encoder.setVertexBytes(&uniforms, length: bytes, index: 0)
            let shardCount = package.seeds.shards.count
            let particleCount = package.seeds.particles.count
            let detail = effect.quality.index
            let kind = effect.generator
            func cards(_ type: UInt32, _ count: Int) {
                var mode = type
                encoder.setRenderPipelineState(atmosphere)
                encoder.setVertexBytes(&mode, length: 4, index: 1)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: count)
            }
            if kind != .smoke && effect.mist > 0 && camera.layers.contains(.mist) {
                cards(0, 4 + detail)
            }
            if camera.layers.contains(.core) {
                if kind == .fire { cards(1, 4 + detail) }
                if kind == .smoke { cards(5, 8 + detail * 3) }
            }
            if camera.layers.contains(.shards), shardCount > 0 {
                encoder.setRenderPipelineState(crystals)
                encoder.setVertexBuffer(seeds, offset: 0, index: 1)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 48, instanceCount: shardCount)
            }
            func strips(_ type: Int, _ count: Int) {
                var mode = UInt32(type)
                encoder.setRenderPipelineState(ribbons)
                encoder.setVertexBytes(&mode, length: 4, index: 1)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 114, instanceCount: count)
            }
            if camera.layers.contains(.core) {
                switch kind {
                case .frost: strips(kind.index, 18)
                case .lightning: strips(kind.index, 4 + detail)
                case .vortex: strips(kind.index, 3)
                case .aura: strips(kind.index, 15 + detail * 2)
                case .shield: strips(kind.index, 2)
                case .portal: strips(kind.index, 15)
                case .impact: strips(kind.index, 17 + 4 * detail)
                default: break
                }
            }
            if camera.layers.contains(.trails) {
                if kind == .orb { strips(0, detail == 0 ? 1 : 2) }
                if sampled.scatter > 0 { strips(10, 1) }
                if sampled.travel > 0 && sampled.scatter < 0.65 { strips(11, detail > 1 ? 3 : 1) }
            }
            if camera.layers.contains(.particles), particleCount > 0 {
                encoder.setRenderPipelineState(sparks)
                encoder.setVertexBuffer(seeds, offset: shardCount * MemoryLayout<VFXGPUSeed>.stride, index: 1)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: particleCount)
            }
        }
        encoder.endEncoding()
        if let drawable { cmd.present(drawable) }
        cmd.commit()
        if drawable == nil {
            cmd.waitUntilCompleted()
            if let error = cmd.error { throw error }
        }
    }

    func snapshot(_ package: VFXPackage, effect: VFXRecipe, clock: Double, camera: VFXCamera,
                  width: Int, height: Int) throws -> CGImage {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: width,
                                                            height: height, mipmapped: false)
        desc.storageMode = .shared
        desc.usage = .renderTarget
        guard let texture = device.makeTexture(descriptor: desc) else { throw VFXIssue.metal }
        try draw(package, effect: effect, clock: clock, camera: camera, target: texture)
        var pixels = Data(count: width * height * 4)
        pixels.withUnsafeMutableBytes { raw in
            texture.getBytes(raw.baseAddress!, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        let flags = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let source = CGDataProvider(data: pixels as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: flags),
                                  provider: source, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw VFXIssue.metal }
        return image
    }
}
