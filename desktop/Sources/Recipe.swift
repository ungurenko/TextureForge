import Foundation
import AppKit

struct Layer: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var type = "noise"
    var color = "#ddbc79"
    var opacity = 1.0
    var enabled = true
    var blend = "normal"
    var seed = 0
    var mask = ""
    var locked = false
    var group = ""
}

struct GraphNode: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var op = "perlin"
    var a = ""
    var b = ""
    var value = 0.5
    var scale = 8
    var seed = 0
}

struct Recipe: Codable, Equatable {
    var version = 1
    var name = "Новый материал"
    var category = "metal"
    var generator = "metal"
    // Absence means legacy URP Lit, including projects saved before shader profiles.
    var shader: String?
    var pattern = "plain"
    var description = ""
    var tags: [String] = []
    var seed = 42
    var resolution = 512
    var color = "#a8b8c6"
    var accent = "#dbc084"
    var roughness = 0.35
    var metallic = 0.0
    var scale = 8
    var depth = 0.3
    var wear = 0.15
    var micro = 0.4
    var glow = 0.0
    var shape = 0.5
    // Optional for v1 projects and variants saved before Hair Studio.
    var thickness: Double?
    var clump: Double?
    var curl: Double?
    var flyaway: Double?
    var taper: Double?
    var grayness: Double?
    var spread: Double?
    var mirror: Bool?
    static let cardPatterns = ["locks", "wisps", "brows", "lashes", "fur"]
    var isHairCard: Bool { generator == "hair" && Self.cardPatterns.contains(pattern) }
    var previewSize: Int {
        if isHairCard { return max(32, min(resolution, 1024)) }
        return max(256, min(resolution, resolution >= 2048 ? 1024 : 512))
    }
    var units = "m"
    var tile_size = 1.0
    var origin = "TextureForge"
    var dependencies: [String] = []
    var rotation = 0
    var layers: [Layer] = []
    var graph: [GraphNode] = []

    static let allowedKeys: Set<String> = [
        "version", "name", "category", "generator", "shader", "pattern", "description", "tags", "seed",
        "resolution", "color", "accent", "roughness", "metallic", "scale", "depth", "wear", "micro", "glow",
        "shape", "thickness", "clump", "curl", "flyaway", "taper", "grayness", "spread", "mirror", "units",
        "tile_size", "origin", "dependencies", "rotation", "layers", "graph"
    ]
    private static let layerKeys: Set<String> = ["id", "type", "color", "opacity", "enabled", "blend", "seed", "mask", "locked", "group"]
    private static let nodeKeys: Set<String> = ["id", "op", "a", "b", "value", "scale", "seed"]

    static func validateKeys(_ raw: [String: Any]) throws {
        guard Set(raw.keys).isSubset(of: allowedKeys) else { throw CocoaError(.fileReadCorruptFile) }
        if let layers = raw["layers"] as? [[String: Any]] {
            for layer in layers where !Set(layer.keys).isSubset(of: layerKeys) {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        if let graph = raw["graph"] as? [[String: Any]] {
            for node in graph where !Set(node.keys).isSubset(of: nodeKeys) {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
    }

    private static func resolve(_ data: Data, presets: URL?, visited: Set<String> = []) throws -> [String: Any] {
        guard var raw = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        if raw["version"] as? Int == 0 {
            guard raw["resolution"] == nil, let size = raw.removeValue(forKey: "size") else {
                throw CocoaError(.fileReadCorruptFile)
            }
            raw["version"] = 1; raw["resolution"] = size
        }
        if let field = raw.removeValue(forKey: "extends") {
            guard let parent = field as? String, let presets = presets, !parent.isEmpty,
                  !parent.contains("/"), !parent.contains(".."), !visited.contains(parent) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let url = presets.appendingPathComponent(parent + ".json")
            let inherited = try resolve(Data(contentsOf: url), presets: presets, visited: visited.union([parent]))
            raw = inherited.merging(raw) { _, child in child }
        }
        return raw
    }
    static func decode(_ data: Data, presets: URL? = nil) throws -> Recipe {
        var raw = try resolve(data, presets: presets)
        try validateKeys(raw)
        guard raw["version"] as? Int == 1, raw["name"] is String, raw["generator"] is String else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let defaults = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Recipe())) as! [String: Any]
        raw = defaults.merging(raw) { _, new in new }
        if let layers = raw["layers"] as? [[String: Any]] {
            let base = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Layer())) as! [String: Any]
            raw["layers"] = layers.map { base.merging($0) { _, new in new } }
        }
        if let graph = raw["graph"] as? [[String: Any]] {
            let base = try JSONSerialization.jsonObject(with: JSONEncoder().encode(GraphNode())) as! [String: Any]
            raw["graph"] = graph.map { base.merging($0) { _, new in new } }
        }
        return try JSONDecoder().decode(Recipe.self, from: JSONSerialization.data(withJSONObject: raw))
    }
}

