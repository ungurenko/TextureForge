import AppKit

// Command-line entry point for the same Metal renderer used in VFX Studio.
// All scene data must come from an exported Blood package.
@main
struct VFXPreview {
    static let help = """
    tf-vfx-preview --input PACKAGE --out FRAME.png [--size 768] [--time SECONDS]
                   [--yaw DEGREES] [--pitch DEGREES] [--zoom SCALE] [--light] [--path] [--no-grid]
    """
    struct Problem: Error, LocalizedError {
        var errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    private static func resolveShader() throws -> URL {
        let bin = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        for path in ["VFX.metal","../desktop/Resources/VFX.metal","../Resources/VFX.metal","../VFX.metal"] {
            let url = bin.appendingPathComponent(path).standardizedFileURL
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        throw Problem("Missing VFX.metal shader")
    }

    private static func write(_ image: CGImage, to file: URL) throws {
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw Problem("Unable to encode PNG")
        }
        try data.write(to: file, options: .withoutOverwriting)
    }

    // Used by desktop/build.sh. Render once, never fork a command per thumbnail
    // while browsing or re-run simulations while the user is playing a scene.
    private static func buildCatalog(_ root: URL, folder: URL, renderer: VFXRenderer) throws {
        let files = FileManager.default
        let library = VFXRecipe.library(at: root)
        guard !library.isEmpty else { throw Problem("Missing VFX catalogue") }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        for recipe in library {
            try autoreleasepool {
                let out = folder.appendingPathComponent(recipe.id + ".png")
                let work = folder.appendingPathComponent(UUID().uuidString)
                defer { try? files.removeItem(at: work) }
                let task = Process()
                task.executableURL = root.appendingPathComponent("bin/textureforge")
                task.arguments = ["vfx", "export", "--preset", recipe.id, "--out", work.path]
                task.standardOutput = FileHandle.nullDevice
                try task.run()
                task.waitUntilExit()
                guard task.terminationStatus == 0 else { throw Problem("Cannot preview " + recipe.id) }
                let package = try VFXPackage(work)
                var camera = VFXCamera()
                camera.fit(recipe)
                camera.grid = false
                camera.zoom = 1.15
                let shot = try renderer.snapshot(package, effect: recipe, clock: recipe.timeline.showcase, camera: camera,
                                                 width: 144, height: 144)
                try write(shot, to: out)
            }
        }
    }

    private static func run() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        if args == ["--help"] { print(help); return }
        var values: [String: String] = [:]
        var flags: Set<String> = []
        var i = 0
        while i < args.count {
            let arg = args[i]
            if ["--light", "--path", "--no-grid"].contains(arg) {
                flags.insert(arg)
                i += 1
            } else if ["--input", "--out", "--size", "--time", "--yaw", "--pitch", "--zoom", "--catalog"].contains(arg),
                      i+1 < args.count {
                values[arg] = args[i+1]
                i += 2
            } else { throw Problem(help) }
        }
        guard let path = values["--out"] else { throw Problem(help) }
        let out = URL(fileURLWithPath: path)
        let renderer = try VFXRenderer(shader: resolveShader())
        if let root = values["--catalog"] {
            try buildCatalog(URL(fileURLWithPath: root).standardizedFileURL, folder: out.standardizedFileURL, renderer: renderer)
            return
        }
        guard let input = values["--input"], out.pathExtension.lowercased() == "png" else { throw Problem(help) }
        let package = try VFXPackage(URL(fileURLWithPath: input))
        let recipe = package.recipe
        var camera = VFXCamera()
        camera.fit(recipe)
        func number(_ key: String, _ fallback: Double, _ range: ClosedRange<Double>) throws -> Double {
            guard let text = values[key] else { return fallback }
            guard let n = Double(text), n.isFinite, range.contains(n) else { throw Problem("Invalid " + key) }
            return n
        }
        let time = min(recipe.timeline.duration, try number("--time", recipe.timeline.showcase, 0...(recipe.timeline.duration+1e-10)))
        guard let size = Int(values["--size"] ?? "768"), (16...4096).contains(size) else { throw Problem("Invalid --size") }
        camera.light = flags.contains("--light")
        camera.grid = !flags.contains("--no-grid")
        camera.path = flags.contains("--path")
        camera.yaw = Float(try number("--yaw",0,-3600...3600)) * .pi / 180
        camera.pitch = Float(try number("--pitch",Double(camera.pitch)*180 / .pi,-89...89)) * .pi / 180
        camera.zoom = Float(try number("--zoom",1,0.06...5))
        let image = try renderer.snapshot(package, effect: recipe, clock: time, camera: camera, width: size, height: size)
        try write(image, to: out)
        let result: [String: Any] = ["id": recipe.id, "size": size, "time": time, "out": out.path]
        print(String(decoding: try JSONSerialization.data(withJSONObject: result, options: .sortedKeys), as: UTF8.self))
    }

    static func main() {
        do { try run() }
        catch {
            let message = (try? JSONSerialization.data(withJSONObject: ["error": error.localizedDescription])) ?? Data()
            FileHandle.standardError.write(message + Data([10]))
            exit(2)
        }
    }
}
