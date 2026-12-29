import Foundation
import SceneKit
import simd

/// Geometry stays in OBJ space. A single parent transform fits the whole kit into the view.
/// SceneKit's general OBJ importer may flatten usemtl or split triangles into anonymous nodes.
struct StudioMesh: @unchecked Sendable {
    struct Bounds {
        var minimum = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var maximum = -SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        mutating func add(_ point: SIMD3<Float>) {
            minimum = simd_min(minimum, point)
            maximum = simd_max(maximum, point)
        }
        var center: SIMD3<Float> { (minimum + maximum) / 2 }
        var span: Float { (maximum - minimum).max() }
    }

    struct Surface {
        var id: String
        var geometry: SCNGeometry
        var vertexGeometry: SCNGeometry?
        var bounds: Bounds
        var triangleCount: Int
        var color: String?
    }

    let id = UUID()
    var surfaces: [Surface]
    var bounds: Bounds
    var hasMaterialLibrary = false
    var hasVertexColors: Bool { surfaces.contains { $0.vertexGeometry != nil } }
    var triangleCount: Int { surfaces.reduce(0) { $0 + $1.triangleCount } }

    private struct Vertex: Hashable {
        let v, t, n: Int
    }
    private final class Builder {
        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var uv: [CGPoint] = []
        var indices: [Int32] = []
        var lookup: [Vertex: Int32] = [:]
        var smooth: [Int: SIMD3<Float>] = [:]
        var bounds = Bounds()
        var tint: SIMD3<Float> = .zero
        var colors = 0
        var rgba: [SIMD4<Float>] = []

        func add(_ v: Vertex, point: SIMD3<Float>, normal: SIMD3<Float>, texcoord: CGPoint, color: SIMD3<Float>?) {
            if v.n < 0 { smooth[v.v, default: .zero] += normal }
            if let index = lookup[v] { indices.append(index); return }
            let index = Int32(vertices.count)
            lookup[v] = index
            vertices.append(SCNVector3(point))
            normals.append(SCNVector3(simd_normalize(normal)))
            uv.append(texcoord)
            indices.append(index)
            bounds.add(point)
            if let color {
                tint += color; colors += 1
                while rgba.count < Int(index) { rgba.append(.one) }
                func linear(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
                rgba.append(SIMD4(linear(color.x), linear(color.y), linear(color.z), 1))
            }
        }

        func surface(_ id: String) -> Surface {
            for (v, i) in lookup where v.n < 0 {
                if let n = smooth[v.v], simd_length_squared(n) > 0 { normals[Int(i)] = SCNVector3(simd_normalize(n)) }
            }
            let sources = [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals),
                           SCNGeometrySource(textureCoordinates: uv)]
            let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
            let geometry = SCNGeometry(sources: sources, elements: [element])
            geometry.name = id
            let color = tint / Float(max(1, colors)) * 255
            let hex = String(format: "#%02X%02X%02X", Int(color.x), Int(color.y), Int(color.z))
            var original: SCNGeometry?
            if colors > 0 {
                while rgba.count < vertices.count { rgba.append(.one) }
                let paint = SCNGeometrySource(data: rgba.withUnsafeBytes { Data($0) }, semantic: .color,
                                              vectorCount: rgba.count, usesFloatComponents: true, componentsPerVector: 4,
                                              bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<SIMD4<Float>>.stride)
                original = SCNGeometry(sources: sources + [paint], elements: [element])
            }
            return Surface(id: id, geometry: geometry, vertexGeometry: original, bounds: bounds, triangleCount: indices.count / 3,
                           color: colors == 0 ? nil : hex)
        }
    }

    // Match studio_mesh.blood. A fan over a concavity creates visible triangles where the baker has none.
    // Keep corner indices intact so that UV seams and split normals survive triangulation.
    static func triangulate(_ points: [SIMD3<Float>], ticket: JobTicket) throws -> [(Int, Int, Int)]? {
        let count = points.count
        guard (3...1024).contains(count) else { return nil }
        if count == 3 { return [(0, 1, 2)] }
        var area = SIMD3<Float>.zero
        for i in 1..<(count - 1) {
            area += simd_cross(points[i] - points[0], points[i + 1] - points[0])
        }
        let axis = abs(area.x) >= abs(area.y) && abs(area.x) >= abs(area.z) ? 0 : (abs(area.y) >= abs(area.z) ? 1 : 2)
        let normal = area[axis]
        guard abs(normal) > 1e-15 else { return nil }
        let epsilon = 1e-7 * normal * normal
        func turn(_ a: Int, _ b: Int, _ c: Int) -> Float {
            simd_cross(points[b] - points[a], points[c] - points[a])[axis] * normal
        }
        if points.indices.allSatisfy({ turn($0, ($0 + 1) % count, ($0 + 2) % count) >= -epsilon }) {
            return (1..<(count - 1)).map { (0, $0, $0 + 1) }
        }
        var ring = Array(points.indices)
        var triangles: [(Int, Int, Int)] = []
        while ring.count > 3 {
            try ticket.check()
            let size = ring.count
            for i in ring.indices {
                let a = ring[(i + size - 1) % size], b = ring[i], c = ring[(i + 1) % size]
                guard turn(a, b, c) > epsilon else { continue }
                let blocked = ring.contains { p in
                    p != a && p != b && p != c && turn(a, b, p) >= -epsilon &&
                        turn(b, c, p) >= -epsilon && turn(c, a, p) >= -epsilon
                }
                if blocked { continue }
                triangles.append((a, b, c))
                ring.remove(at: i)
                break
            }
            if ring.count == size { return nil }
        }
        triangles.append((ring[0], ring[1], ring[2]))
        return triangles
    }

