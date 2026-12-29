import Foundation
import ImageIO

enum VFXKind: String, Codable, CaseIterable {
    case orb, fire, frost, lightning, vortex, smoke, aura, shield, portal, impact
    var index: Int { Self.allCases.firstIndex(of: self)! }
    var title: String {
        switch self {
        case .orb: return "Сферы"
        case .fire: return "Пламя"
        case .frost: return "Лёд"
        case .lightning: return "Молнии"
        case .vortex: return "Вихри"
        case .smoke: return "Дым"
        case .aura: return "Ауры"
        case .shield: return "Щиты"
        case .portal: return "Порталы"
        case .impact: return "Вспышки"
        }
    }
}

enum VFXQuality: String, Codable, CaseIterable {
    case mobile, low, medium, high, cinematic
    var index: Int { Self.allCases.firstIndex(of: self)! }
    var title: String { ["Мобильное", "Низкое", "Среднее", "Высокое", "Кино"][index] }
}

enum VFXAnchor: String, Codable, CaseIterable {
    case palm, weapon, body, world
    var title: String {
        switch self {
        case .palm: return "Ладонь"
        case .weapon: return "Оружие"
        case .body: return "Тело"
        case .world: return "Мир"
        }
    }
}

enum VFXStage: Int, CaseIterable {
    case appear, charge, hold, release, flight, impact, residue, fade
    var title: String {
        ["Появление", "Заряд", "Удержание", "Выпуск", "Полёт", "Удар", "След", "Угасание"][rawValue]
    }
    var key: WritableKeyPath<VFXTiming, Double> {
        switch self {
        case .appear: return \.appear
        case .charge: return \.charge
        case .hold: return \.hold
        case .release: return \.release
        case .flight: return \.flight
        case .impact: return \.impact
        case .residue: return \.residue
        case .fade: return \.fade
        }
    }
}

struct VFXTiming: Codable, Equatable {
    var appear: Double, charge: Double, hold: Double, release: Double
    var flight: Double, impact: Double, residue: Double, fade: Double
    subscript(_ stage: VFXStage) -> Double {
        get { self[keyPath: stage.key] }
        set { self[keyPath: stage.key] = newValue }
    }
    var duration: Double { VFXStage.allCases.reduce(0) { $0 + self[$1] } }
    func start(_ stage: VFXStage) -> Double {
        VFXStage.allCases.prefix(stage.rawValue).reduce(0) { $0 + self[$1] }
    }
    func stage(at seconds: Double) -> VFXStage {
        var end = 0.0
        for stage in VFXStage.allCases {
            end += self[stage]
            if seconds < end { return stage }
        }
        return VFXStage.allCases.last(where: { self[$0] > 0 }) ?? .fade
    }
    func position(_ stage: VFXStage, _ fraction: Double) -> Double {
        start(stage) + self[stage] * min(1, max(0, fraction))
    }
    var showcase: Double {
        for stage in [VFXStage.hold, .impact, .charge, .flight, .release, .appear, .residue, .fade] where self[stage] > 0 {
            return position(stage, stage == .impact ? 0.23 : 0.47)
        }
        return 0
    }
}

// One codable recipe is shared by the library, user projects and the Blood CLI.
// Only these six inputs plus stage lengths can invalidate the offline simulation.
struct VFXRecipe: Codable, Equatable, Identifiable {
    var version: Int
    var id: String, name: String, nameRu: String
    var generator: VFXKind
    var seed: Int, quality: VFXQuality, binding: VFXAnchor
    var color: String, core: String, accent: String
    var diameter: Double, lift: Double, opacity: Double, intensity: Double
    var spin: Double, pulse: Double
    var particles: Int, shards: Int
    var mist: Double, lightRadius: Double, speed: Double, spread: Double, turbulence: Double
    var timeline: VFXTiming

    func sharesSimulation(with other: Self) -> Bool {
        seed == other.seed && generator == other.generator && quality == other.quality &&
        turbulence == other.turbulence && particles == other.particles && shards == other.shards && timeline == other.timeline
    }

    var isValid: Bool {
        let identifier = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789_")
        let hex = CharacterSet(charactersIn: "abcdefABCDEF0123456789")
        return version == 1 && (1...64).contains(id.count) && id.unicodeScalars.allSatisfy(identifier.contains) &&
            [name, nameRu].allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.rangeOfCharacter(from: .controlCharacters) == nil } &&
            [color, core, accent].allSatisfy { $0.hasPrefix("#") && $0.count == 7 && $0.dropFirst().unicodeScalars.allSatisfy(hex.contains) } &&
            (0...2_147_483_647).contains(seed) && (0.02...8).contains(diameter) && (-2...4).contains(lift) &&
            (0...1).contains(opacity) && (0...6).contains(intensity) && (-720...720).contains(spin) &&
            (0...10).contains(pulse) && (0...512).contains(particles) && (0...64).contains(shards) &&
            (0...1).contains(mist) && (0...10).contains(lightRadius) && (0.01...8).contains(speed) &&
            (0.01...5).contains(spread) && (0...2).contains(turbulence) && Float(timeline.duration) > 0 &&
            VFXStage.allCases.allSatisfy { (0...30).contains(timeline[$0]) }
    }

    static func library(at root: URL) -> [Self] {
        let dir = root.appendingPathComponent("vfx/presets")
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        let items: [Self] = urls.filter { $0.pathExtension == "json" }.compactMap { url in
            guard let data = try? Data(contentsOf: url), let effect = try? JSONDecoder().decode(Self.self, from: data),
                  effect.isValid, effect.id == url.deletingPathExtension().lastPathComponent else { return nil }
            return effect
        }
        // Expose the ten different silhouettes in the first few rows.
        let groups = VFXKind.allCases.map { kind in
            items.filter { $0.generator == kind }.sorted { a, b in
                if a.id == "ice_orb" || b.id == "ice_orb" { return a.id == "ice_orb" }
                return a.id < b.id
            }
        }
        return (0..<(groups.map(\.count).max() ?? 0)).flatMap { row in
            groups.compactMap { row < $0.count ? $0[row] : nil }
        }
    }
}

