import Foundation

struct Cue: Codable, Equatable, Identifiable {
    var id: String
    var time: Double
}

enum TrackShape: String, Codable, CaseIterable {
    case effect, wing, jaw, tendril, ring, ribbon, burst
    var title: String {
        switch self {
        case .effect: return "Эффект"
        case .wing: return "Крылья"
        case .jaw: return "Челюсти"
        case .tendril: return "Щупальца"
        case .ring: return "Кольцо"
        case .ribbon: return "Лента"
        case .burst: return "Вспышка"
        }
    }
}

enum CurveChannel: Int, CaseIterable {
    case scale, alpha, spin, travel, x, y, z
    var title: String { ["Масштаб","Непрозрачность","Вращение","Путь к цели","X","Y","Z"][rawValue] }
    var path: WritableKeyPath<MotionKey, Double> { [\.scale,\.alpha,\.spin,\.travel,\.x,\.y,\.z][rawValue] }
    var range: ClosedRange<Double> {
        switch self {
        case .scale: return 0...12
        case .alpha, .travel: return 0...1
        case .spin: return -36000...36000
        default: return -100...100
        }
    }
}

struct MotionKey: Codable, Equatable {
    var t: Double
    var x = 0.0, y = 0.0, z = 0.0, travel = 0.0, scale = 1.0, alpha = 1.0, spin = 0.0
    var ease = "smooth"
}

struct EffectTrack: Codable, Identifiable, Equatable {
    var id: String, name: String
    var enabled = true
    var preset = "ice_orb"
    var shape: TrackShape
    var anchor = "source", event = ""
    var start = 0.0, duration = 1.5
    var color = "#74DEFF"
    var count = 1, seed = 23
    var keys = [MotionKey(t: 0, scale: 0.2, alpha: 0), MotionKey(t: 0.28),
                MotionKey(t: 0.78), MotionKey(t: 1, scale: 1.2, alpha: 0)]

    func sample(_ u: Double) -> MotionKey {
        guard let i = keys.firstIndex(where: { $0.t > u }) else { return keys[keys.count-1] }
        if i == 0 { return keys[0] }
        let a = keys[i-1], b = keys[i]
        let t = (u - a.t) / (b.t - a.t)
        let f = a.ease == "hold" ? 0 : a.ease == "smooth" ? t*t*(3-2*t) : t
        var result = a
        result.t = u
        for channel in CurveChannel.allCases {
            let path = channel.path
            result[keyPath: path] += (b[keyPath: path] - a[keyPath: path]) * f
        }
        return result
    }

    // Sample exactly as the Unity player does between adjacent baked frames.
    func frame(_ u: Double) -> MotionKey {
        let intervals = floor(duration*60+0.5)
        let t = max(0,min(1,u))*intervals
        let i = min(intervals-1,floor(t))
        let a = sample(i/intervals), b = sample((i+1)/intervals)
        var frame = a
        for channel in CurveChannel.allCases {
            let path = channel.path
            frame[keyPath:path] += (b[keyPath:path]-a[keyPath:path])*(t-i)
        }
        return frame
    }

    func position(_ key: MotionKey) -> SIMD3<Double> {
        let x: Double = anchor == "source" ? -1 : anchor == "target" ? 1 : 0
        return SIMD3(x + (1-x)*key.travel + key.x, key.y, key.z)
    }
}

struct Composition: Codable, Identifiable, Equatable {
    var version = 1
    var id = "composition", name = "Composition", duration = 2.4
    var events: [Cue] = []
    var layers = [EffectTrack(id: "orb", name: "Glacier Heart", shape: .effect, duration: 2.4)]

