import Foundation

struct UnityProfile: Decodable, Identifiable {
    let id: String

    private struct Catalog: Decodable {
        let version: Int
        let profiles: [UnityProfile]
    }

    static func load(root: URL) -> [UnityProfile] {
        let file = root.appendingPathComponent("integrations/unity/Shaders/TextureForgeProfiles.json")
        guard let data = try? Data(contentsOf: file),
              let catalog = try? JSONDecoder().decode(Catalog.self, from: data),
              catalog.version == 1 else { return [] }
        return catalog.profiles
    }

    func name(in language: AppLanguage) -> String {
        if language.resolved == .en { return id.capitalized }
        return Self.russian[id] ?? id.capitalized
    }

    private static let russian = [
        "skin": "Кожа тела", "eye": "Глаз", "hair": "Волосы", "fur": "Мех",
        "silk": "Шёлк", "velvet": "Бархат", "leather": "Дублёная кожа", "metal": "Металл",
        "gemstone": "Самоцвет", "crystal": "Кристалл", "iridescent": "Перламутр",
        "ice": "Лёд", "lava": "Лава", "organic": "Органика", "magic": "Магия",
        "holographic": "Голограмма", "ethereal": "Призрачный"
    ]
}