struct VFXSeed: Decodable {
    let phase: Float, radius: Float, height: Float, size: Float, rate: Float, tilt: Float
}

struct VFXSeeds: Decodable {
    let particles: [VFXSeed], shards: [VFXSeed]
}

struct VFXFrame: Decodable {
    let time: Double
    let stage: Int
    let progress: Float, size: Float, energy: Float, travel: Float, scatter: Float

    func interpolated(to b: Self, at t: Double, timing: VFXTiming) -> Self {
        let k = Float(min(1, max(0, (t - time) / max(b.time - time, 0.0000001))))
        func mix(_ a: Float, _ b: Float) -> Float { a + (b - a) * k }
        let current = timing.stage(at: t)
        let fraction = (t - timing.start(current)) / max(0.0000001, timing[current])
        return Self(time: t, stage: current.rawValue, progress: Float(max(0,min(1,fraction))),
                    size: mix(size, b.size), energy: mix(energy, b.energy),
                    travel: mix(travel, b.travel), scatter: mix(scatter, b.scatter))
    }
}

struct VFXFrames: Decodable {
    let frames: [VFXFrame]

    // Return the first sample strictly after t. Never assume a fixed 1/60 s
    // step for the terminal sample, which often lands between two ticks.
    private func upperBound(_ t: Double) -> Int {
        var lo = 0, hi = frames.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if frames[mid].time <= t { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }
    func neighbor(_ t: Double, forward: Bool) -> Double {
        let index = upperBound(t)
        if forward { return frames[min(frames.count-1,index)].time }
        let before = max(0,index-1)
        return frames[before].time < t ? frames[before].time : frames[max(0,before-1)].time
    }
    func sample(_ t: Double, timing: VFXTiming) -> VFXFrame {
        let hi = upperBound(t)
        if hi == 0 { return frames[0] }
        if hi == frames.count { return frames[hi-1] }
        return frames[hi-1].interpolated(to: frames[hi], at: t, timing: timing)
    }
}

enum VFXIssue: Error, LocalizedError {
    case invalid, field, metal, kit, output
    var errorDescription: String? {
        switch self {
        case .invalid: return "Проверьте формат рецепта и длительность фаз."
        case .field: return "Не удалось прочитать карту эффекта."
        case .metal: return "Не удалось запустить Metal."
        case .kit: return "Не найден комплект VFX для Unity."
        case .output: return "Выберите новую папку для экспорта."
        }
    }
}

// The PNG stores four independent linear channels. Drawing it through NSImage,
// Core Image or a premultiplied CGContext would discard field data when A = 0.
struct VFXField {
    let width: Int, bytesPerRow: Int, pixels: Data
    init(_ url: URL) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.bitsPerComponent == 8, image.bitsPerPixel == 32, image.alphaInfo == .last,
              image.width == image.height, (1...4096).contains(image.width),
              let data = image.dataProvider?.data, CFDataGetLength(data) >= image.bytesPerRow * image.height
        else { throw VFXIssue.field }
        width = image.width
        bytesPerRow = image.bytesPerRow
        pixels = data as Data
    }
}

final class VFXPackage {
    let recipe: VFXRecipe
    let field: VFXField, seeds: VFXSeeds, timeline: VFXFrames

    init(_ folder: URL) throws {
        func read<T: Decodable>(_ name: String) throws -> T {
            try JSONDecoder().decode(T.self, from: Data(contentsOf: folder.appendingPathComponent(name)))
        }
        recipe = try read("effect.json")
        field = try VFXField(folder.appendingPathComponent("field.png"))
        seeds = try read("particles.json")
        timeline = try read("timeline.json")
        guard recipe.isValid, (2...14_416).contains(timeline.frames.count), timeline.frames.first?.time == 0,
              let last = timeline.frames.last, abs(last.time - recipe.timeline.duration) < 0.0001,
              last.size == 0, last.energy == 0, seeds.particles.count <= 512, seeds.shards.count <= 64,
              (seeds.particles + seeds.shards).allSatisfy({ seed in
                  (0...1).contains(seed.phase) && (0...1).contains(seed.radius) && (-1...1).contains(seed.height) &&
                  (0.4...1.6).contains(seed.size) && (0.4...1.6).contains(seed.rate) && (-1...1).contains(seed.tilt)
              })
        else { throw VFXIssue.invalid }
        var previous = -1.0
        for frame in timeline.frames {
            guard frame.time > previous, (0...7).contains(frame.stage), (0...1).contains(frame.progress),
                  (0...1).contains(frame.travel), (0...1).contains(frame.scatter), (0...8).contains(frame.size),
                  (0...8).contains(frame.energy) else { throw VFXIssue.invalid }
            previous = frame.time
        }
    }
}
