import Foundation

enum PatternCatalog {
    static let defaults: [String: [String]] = [
        "metal": ["brushed", "hammered", "filigree", "runes", "plate"],
        "leather": ["embossed", "sewn", "plain"],
        "fabric": ["weave", "twill", "brocade", "stripe", "gauze"],
        "skin": ["face", "lips"], "eye": ["round", "slit"],
        "stone": ["blocks", "basalt", "granite", "marble", "strata"],
        "wood": ["grain", "planks", "bark", "rings"],
        "nature": ["sand", "moss", "soil", "ice", "lava", "gravel", "snow"],
        "fantasy": ["scales", "runes", "crystal", "bone"], "hair": ["hair"] + Recipe.cardPatterns,
        "source": ["mineral"],
        "noise": ["value", "perlin", "simplex", "opensimplex", "volume3", "worley", "voronoi", "cellular", "fbm", "ridged", "turbulence", "warp", "curl", "white", "blue", "wave", "gabor"],
        "pattern": ["tile", "brick", "plate", "planks", "chain", "mesh", "stitches", "weave", "cracks", "honeycomb", "radial", "ornament", "parquet", "scales", "stone", "pavers", "mosaic", "chips", "crystal", "organic", "fibres", "strata", "seam", "embroidery", "scratches", "runes"]
    ]
    static func load(executable: URL) -> [String: [String]] {
        guard FileManager.default.isExecutableFile(atPath: executable.path) else { return defaults }
        let process = Process(), pipe = Pipe()
        process.executableURL = executable; process.arguments = ["patterns"]
        process.standardOutput = pipe; process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0,
                  let catalog = try JSONSerialization.jsonObject(with: data) as? [String: [String]],
                  !catalog.isEmpty else { return defaults }
            return catalog
        } catch { return defaults }
    }
    static func title(_ pattern: String) -> String {
        [
            "plain": "Без узора", "brushed": "Шлифовка", "hammered": "Ковка", "filigree": "Филигрань",
            "runes": "Руны", "plate": "Пластины", "embossed": "Тиснение", "sewn": "Швы",
            "weave": "Плетение", "twill": "Саржа", "brocade": "Парча", "stripe": "Полосы", "gauze": "Марля",
            "face": "Лицо", "lips": "Губы", "round": "Круглый", "slit": "Щелевой",
            "blocks": "Блоки", "basalt": "Базальт", "granite": "Гранит", "marble": "Мрамор",
            "strata": "Пласты", "gravel": "Гравий", "grain": "Волокна", "planks": "Доски",
            "bark": "Кора", "rings": "Кольца", "sand": "Песок", "moss": "Мох", "soil": "Почва",
            "ice": "Лёд", "lava": "Лава", "snow": "Снег", "scales": "Чешуя", "crystal": "Кристалл",
            "locks": "Пряди", "wisps": "Тонкие пряди", "brows": "Бровь", "lashes": "Ресницы", "fur": "Мех",
            "bone": "Кость", "hair": "Волосы", "mineral": "Минерал", "tile": "Плитка",
            "brick": "Кирпич", "chain": "Кольчуга", "mesh": "Сетка", "stitches": "Стежки",
            "cracks": "Трещины", "honeycomb": "Соты", "radial": "Радиальный",
            "ornament": "Орнамент", "parquet": "Паркет", "stone": "Камень", "pavers": "Брусчатка", "mosaic": "Мозаика",
            "chips": "Сколы", "organic": "Органический", "fibres": "Волокна", "seam": "Шов",
            "embroidery": "Вышивка", "scratches": "Царапины", "value": "Шум значений",
            "perlin": "Шум Перлина", "simplex": "Симплексный шум", "opensimplex": "OpenSimplex",
            "volume3": "Объёмный шум", "worley": "Шум Ворли", "voronoi": "Ячейки Вороного",
            "cellular": "Ячеистый шум", "fbm": "Фрактальный шум", "ridged": "Гребни",
            "turbulence": "Турбулентность", "warp": "Искажение координат", "curl": "Вихревой шум",
            "white": "Белый шум", "blue": "Синий шум", "wave": "Волны", "gabor": "Шум Габора"
        ][pattern] ?? pattern
    }
}
