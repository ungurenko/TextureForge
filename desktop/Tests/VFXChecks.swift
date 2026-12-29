import AppKit
import MetalKit
import SwiftUI

extension Checks {
    @MainActor static func checkVFXCanvas(_ editor: Editor, _ studio: VFXStudio) async throws {
        setenv("TF_CAPTURE_LIVE_METAL","1",1)
        defer { unsetenv("TF_CAPTURE_LIVE_METAL") }
        let window = NSWindow(contentRect: NSRect(x: -10000,y: -10000,width: 1280,height: 800),
                              styleMask: [.borderless],backing: .buffered,defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: MainWindow().environmentObject(editor))
        window.contentView = host
        window.setFrameOrigin(NSPoint(x:-10000,y:-10000))
        window.orderBack(nil)
        defer { studio.transport.pause(); window.orderOut(nil); window.close() }
        func surface(_ root: NSView) -> VFXMetalView? {
            if let metal = root as? VFXMetalView { return metal }
            for view in root.subviews { if let metal = surface(view) { return metal } }
            return nil
        }
        try await Task.sleep(nanoseconds: 300_000_000)
        host.layoutSubtreeIfNeeded()
        guard let view = surface(host) else { throw CheckFailure(description: "No MTKView in live workspace") }
        try require(view.bounds.width > 400 && view.bounds.height > 260, "Non-empty Metal viewport")
        let first = view.renderedFrames
        studio.transport.play()
        try await Task.sleep(nanoseconds: 650_000_000)
        studio.transport.pause()
        let count = view.renderedFrames-first
        if count == 0 { view.draw(view.bounds) }
        try require(view.renderedFrames>first && studio.renderError == nil, "Live Metal view did not submit any frames")
        print("PASS Live MTKView: \(count) timed frames in 650 ms, \(Int(view.drawableSize.width)) × \(Int(view.drawableSize.height))")
    }