    static func parse(_ data: Data, ticket: JobTicket) throws -> StudioMesh {
        var points: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [], uvs: [CGPoint] = []
        var colors: [Int: SIMD3<Float>] = [:]
        var builders: [String: Builder] = [:], order: [String] = []
        var active = "default", lineNumber = 0, triangles = 0
        var hasMaterialLibrary = false
        var bounds = Bounds()
        func issue() -> StudioIssue { StudioIssue("Проверьте геометрию, UV и usemtl в OBJ", "#\(lineNumber)") }
        func scalar(_ s: Substring) throws -> Float {
            guard let f = Float(s), f.isFinite, abs(f) <= 100000 else { throw issue() }
            return f
        }
        func vector(_ words: [Substring], from i: Int = 1) throws -> SIMD3<Float> {
            guard words.count >= i + 3 else { throw issue() }
            return try SIMD3(scalar(words[i]), scalar(words[i + 1]), scalar(words[i + 2]))
        }
        func index(_ s: Substring, _ count: Int) throws -> Int {
            guard let value = Int(s), value != 0, value <= count, value >= -count else { throw issue() }
            return value > 0 ? value - 1 : count + value
        }
        func vertex(_ s: Substring) throws -> Vertex {
            let fields = s.split(separator: "/", omittingEmptySubsequences: false)
            guard (2...3).contains(fields.count) else { throw issue() }
            return try Vertex(v: index(fields[0], points.count), t: index(fields[1], uvs.count),
                              n: fields.count > 2 && !fields[2].isEmpty ? index(fields[2], normals.count) : -1)
        }
        func append(_ a: Vertex, _ b: Vertex, _ c: Vertex, to builder: Builder) {
            let cross = simd_cross(points[b.v] - points[a.v], points[c.v] - points[a.v])
            guard simd_length_squared(cross) > 0 else { return }
            for v in [a, b, c] {
                builder.add(v, point: points[v.v], normal: v.n < 0 ? cross : normals[v.n],
                            texcoord: uvs[v.t], color: colors[v.v])
            }
        }
        let text = String(decoding: data, as: UTF8.self)
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            lineNumber += 1
            if lineNumber % 1024 == 0 { try ticket.check() }
            let words = line.prefix { $0 != "#" }.split(whereSeparator: \.isWhitespace)
            guard let tag = words.first else { continue }
            switch tag {
            case "v":
                if words.count >= 7 {
                    let color = try vector(words, from: 4)
                    guard color.min() >= 0, color.max() <= 1 else { throw issue() }
                    colors[points.count] = color
                }
                points.append(try vector(words))
            case "vn":
                let n = try vector(words)
                guard simd_length_squared(n) > 1e-14 else { throw issue() }
                normals.append(simd_normalize(n))
            case "vt":
                guard words.count >= 3 else { throw issue() }
                let u = try scalar(words[1]), v = try scalar(words[2])
                guard (-0.00001...1.00001).contains(u), (-0.00001...1.00001).contains(v) else { throw issue() }
                uvs.append(CGPoint(x: CGFloat(min(1, max(0, u))), y: CGFloat(1 - min(1, max(0, v)))))
            case "mtllib":
                hasMaterialLibrary = true
            case "usemtl":
                guard words.count == 2, StudioKit.validID(String(words[1])),
                      !StudioKit.reservedSlots.contains(words[1].lowercased()) else { throw issue() }
                active = String(words[1])
            case "f":
                guard (4...1025).contains(words.count) else { throw issue() }
                if builders[active] == nil {
                    guard order.count < 128, !order.contains(where: { $0.lowercased() == active.lowercased() }) else {
                        throw issue()
                    }
                    builders[active] = Builder()
                    order.append(active)
                }
                let builder = builders[active]!
                if words.count == 4 {
                    try append(vertex(words[1]), vertex(words[2]), vertex(words[3]), to: builder)
                } else {
                    let corners = try words.dropFirst().map(vertex)
                    guard let faces = try triangulate(corners.map { points[$0.v] }, ticket: ticket) else { throw issue() }
                    for (a, b, c) in faces { append(corners[a], corners[b], corners[c], to: builder) }
                }
                triangles += words.count - 3
            default: continue // Ignore mtllib and all other external references.
            }
            guard triangles <= 2_000_000, points.count <= 2_000_000, normals.count <= 6_000_000, uvs.count <= 6_000_000 else {
                throw StudioIssue("Модель превышает предел в 2 млн треугольников")
            }
        }
        let surfaces = try order.map { name -> Surface in
            try ticket.check()
            guard let builder = builders.removeValue(forKey: name), !builder.indices.isEmpty else { throw issue() }
            let surface = builder.surface(name)
            guard surface.triangleCount > 0 else { throw issue() }
            bounds.add(surface.bounds.minimum)
            bounds.add(surface.bounds.maximum)
            return surface
        }
        guard !surfaces.isEmpty, bounds.span > 0 else { throw issue() }
        return StudioMesh(surfaces: surfaces, bounds: bounds, hasMaterialLibrary: hasMaterialLibrary)
    }
}
