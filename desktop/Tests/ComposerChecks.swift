import AppKit
import AVFoundation

extension Checks {
    @MainActor static func checkCombat(_ cli: URL, folder: URL) async throws {
        let combat = CombatSession()
        combat.executable = cli
        combat.load(combat.example)
        try require(combat.id == "storm_a2" && combat.tracks.count == 4 && !combat.dirty, "Load combat score")
        let source = combat.json
        combat.row = 1
        combat.update("duration", -1.0)
        let output = folder.appendingPathComponent("combat-copy.json")
        combat.perform("validate",save:output)
        try await wait { !combat.busy }
        try require(combat.problem != nil && !FileManager.default.fileExists(atPath:output.path), "Invalid combat save")
        combat.problem = nil
        combat.undo()
        try require(combat.json == source && !combat.dirty, "Combat undo")
        combat.update("power", 1.38)
        try require(combat.dirty, "Combat edit")
        combat.perform("validate",save:output)
        try await wait { !combat.busy }
        let copy = try Data(contentsOf:output)
        try require(copy == combat.json && copy != source && !combat.dirty, "Combat save")
        combat.load(output)
        try require(combat.json == copy && combat.problem == nil, "Combat reopen")
        for kind in CombatSession.cinematicKinds { combat.add(kind) }
        try require(combat.doc["version"] as? Int == 2 && combat.tracks.count == 11, "Promote existing scene to v2")
        try require(!combat.canAdd("tempo") && !combat.canAdd("shot"), "Duplicate clocks or shots")
        combat.remove()
        try require(combat.tracks.count == 10, "Remove track")
        combat.undo()
        let extended = folder.appendingPathComponent("extended.json")
        combat.perform("validate",save:extended)
        try await wait { !combat.busy }
        try require(combat.problem == nil && FileManager.default.fileExists(atPath:extended.path), "Add cinematic controls")
        combat.load(combat.impact)
        try require(combat.id == "impact_a3" && combat.tracks.count == 7, "Open cinematic example")
        combat.update("duration",1.5)
        try require(combat.selected["offset"] as? Double == -0.6, "Keep shot aligned")
        combat.row = 4
        combat.update("split",0.26)
        combat.update("form","shell")
        try require(combat.selected["offset"] as? Double == -0.26 &&
                    combat.selected["height"] as? Double == combat.selected["radius"] as? Double, "Split sync and shell clearance")
        let revised = folder.appendingPathComponent("impact.json")
        combat.perform("validate",save:revised)
        try await wait { !combat.busy }
        try require(combat.problem == nil && FileManager.default.fileExists(atPath:revised.path), "Save v2")
        let recipe = combat.json
        combat.load(revised)
        try require(combat.json == recipe && !combat.dirty, "Cinematic round trip")
        combat.load(combat.tempest)
        try require(combat.id == "tempest_a3" && combat.isScene, "Open v3")
        try require(!combat.canAdd("shot") && !combat.canAdd("sequence"), "Only one camera")
        combat.load(combat.example)
        let basic = combat.json
        for kind in CombatSession.sceneKinds { combat.add(kind) }
        try require(combat.tracks.count == 15 && combat.isScene, "Add all v3 controls")
        let scene = folder.appendingPathComponent("scene.json")
        combat.perform("validate",save:scene)
        try await wait { !combat.busy }
        try require(combat.problem == nil && FileManager.default.fileExists(atPath:scene.path),"Save all v3 controls: "+(combat.problem ?? ""))
        let complete=combat.json
        combat.load(scene)
        try require(combat.json == complete && combat.afterLabel == "1.0" && combat.beforeLabel == "0.9","v3 round trip")
        combat.row=combat.tracks.firstIndex(where:{$0["kind"] as? String == "choreograph"})!
        combat.update("duration",1.14)
        try require(combat.selected["offset"] as? Double == -0.57 && combat.isScene, "Keep MotionForge pivot")
        combat.undo()
        combat.row=combat.tracks.firstIndex(where:{$0["kind"] as? String == "audio"})!
        combat.changeStyle("mix")
        try require(combat.selected["clip"]==nil && combat.selected["sync"]==nil, "Change cue to bus")
        combat.undo()
        let linked=(combat.tracks.last!["include"] as! [String])[0]
        combat.row=combat.tracks.firstIndex(where:{$0["id"] as? String == linked})!
        combat.remove()
        try require(!combat.tracks.contains(where:{$0["kind"] as? String == "variant"}), "Remove dangling gate")
        combat.undo()
        try require(combat.json == complete && combat.json != basic, "Undo link removal")
        combat.load(combat.directionExample)
        try require(combat.id=="sunfall_a3" && combat.isDirected && combat.beforeLabel=="1.0" && combat.afterLabel=="1.1","Open v4")
        try require(!combat.canAdd("director") && !combat.canAdd("sequence") && !combat.canAdd("shot"),"One camera per take")
        combat.load(combat.example)
        for kind in CombatSession.directionKinds { combat.add(kind) }
        try require(combat.isDirected && combat.tracks.count==10,"Add all six direction controls")
        let directed=folder.appendingPathComponent("directed.json")
        combat.perform("validate",save:directed)
        try await wait { !combat.busy }
        try require(combat.problem==nil && FileManager.default.fileExists(atPath:directed.path),"Save v4 controls "+(combat.problem ?? ""))
        try require(combat.sourceURL==directed && !combat.dirty, "Save as keeps its new source")
        let unkeyed:CombatObject=["kind":"action"]
        try require(CombatSession.duration(unkeyed)==1 && CombatSession.offset(unkeyed) == -0.5,"Action defaults")
        let short=combat.directionTrack("director",hit:0.03,tail:1.75)
        let plans=short["plans"] as? [CombatObject] ?? []
        let times=plans.compactMap{ ($0["at"] as? NSNumber)?.doubleValue }
        try require(times.count==4 && times[1]<times[2],"Early contact creates ascending fields")
        let existing=combat.tracks.first { $0["kind"] as? String=="time" }!
        let used=existing["channel"] as? String ?? "caster"
        try require(!combat.availableClocks.contains(used) && combat.clockOptions(existing).contains(used),
                    "Preserve the current clock, hide occupied clocks")
        let post:CombatObject=["offset":0,"duration":0.2]
        try require(combat.clockOptions(post).contains(used),"A second non-overlapping clock is valid")
        let staged=combat.json
        combat.load(directed)
        try require(combat.json==staged && combat.isDirected && !combat.dirty,"v4 round trip")
        combat.row=combat.tracks.firstIndex(where:{$0["kind"] as? String == "layers"})!
        combat.update("hide",["track:actor"])
        combat.row=combat.tracks.firstIndex(where:{$0["kind"] as? String == "actor"})!
        combat.remove()
        try require(!combat.tracks.contains(where:{$0["kind"] as? String == "layers"}),"Remove an empty mute group")
        combat.undo()
        combat.undo()
        combat.add("contact")
        combat.changeStyle("reach")
        combat.update("guardHeight",1.24)
        try require(combat.selected["guardHeight"] as? Double==1.24 && combat.isDirected,"Keep v4 while tuning reach")
        combat.changeStyle("brace")
        try require(combat.selected["guardHeight"]==nil,"Release guard override")
        if let root = ProcessInfo.processInfo.environment["TF_COMBAT_TEST_GALLERY"] {
            combat.project = URL(fileURLWithPath:root)
            let gallery = combat.gallery
            try require(combat.initialAbility.lastPathComponent=="malgar_a3.json","Start on the ability with takes")
            try require(gallery.count >= 4,"Missing paired takes")
            var pairs = 0
            for file in gallery {
                combat.load(file)
                if combat.actor?["awakened"] as? Bool == false {
                    let album = combat.isDirected ? "gallery-1.1" : combat.isScene ? "gallery-1.0" : "gallery-0.9"
                    let stored = URL(fileURLWithPath:root).appendingPathComponent("work/combat/"+album+"/"+combat.id)
                    if let info = combat.readReport(stored), let form = info["awake"] as? Bool {
                        try require(combat.awakened == form && combat.take != nil, "Load single-form actors with either saved form flag")
                        try await wait { combat.picture != nil }
                    }
                }
                guard combat.reference != nil else { continue }
                if combat.isScene {
                    pairs+=1
                    if combat.isDirected {
                        try require(combat.beforeLabel=="1.0" && combat.afterLabel=="1.1","Direction reference labels")
                        if combat.id=="malgar_a3" {
                            try require(combat.extraTakes.count==2 && !combat.compositionLayers.isEmpty,"Alternate takes and legacy layers")
                            try await checkScreening(combat.screening())
                            var incompatible=combat.metrics
                            incompatible["targets"]=88
                            try require(!combat.comparable(incompatible),"Reject a different number of targets")
                            incompatible=combat.metrics
                            incompatible["hit_frame"]=combat.hitFrame+1
                            try require(!combat.comparable(incompatible),"Reject a different contact frame")
                            incompatible=combat.metrics
                            incompatible["outcomes"]=[["index":0,"events":["burning","feed"]]]
                            try require(!combat.sameOutcome(incompatible),"Blind playback requires the same result for every target")
                            combat.seek(combat.hitFrame-7)
                            combat.inspection = .split
                            combat.solo=true
                            combat.resetOptions()
                            combat.load(combat.extraTakes[1],keepingSetup:true)
                            try await wait { combat.picture != nil && combat.otherPicture != nil }
                            try require(combat.screening().clips.count==3,"Only bare performances in the blockout screening")
                            try require(combat.solo && combat.frame==combat.hitFrame-7 && combat.inspection == .split,
                                        "Preserve split, position and blockout")
                            combat.solo=false
                            combat.scenario="forge"
                            combat.resetOptions()
                            combat.load(combat.extraTakes[0],keepingSetup:true)
                            try require(combat.screening().clips.count==4 && combat.reference?.lastPathComponent=="forge",
                                        "Use the surviving target from the archived healing scenario")
                            try await wait { combat.picture != nil && combat.otherPicture != nil }
                            try require(combat.take != nil && combat.frame==combat.hitFrame-7 && combat.scenario=="forge",
                                        "Keep the battle and relative frame across takes")
                            combat.scenario="standard"
                            combat.speed=2
                            combat.resetOptions()
                            combat.seek(combat.hitFrame+3)
                            combat.load(file,keepingSetup:true)
                            try require(combat.take != nil && combat.speed==2 && combat.frame==combat.hitFrame+3,
                                        "Keep fast review across takes")
                            try require(combat.referenceSheet != nil && combat.screening().clips.count==4,
                                        "Match the archived recording at double speed")
                            try await checkProfiles(combat)
                            for alt in combat.extraTakes+[file] {
                                combat.load(alt)
                                try require(combat.sourceURL==alt && combat.take != nil && combat.referenceSheet != nil,"Match alternate take")
                                try await wait { combat.picture != nil }
                                combat.solo=true
                                combat.resetOptions()
                                try require(combat.take != nil && combat.referenceSheet != nil && combat.metrics["solo"] as? Bool==true,"Load blockout")
                                try await wait { combat.picture != nil }
                                combat.solo=false
                                combat.resetOptions()
                            }
                        }
                    } else { try require(combat.beforeLabel=="0.9" && combat.afterLabel=="1.0","Scene reference labels") }
                    try require(!combat.review.isEmpty, "Missing QA for the selected take")
                    for key in combat.scenarios.keys.sorted() {
                        combat.scenario=key
                        combat.resetOptions()
                        try require(combat.take != nil, "Load a project scenario")
                        if combat.isDirected && combat.id=="malgar_a3" {
                            let group=combat.screening()
                            try require(combat.reference?.lastPathComponent==key && combat.referenceSheet != nil &&
                                        group.clips.count==4 && group.clips.allSatisfy{$0.folder.lastPathComponent==key},
                                        "All four recordings must use the same scenario")
                            try require(group.clips.filter{$0.version=="1.0"}.count==1, "Exactly one matching archived scenario")
                        } else {
                            try require(combat.reference == nil, "Never substitute a standard take for a missing scenario")
                        }
                        try require(combat.metrics["scenario"] as? String == key && !(combat.review["outcomes"] as? [CombatObject] ?? []).isEmpty,
                                    "Report the actual alternative outcome")
                        if combat.scenarios[key]?["awakened"] as? Bool == true {
                            combat.awakened=false
                            combat.resetOptions()
                            try require(combat.scenario == "standard" && (combat.take == nil || combat.metrics["awake"] as? Bool == false), "Discard an incompatible awakened scenario")
                            combat.awakened=true
                        }
                    }
                    combat.scenario="standard"
                    combat.cut="short"
                    combat.resetOptions()
                    if combat.isDirected && combat.id=="malgar_a3" {
                        try require(combat.referenceSheet != nil && combat.hitFrame==67 && combat.screening().clips.count==4,
                                    "Compare four short performances with the same hit")
                    } else {
                        try require(combat.reference == nil && (combat.take == nil || combat.metrics["cut"] as? String == "short"), "No mismatched reference")
                    }
                    combat.cut="full"
                    combat.resetOptions()
                }
                try require(combat.take != nil && combat.referenceSheet != nil && combat.lastFrame > 0, "Pair old and new takes")
                try await wait { combat.picture != nil }
                let hit = combat.hitFrame
                combat.seek(hit+15)
                combat.inspection = .original
                try await wait { combat.picture != nil }
                try require(combat.frame == hit+15 && combat.lastFrame >= hit+15 && combat.problem == nil, "Match reference frame")
                combat.inspection = .split
                try await wait { combat.picture != nil && combat.otherPicture != nil }
                try require(combat.frame == hit+15 && combat.problem == nil, "Paired movie frame")
                combat.inspection = .current
                combat.seek(-9)
                try require(combat.frame == 0, "Lower limit")
                combat.seek(99999)
                try require(combat.frame == combat.lastFrame, "Upper limit")
                combat.update("power",0.9)
                try require(combat.picture == nil && combat.take == nil && combat.previous != nil, "No stale picture")
                combat.undo()
                try require(combat.take != nil && combat.previous == nil, "Undo should restore the matching take")
            }
            try require(pairs>=4,"Test all 0.9 and 1.0 reference pairs")
            for file in gallery where ["malgar_a3","nyxara_a3","soleya_a3","ferron_a3"].contains(file.deletingPathExtension().lastPathComponent) {
                let key=file.deletingPathExtension().lastPathComponent
                let base=URL(fileURLWithPath:root).appendingPathComponent("work/combat/gallery-0.9/"+key+"/recipe.json")
                combat.load(base)
                try require(combat.directionName.isEmpty && combat.take?.lastPathComponent==key,"Archive path is not a variant: "+key)
                try require(combat.beforeLabel=="0.8" && combat.afterLabel=="0.9" && combat.referenceSheet != nil,"Keep earlier references for "+key)
            }
        }
        print("PASS Combat Studio v1/v2/v3/v4 edit, undo, promotion, clock, fracture, sync and round trip")
    }