    @MainActor static func checkVFX(_ folder: URL) async throws {
        let suite = "TextureForgeVFX-" + UUID().uuidString
        let preferences = UserDefaults(suiteName: suite)!
        let support = folder.appendingPathComponent("effects")
        let editor = Editor(supportDirectory: support, preferences: preferences)
        defer { editor.shutdown(); preferences.removePersistentDomain(forName: suite) }
        guard let studio = editor.effects else { throw CheckFailure(description: "No effects studio") }
        let base = editor.recipe
        editor.language = .ru
        editor.enterVFX()
        try await wait { !studio.generating && (studio.renderer != nil || studio.renderError != nil) }
        guard let pack = studio.package, let renderer = studio.renderer else {
            throw CheckFailure(description: studio.renderError ?? "No preview")
        }
        let original = studio.recipe
        let clock = studio.transport
        clock.pause()
        try require(editor.inVFX && studio.library.count == 50 && studio.selection == "ice_orb", "VFX entry")
        try require(studio.name == "Сердце ледника" && pack.recipe == original, "First recipe")
        try require(pack.field.width == 512 && pack.seeds.particles.count == 32 && pack.seeds.shards.count == 9, "Real Blood package")
        let data = [UInt8](pack.field.pixels.prefix(512))
        try require(stride(from: 0,to: 512,by: 4).contains { data[$0+3]==0 && data[$0]>0 }, "Non-premultiplied RGBA")
        for kind in VFXKind.allCases {
            studio.filter = kind
            try require(studio.entries.count == 5 && studio.entries.allSatisfy { $0.recipe.generator == kind }, "Category " + kind.rawValue)
        }
        studio.clearSearch()
        editor.language = .en
        try require(studio.name == "Glacier Heart" && studio.ui("Привязка") == "Attachment", "VFX English")
        for query in ["ice_orb", "ледника", "glacier", "сферы"] {
            studio.query = query
            try require(studio.entries.contains { $0.id == original.id }, "VFX bilingual search " + query)
        }
        studio.clearSearch()
        studio.toggleFavorite("ice_orb")
        studio.favoritesOnly = true
        try require(studio.entries.count == 1, "VFX favorites")
        studio.clearSearch()

        let frames = pack.timeline
        let boundary = frames.sample(0.212, timing: original.timeline)
        try require(boundary.stage == 1 && abs(boundary.progress - Float(0.002/0.48)) < 0.0001, "True phase at 212 ms")
        for (index,frame) in frames.frames.enumerated() {
            let time = frame.time
            let sample = frames.sample(time,timing: original.timeline)
            try require(abs(sample.size-frame.size)<0.00001 && abs(sample.energy-frame.energy)<0.00001, "Frame sampling \(index)")
            try require(frames.neighbor(time,forward: true) == frames.frames[min(index+1,frames.frames.count-1)].time, "Forward step")
            try require(frames.neighbor(time,forward: false) == frames.frames[max(index-1,0)].time, "Backward step")
        }
        clock.seek(original.timeline.duration)
        clock.step(frames, forward: false)
        try require(!clock.playing && clock.seconds == frames.frames[frames.frames.count-2].time, "Final partial step")
        clock.step(frames, forward: true)
        try require(clock.seconds == frames.frames.last?.time, "Terminal step")
        for stage in VFXStage.allCases {
            clock.select(stage)
            try require(clock.phase == stage && clock.timing.stage(at: clock.seconds) == stage, "Select phase")
            clock.togglePhaseLoop()
            clock.advance(clock.timing[stage]*3.5)
            try require(clock.phase == stage, "Loop phase \(stage.rawValue)")
            clock.togglePhaseLoop()
        }
        clock.looping = false
        clock.replay()
        clock.advance(10)
        try require(!clock.playing && clock.seconds == clock.timing.duration, "Pause at end")
        clock.looping = true
        clock.rate = 0.5
        clock.replay()
        clock.advance(0.58)
        try require(abs(clock.seconds-0.29) < 0.001 && clock.playing, "Playback speed")
        clock.pause()
        clock.rate = 1

        func sample(_ package: VFXPackage, _ time: Double, _ camera: VFXCamera, _ width: Int = 224) throws -> Data {
            let img = try renderer.snapshot(package,effect: package.recipe,clock: time,camera: camera,width: width,height: width)
            guard let raw = img.dataProvider?.data else { throw CheckFailure(description: "GPU readback") }
            return raw as Data
        }
        let camera = studio.camera
        let highlight = try sample(pack,1.34,camera)
        let next = try sample(pack,1.35,camera)
        let repeatFrame = try sample(pack,1.34,camera)
        try require(highlight != next && repeatFrame == highlight, "Time-dependent deterministic Metal render")
        for layer in VFXLayer.allCases {
            var isolate = camera
            isolate.layers.remove(layer)
            let altered = try sample(pack,1.34,isolate)
            try require(altered != highlight && studio.recipe == original, "Preview-only layer " + layer.rawValue)
        }
        var orbit = camera
        orbit.rotate(dx: 62,dy: 26)
        orbit.magnify(0.18)
        let rotated = try sample(pack,1.34,orbit)
        try require(rotated != highlight, "Orbit and zoom")
        orbit.fit(original)
        try require(orbit == camera, "Restore camera")
        // The tracking camera moves over a world-space grid. Compare the
        // endpoints with a fixed view of the entire flight path.
        var fixed = camera
        fixed.path = true
        let empty = try sample(pack,0,fixed)
        let end = try sample(pack,original.timeline.duration,fixed)
        try require(empty == end && empty != highlight, "Light and particles leave no terminal residue")

        try await checkVFXCanvas(editor,studio)
        for group in VFXKind.allCases {
            let item = studio.library.first { $0.generator == group }!
            studio.select(item.id)
            try await wait { !studio.generating }
            guard let packet = studio.package else { throw CheckFailure(description: "No effect: " + item.id) }
            let shown = try sample(packet,item.timeline.showcase,studio.camera)
            let gone = try sample(packet,item.timeline.duration,studio.camera)
            try require(packet.recipe.id == item.id && shown != gone, "Visible " + item.id)
        }
        studio.select("ice_orb")
        try await wait { !studio.generating }
        studio.edit("color") { $0.color = "#3A9DCC" }
        studio.edit("color") { $0.color = "#DA5933" }
        try require(studio.undoStack.count == 1 && !studio.generating, "Merge live color edits")
        studio.undo()
        try require(studio.recipe == original, "Undo")
        studio.redo()
        try require(studio.recipe.color == "#DA5933", "Redo")
        studio.edit("") { $0.seed = 2701; $0.quality = .cinematic }
        studio.edit("") { $0.seed = 7463; $0.quality = .mobile; $0.particles = 99; $0.shards = 16 }
        studio.edit("") { $0.timeline.hold = 0.77; $0.timeline.release = 0 }
        try await wait { !studio.generating }
        try require(studio.package?.recipe == studio.recipe && studio.package?.field.width == 64 &&
                    studio.package?.seeds.particles.count == 25 && studio.package?.seeds.shards.count == 4, "Live quality and stale job cancellation")
        clock.select(.hold)
        studio.comparing = true
        try require(studio.displayRecipe == original && studio.displayPackage?.recipe == original &&
                    abs(studio.displayTime(clock.seconds)-original.timeline.position(.hold,0.5))<0.0001, "Before comparison at matching phase")
        studio.comparing = false
        let edited = studio.recipe
        studio.select("aura_dawn")
        studio.select("ice_orb")
        try require(studio.recipe == edited, "Draft restored after switching")
        let project = folder.appendingPathComponent("Эффект.textureforge")
        try studio.writeProject(to: project)
        studio.edit("") { $0.opacity = 0.81 }
        studio.persistNow()
        let other = Editor(supportDirectory: support, preferences: preferences)
        defer { other.shutdown() }
        try require(other.effects?.recipe.opacity == 0.81 && other.effects?.favorites.contains("ice_orb") == true, "Persistent session")
        other.openURL(project)
        try require(other.inVFX && other.effects?.recipe == edited, "Native project open")
        let raw = folder.appendingPathComponent("VFX-recipe.json")
        try VFXEngine.write(edited,to: raw)
        editor.leaveEffects()
        editor.receiveDrop([raw])
        try require(editor.inVFX && studio.recipe == edited && studio.document.project == nil, "Recipe drop")
        let bad = folder.appendingPathComponent("VFX-bad.json")
        var object = try JSONSerialization.jsonObject(with: Data(contentsOf: raw)) as! [String: Any]
        object["newSetting"] = 1
        try JSONSerialization.data(withJSONObject: object).write(to: bad)
        editor.openURL(bad)
        try require(editor.error != nil && studio.recipe == edited, "No loss on unsupported recipe")
        editor.error = nil

        let export = folder.appendingPathComponent("Эффекты Unity")
        try FileManager.default.createDirectory(at: export, withIntermediateDirectories: true)
        studio.export(to: export)
        try await wait { !studio.exporting }
        guard let dest = studio.latestExport else { throw CheckFailure(description: studio.error ?? "Export did not finish") }
        let exported = try VFXPackage(dest)
        try require(exported.recipe == edited && exported.field.width == 64 && exported.seeds.shards.count == 4, "Unity output")
        studio.export(to: export)
        try await wait { !studio.exporting }
        try require(studio.latestExport != dest && FileManager.default.fileExists(atPath: dest.path), "Repeat export preserves previous directory")
        let kit = try VFXEngine.copyKit(from: studio.kit, into: export)
        try require(FileManager.default.fileExists(atPath: kit.appendingPathComponent("Editor/ForgeEffectImporter.cs").path), "Unity importer")
        do {
            _ = try VFXEngine.copyKit(from: studio.kit, into: export)
            throw CheckFailure(description: "Unity kit overwrite")
        } catch VFXIssue.output { }
        editor.toggleLibrary()
        try require(!editor.inVFX && editor.inLibrary && editor.recipe == base, "Return to materials")
        print("PASS VFX Studio: 50 recipes, 10 Metal scenes, RGBA, layers, phase loop, frame stepping, history, persistence, export and Unity kit")
    }
}
