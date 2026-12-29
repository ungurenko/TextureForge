import Foundation
import ImageIO

struct StudioMapSource: Equatable {
    let material: StudioMaterial?
    let vertexMix: Double
    let layers: [StudioLayer]
    let inks: [StudioMaterial]

    init(_ kit: StudioKit, part: StudioPart, variant: String) {
        material = kit.material(part, variant)
        vertexMix = part.vertex_mix
        let visible = part.layers.filter { $0.enabled && $0.applies(to: variant) }
        layers = visible
        let references = Set(visible.filter { $0.effect == "material" }.map(\.material))
        inks = kit.materials.filter { references.contains($0.id) }
    }
}

struct StudioSurfaceInfo: Decodable {
    let id: String
    let triangles, coverage, overlaps, degenerate: Int
    var warning: Bool { overlaps > 0 || degenerate > 0 || coverage == 0 }
    var blocked: Bool { overlaps > 2 + coverage / 1000 }
    var percent: Int = 0

    enum CodingKeys: String, CodingKey { case id, triangles, coverage, overlaps, degenerate }

    func description(_ language: AppLanguage) -> String {
        String(format: language.text("Треугольников — %d, перекрытий UV — %d, вырожденных граней — %d."), triangles, overlaps, degenerate)
    }
}

private struct StudioManifest: Decodable {
    var parts: [StudioSurfaceInfo]
}

struct StudioMaps {
    let source: StudioMapSource
    let textures: TextureMaps
    var info: StudioSurfaceInfo?
}

enum StudioEngine {
    typealias Progress = @Sendable (Int, Int) -> Void

    static func run(_ executable: URL, _ args: [String], ticket: JobTicket, progress: Progress? = nil) throws {
        let process = Process(), pipe = Pipe()
        process.executableURL = executable
        process.arguments = args
        process.standardOutput = FileHandle.nullDevice
        process.standardError = pipe
        if args.first == "prepare", ProcessInfo.processInfo.environment["TEXTUREFORGE_BLENDER"] == nil {
            if let blender = ["/Applications/Blender.app/Contents/MacOS/Blender", "/opt/homebrew/bin/blender"]
                .first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
                var env = ProcessInfo.processInfo.environment
                env["TEXTUREFORGE_BLENDER"] = blender
                process.environment = env
            }
        }
        try ticket.start(process)
        defer { ticket.finish() }
        var pending = Data(), diagnostic = ""
        func receive(_ line: Data) {
            if let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any] {
                if let done = json["done"] as? Int, let total = json["total"] as? Int {
                    progress?(done, total)
                    return
                }
                if let error = json["error"] as? String { diagnostic = error; return }
            }
            diagnostic = String((diagnostic + "\n" + String(decoding: line, as: UTF8.self)).suffix(1200))
        }
        while true {
            let chunk = pipe.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            pending.append(chunk)
            while let end = pending.firstIndex(of: 10) {
                receive(pending.prefix(upTo: end))
                pending.removeSubrange(...end)
            }
        }
        if !pending.isEmpty { receive(pending) }
        process.waitUntilExit()
        try ticket.check()
        if process.terminationStatus != 0 {
            throw StudioIssue(args.first == "prepare" ? "Не удалось подготовить модель. Проверьте UV и установку Blender." : "Ошибка Material Studio",
                              diagnostic.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    static func preview(_ project: StudioProject, executable: URL, variant: String, previous: [String: StudioMaps],
                        ticket: JobTicket, progress: @escaping Progress) throws -> [String: StudioMaps] {
        let kit = project.kit
        let sources = Dictionary(uniqueKeysWithValues: kit.parts.map {
            ($0.id, StudioMapSource(kit, part: $0, variant: variant))
        })
        let changed = sources.keys.filter { previous[$0]?.source != sources[$0] }
        if changed.isEmpty { return previous }
        let name = UUID().uuidString
        let json = project.home.appendingPathComponent(name + ".json")
        let folder = project.home.appendingPathComponent(name)
        defer {
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.removeItem(at: json)
        }
        try kit.write(to: json)
        let size = kit.parts.count > 32 ? 128 : 256
        var args = ["studio", "--kit", json.path, "--variant", variant, "--size", String(size), "--draft", "--masks", "--out", folder.path]
        if changed.count < kit.parts.count { args += ["--part", changed.sorted().joined(separator: ",")] }
        try run(executable, args, ticket: ticket, progress: progress)
        let manifest = try JSONDecoder().decode(StudioManifest.self, from: Data(contentsOf: folder.appendingPathComponent("kit.json")))
        var maps = previous
        for id in changed {
            try ticket.check()
            let directory = folder.appendingPathComponent(id)
            var textures = SurfaceRenderer.load(directory: directory)
            for layer in sources[id]?.layers ?? [] {
                let key = "masks/" + layer.id
                if let data = try? Data(contentsOf: directory.appendingPathComponent(key + ".png")),
                   let source = CGImageSourceCreateWithData(data as CFData, nil) {
                    textures.images[key] = CGImageSourceCreateImageAtIndex(source, 0, nil)
                }
            }
            guard textures.images["basecolor"] != nil, textures.images["mask"] != nil else {
                throw StudioIssue("Не удалось прочитать карты поверхности", id)
            }
            var info = manifest.parts.first { $0.id == id }
            if let count = info?.coverage { info?.percent = Int((Double(count * 100) / Double(size * size)).rounded()) }
            maps[id] = StudioMaps(source: sources[id]!, textures: textures, info: info)
        }
        return maps
    }

    static func export(_ project: StudioProject, executable: URL, folder: URL, ticket: JobTicket,
                       progress: @escaping Progress) throws -> URL {
        let fm = FileManager.default, id = UUID().uuidString
        let staging = folder.appendingPathComponent(".TextureForge-" + id)
        let json = project.home.appendingPathComponent(id + ".json")
        defer {
            try? fm.removeItem(at: staging)
            try? fm.removeItem(at: json)
        }
        try project.kit.write(to: json)
        try run(executable, ["studio", "--kit", json.path, "--variant", "all", "--masks", "--size", String(project.kit.resolution),
                             "--out", staging.path], ticket: ticket, progress: progress)
        guard fm.fileExists(atPath: staging.appendingPathComponent("kit.json").path) else {
            throw StudioIssue("Не найден файл kit.json")
        }
        var name = project.kit.name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        if name.isEmpty || name.hasPrefix(".") { name = "Material Studio" }
        var destination = folder.appendingPathComponent(name)
        if fm.fileExists(atPath: destination.path) { destination = folder.appendingPathComponent(name + "-" + id.prefix(6)) }
        try ticket.check()
        try fm.moveItem(at: staging, to: destination)
        return destination
    }
}