    @MainActor static func checkProfiles(_ combat:CombatSession) async throws {
        for (rate,cut,awake,mobile,steady) in [
            (3,"full",true,false,false), (1,"fast",true,false,false),
            (1,"full",true,true,false), (2,"full",true,true,false), (3,"full",true,true,false),
            (1,"full",false,false,false), (1,"full",false,true,false), (1,"full",true,false,true)
        ] {
            combat.speed=rate
            combat.cut=cut
            combat.awakened=awake
            combat.mobile=mobile
            combat.steady=steady
            combat.resetOptions()
            guard let ref=combat.reference, let info=combat.readReport(ref) else {
                throw CheckFailure(description:"Missing reference for " + (combat.take?.path ?? "missing take"))
            }
            let group=combat.screening()
            try require(combat.referenceSheet != nil && combat.matching(info) && group.clips.count==4 &&
                        group.clips.filter{$0.version=="1.0"}.count==1, "Match four recordings for " + ref.path)
            if rate==3 && !mobile {
                try require(group.hit==35 && group.frames==97, "Triple-speed timing")
                combat.seek(group.hit)
                combat.inspection = .split
                try await wait { combat.picture != nil && combat.otherPicture != nil }
                try await checkScreening(group)
            }
        }
        combat.mobile=true
        combat.resetOptions()
        try require(combat.reference == nil, "Do not replace an unavailable steady mobile reference")
    }

