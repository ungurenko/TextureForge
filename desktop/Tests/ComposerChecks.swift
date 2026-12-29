import AppKit

extension Checks {
    @MainActor static func checkComposer(_ folder: URL) throws {
        let suite = "TextureForgeComposer-" + UUID().uuidString
        let preferences = UserDefaults(suiteName:suite)!
        let support = folder.appendingPathComponent("composer")
        let editor = Editor(supportDirectory:support,preferences:preferences)
        defer { editor.shutdown(); preferences.removePersistentDomain(forName:suite) }
        let m = editor.composer
        editor.language = .en
        editor.enterComposer()
        try require(editor.inComposer && m.examples.count >= 3 && m.doc.id == "sky_chorus", "Composer entry")
        try require(m.ui("Сцена и события") == "Scene & events" && m.sourceLabel == "Source","Composer localization")
        let original = m.doc
        let cue = m.current.event, start = m.start
        m.moveCue(cue,to:m.doc.cue(cue)+0.01)
        try require(abs(m.start-start-0.01) < 1e-8,"Linked cue carries layer")
        m.undo()
        try require(m.doc == original,"Undo cue")
        m.undo(true)
        m.undo()
        m.edit { $0.attach(0,to:"") }
        try require(abs(m.start-start) < 1e-8,"Detach preserves absolute time")
        m.undo()
        m.moveLayer(0,by:2)
        try require(m.current.id == original.layers[0].id && m.row == 2,"Reorder tracks")
        m.undo()
        m.insert(0.502)
        m.changeKey("position") { $0.x = -1; $0.y = 1.5; $0.z = 2 }
        m.changeKey("position") { $0.x = -2 }
        try require(m.key.x == -2 && m.current.keys.count == original.layers[0].keys.count+1,"Key insertion")
        m.undo()
        try require(m.key.x == 0,"Coalesced drag undo")
        m.undo(true)
        m.eraseKey()
        try require(m.doc == original,"Key deletion")
        m.add(.tendril)
        m.add()
        try require(m.doc.layers.count == original.layers.count+2 && m.doc.valid(m.presets),"Duplicate layer")
        m.track { $0.enabled = false }
        let saved = m.doc, file = folder.appendingPathComponent("scene.json")
        try m.write(file)
        m.replace(original)
        editor.leaveEffects()
        editor.receiveDrop([file])
        try require(editor.inComposer && m.doc == saved && !m.dirty,"Open composition JSON")
        m.persist()
        let restored = Composer(root:editor.engineRoot,support:support,library:editor.effects!.library,language:.en)
        try require(restored.doc == saved && restored.file == file,"Restore session")
        var invalid = saved
        invalid.layers[0].keys[1].t = 0
        try require(!invalid.valid(m.presets),"Reject duplicate times")
        invalid = saved
        invalid.layers[0].event = "missing"
        try require(!invalid.valid(m.presets),"Reject orphaned event")
        let malformed = String(decoding:try JSONEncoder().encode(saved),as:UTF8.self).replacingOccurrences(of:"\"alpha\":",with:"\"future\":true,\"alpha\":")
        let read = try? Composition.read(Data(malformed.utf8),presets:m.presets)
        try require(read == nil,"Reject unknown nested properties")
        var frames = 0
        for scene in m.examples + [saved] {
            let out = try scene.export(executable:m.executable,parent:folder,ticket:JobTicket())
            let data = try Data(contentsOf:out.appendingPathComponent("composition.json"))
            let reread = try Composition.read(data,presets:m.presets)
            try require(reread == scene,"Exported recipe roundtrip")
            let manifest = try Data(contentsOf:out.appendingPathComponent("manifest.json"))
            struct Manifest: Decodable {
                struct Track: Decodable { let id: String, start: Double, frames: [[String:Double]] }
                let layers: [Track]
            }
            let baked = try JSONDecoder().decode(Manifest.self,from:manifest)
            let active = scene.layers.filter(\.enabled)
            try require(baked.layers.map(\.id) == active.map(\.id),"Only enabled tracks")
            for (layer,track) in zip(active,baked.layers) {
                try require(abs(track.start-scene.start(layer)) < 1e-9,"Resolved start")
                try require(track.frames.count == Int(floor(layer.duration*60+0.5))+1,"Bake sample count")
                for (i,sample) in track.frames.enumerated() {
                    let key = layer.frame(Double(i)/Double(track.frames.count-1))
                    let expected = ["x":key.x,"y":key.y,"z":key.z,"travel":key.travel,"scale":key.scale,"spin":key.spin,"alpha":key.alpha]
                    try require(expected.allSatisfy { abs($0.value-(sample[$0.key] ?? .nan)) < 1e-7 },"Desktop/Blood frame mismatch")
                    frames += 1
                }
                if layer.shape == .effect {
                    let pack = try VFXPackage(out.appendingPathComponent(layer.id))
                    try require(pack.recipe.seed == layer.seed && pack.recipe.lift == 0,"Nested effect kit")
                }
            }
        }
        editor.enterVFX()
        try require(!editor.inComposer && editor.inVFX,"Return to VFX Studio")
        editor.enterComposer()
        try require(editor.inVFX && editor.inComposer && m.doc == saved, "Reopen composition from VFX Studio")
        editor.toggleLibrary()
        try require(editor.inLibrary && !editor.inVFX && !editor.inComposer, "Library exits both effect modes")
        print("PASS Composer: events, keys, drag undo, recovery, nested kits and \(frames) frames compared to Blood")
    }
}