    func cue(_ id: String) -> Double { events.first { $0.id == id }?.time ?? 0 }
    func start(_ track: EffectTrack) -> Double { cue(track.event) + track.start }
    var minimumDuration: Double {
        max(0.1, events.map(\.time).max() ?? 0, layers.map { start($0) + $0.duration }.max() ?? 0)
    }
    func cueRange(_ id: String) -> ClosedRange<Double> {
        let bound = layers.filter { $0.event == id }
        let lower = max(0, bound.map { -$0.start }.max() ?? 0)
        let upper = min(duration, bound.map { duration - $0.duration - $0.start }.min() ?? duration)
        return lower...max(lower,upper)
    }
    mutating func attach(_ i: Int, to id: String) {
        let old = start(layers[i])
        layers[i].event = id
        layers[i].start = old - cue(id)
    }
    static func validID(_ id: String) -> Bool {
        (1...64).contains(id.utf8.count) && id.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 95 }
    }

    func valid(_ presets: Set<String>) -> Bool {
        func named(_ name: String) -> Bool {
            !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.rangeOfCharacter(from: .controlCharacters) == nil
        }
        guard version == 1, Self.validID(id), named(name), (0.1...30).contains(duration),
              events.count <= 32, (1...32).contains(layers.count), Set(events.map(\.id)).count == events.count,
              Set(layers.map(\.id)).count == layers.count,
              events.allSatisfy({ Self.validID($0.id) && (0...duration).contains($0.time) }) else { return false }
        for layer in layers {
            guard Self.validID(layer.id), named(layer.name), presets.contains(layer.preset),
                  ["source","world","target"].contains(layer.anchor),
                  layer.event.isEmpty || events.contains(where: { $0.id == layer.event }),
                  (0...2147483647).contains(layer.seed), (1...32).contains(layer.count),
                  layer.color.count == 7, layer.color.hasPrefix("#"), layer.color.dropFirst().allSatisfy({ $0.isHexDigit && $0.isASCII }),
                  (0.05...30).contains(layer.duration), start(layer) >= -1e-12,
                  start(layer)+layer.duration <= duration+1e-12, (2...64).contains(layer.keys.count),
                  layer.keys.first?.t == 0, layer.keys.last?.t == 1 else { return false }
            var last = -1.0
            for key in layer.keys {
                guard key.t > last, ["hold","smooth","linear"].contains(key.ease),
                      CurveChannel.allCases.allSatisfy({ $0.range.contains(key[keyPath: $0.path]) }) else { return false }
                last = key.t
            }
        }
        return true
    }

    static func read(_ data: Data, presets: Set<String>) throws -> Composition {
        let doc = try JSONDecoder().decode(Self.self, from: data)
        // Reject unrecognized fields at any depth to avoid data loss on save.
        guard doc.valid(presets), let source = try JSONSerialization.jsonObject(with: data) as? NSDictionary,
              source.isEqual(try JSONSerialization.jsonObject(with: JSONEncoder().encode(doc))) else {
            throw StudioIssue("Проверьте слои, события и ключи композиции.")
        }
        return doc
    }

    func export(executable: URL, parent: URL, ticket: JobTicket, quality: VFXQuality = .high) throws -> URL {
        let files = FileManager.default
        let staging = parent.appendingPathComponent(".tf-compose-" + UUID().uuidString)
        let recipe = staging.appendingPathExtension("json")
        defer { try? files.removeItem(at: recipe); try? files.removeItem(at: staging) }
        try VFXEngine.write(self, to: recipe)
        do {
            try StudioEngine.run(executable, ["compose","export","--recipe",recipe.path,"--out",staging.path,"--quality",quality.rawValue], ticket: ticket)
        } catch let failure as StudioIssue {
            throw StudioIssue("Ошибка экспорта",failure.detail)
        }
        try ticket.check()
        for file in ["composition.json", "manifest.json"] {
            guard files.fileExists(atPath: staging.appendingPathComponent(file).path) else { throw StudioIssue("Ошибка экспорта",file) }
        }
        var result = parent.appendingPathComponent(id)
        if files.fileExists(atPath: result.path) { result = parent.appendingPathComponent(id + "-" + UUID().uuidString.prefix(6)) }
        try files.moveItem(at: staging, to: result)
        return result
    }
}
