import AppKit
import SwiftUI

struct MaterialIndex {
    static let showcase = [
        "mineral_abalone", "loom_gold_palmette", "loom_brushed_damascus", "wild_feather_flight",
        "wild_chitin_carapace", "loom_scarlet_jacquard", "mineral_malachite", "loom_black_strap",
        "wild_shell_fishscale", "mineral_cobalt", "loom_ivory_lace", "wild_horn_annular",
        "loom_riveted_mail", "wild_leaf_pinnate", "mineral_tiger_eye", "wild_shell_nacre",
        "mineral_kintsugi", "wild_bark_pine", "loom_pearl_silk", "mineral_amethyst",
        "mineral_cobble", "wild_bone_lamellar", "mineral_dune", "loom_laurel_sprig"
    ]
    var words: [String: [String]] = [:]
    var terms: [String: String] = [:]
    var images: [String: URL] = [:]
    var order: [String: Int] = [:]

    init() {}

    init(root: URL, recipes: [Recipe], keys: [String: String], catalog: PresetCatalog) {
        if let source = try? Data(contentsOf: root.appendingPathComponent("locales/library.json")) {
            words = (try? JSONDecoder().decode([String: [String]].self, from: source)) ?? [:]
        }
        #if CAPTURE
        let imageRoot = root.appendingPathComponent("desktop/Resources/Swatches")
        #else
        let imageRoot = root.appendingPathComponent("Swatches")
        #endif
        for item in recipes {
            guard let id = keys[item.name] else { continue }
            let english = catalog.presets[id]
            var terms = [id, item.name, item.description, english?.name ?? "", english?.description ?? "",
                         item.generator, item.category, item.pattern, item.shader ?? "lit"] + item.tags
            for key in [item.category, item.generator, item.generator + "." + item.pattern] {
                terms += words[key] ?? []
            }
            self.terms[item.name] = Self.fold(terms.joined(separator: " "))
            let image = imageRoot.appendingPathComponent(id).appendingPathExtension("jpg")
            if FileManager.default.fileExists(atPath: image.path) { images[item.name] = image }
            if let i = Self.showcase.firstIndex(of: id) { order[item.name] = i }
        }
    }

    static func fold(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "ru_RU"))
    }

    static func tokens(_ text: String) -> [String] {
        fold(text).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    func title(_ key: String, _ language: AppLanguage) -> String? {
        guard let values = words[key], values.count == 2 else { return nil }
        return values[language.resolved == .en ? 1 : 0]
    }
}

enum LibraryScope: String, CaseIterable {
    case all = "Все материалы"
    case fresh = "Новинки"
    case starred = "Избранное"
    case recent = "Недавние"

    var icon: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .fresh: return "sparkles"
        case .starred: return "star"
        case .recent: return "clock"
        }
    }
}

extension Editor {
    func toggleLibrary() {
        if inVFX { inVFX = false }
        if !inLibrary {
            let item = inStudio ? studio.material?.recipe.name : nil
            if libraryFocus.isEmpty {
                libraryFocus = item.flatMap { keysByName[$0] } ?? MaterialIndex.showcase.first ?? ""
            }
        }
        inLibrary.toggle()
    }

    func rememberMaterial(_ item: Recipe) {
        guard let id = keysByName[item.name] else { return }
        recentMaterials = Array(([id] + recentMaterials.filter { $0 != id }).prefix(20))
        preferences.set(recentMaterials, forKey: "recentMaterialIDs")
    }

    func generatorLabel(_ generator: String) -> String {
        materialIndex.title(generator, language) ?? ui(categoryTitle(generator))
    }

    func shapeLabel(_ generator: String) -> String {
        materialIndex.title(generator + ".shape", language) ?? ui(generator == "skin" ? "Складки" : "Форма")
    }

    func patternLabel(_ generator: String, _ pattern: String) -> String {
        materialIndex.title(generator + "." + pattern, language) ?? ui(PatternCatalog.title(pattern))
    }

    func matches(_ item: Recipe, query: String) -> Bool {
        let tokens = MaterialIndex.tokens(query)
        if tokens.isEmpty { return true }
        let terms = materialIndex.terms[item.name] ?? MaterialIndex.fold(
            ([item.name, item.description, item.category, generatorLabel(item.generator),
              patternLabel(item.generator, item.pattern)] + item.tags).joined(separator: " "))
        return tokens.allSatisfy { terms.contains($0) }
    }

    func includes(_ item: Recipe, in scope: LibraryScope) -> Bool {
        let key = keysByName[item.name] ?? ""
        switch scope {
        case .all: return true
        case .fresh: return ["wild_", "loom_", "mineral_"].contains { key.hasPrefix($0) }
        case .starred: return favorites.contains(item.name)
        case .recent: return recentMaterials.contains(key)
        }
    }

    func browse(scope: LibraryScope, category: String, text: String, alphabetical: Bool) -> [Recipe] {
        let tokens = MaterialIndex.tokens(text)
        var items = library.filter { recipe in
            guard includes(recipe, in: scope), category.isEmpty || recipe.category == category else { return false }
            let terms = materialIndex.terms[recipe.name] ?? ""
            return tokens.allSatisfy { terms.contains($0) }
        }
        let ranks = materialIndex.order
        let names = Dictionary(uniqueKeysWithValues: items.map { ($0.name, localized($0).name) })
        func rank(_ recipe: Recipe) -> Int {
            if alphabetical { return 0 }
            if scope == .recent { return recentMaterials.firstIndex(of: keysByName[recipe.name] ?? "") ?? .max }
            return ranks[recipe.name] ?? .max
        }
        items.sort { a, b in
            let lhs = rank(a), rhs = rank(b)
            if lhs != rhs { return lhs < rhs }
            return (names[a.name] ?? "").localizedStandardCompare(names[b.name] ?? "") == .orderedAscending
        }
        return items
    }

    func applyToStudio(_ recipe: Recipe, linked: Bool, all: Bool) {
        guard studio.part != nil, studio.material != nil, !studio.loading, !studio.exporting else { return }
        if linked && !all { studio.newMaterial(recipe) }
        else { studio.updateMaterial("") { $0.recipe = recipe; $0.input = nil } }
        if studio.material?.recipe == recipe { rememberMaterial(recipe) }
    }
}
