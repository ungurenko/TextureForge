import Foundation

// The engine's v1 kit format. IDs carry references; display names can be translated, renamed or repeated.
struct StudioPoint: Codable, Equatable {
    var x, y, z, nx, ny, nz: Double
    var valid: Bool {
        let length = nx * nx + ny * ny + nz * nz
        return abs(x) + abs(y) + abs(z) < 1_000_000 && length > 0.00001 && length < 100
    }
}

struct StudioLayer: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var kind = "paint"
    var enabled = true
    var variant = ""
    var effect = "color"
    var material = ""
    var color = "#e4ba74"
    var opacity = 1.0
    var value = 0.6
    var radius = 0.1
    var hardness = 0.65
    var symmetry = false
    var angle = 0.0
    var aspect = 1.0
    var pattern = "star"
    var file = ""
    var mask = "edge"
    var seed = 42
    var points: [StudioPoint] = []

    func applies(to id: String) -> Bool { variant.isEmpty || variant == id }
}

struct StudioMaterial: Codable, Identifiable, Equatable {
    var id: String
    var recipe: Recipe
    var input: String?
    // Only the editor's automatic copies have an owner. Never infer ownership from a name or a UUID.
    var variant_copy: String?
}

struct StudioPart: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var material: String
    var group = ""
    var vertex_mix = 0.0
    var layers: [StudioLayer] = []
}

struct StudioVariant: Codable, Identifiable, Equatable {
    struct Assignment: Codable, Equatable {
        var part: String
        var material: String
    }

    var id: String
    var name: String
    var bindings: [Assignment] = []
}

struct StudioIssue: LocalizedError {
    var key: String
    var detail = ""
    init(_ key: String, _ detail: String = "") {
        self.key = key
        self.detail = detail
    }
    func message(_ language: AppLanguage) -> String {
        language.text(key) + (detail.isEmpty ? "" : " · " + detail)
    }
    var errorDescription: String? { message(.system) }
}

struct StudioKit: Codable, Equatable {
    static let materialLimit = 256
    static let reservedSlots: Set<String> = ["source", "renders"]
    var version = 1
    var name: String
    var model: String
    var resolution = 512
    var materials: [StudioMaterial]
    var parts: [StudioPart]
    var variants: [StudioVariant]

    // Honor the same defaults as the CLI when opening hand-written documents.
    static func decode(_ data: Data) throws -> StudioKit {
        typealias Object = [String: Any]
        guard var raw = try JSONSerialization.jsonObject(with: data) as? Object,
              raw["version"] as? Int == 1, var materials = raw["materials"] as? [Object],
              var parts = raw["parts"] as? [Object] else { throw StudioIssue("Нужен проект Material Studio версии 1") }
        let kitKeys: Set<String> = ["version", "name", "model", "resolution", "materials", "parts", "variants"]
        let materialKeys: Set<String> = ["id", "recipe", "input", "variant_copy"]
        let partKeys: Set<String> = ["id", "name", "material", "group", "vertex_mix", "layers"]
        let layerKeys: Set<String> = ["id", "kind", "enabled", "variant", "effect", "material", "color", "opacity", "value", "radius", "hardness", "symmetry", "angle", "aspect", "pattern", "file", "mask", "seed", "points"]
        let pointKeys: Set<String> = ["x", "y", "z", "nx", "ny", "nz"]
        let variantKeys: Set<String> = ["id", "name", "bindings"]
        let bindingKeys: Set<String> = ["part", "material"]
        guard Set(raw.keys).isSubset(of: kitKeys),
              materials.allSatisfy({ Set($0.keys).isSubset(of: materialKeys) }),
              parts.allSatisfy({ Set($0.keys).isSubset(of: partKeys) }) else {
            throw StudioIssue("Неизвестное поле в проекте Material Studio")
        }
        for part in parts {
            guard let layers = part["layers"] as? [Object] else { continue }
            for layer in layers {
                guard Set(layer.keys).isSubset(of: layerKeys) else { throw StudioIssue("Неизвестное поле слоя") }
                if let points = layer["points"] as? [Object],
                   points.contains(where: { !Set($0.keys).isSubset(of: pointKeys) }) {
                    throw StudioIssue("Неизвестное поле точки слоя")
                }
            }
        }
        if let variants = raw["variants"] as? [Object] {
            for variant in variants {
                guard Set(variant.keys).isSubset(of: variantKeys) else { throw StudioIssue("Неизвестное поле варианта") }
                if let bindings = variant["bindings"] as? [Object],
                   bindings.contains(where: { !Set($0.keys).isSubset(of: bindingKeys) }) {
                    throw StudioIssue("Неизвестное поле привязки материала")
                }
            }
        }
        let encoder = JSONEncoder()
        let defaults = try JSONSerialization.jsonObject(with: encoder.encode(StudioLayer())) as! Object
        for i in materials.indices {
            guard let recipe = materials[i]["recipe"] as? Object else { throw StudioIssue("Не найден рецепт материала") }
            let normalized = try Recipe.decode(JSONSerialization.data(withJSONObject: recipe))
            materials[i]["recipe"] = try JSONSerialization.jsonObject(with: encoder.encode(normalized))
        }
        raw["materials"] = materials
        for i in parts.indices {
            parts[i]["group"] = parts[i]["group"] ?? ""
            parts[i]["name"] = parts[i]["name"] ?? parts[i]["id"]
            parts[i]["layers"] = parts[i]["layers"] ?? []
            parts[i]["vertex_mix"] = parts[i]["vertex_mix"] ?? 0
            if let layers = parts[i]["layers"] as? [Object] {
                parts[i]["layers"] = try layers.map { layer in
                    guard layer["id"] != nil, layer["kind"] != nil else { throw StudioIssue("Проверьте тип и имя слоя") }
                    return defaults.merging(layer) { _, value in value }
                }
            }
        }
        raw["parts"] = parts
        raw["resolution"] = raw["resolution"] ?? 512
        if let variants = raw["variants"] as? [Object] {
            raw["variants"] = variants.map { item -> Object in
                var variant = item
                variant["bindings"] = variant["bindings"] ?? []
                return variant
            }
        } else if raw["variants"] == nil {
            raw["variants"] = [["id":"base", "name":"Base", "bindings":[]] as Object]
        }
        let kit = try JSONDecoder().decode(Self.self, from: JSONSerialization.data(withJSONObject: raw))
        try kit.validate()
        return kit
    }

