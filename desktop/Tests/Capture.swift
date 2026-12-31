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
        let size = compact ? NSSize(width: 1050, height: 680)
            : env["TF_CAPTURE_LAPTOP"] == "1" ? NSSize(width: 1280, height: 800) : NSSize(width: 1320, height: 820)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let combat = env["TF_CAPTURE_COMBAT"] == "1"
        let view:AnyView
        if combat && env["TF_CAPTURE_SCREENING_FRAME"] != nil {
            let model=CombatSession()
            model.setup(editor.composer.executable)
            let group=model.screening()
            guard group.clips.count>=2 else { exit(4) }
            view=AnyView(CombatScreeningView(group:group,russian:editor.language.resolved == .ru,palette:Palette(dark:true)))
        } else {
            view=combat ? AnyView(CombatWorkspace().environmentObject(editor)) : AnyView(MainWindow().environmentObject(editor))
        }
        let host = NSHostingView(rootView:view)
        window.contentView = host
        window.setContentSize(size)
        let materialStudio = env["TF_CAPTURE_STUDIO"] == "1"
        let materialLibrary = env["TF_CAPTURE_LIBRARY"] == "1"
        let composer = env["TF_CAPTURE_COMPOSER"] == "1"
        let effects = env["TF_CAPTURE_VFX"] == "1" || composer
        if materialStudio || materialLibrary || effects || combat {
            window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
            window.orderBack(nil)
        } else { window.orderFrontRegardless() }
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
                if combat {
                    await shot("Combat")
                    editor.dark = false
                    await shot("Combat-light")
                } else if composer {
                    editor.enterComposer()
                    let model = editor.composer
                    for example in model.examples {
                        model.replace(example)
                        model.seek(model.doc.cue("hit")+0.07)
                        await shot("Composer-" + example.id)
                    }
                    editor.dark = false
                    model.showScene = true
                    await shot("Composer-light")
                } else if effects {
                    guard let studio = editor.effects else { print("Missing effects"); exit(6) }
                    if env["TF_CAPTURE_FAST"] == nil { await shot("VFX-entry") }
                    editor.enterVFX()
                    @MainActor func ready() async {
                        let deadline = Date().addingTimeInterval(30)
                        while (studio.renderer == nil || studio.generating) && studio.renderError == nil && Date() < deadline {
                            try? await Task.sleep(nanoseconds: 50_000_000)
                        }
                        guard studio.package != nil, studio.renderer != nil, studio.renderError == nil else {
                            print(studio.renderError ?? "No effect"); exit(6)
                        }
                        studio.transport.pause()
                    }
                    await ready()
                    await shot("VFX-dark")
                    if env["TF_CAPTURE_FAST"] == nil {
                        editor.dark = false
                        studio.camera.light = true
                        studio.selectedTab = 1
                        studio.transport.seek(1.8)
                        await shot("VFX-light")
                        editor.dark = true
                        studio.camera.light = false
                        studio.camera.path = true
                        studio.transport.seek(2.84)
                        await shot("VFX-flight")
                        studio.camera.path = false
                        studio.selectedTab = 0
                        studio.select("fire_comet")
                        await ready()
                        await shot("VFX-fire")
                        studio.select("portal_gate")
                        await ready()
                        await shot("VFX-portal")
                    }
                }
                if materialStudio {
                    let studio = editor.studio
                    if let file = env["TF_CAPTURE_KIT"] {
                        editor.inStudio = true
                        studio.open(URL(fileURLWithPath: file))
                    } else {
                        await shot("Studio-entry")
                        editor.enterMaterialStudio()
                    }
                    @MainActor func ready() async {
                        while studio.busy { try? await Task.sleep(nanoseconds: 50_000_000) }
                        if let issue = studio.error ?? studio.renderIssue { print(issue); exit(5) }
                    }
                    await ready()
                    if let id = env["TF_CAPTURE_PART"] { studio.select(id) }
                    await shot("Studio")
                    if studio.project?.mesh.hasVertexColors == true {
                        studio.channel = "vertex"
                        await shot("Studio-vertex")
                        studio.channel = "material"
                    }
                    if let id = studio.project?.kit.variants.dropFirst().first?.id {
                        studio.compare(id)
                        await ready()
                        await shot("Studio-compare")
                        studio.compare("")
                        await ready()
                    }
                    editor.dark = false
                    studio.chooseTool(.paint)
                    await shot("Studio-brush")
                    editor.dark = true
                    studio.chooseTool(.decal)
                    await shot("Studio-stamp")
                    studio.chooseTool(.pick)
                    await shot("Studio-layers")
                    if let layer = studio.layers.first {
                        studio.selectLayer(layer.id)
                        studio.channel = "masks/" + layer.id
                        await shot("Studio-mask")
                    }
                    if env["TF_CAPTURE_KIT"] == nil {
                        studio.newProject()
                        await shot("Studio-empty")
                    }
                }
                if materialLibrary {
                    editor.toggleLibrary()
                    editor.libraryFocus = env["TF_CAPTURE_FOCUS"] ?? MaterialIndex.showcase[0]
                    for dark in [true, false] {
                        editor.dark = dark
                        await shot(dark ? "Library-dark" : "Library-light")
                    }
                    editor.toggleLibrary()
                }
                for dark in [true, false] where !materialStudio && !effects && !combat {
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
