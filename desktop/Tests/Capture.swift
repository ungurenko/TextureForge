import AppKit
import SwiftUI
import SceneKit
import Metal

@main
struct Capture {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let support = FileManager.default.temporaryDirectory.appendingPathComponent("TextureForgeCapture-" + UUID().uuidString)
        let suite = "TextureForgeTests-" + UUID().uuidString
        let preferences = UserDefaults(suiteName: suite)!
        let editor = Editor(supportDirectory: support, preferences: preferences)
        if let mode = ProcessInfo.processInfo.environment["TEXTUREFORGE_CAPTURE_BACKEND"] { editor.backend = mode }
        let env = ProcessInfo.processInfo.environment
        if let lang = env["TF_CAPTURE_LANGUAGE"].flatMap(AppLanguage.init(rawValue:)) { editor.language = lang }
        let compact = env["TF_CAPTURE_COMPACT"] == "1"
        let size = compact ? NSSize(width: 1050, height: 680) : NSSize(width: 1320, height: 820)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: MainWindow().environmentObject(editor))
        window.contentView = host
        window.setContentSize(size)
        window.orderFrontRegardless()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            let folder = URL(fileURLWithPath: CommandLine.arguments.last!, isDirectory: true)
            if ProcessInfo.processInfo.arguments.contains("--debug-scene") {
                let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TEXTUREFORGE_CAPTURE_ROOT"]!)
                let executable = root.appendingPathComponent("bin/textureforge")
                for name in ["bronze", "gold_engraving", "enchanted_steel", "silver"] {
                    guard let data = try? Data(contentsOf: root.appendingPathComponent("presets/\(name).json")),
                          let recipe = try? Recipe.decode(data),
                          let output = try? Editor.runCLI(recipe, executable: executable, temp: FileManager.default.temporaryDirectory, image: nil, size: 512, full: true) else { continue }
                    let stage = SceneStage()
                    stage.scene.background.contents = NSColor(hex: "#1B292D")
                    stage.apply(SurfaceRenderer.load(directory: output), channel: .material, exposure: 1, rig: 0)
                    let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
                    renderer.scene = stage.scene; renderer.pointOfView = stage.camera
                    let shot = renderer.snapshot(atTime: 0, with: CGSize(width: 700, height: 600), antialiasingMode: .none)
                    if let tiff = shot.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
                    }
                    try? FileManager.default.removeItem(at: output.deletingLastPathComponent())
                }
            } else {
                @MainActor func shot(_ name: String) async {
                    try? await Task.sleep(nanoseconds: 800_000_000)
                    host.layoutSubtreeIfNeeded()
                    host.displayIfNeeded()
                    guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { exit(3) }
                    host.cacheDisplay(in: host.bounds, to: bitmap)
                    let data = bitmap.representation(using: .png, properties: [:])!
                    try! data.write(to: folder.appendingPathComponent(name + ".png"))
                }
                for dark in [true, false] {
                    editor.dark = dark
                    await shot(dark ? "Desktop-dark" : "Desktop-light")
                }
                if env["TF_CAPTURE_HAIR"] == "1" {
                    editor.dark = true
                    guard editor.hairPresets.count == Recipe.cardPatterns.count else { exit(4) }
                    editor.enterHairStudio()
                    for item in editor.hairPresets {
                        editor.selectPreset(item)
                        while editor.busy { try? await Task.sleep(nanoseconds: 80_000_000) }
                        guard editor.maps.images["flow"] != nil, editor.maps.images["strand"] != nil else {
                            print(editor.statusText)
                            exit(4)
                        }
                        editor.hairPreview.backdrop = ["brows", "lashes"].contains(item.pattern) ? .skin : .grid
                        await shot("Hair-" + item.pattern)
                        if item.pattern == "locks" {
                            editor.addVariant()
                            editor.dark = false
                            editor.hairPreview.backdrop = .light
                            await shot("Hair-light")
                            editor.dark = true
                            editor.hairPreview.backdrop = .dark
                            editor.hairPreview.selectedMap = .flow
                            await shot("Hair-flow")
                            editor.hairPreview.selectedMap = .basecolor
                            editor.hairPreview.zoom = 2
                            editor.hairPreview.offset = CGSize(width: 50, height: -30)
                            editor.hairPreview.backdrop = .light
                            await shot("Hair-zoom")
                            editor.hairPreview.zoom = 1
                            editor.hairPreview.offset = .zero
                            editor.useGeneralEditor = true
                            editor.shape = .plane
                            await shot("Hair-3D")
                            editor.enterHairStudio()
                            editor.shape = .sphere
                        }
                    }
                    editor.compareVariant(editor.variants[0])
                    while editor.compare != nil && editor.compareMaps.images.isEmpty {
                        try? await Task.sleep(nanoseconds: 80_000_000)
                    }
                    guard editor.compare != nil else { exit(4) }
                    await shot("Hair-compare")
                    editor.closeComparison()
                }
                if env["TF_CAPTURE_MORE"] == "1" {
                    editor.dark = true
                    if let steel = editor.library.first(where: { $0.tags.contains("enchanted_steel") }) {
                        editor.selectPreset(steel)
                    }
                    editor.edit("shader") { $0.shader = "magic" }
                    while editor.busy { try? await Task.sleep(nanoseconds: 80_000_000) }
                    await shot("Unity")
                    editor.selectedSection = "Слои"
                    await shot("Layers")
                    editor.recipe.graph = [GraphNode(id: "noise", op: "perlin")]
                    editor.selectedSection = "Граф"
                    await shot("Graph")
                    editor.language = editor.language.resolved == .en ? .ru : .en
                    editor.selectedSection = "Материал"
                    await shot("Switched")
                }
            }
            preferences.removePersistentDomain(forName: suite)
            editor.shutdown()
            try? FileManager.default.removeItem(at: support)
            exit(0)
        }
        app.run()
    }
}