    func validate() throws {
        func unique(_ ids: [String]) -> Bool {
            Set(ids.map { $0.lowercased() }).count == ids.count && ids.allSatisfy(Self.validID)
        }
        guard version == 1, (32...4096).contains(resolution), !name.isEmpty, Self.validFile(model, "obj"),
              (1...128).contains(parts.count), (1...Self.materialLimit).contains(materials.count),
              (1...16).contains(variants.count), unique(parts.map(\.id)), unique(materials.map(\.id)),
              unique(variants.map(\.id)) else {
            throw StudioIssue("Проверьте размер проекта и уникальность идентификаторов")
        }
        for material in materials {
            if let input = material.input, !input.isEmpty {
                guard Self.validFile(input, "png") else { throw StudioIssue("Нужен локальный файл", input) }
            } else if material.recipe.generator == "source" || !material.recipe.dependencies.isEmpty {
                throw StudioIssue("Нет исходной текстуры PNG", material.id)
            }
        }
        let materialIDs = Set(materials.map(\.id)), partIDs = Set(parts.map(\.id)), variantIDs = Set(variants.map(\.id))
        for variant in variants {
            guard !variant.name.isEmpty, variant.id.lowercased() != "all",
                  !Self.reservedSlots.contains(variant.id.lowercased()) else {
                throw StudioIssue("Проверьте название и идентификатор варианта", variant.id)
            }
            guard unique(variant.bindings.map(\.part)), variant.bindings.allSatisfy({
                partIDs.contains($0.part) && materialIDs.contains($0.material)
            }) else { throw StudioIssue("Проверьте связи материалов", variant.name) }
        }
        for part in parts {
            guard !part.name.isEmpty, !Self.reservedSlots.contains(part.id.lowercased()),
                  materialIDs.contains(part.material), (0...1).contains(part.vertex_mix),
                  part.layers.count <= 128, unique(part.layers.map(\.id)) else {
                throw StudioIssue("Проверьте материал и слои поверхности", part.name)
            }
            for layer in part.layers {
                guard ["paint","smart","decal"].contains(layer.kind),
                      StudioOptions.effects.contains(layer.effect), StudioOptions.masks.contains(layer.mask),
                      layer.pattern == "image" || StudioOptions.stamps.contains(layer.pattern),
                      layer.variant.isEmpty || variantIDs.contains(layer.variant),
                      layer.effect != "material" || materialIDs.contains(layer.material),
                      layer.kind == "smart" || !layer.points.isEmpty,
                      layer.file.isEmpty || Self.validFile(layer.file, "png"),
                      layer.kind != "decal" || layer.pattern != "image" || !layer.file.isEmpty,
                      layer.color.utf8.count == 7, layer.color.first == "#", layer.color.dropFirst().allSatisfy(\.isHexDigit),
                      layer.radius > 0, layer.radius < 100_000, (0.1...10).contains(layer.aspect),
                      abs(layer.angle) <= 36_000, (0...1_000_000_000).contains(layer.seed),
                      (0...1).contains(layer.opacity), (0...1).contains(layer.hardness),
                      (0...1).contains(layer.value), layer.points.count <= 8192, layer.points.allSatisfy(\.valid) else {
                    throw StudioIssue("Проверьте параметры слоя", part.name + " / " + layer.id)
                }
            }
        }
    }

