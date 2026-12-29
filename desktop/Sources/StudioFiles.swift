import AppKit
import UniformTypeIdentifiers

struct StudioProject {
    var kit: StudioKit
    let mesh: StudioMesh
    let home: URL
    // Keep the bytes we decoded, not a second read after the asynchronous mesh import.
    var sourceJSON: Data?

    static func open(_ url: URL, root: URL, executable: URL, ticket: JobTicket) throws -> StudioProject {
        let fm = FileManager.default
        let home = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        do {
            try ticket.check()
            let ext = url.pathExtension.lowercased()
            if ext == "obj" {
                let data = try Data(contentsOf: url)
                if let mesh = try? StudioMesh.parse(data, ticket: ticket) {
                    let name = url.deletingPathExtension().lastPathComponent
                    var materials: [StudioMaterial] = [], parts: [StudioPart] = []
                    for surface in mesh.surfaces {
                        let label = surface.id.replacingOccurrences(of: "_", with: " ")
                        var recipe = Recipe(name: label)
                        if let color = surface.color { recipe.color = color }
                        materials.append(.init(id: surface.id, recipe: recipe))
                        parts.append(.init(id: surface.id, name: label, material: surface.id, vertex_mix: surface.color == nil ? 0 : 1))
                    }
                    let project = StudioKit(name: name, model: "model.obj", materials: materials, parts: parts,
                                            variants: [.init(id: "base", name: "Base")])
                    try project.validate()
                    try data.write(to: home.appendingPathComponent(project.model))
                    return StudioProject(kit: project, mesh: mesh, home: home)
                }
            }
            var json = url
            if ext != "json" && ext != "textureforge" {
                try ticket.check()
                let output = home.appendingPathComponent("prepared", isDirectory: true)
                try StudioEngine.run(executable, ["prepare", "--input", url.path, "--out", output.path], ticket: ticket)
                json = output.appendingPathComponent("project.json")
            }
            let data = try Data(contentsOf: json)
            // Finder grants access to the selected document. A portable kit
            // never needs access to other files in the user's folder.
            let manifest: Data
            if (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["studio_bundle"] != nil {
                let input = home.appendingPathComponent("document.textureforge")
                let contents = home.appendingPathComponent("unpacked", isDirectory: true)
                defer {
                    try? fm.removeItem(at: input)
                    try? fm.removeItem(at: contents)
                }
                try data.write(to: input, options: .withoutOverwriting)
                try StudioEngine.run(executable, ["studio", "--kit", input.path, "--unpack", "--out", contents.path], ticket: ticket)
                let decoded = contents.appendingPathComponent("project.json")
                manifest = try Data(contentsOf: decoded)
                let embedded = try StudioKit.decode(manifest)
                for name in embedded.images.union([embedded.model]) {
                    try ticket.check()
                    let path = try adjacent(name, extension: name == embedded.model ? "obj" : "png", to: decoded)
                    try fm.moveItem(at: path, to: home.appendingPathComponent(name))
                }
            } else {
                manifest = data
            }
            let kit = try StudioKit.decode(manifest)
            for name in kit.images.union([kit.model]) where !fm.fileExists(atPath: home.appendingPathComponent(name).path) {
                try ticket.check()
                let suffix = name == kit.model ? "obj" : "png"
                let file = try adjacent(name, extension: suffix, to: json)
                try fm.copyItem(at: file, to: home.appendingPathComponent(name))
            }
            let mesh = try StudioMesh.parse(Data(contentsOf: home.appendingPathComponent(kit.model)), ticket: ticket)
            guard Set(mesh.surfaces.map(\.id)) == Set(kit.parts.map(\.id)) else {
                throw StudioIssue("Имена usemtl в OBJ не совпадают с поверхностями проекта")
            }
            return StudioProject(kit: kit, mesh: mesh, home: home, sourceJSON: data)
        } catch {
            try? fm.removeItem(at: home)
            throw error
        }
    }

    private static func adjacent(_ name: String, extension suffix: String, to json: URL) throws -> URL {
        guard StudioKit.validFile(name, suffix) else {
            throw StudioIssue("Модель и карты должны лежать рядом с проектом", name)
        }
        let url = json.deletingLastPathComponent().appendingPathComponent(name)
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true else { throw StudioIssue("Нужен локальный файл", name) }
        return url
    }

    // Keep every generated byte in the session directory until the archive
    // has been validated. A failed save leaves the previous document intact.
    func savePortable(to url: URL, executable: URL) throws -> Data {
        try kit.validate()
        let id = UUID().uuidString
        let input = home.appendingPathComponent(id + ".json")
        let result = home.appendingPathComponent(id + ".textureforge")
        defer {
            try? FileManager.default.removeItem(at: input)
            try? FileManager.default.removeItem(at: result)
        }
        try kit.write(to: input)
        try StudioEngine.run(executable, ["studio", "--kit", input.path, "--bundle", "--out", result.path], ticket: JobTicket())
        let document = try Data(contentsOf: result)
        try document.write(to: url, options: .atomic)
        return document
    }

    // Editable JSON keeps resources adjacent. Never overwrite an unrelated file.
    @discardableResult
    func save(to json: URL) throws -> Data {
        let fm = FileManager.default, folder = json.deletingLastPathComponent()
        var copy = kit, created: [URL] = []
        do {
            try kit.validate()
            for name in kit.images.union([kit.model]) {
                let source = home.appendingPathComponent(name)
                var destination = folder.appendingPathComponent(name)
                var n = 0
                while fm.fileExists(atPath: destination.path) {
                    let info = try destination.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                    if info.isRegularFile == true, info.isSymbolicLink != true,
                       fm.contentsEqual(atPath: source.path, andPath: destination.path) { break }
                    repeat {
                        n += 1
                        destination = folder.appendingPathComponent("asset-\(n)." + source.pathExtension)
                    } while kit.images.contains(destination.lastPathComponent)
                }
                if destination.lastPathComponent != name {
                    if name == kit.model { copy.model = destination.lastPathComponent }
                    else { copy.renameImage(name, to: destination.lastPathComponent) }
                }
                if !fm.fileExists(atPath: destination.path) {
                    try fm.copyItem(at: source, to: destination)
                    created.append(destination)
                }
            }
            return try copy.write(to: json)
        } catch {
            for file in created { try? fm.removeItem(at: file) }
            throw error
        }
    }

    /// Convert SVG to a local transparent stencil once. The engine consumes portable PNGs only.
    static func importImage(_ url: URL, into home: URL) throws -> (file: String, aspect: Double) {
        let data = try Data(contentsOf: url)
        let png: Data
        let aspect: Double
        if url.pathExtension.lowercased() == "svg" {
            try StudioSVG.validate(data)
            guard let image = NSImage(data: data), image.size.width > 0, image.size.height > 0,
                  image.size.width.isFinite, image.size.height.isFinite else {
                throw StudioIssue("Не удалось прочитать SVG")
            }
            aspect = image.size.width / image.size.height
            let factor = 2048 / max(image.size.width, image.size.height)
            guard factor.isFinite else { throw StudioIssue("Не удалось прочитать SVG") }
            let width = max(1, Int((image.size.width * factor).rounded()))
            let height = max(1, Int((image.size.height * factor).rounded()))
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                              bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                              colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                  let context = NSGraphicsContext(bitmapImageRep: rep) else { throw StudioIssue("Не удалось прочитать SVG") }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            image.draw(in: NSRect(x: 0, y: 0, width: width, height: height),
                       from: .zero, operation: .copy, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()
            guard let result = rep.representation(using: .png, properties: [:]) else { throw StudioIssue("Не удалось прочитать SVG") }
            png = result
        } else {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  CGImageSourceGetType(source) as String? == UTType.png.identifier,
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.height > 0 else {
                throw StudioIssue("Нужен файл PNG или SVG")
            }
            aspect = Double(image.width) / Double(image.height)
            png = data
        }
        let name = "image-" + UUID().uuidString + ".png"
        try png.write(to: home.appendingPathComponent(name), options: .atomic)
        return (name, min(10, max(0.1, aspect)))
    }
}

/// AppKit can draw vector artwork, but imported stamps must be self-contained.
/// Parse before constructing NSImage. Restrict resource references to local fragments.
private final class StudioSVG: NSObject, XMLParserDelegate {
    private static let shapes: Set<String> = [
        "svg", "g", "path", "circle", "ellipse", "rect", "line", "polygon", "polyline", "title", "desc",
        "defs", "linearGradient", "radialGradient", "stop", "clipPath", "mask", "symbol", "use"
    ]
    private var valid = true
    private var root = false

    static func validate(_ data: Data) throws {
        let issue = StudioIssue("Используйте SVG с векторными фигурами без внешних ссылок или сохраните рисунок как PNG.")
        guard let source = String(data: data, encoding: .utf8), !source.contains("\0"),
              !source.localizedCaseInsensitiveContains("<!DOCTYPE"),
              !source.localizedCaseInsensitiveContains("<!ENTITY") else { throw issue }
        let delegate = StudioSVG()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = delegate
        guard parser.parse(), delegate.valid, delegate.root else { throw issue }
    }

    func parser(_ parser: XMLParser, foundProcessingInstructionWithTarget target: String, data: String?) {
        valid = false
        parser.abortParsing()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        guard Self.shapes.contains(elementName), root || elementName == "svg" else {
            valid = false; parser.abortParsing(); return
        }
        root = true
        for (attribute, value) in attributeDict {
            let key = attribute.lowercased()
            let safeValue = value.replacingOccurrences(of: #"(?i)url\(\s*#[a-z0-9._:-]+\s*\)"#,
                                                       with: "", options: .regularExpression).lowercased()
            if key.hasPrefix("on") || key == "xml:base" || key == "src" ||
                (key.split(separator: ":").last == "href" && !value.hasPrefix("#")) ||
                safeValue.contains("url") || safeValue.contains("@") || safeValue.contains("\\") ||
                safeValue.contains("/*") || safeValue.contains("image-set") {
                valid = false
                parser.abortParsing()
                return
            }
        }
    }
}
