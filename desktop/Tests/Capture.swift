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
        let editor = Editor(supportDirectory: support)
        if let mode = ProcessInfo.processInfo.environment["TEXTUREFORGE_CAPTURE_BACKEND"] { editor.backend = mode }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: 820), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: MainWindow().environmentObject(editor))
        window.contentView = host
        window.setContentSize(NSSize(width: 1320, height: 820))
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
                for dark in [true, false] {
                    editor.dark = dark
                    try? await Task.sleep(nanoseconds: 800_000_000)
                    host.layoutSubtreeIfNeeded()
                    host.displayIfNeeded()
                    guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { exit(3) }
                    host.cacheDisplay(in: host.bounds, to: bitmap)
                    let data = bitmap.representation(using: .png, properties: [:])!
                    try! data.write(to: folder.appendingPathComponent(dark ? "Desktop-dark.png" : "Desktop-light.png"))
                }
            }
            editor.shutdown()
            try? FileManager.default.removeItem(at: support)
            exit(0)
        }
        app.run()
    }
}