    static func validFile(_ name: String, _ suffix: String) -> Bool {
        name.utf8.count <= 255 && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\\") &&
        !name.contains(":") && !name.utf8.contains { $0 < 32 } && name.lowercased().hasSuffix("." + suffix)
    }

    static func validID(_ value: String) -> Bool {
        (1...64).contains(value.utf8.count) && value.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
        }
    }

    func materialID(_ part: StudioPart, _ variant: String) -> String {
        variants.first { $0.id == variant }?.bindings.first { $0.part == part.id }?.material ?? part.material
    }

    func material(_ part: StudioPart, _ variant: String) -> StudioMaterial? {
        let id = materialID(part, variant)
        return materials.first { $0.id == id }
    }

    mutating func assign(_ material: String, to part: StudioPart, in variant: String) {
        guard let i = variants.firstIndex(where: { $0.id == variant }) else { return }
        variants[i].bindings.removeAll { $0.part == part.id }
        if material != part.material {
            variants[i].bindings.append(.init(part: part.id, material: material))
        }
    }

    // Duplicate recipes once per distinct link, including material-filled strokes.
    // Shared layers keep their global scope. Variant-only strokes remain independent.
    mutating func duplicate(_ source: String, name: String) throws -> String {
        guard variants.count < 16 else { throw StudioIssue("В проекте может быть до 16 вариантов") }
        let id = UUID().uuidString
        var bindings: [StudioVariant.Assignment] = []
        var links = [String: String]()
        func clone(_ old: String, in items: inout [StudioMaterial]) throws -> String {
            if let existing = links[old] { return existing }
            guard items.count < Self.materialLimit, var item = items.first(where: { $0.id == old }) else {
                throw StudioIssue("В проекте может быть до 256 материалов")
            }
            item.id = UUID().uuidString
            item.variant_copy = id
            items.append(item)
            links[old] = item.id
            return item.id
        }
        for i in parts.indices {
            let part = parts[i], material = materialID(part, source)
            bindings.append(.init(part: part.id, material: try clone(material, in: &materials)))
            var layers = [StudioLayer]()
            for layer in part.layers {
                layers.append(layer)
                guard layer.variant == source else { continue }
                var copy = layer
                copy.id = UUID().uuidString
                copy.variant = id
                if copy.effect == "material" { copy.material = try clone(layer.material, in: &materials) }
                layers.append(copy)
            }
            guard layers.count <= 128 else { throw StudioIssue("На поверхности может быть до 128 слоёв", part.name) }
            parts[i].layers = layers
        }
        variants.append(.init(id: id, name: name, bindings: bindings))
        return id
    }

    mutating func removeVariant(_ id: String) {
        guard variants.count > 1, let removed = variants.first(where: { $0.id == id }) else { return }
        var detached = Set(removed.bindings.map(\.material))
        variants.removeAll { $0.id == id }
        var keep = Set(parts.map(\.material))
        for variant in variants { keep.formUnion(variant.bindings.map(\.material)) }
        for i in parts.indices {
            for layer in parts[i].layers {
                if layer.variant == id { detached.insert(layer.material) }
                else { keep.insert(layer.material) } // Includes disabled layers and their saved tool choices.
            }
            parts[i].layers.removeAll { $0.variant == id }
        }
        materials.removeAll {
            guard let owner = $0.variant_copy, !keep.contains($0.id) else { return false }
            return owner == id || detached.contains($0.id)
        }
    }

    // Each binding and each material-filled layer is an independently editable use.
    var materialUses: [String: [String]] {
        var result: [String: [String]] = [:]
        for variant in variants {
            let bindings = Dictionary(uniqueKeysWithValues: variant.bindings.map { ($0.part, $0.material) })
            for part in parts {
                let path = variant.name + " / " + part.name
                result[bindings[part.id] ?? part.material, default: []].append(path)
                for (index, layer) in part.layers.enumerated() where layer.effect == "material" && layer.applies(to: variant.id) {
                    result[layer.material, default: []].append(path + " · #\(index + 1)")
                }
            }
        }
        return result
    }

    var images: Set<String> {
        Set(materials.compactMap(\.input) + parts.flatMap { $0.layers.map(\.file) }).subtracting([""])
    }

    mutating func renameImage(_ file: String, to name: String) {
        for i in materials.indices where materials[i].input == file { materials[i].input = name }
        for i in parts.indices {
            for j in parts[i].layers.indices where parts[i].layers[j].file == file { parts[i].layers[j].file = name }
        }
    }

    @discardableResult
    func write(to url: URL) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(self)
        try data.write(to: url, options: .atomic)
        return data
    }
}