enum MapInput: String, CaseIterable, Identifiable {
    case basecolor, height, roughness, mask
    var id: String { rawValue }
    var title: String {
        switch self {
        case .basecolor: return "Базовый цвет"
        case .height: return "Высота"
        case .roughness: return "Шероховатость"
        case .mask: return "Маска"
        }
    }
}

struct MaterialVariant: Codable, Equatable {
    var recipe: Recipe
    var sourceImage: Data? = nil
    var inputMaps: [String: Data] = [:]
    var legacy = false
    enum CodingKeys: String, CodingKey { case recipe, sourceImage, inputMaps }
    init(recipe: Recipe, sourceImage: Data? = nil, inputMaps: [String: Data] = [:]) {
        self.recipe = recipe; self.sourceImage = sourceImage; self.inputMaps = inputMaps
    }
    init(from decoder: Decoder) throws {
        if let c = try? decoder.container(keyedBy: CodingKeys.self), c.contains(.recipe) {
            recipe = try c.decode(Recipe.self, forKey: .recipe)
            sourceImage = try c.decodeIfPresent(Data.self, forKey: .sourceImage)
            inputMaps = try c.decodeIfPresent([String: Data].self, forKey: .inputMaps) ?? [:]
            legacy = false
        } else {
            recipe = try Recipe(from: decoder)
            sourceImage = nil; inputMaps = [:]; legacy = true
        }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(recipe, forKey: .recipe)
        try c.encodeIfPresent(sourceImage, forKey: .sourceImage)
        try c.encode(inputMaps, forKey: .inputMaps)
    }
}

struct ProjectFile: Codable {
    var format = 1
    var recipe: Recipe
    var variants: [MaterialVariant]
    var sourceImage: Data?
    var inputMaps: [String: Data]? = nil
    var modelPath: String? = nil
    var surface: String? = nil
    var orbit: Orbit? = nil
    var rig: Int? = nil
    var exposure: Double? = nil

    private static let keys: Set<String> = [
        "format", "recipe", "variants", "sourceImage", "inputMaps", "modelPath", "surface", "orbit", "rig", "exposure"
    ]
    private static let variantKeys: Set<String> = ["recipe", "sourceImage", "inputMaps"]

    static func decode(_ data: Data) throws -> ProjectFile {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys).isSubset(of: keys),
              let recipe = object["recipe"] as? [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
        try Recipe.validateKeys(recipe)
        if let variants = object["variants"] as? [[String: Any]] {
            for variant in variants {
                if let nested = variant["recipe"] as? [String: Any] {
                    guard Set(variant.keys).isSubset(of: variantKeys) else { throw CocoaError(.fileReadCorruptFile) }
                    try Recipe.validateKeys(nested)
                } else {
                    try Recipe.validateKeys(variant)
                }
            }
        }
        return try JSONDecoder().decode(ProjectFile.self, from: data)
    }
}

enum Surface: String, CaseIterable, Identifiable {
    case sphere = "Сфера", plane = "Плоскость", cube = "Куб", cylinder = "Цилиндр", model = "Модель"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .sphere: return "globe"
        case .plane: return "square"
        case .cube: return "cube"
        case .cylinder: return "cylinder"
        case .model: return "shippingbox"
        }
    }
}

enum Channel: String, CaseIterable, Identifiable {
    case material = "Материал", basecolor = "Цвет", normal = "Нормаль", roughness = "Шероховатость"
    case metallic = "Металл", height = "Высота", ao = "Окклюзия", emission = "Свечение", opacity = "Прозрачность"
    case smoothness = "Гладкость", metallic_smoothness = "Металл + гладкость", cavity = "Углубления"
    case curvature = "Кривизна", mask = "Маска", thickness = "Толщина", subsurface = "Подповерхность", anisotropy = "Анизотропия"
    var id: String { rawValue }
    var key: String { self == .material ? "basecolor" : String(describing: self) }
}

extension NSColor {
    convenience init(hex: String) {
        let v = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x687D83
        self.init(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? self
        return String(format: "#%02X%02X%02X", Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
    }
}

import UniformTypeIdentifiers
extension UTType {
    static var textureForge: UTType { UTType(filenameExtension: "textureforge") ?? .json }
}


func categoryTitle(_ category: String) -> String {
    ["metal": "Металл", "stone": "Камень", "wood": "Дерево", "leather": "Кожа", "fabric": "Ткань", "fantasy": "Фэнтези", "eye": "Глаза", "skin": "Кожа тела", "nature": "Природа", "hair": "Волосы", "noise": "Шум", "pattern": "Узор", "source": "Источник"][category] ?? category
}

struct Orbit: Codable, Equatable {
    var yaw = 0.0
    var pitch = 0.027
    var distance = 5.5
}