    @MainActor static func checkScreening(_ group:CombatScreening) async throws {
        try require(group.clips.count==4 && group.clips.filter{$0.version=="1.0"}.count==1 &&
                    Set(group.clips.map{$0.title}).count==4,"Four unique blind takes including 1.0")
        let movie=try await group.movie()
        let duration=try await movie.load(.duration)
        try require(duration==group.time(group.count),"Whole-frame duration after joining the four audio buffers")
        for type:AVMediaType in [.audio,.video] {
            guard let track=try await movie.loadTracks(withMediaType:type).first else {
                throw CheckFailure(description:"Incomplete screening tracks")
            }
            let clips=try await track.load(.segments).filter { !$0.isEmpty }
            var starts=[CMTime]()
            for (i,take) in group.clips.enumerated() {
                starts.append(group.time(i*group.frames))
                if type == .video && take.version=="1.0" { starts.append(group.time(i*group.frames+1)) }
            }
            try require(clips.count==starts.count,"Missing or extra segment in \(type.rawValue)")
            for (i,s) in clips.enumerated() {
                let start=starts[i]
                try require(abs((s.timeMapping.target.start-start).seconds)<0.00004,"Drift at edit \(i) / \(type)")
            }
        }
        func reader(_ asset:AVAsset) -> AVAssetImageGenerator {
            let r=AVAssetImageGenerator(asset:asset)
            r.maximumSize=CGSize(width:224,height:126)
            r.requestedTimeToleranceBefore = .zero
            r.requestedTimeToleranceAfter = .zero
            return r
        }
        func pixels(_ r:AVAssetImageGenerator,_ frame:Int) async throws -> [UInt8] {
            let target=group.time(frame)
            let result=try await r.image(at:target)
            try require(abs((target-result.actualTime).seconds)<0.001,"Off by one frame at \(frame)")
            var bytes=[UInt8](repeating:0,count:224*126*4)
            bytes.withUnsafeMutableBytes { raw in
                let c=CGContext(data:raw.baseAddress,width:224,height:126,bitsPerComponent:8,bytesPerRow:224*4,
                                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
                c.draw(result.image,in:CGRect(x:0,y:0,width:224,height:126))
            }
            return bytes
        }
        let joined=reader(movie)
        for (i,take) in group.clips.enumerated() {
            let original=reader(AVURLAsset(url:take.movie))
            for frame in [0,1,2,group.hit-1,group.hit,group.hit+4,group.frames-1] {
                let reference=frame==0 && take.version=="1.0" ? 1:frame
                let a=try await pixels(original,reference)
                let b=try await pixels(joined,i*group.frames+frame)
                let distance=zip(a,b).reduce(0){$0+abs(Int($1.0)-Int($1.1))}
                try require(distance<a.count*2,"Different image in joined movie at \(i), frame \(frame)")
            }
        }
        let film=ScreeningPlayer(group)
        film.muted=true
        defer {film.stop()}
        await film.prepare()
        try await wait {film.ready || film.failed}
        try require(film.ready && !film.revealed && !film.running,"Prepare local screening")
        let view=ScreeningSurface(frame:NSRect(x:0,y:0,width:512,height:288))
        view.wantsLayer=true
        try require(view.screen != nil,"Native video layer")
        view.screen?.player=film.player
        defer {view.screen?.player=nil}
        try await wait { film.still != nil && view.screen?.isReadyForDisplay == true }
        film.move(group.hit)
        for i in [3,0,2,1,2,0,3] { film.select(i) }
        try await wait { !film.seeking && film.still != nil }
        try require(group.index(film.player.currentTime())==group.frames*3+group.hit &&
                    film.frame==group.hit && film.selected==3 && !film.failed,"Rapid switches retain the actual hit")
        film.setSpeed(0.25)
        film.seek(group.frames-3,resume:true)
        try await wait {film.selected==1}
        film.toggle()
        try require(!film.running && film.speed==0.25 && film.frame<20,"Quarter speed through a cut")
        film.reveal(2)
        film.reveal(0)
        try await wait { !film.seeking }
        try require(film.selected==2 && film.picked==2 && film.revealed,"Reveal one choice only")
        film.setSpeed(1)
        film.seek(group.count-6,resume:true)
        try await wait { !film.seeking && !film.running }
        try require(film.position==group.count-1,"End screening on the final frame")
        film.toggle()
        try await wait { film.selected==0 && !film.seeking }
        film.stop()
        try require(film.player.currentItem==nil && film.still==nil && !film.running && !film.ready,"Release the local player")
        let other=ScreeningPlayer(group)
        other.reveal(nil)
        try require(other.revealed && other.picked==nil,"Allow no perceptible difference")
        print("PASS Four anonymous clips, 28 matched frames, sound, rapid seek, quarter speed, reveal, restart and close")
    }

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
