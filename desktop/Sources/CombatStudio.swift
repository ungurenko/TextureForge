import AppKit
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

// Keep the full source object. Editing one track must preserve every other field.
typealias CombatObject = [String: Any]
private struct CombatIssue: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@MainActor final class CombatSession: ObservableObject {
    @Published var doc: CombatObject = [:]
    private(set) var sourceURL: URL?
    @Published var row = 0
    @Published var reviewVisible=false
    @Published var screeningGroup:CombatScreening?
    @Published var filter=""
    @Published var history = [CombatObject]()
    @Published var busy = false
    @Published var problem: String?
    @Published var take: URL? {
        didSet {
            frameTask?.cancel()
            decoder?.cancelAllCGImageGeneration()
            otherDecoder?.cancelAllCGImageGeneration()
            decoder = nil
            otherDecoder = nil
            picture = nil
            otherPicture = nil
            lastFrame = 0
            sheet = nil
            referenceSheet = nil
            metrics = [:]
            frames = []
            inspection = .current
            if let take {
                sheet = NSImage(contentsOf:take.appendingPathComponent("strip.jpg"))
                if let data = try? Data(contentsOf:take.appendingPathComponent("report.json")),
                   let report = try? JSONSerialization.jsonObject(with:data) as? CombatObject {
                    metrics = report
                    frames = report["frames"] as? [Int] ?? []
                    if let reference, let info = readReport(reference), info["frames"] as? [Int] == frames,
                       info["hit_frame"] as? Int == report["hit_frame"] as? Int {
                        referenceSheet = NSImage(contentsOf:reference.appendingPathComponent("strip.jpg"))
                    }
                    frame = report["hit_frame"] as? Int ?? 0
                    openMovie()
                }
            }
        }
    }
    @Published var frame = 0
    @Published var lastFrame = 0
    @Published var picture: NSImage?
    @Published var otherPicture: NSImage?
    private var frameTask: Task<Void,Never>?
    private var decoder: AVAssetImageGenerator?
    private var otherDecoder: AVAssetImageGenerator?
    private var fps: Int32 = 60
    var hitFrame: Int { metrics["hit_frame"] as? Int ?? 0 }
    var focus: Int { frames.firstIndex(of:frame) ?? -1 }
    var sheet: NSImage?
    var referenceSheet: NSImage?
    @Published var divider: CGFloat = 0.5
    enum Inspection { case original, split, current }
    var showingReference: Bool { inspection == .original }
    @Published var inspection: Inspection = .current {
        didSet { if oldValue != inspection && !frames.isEmpty { openMovie() } }
    }
    var metrics: CombatObject = [:]
    var baseline: URL?
    private var referenceInfo: CombatObject = [:]
    private var previousInfo: CombatObject = [:]
    private var referenceAwake: Bool { referenceInfo["awake"] as? Bool ?? true }
    private var pendingPosition: (relative:Int,view:Inspection)?
    private var oneForm: Bool { actor?["awakened"] as? Bool == false }
    func comparable(_ info: CombatObject) -> Bool {
        guard let hit = info["hit_frame"] as? Int, let targets = info["targets"] as? Int,
              let form = info["awake"] as? Bool, info["ability"] as? String == id,
              info["speed"] as? Int == speed, oneForm || form == awakened,
              (info["mobile"] as? Bool ?? false) == mobile,
              (info["scenario"] as? String ?? "standard") == scenario,
              (info["steady"] as? Bool ?? false) == steady,
              (info["cut"] as? String ?? "full") == playbackCut else { return false }
        return take == nil || (metrics["hit_frame"] as? Int == hit && metrics["targets"] as? Int == targets)
    }
    var reference: URL? {
        guard isDirected || (speed == 1 && cut == "full" && !mobile && !solo),
              (doc["version"] as? Int ?? 1) >= 2, comparable(referenceInfo) else { return nil }
        return baseline
    }
    var recent: URL? { comparable(previousInfo) ? previous : nil }
    var comparison: URL? { reference ?? recent }
    func rememberPosition() {
        guard take != nil, lastFrame > 0 else { return }
        pendingPosition = ((frame-hitFrame) * (metrics["speed"] as? Int ?? 1),inspection)
    }
    private func resumePosition() {
        guard let state=pendingPosition, take != nil, lastFrame > 0 else { return }
        pendingPosition=nil
        seek(hitFrame + Int((Double(state.relative)/Double(speed)).rounded()))
        if referenceSheet != nil { inspection=state.view }
    }
    func readReport(_ file: URL) -> CombatObject? {
        guard let data = try? Data(contentsOf:file.appendingPathComponent("report.json")) else { return nil }
        return try? JSONSerialization.jsonObject(with:data) as? CombatObject
    }
    var frames = [Int]()
    private func openMovie() {
        frameTask?.cancel()
        decoder?.cancelAllCGImageGeneration()
        otherDecoder?.cancelAllCGImageGeneration()
        decoder = nil
        otherDecoder = nil
        picture = nil
        otherPicture = nil
        guard let folder = showingReference ? reference : take, let source = openReader(folder) else { return }
        fps = source.fps
        lastFrame = source.end
        decoder = source.reader
        if inspection == .split, let reference, let original = openReader(reference), original.fps == fps {
            lastFrame = min(lastFrame,original.end)
            otherDecoder = original.reader
        }
        seek(frame)
    }
    private func openReader(_ folder: URL) -> (reader:AVAssetImageGenerator,fps:Int32,end:Int)? {
        guard let line = try? String(contentsOf:folder.appendingPathComponent("capture.tsv"),encoding:.utf8)
        else { return nil }
        let fields = line.split(whereSeparator:{ $0.isWhitespace }).compactMap { Int($0) }
        guard fields.count == 6, (1...240).contains(fields[2]), (1...72000).contains(fields[3]) else { return nil }
        let movie = AVURLAsset(url:folder.appendingPathComponent("movie.mp4"))
        let reader = AVAssetImageGenerator(asset:movie)
        reader.requestedTimeToleranceBefore = .zero
        reader.requestedTimeToleranceAfter = .zero
        return (reader,Int32(fields[2]),fields[3]-1)
    }
    func seek(_ index: Int) {
        frame = min(max(index,0),lastFrame)
        guard let decoder else { return }
        frameTask?.cancel()
        decoder.cancelAllCGImageGeneration()
        let other = otherDecoder
        other?.cancelAllCGImageGeneration()
        let time = CMTime(value:Int64(frame),timescale:fps)
        frameTask = Task { [weak self] in
            do {
                guard !Task.isCancelled else { return }
                let result = try await decoder.image(at:time)
                guard !Task.isCancelled else { return }
                let original = try await other?.image(at:time)
                guard !Task.isCancelled else { return }
                self?.otherPicture = original.map { NSImage(cgImage:$0.image,size:.zero) }
                self?.picture = NSImage(cgImage:result.image,size:.zero)
            } catch {
                if !Task.isCancelled { self?.problem = error.localizedDescription }
            }
        }
    }
    @Published var previous: URL? {
        didSet { previousInfo = previous.flatMap { readReport($0) } ?? [:] }
    }
    @Published var project: URL?
    @Published var speed = 1
    @Published var mobile = false
    @Published var cut = "full"
    @Published var solo = false
    @Published var steady = false
    @Published var awakened = true
    @Published var scenario = "standard"
    var scenarios = [String:CombatObject]()
    var catalog: CombatObject = [:]
    @Published var saved: Data?
    var executable = URL(fileURLWithPath: "/")
    var tracks: [CombatObject] { doc["tracks"] as? [CombatObject] ?? [] }
    var selected: CombatObject { tracks.indices.contains(row) ? tracks[row] : [:] }
    var events: [String:Double] { doc["events"] as? [String:Double] ?? [:] }
    var id: String { doc["id"] as? String ?? "" }
    var json: Data? { try? JSONSerialization.data(withJSONObject:doc, options:[.prettyPrinted,.sortedKeys]) }
    var dirty: Bool { saved != json && !doc.isEmpty }
    var gallery: [URL] {
        guard let directory = project?.appendingPathComponent("ArtSource/VFX/Combat"),
              let items = try? FileManager.default.contentsOfDirectory(at:directory, includingPropertiesForKeys:nil)
        else { return [] }
        return items.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
    var initialAbility:URL {
        let files=gallery
        if let root=project?.appendingPathComponent("ArtSource/VFX/CombatAlternatives"),
           let first=files.first(where:{file in
               let dir=root.appendingPathComponent(file.deletingPathExtension().lastPathComponent)
               return (try? FileManager.default.contentsOfDirectory(atPath:dir.path).contains { $0.hasSuffix(".json") }) == true
           }) {return first}
        return files.first ?? impact
    }
    var example: URL { executable.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("combat/storm.json") }

    var impact: URL { example.deletingLastPathComponent().appendingPathComponent("impact.json") }
    static let cinematicKinds = ["shot","tempo","distort","shatter","crater","vortex","fan"]
    var order: [Int] {
        let list = tracks
        let ranked=Self.directionKinds+Self.sceneKinds+Self.cinematicKinds
        func priority(_ n: Int) -> Int { ranked.firstIndex(of:list[n]["kind"] as? String ?? "") ?? 40 }
        return list.indices.sorted { priority($0) < priority($1) }
    }
    static func duration(_ track: CombatObject) -> Double {
        let kind = track["kind"] as? String
        let defaults=["director":1.0,"action":1.0,"tempo":0.24,"shatter":0.9,"choreograph":1.08,"contact":0.5,"force":0.9,
                      "surface":0.95,"sequence":1.2,"stylize":0.35,"audio":0.2]
        return (track["duration"] as? NSNumber)?.doubleValue ?? defaults[kind ?? ""] ?? 0.4
    }
    static func offset(_ track: CombatObject) -> Double {
        let kind = track["kind"] as? String
        if let n=track["offset"] as? NSNumber { return n.doubleValue }
        if kind == "director" || kind == "action" { return -0.5 }
        if kind == "choreograph" { return -0.54 }
        if kind == "sequence" { return -0.6 }
        return ["tempo","shatter","contact","force","surface","stylize","audio","variant"].contains(kind ?? "") ? 0 : -0.4
    }
    func title(_ item: URL) -> String {
        let key = item.deletingPathExtension().lastPathComponent
        guard let data = try? Data(contentsOf:item),
              let record = try? JSONSerialization.jsonObject(with:data) as? CombatObject,
              let name = record["name"] as? String else { return key }
        return name + "  ·  " + key
    }

    func setup(_ cli: URL) {
        guard doc.isEmpty else { return }
        executable = cli
        let config = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("AI/game-assets-mcp/project.path")
        let path = ProcessInfo.processInfo.environment["TF_COMBAT_PROJECT"] ?? (try? String(contentsOf:config,encoding:.utf8))
        if let path, path.hasPrefix("/") {
            project = URL(fileURLWithPath:path.trimmingCharacters(in:.whitespacesAndNewlines))
        }
        load(initialAbility)
        #if CAPTURE
        let env = ProcessInfo.processInfo.environment
        if let key = env["TF_CAPTURE_ABILITY"], let url = gallery.first(where:{ $0.deletingPathExtension().lastPathComponent == key }) {
            load(url)
        }
        if let key=env["TF_CAPTURE_TAKE"], let url=extraTakes.first(where:{ $0.deletingPathExtension().lastPathComponent==key }) {
            load(url, keepingSetup:true)
        }
        if env["TF_CAPTURE_CLEAN"] == "1" { solo=true; resetOptions() }
        if let key=env["TF_CAPTURE_SCENARIO"],scenarios[key] != nil { scenario=key; resetOptions() }
        if let kind = env["TF_CAPTURE_TRACK"], let index = tracks.firstIndex(where:{ $0["kind"] as? String == kind }) { row = index }
        if let n = env["TF_CAPTURE_FRAME"].flatMap(Int.init), frames.indices.contains(n) { seek(frames[n]) }
        if let n = env["TF_CAPTURE_NUMBER"].flatMap(Int.init) { seek(n) }
        if env["TF_CAPTURE_REFERENCE"] == "1", referenceSheet != nil { inspection = .original }
        if env["TF_CAPTURE_SPLIT"] == "1", referenceSheet != nil { inspection = .split }
        #endif
    }

    func load(_ file: URL, keepingSetup: Bool = false) {
        do {
            try Self.run(executable, ["validate","--recipe",file.path])
            guard let source = try JSONSerialization.jsonObject(with: Data(contentsOf:file)) as? CombatObject else { return }
            let keep = keepingSetup && isDirected && source["id"] as? String == id && source["version"] as? Int == 4
            let key = selected["id"] as? String
            if keep { rememberPosition() } else { pendingPosition=nil }
            sourceURL = file
            doc = source
            if !keep { filter = "" }
            row = (keep ? tracks.firstIndex { $0["id"] as? String == key } : nil) ?? order.first ?? 0
            saved = json
            history.removeAll()
            previous = nil
            take = nil
            if !keep {
                mobile = false
                speed = 1
                cut = "full"
                solo = false
                steady = false
                awakened = true
                scenario = "standard"
            }
            scenarios = [:]
            if isScene, let file = project?.appendingPathComponent("Tools/ForgeProject/combat-scenarios.json"),
               let bytes = try? Data(contentsOf:file),
               let content = try? JSONSerialization.jsonObject(with:bytes) as? [String:[String:CombatObject]] {
                scenarios = content[id] ?? [:]
            }
            if scenarios[scenario] == nil { scenario = "standard" }
            catalog = [:]
            if let file = project?.appendingPathComponent("Tools/ForgeProject/combat-catalog.json"),
               let bytes = try? Data(contentsOf:file),
               let content = try? JSONSerialization.jsonObject(with:bytes) as? CombatObject { catalog = content }
            refreshReference()
            // A single-form actor has no form switch. Earlier adapters recorded
            // the same rig with either request flag. Honor its stored take.
            if actor?["awakened"] as? Bool == false {
                let info = galleryTake.flatMap { readReport($0) }
                awakened = (info?["awake"] as? Bool) ?? (baseline != nil && referenceAwake)
            }
            restoreMatchingTake()
        } catch { problem = error.localizedDescription }
    }

    // Both sides use the same path for playback settings. The original
    // release galleries stay immutable when we capture more profiles later.
    private var profilePath: String {
        guard isDirected else { return "" }
        var path = ""
        if speed > 1 { path += "x" + String(speed) + "/" }
        else if playbackCut != "full" { path += playbackCut + "/" }
        if !awakened && !oneForm { path += "base/" }
        if mobile { path += "mobile/" }
        if steady { path += "steady/" }
        return path
    }

    func refreshReference() {
        baseline = nil
        referenceInfo = [:]
        guard let work = project?.appendingPathComponent("work/combat") else { return }
        // Compare like-for-like battles. A lethal hit is not a suitable
        // reference for the same attack on a surviving opponent.
        let album = isDirected ? "gallery-1.0/" : isScene ? "gallery-0.9/" : "gallery/"
        let path = scenario == "standard" ? id : "variants/"+id+"/"+scenario
        let directory = profilePath.isEmpty ? album : "references/" + beforeLabel + "/" + profilePath
        let old = work.appendingPathComponent(directory+path)
        guard let info = readReport(old), info["ability"] as? String == id,
              (info["scenario"] as? String ?? "standard") == scenario,
              (info["solo"] as? Bool ?? false) == false,
              (info["engine"] as? String ?? "0.8.0").hasPrefix(beforeLabel+"."),
              info["speed"] as? Int == speed, info["mobile"] as? Bool == mobile,
              (info["cut"] as? String ?? "full") == playbackCut,
              (info["steady"] as? Bool ?? false) == steady,
              info["awake"] is Bool,
              FileManager.default.fileExists(atPath:old.appendingPathComponent("movie.mp4").path) else { return }
        referenceInfo = info
        baseline = old
    }

    private var galleryTake: URL? { galleryFolder(directionName) }
    func galleryFolder(_ name:String) -> URL? {
        let album = isDirected ? "gallery-1.1/" : isScene ? "gallery-1.0/" : "gallery-0.9/"
        let base = name.isEmpty ? id : "alternatives/"+id+"/"+name
        let folder = scenario == "standard" ? base : "variants/"+base+"/"+scenario
        let prefix = profilePath + (isDirected && solo ? "blockout/" : "")
        return project?.appendingPathComponent("work/combat/"+album+prefix+folder)
    }

    func restoreMatchingTake() {
        guard take == nil else { return }
        for folder in [previous,galleryTake,baseline].compactMap({$0}) {
            guard let info = readReport(folder), matching(info),
                  let content = try? Data(contentsOf:folder.appendingPathComponent("recipe.json")),
                  let snapshot = try? JSONSerialization.jsonObject(with:content) as? NSDictionary,
                  snapshot.isEqual(doc as NSDictionary),
                  FileManager.default.fileExists(atPath:folder.appendingPathComponent("movie.mp4").path) else { continue }
            if previous == folder { previous = nil }
            take = folder
            resumePosition()
            return
        }
    }

    func invalidate() {
        if let take { previous = take }
        take = nil
    }
    func replaceTracks(_ list: [CombatObject]) {
        history = Array((history + [doc]).suffix(60))
        if isDirected || list.contains(where: { track in
            Self.directionKinds.contains(track["kind"] as? String ?? "") || track["condition"] as? String == "ignited" ||
                ["temper","spatter","basalt"].contains(track["style"] as? String ?? "") ||
                track["guardHeight"] != nil || track["clock"] != nil || track["playback"] != nil
        }) {
            doc["version"] = 4
        } else if list.contains(where: { Self.sceneKinds.contains($0["kind"] as? String ?? "") }) {
            doc["version"] = 3
        } else if (doc["version"] as? Int ?? 1) < 2 && list.contains(where: { Self.cinematicKinds.contains($0["kind"] as? String ?? "") }) {
            doc["version"] = 2
        }
        refreshReference()
        doc["tracks"] = list
        invalidate()
    }
    func update(_ field: String, _ value: Any) {
        var list = tracks
        guard list.indices.contains(row) else { return }
        var track = list[row]
        track[field] = value
        if field == "framing" && value as? String == "portrait" {
            if !["eyes","origin","blade","cast"].contains(track["from"] as? String ?? "")
                && !(track["from"] as? String ?? "").hasPrefix("bone:") { track["from"]="eyes" }
            track["scope"]="single"
            track.removeValue(forKey:"arrival")
        }
        if field == "scope" && value as? String != "each" { track.removeValue(forKey:"arrival") }
        if field == "condition", let mode = value as? String {
            let possible = eligible(for:mode,key:track["id"] as? String ?? "")
            let kept = (track["include"] as? [String] ?? []).filter { possible.contains($0) }
            track["include"] = kept.isEmpty ? Array(possible.prefix(1)) : kept
        }
        let kind = track["kind"] as? String
        if kind == "shatter" && track["form"] as? String == "shell" {
            track["height"] = max(track["height"] as? Double ?? 0, track["radius"] as? Double ?? 1.35)
        }
        if let lock = track["sync"] as? String, let instant = events[lock],
           let event = events[track["event"] as? String ?? "hit"],
           ["event","duration","peak","split","pivot"].contains(field) {
            let ratio = kind == "shatter" ? (track["split"] as? Double ?? 0) : (track["peak"] as? Double ?? 0.55)
            let moment = (kind == "choreograph" || kind == "action") ? (track["pivot"] as? Double ?? 0.5) : ratio
            let peak = ["sound","tempo","audio"].contains(kind ?? "") ? 0 : moment * Self.duration(track)
            track["offset"] = ((instant - event - peak)*1e7).rounded()/1e7
        }
        list[row] = track
        replaceTracks(list)
    }
    func canAdd(_ kind: String) -> Bool {
        guard !doc.isEmpty, tracks.count < 64, let hit = events["hit"], let end = doc["duration"] as? Double,
              end-hit >= (kind == "shatter" ? 0.15 : 0.015) else { return false }
        let count = tracks.filter { $0["kind"] as? String == kind }.count
        if kind == "time" && (availableClocks.isEmpty || hit < 0.015) { return false }
        if kind == "director" && hit < 0.015 { return false }
        if kind == "shot" || kind == "sequence" || kind == "director" {
            return !tracks.contains { ["shot","sequence","director"].contains($0["kind"] as? String ?? "") }
        }
        if kind == "tempo" { return count == 0 }
        if kind == "variant" { return !eligible(for:"awakened",key:"").isEmpty }
        if kind == "choreograph" && min(hit,end-hit) < 0.2 { return false }
        let limits = ["action":10,"actor":4,"layers":12,"world":3,"time":12,"choreograph":3,"secondary":8,"force":8,"surface":8,"atmosphere":4,"environment":12]
        if let limit=limits[kind] { return count < limit }
        return kind != "shatter" || count < 3
    }
    func add(_ kind: String) {
        guard (Self.cinematicKinds + Self.sceneKinds + Self.directionKinds).contains(kind), canAdd(kind), let hit = events["hit"],
              let end = doc["duration"] as? Double else { return }
        let tail = end-hit
        var key = kind, n = 2
        while tracks.contains(where:{ $0["id"] as? String == key }) { key = kind + "_" + String(n); n += 1 }
        var item: CombatObject = ["id":key,"kind":kind,"from":"floor","offset":0,"duration":min(tail,0.86),"color":"#FFC072"]
        if Self.directionKinds.contains(kind) {
            item = ["id":key,"kind":kind]
            item.merge(directionTrack(kind,hit:hit,tail:tail)) { _,v in v }
        } else if Self.sceneKinds.contains(kind) {
            let extra = sceneTrack(kind,id:key,hit:hit,tail:tail)
            if kind == "variant" { item = extra } else { item.merge(extra) { _,v in v } }
        } else {
        switch kind {
        case "shot":
            let lead = min(hit,0.44), duration = lead+min(tail,0.86)
            item.merge(["from":"center","height":1,"offset":-lead,"duration":duration,"peak":lead/duration,
                        "sync":"hit","orbit":12,"pitch":-3,"push":0.48,"look":0.32,"kick":0.12,"color":"#73B8FD"]) { _,v in v }
        case "tempo":
            item["duration"] = min(tail,0.26)
            item["freeze"] = min(tail*0.4,0.06)
            item["color"] = "#60DACE"
        case "distort":
            item["height"] = 0.62
            item["radius"] = 2.8
            item["duration"] = min(tail,0.52)
            item["color"] = "#8FCDEF"
        case "shatter":
            item["sync"] = "hit"
            item["color"] = "#FF7233"
        case "fan":
            item["from"] = "feet"; item["to"] = "view"; item["scope"] = "each"
            item["radius"] = 1.32
        case "vortex":
            item["radius"] = 2.4; item["height"] = 1.8; item["width"] = 0.18
            item["color"] = "#8650FF"
        default:
            item["radius"] = 1.6; item["height"] = 0.04; item["color"] = "#FF5D17"
        }
        }
        // Swift integer literals in new keys should behave exactly like
        // NSNumber values parsed from disk, including nested XYZ arrays.
        guard let raw=try? JSONSerialization.data(withJSONObject:item),
              let normalized=try? JSONSerialization.jsonObject(with:raw) as? CombatObject else { return }
        replaceTracks(tracks + [normalized])
        row = tracks.count-1
    }
    func remove() {
        var list = tracks
        guard list.count > 1, list.indices.contains(row) else { return }
        let key = list.remove(at:row)["id"] as? String
        list = list.compactMap { track in
            let layers = track["kind"] as? String == "layers"
            let field = layers ? "hide":"include"
            guard let key, var links = track[field] as? [String] else { return track }
            links.removeAll { $0 == (layers ? "track:"+key:key) }
            if links.isEmpty { return nil }
            var clean = track
            clean[field] = links
            return clean
        }
        guard !list.isEmpty else { return }
        replaceTracks(list)
        row = min(row,list.count-1)
    }
    func undo() {
        if let last = history.popLast() {
            doc = last
            refreshReference()
            row = min(row,max(0,tracks.count-1))
            invalidate()
            restoreMatchingTake()
        }
    }

    nonisolated static func run(_ cli: URL, _ args: [String]) throws {
        let process = Process(), pipe = Pipe()
        process.executableURL = cli
        process.arguments = ["combat"] + args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
        process.environment = env
        process.standardOutput = FileHandle.nullDevice
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            let error = try? JSONSerialization.jsonObject(with:data) as? CombatObject
            throw CombatIssue(message: error?["error"] as? String ?? String(decoding:data.suffix(600),as:UTF8.self))
        }
    }

    func perform(_ action: String, save: URL? = nil) {
        guard let data = json, !busy else { return }
        let cli = executable, game = project
        let out = FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("TextureForge/Combat/"+UUID().uuidString)
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".json")
        var args = [action, "--recipe", input.path]
        if (action == "compare" || action == "recent"), let before = action == "recent" ? recent : comparison, let take {
            args = ["compare","--left",before.path,"--right",take.path,"--out",out.path]
            if let game { args += ["--project",game.path] }
        } else if action == "compare" || action == "recent" { return
        } else if action == "preview", let game {
            args += ["--project",game.path,"--speed",String(speed),"--out",out.path]
            if mobile { args.append("--mobile") }
            args += ["--cut",playbackCut,"--scenario",scenario]
            if !awakened { args.append("--base") }
            if solo { args.append("--solo") }
            if steady { args.append("--steady") }
        } else if action == "export", let save {
            args += ["--out",save.path]
        }
        if let game, actor != nil, action == "validate" || action == "export" {
            args += ["--project",game.path]
        }
        let command = args
        busy = true
        Task {
            defer { busy = false }
            do {
                try await Task.detached {
                    try data.write(to:input,options:.withoutOverwriting)
                    defer { try? FileManager.default.removeItem(at:input) }
                    try Self.run(cli,command)
                }.value
                if action == "preview" {
                    rememberPosition()
                    invalidate()
                    take = out
                    resumePosition()
                } else if action == "compare" || action == "recent" {
                    NSWorkspace.shared.open(out.appendingPathComponent("comparison.mp4"))
                } else if action == "validate", let save {
                    try data.write(to:save,options:.atomic)
                    sourceURL = save
                    saved = data
                } else if let save {
                    NSWorkspace.shared.activateFileViewerSelecting([save])
                }
            } catch { problem = error.localizedDescription }
        }
    }
}

struct CombatWorkspace: View {
    @EnvironmentObject private var editor: Editor
    @StateObject private var model = CombatSession()

    private var p: Palette { Palette(dark: editor.dark) }
    private func tr(_ ru: String, _ en: String) -> String { editor.language.resolved == .ru ? ru : en }
    private var name: String { model.doc["name"] as? String ?? "Combat Studio" }
    private var length: Double { model.doc["duration"] as? Double ?? 1 }
    private var hit: Double { model.events["hit"] ?? 0 }
    private var selected: CombatObject { model.selected }

    private func replace(_ url: URL, project: Bool = false) {
        if model.dirty {
            let alert = NSAlert()
            alert.messageText = tr("Открыть без сохранения изменений?", "Discard unsaved edits?")
            alert.addButton(withTitle:tr("Отмена","Cancel"))
            alert.addButton(withTitle:tr("Открыть","Open"))
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        if project {
            let alert = NSAlert()
            alert.messageText = tr("Доверять этому проекту Unity?", "Trust this Unity project?")
            alert.informativeText = tr("Для записи будет запущен скрипт проекта.", "Recording runs the project's local script.") + "\n" + url.path + "/Tools/ForgeProject/combat-preview.sh"
            alert.addButton(withTitle:tr("Отмена","Cancel"))
            alert.addButton(withTitle:tr("Подключить","Connect"))
            guard alert.runModal() == .alertSecondButtonReturn else { return }
            model.project = url
            model.load(model.initialAbility)
        } else {
            model.load(url, keepingSetup:true)
        }
    }

    private func open(_ project: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = project
        panel.canChooseFiles = !project
        if !project { panel.allowedContentTypes = [.json] }
        if panel.runModal() == .OK, let url = panel.url { replace(url,project:project) }
    }
    private func save(_ export: Bool) {
        let panel = NSSavePanel()
        let stem = model.sourceURL?.deletingPathExtension().lastPathComponent ?? model.id
        panel.nameFieldStringValue = stem + (export ? "-unity" : ".json")
        if !export { panel.allowedContentTypes = [.json] }
        if panel.runModal() == .OK, let url = panel.url {
            model.perform(export ? "export" : "validate", save:url)
        }
    }

    var body: some View {
        VStack(spacing:0) {
            header
            Divider()
            HStack(spacing:0) {
                VStack(spacing:0) {
                    preview.frame(maxHeight:390)
                    Divider()
                    timeline
                }
                Divider()
                inspector.id(model.row).frame(width:294).background(p.panel)
            }
        }
        .background(p.bg).foregroundStyle(p.text).tint(p.accent)
        .preferredColorScheme(editor.dark ? .dark : .light)
        .frame(minWidth:970,minHeight:660)
        .disabled(model.busy)
        .onAppear { model.setup(editor.composer.executable) }
        .onChange(of:model.id) { _,_ in model.filter="" }
        .sheet(isPresented:$model.reviewVisible) { reviewPanel }
        .sheet(item:$model.screeningGroup) { group in
            CombatScreeningView(group:group, russian:editor.language.resolved == .ru, palette:p)
        }
        .alert("Combat Studio",isPresented:Binding(get:{model.problem != nil},set:{ if !$0 { model.problem = nil } })) {
            Button(tr("Закрыть","Close")) { model.problem = nil }
        } message: { Text(model.problem ?? "") }
    }
    private func startScreening() {
        let session=model.screening()
        if session.clips.count >= 2 { model.screeningGroup=session }
        else { model.problem=tr("Нужны хотя бы два дубля с тем же кадром удара и условиями боя. Выберите полную запись ×1.","Choose the full 1× recording. At least two takes must match the hit frame and battle settings.") }
    }
    private var header: some View {
        HStack(spacing:10) {
            ForgeMark().frame(width:26,height:32)
            VStack(alignment:.leading,spacing:3) {
                Text("COMBAT STUDIO").font(.system(size:10,weight:.bold)).tracking(1.7).foregroundStyle(p.accent)
                Text(name+(model.dirty ? "  •" : "")).font(.headline).lineLimit(1)
                    .truncationMode(.middle).minimumScaleFactor(0.86).help(name)
            }
            Menu {
                ForEach(model.gallery,id:\.self) { item in
                    Button { replace(item) } label: {
                        if model.sourceURL == item {
                            Label(model.title(item),systemImage:"checkmark")
                        } else { Text(model.title(item)) }
                    }
                }
                Divider()
                Button("Hollow sun") { replace(model.directionExample) }
                Button("Hollow sky") { replace(model.tempest) }
                Button("Obsidian eclipse") { replace(model.impact) }
                Button("Static orchard") { replace(model.example) }
                Divider()
                Button(tr("Открыть рецепт…","Open recipe…")) { open(false) }
                Button(tr("Проект Unity…","Unity project…")) { open(true) }
            } label: { Label(tr("Умения","Abilities"),systemImage:"square.stack.3d.up") }.fixedSize()
            if !model.extraTakes.isEmpty {
                Menu {
                    ForEach([model.primaryURL].compactMap({$0}) + model.extraTakes,id:\.self) { item in
                        Button { replace(item) } label: {
                            if item == model.sourceURL { Label(model.title(item),systemImage:"checkmark") }
                            else { Text(model.title(item)) }
                        }
                    }
                    Divider()
                    Button(tr("Сравнить вслепую…","Blind comparison…"), action:startScreening)
                        .disabled(model.take == nil)
                } label: { Label(tr("Дубли","Takes"),systemImage:"film.stack") }.fixedSize()
                Button(action:startScreening) {
                    Label(tr("Вслепую","Blind"),systemImage:"eye.slash").labelStyle(.iconOnly)
                }.disabled(model.take == nil).accessibilityLabel(tr("Сравнить вслепую","Blind comparison"))
                    .help(tr("Смотреть дубли в случайном порядке без названий","Watch takes in random order without labels"))
            }
            Spacer(minLength:0)
            Button(action:model.undo) { Image(systemName:"arrow.uturn.backward") }.disabled(model.history.isEmpty)
            Button(tr("Сохранить как…","Save as…")) { save(false) }
            Button(tr("Экспорт для Unity…","Unity export…")) { save(true) }
            Button { model.perform("preview") } label: {
                Label(tr("Снять в Unity","Record in Unity"),systemImage:"video")
            }.buttonStyle(.borderedProminent).disabled(model.project == nil || model.id.isEmpty)
        }.padding(.horizontal,18).frame(height:62).background(p.panel)
    }
    private func contactSheet(_ image: NSImage) -> some View {
        GeometryReader { area in
            let w = min((area.size.width - 30) * 0.59, area.size.height * 16 / 9)
            let h = w * 9 / 16
            let i = model.focus
            HStack(spacing:12) {
                Group {
                    if let picture = model.picture {
                        Image(nsImage:picture).resizable().frame(width:w,height:h)
                    } else if model.frames.indices.contains(i) {
                        Image(nsImage:image).resizable()
                            .frame(width:w*1444/480,height:h*814/270)
                            .offset(x:-CGFloat(i%3)*w*482/480,y:-CGFloat(i/3)*h*272/270)
                            .frame(width:w,height:h,alignment:.topLeading).clipped()
                    } else {
                        ProgressView().frame(width:w,height:h)
                    }
                }
                    .overlay {
                        if let original = model.otherPicture, model.inspection == .split {
                            wipe(original,w,h)
                        }
                    }
                    .overlay(alignment:.bottomLeading) {
                        if model.lastFrame > 0 {
                            Text(tr("Кадр ","Frame ") + String(model.frame))
                                .font(.caption.monospacedDigit()).foregroundStyle(.white)
                                .padding(.horizontal,7).padding(.vertical,4)
                                .background(.black.opacity(0.65),in:Capsule()).padding(8)
                                .allowsHitTesting(false)
                        }
                    }
                Image(nsImage:image).resizable().scaledToFit().frame(maxWidth:w * 0.68)
                    .overlay {
                        GeometryReader { grid in
                            let width = grid.size.width/3
                            let height = grid.size.height/3
                            ForEach(0..<9,id:\.self) { k in
                                Button { if model.frames.indices.contains(k) { model.seek(model.frames[k]) } } label: {
                                    Rectangle().strokeBorder(k == i ? p.accent : .clear,lineWidth:2)
                                        .frame(width:width,height:height).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                    .offset(x:CGFloat(k%3)*width,y:CGFloat(k/3)*height)
                                    .accessibilityLabel(tr("Выбрать кадр ","Select frame ") + String(k+1))
                            }
                        }
                    }
            }.padding(.horizontal,8).frame(width:area.size.width,height:area.size.height)
        }
    }

    private func wipe(_ original:NSImage, _ w:CGFloat, _ h:CGFloat) -> some View {
        ZStack(alignment:.leading) {
            Image(nsImage:original).resizable().frame(width:w,height:h)
                .mask(alignment:.leading) { Rectangle().frame(width:model.divider*w) }
            HStack {
                Text(model.beforeLabel).padding(5).background(.black.opacity(0.72),in:RoundedRectangle(cornerRadius:5))
                Spacer()
                Text(model.afterLabel).padding(5).background(.black.opacity(0.72),in:RoundedRectangle(cornerRadius:5))
            }.padding(9).font(.caption.bold()).frame(height:h,alignment:.top)
            Rectangle().frame(width:1.5,height:h).offset(x:model.divider*w-0.75)
            Image(systemName:"arrow.left.and.right").font(.caption.bold())
                .frame(width:26,height:26).background(.black.opacity(0.8),in:Circle()).offset(x:model.divider*w-13)
        }
        .frame(width:w,height:h).foregroundStyle(Color.white).contentShape(Rectangle()).clipped()
        .gesture(DragGesture(minimumDistance:0).onChanged { model.divider = min(0.98,max(0.02,$0.location.x / w)) })
        .accessibilityLabel(tr("Граница сравнения","Comparison divider"))
        .accessibilityAdjustableAction { step in
            model.divider = min(0.98,max(0.02,model.divider + (step == .increment ? 0.05 : -0.05)))
        }
    }

    private var orderedTracks: [Int] {
        let term = model.filter.trimmingCharacters(in:.whitespacesAndNewlines)
        if term.isEmpty { return model.order }
        return model.order.filter { i in
            let item = model.tracks[i], kind = item["kind"] as? String ?? ""
            let fields = ["id","kind","style","condition","from","to","clip"]
            let keys = fields.compactMap { item[$0] as? String }
            return (keys+[kindTitle(kind)]).joined(separator:" ").localizedCaseInsensitiveContains(term)
        }
    }

    private func setting(_ field:ReferenceWritableKeyPath<CombatSession,Bool>) -> Binding<Bool> {
        Binding(get:{model[keyPath:field]},set:{model[keyPath:field]=$0; model.resetOptions()})
    }
    private func scenarioName(_ key:String)->String {
        guard let entry=model.scenarios[key] else { return tr("Эталонный бой","Reference battle") }
        return entry[tr("ru","en")] as? String ?? key
    }
    private var recordingOptions: some View {
        Menu {
            if !model.scenarios.isEmpty {
                Picker(tr("Условия боя","Battle scenario"),selection:Binding(
                    get:{model.scenario},set:{model.scenario=$0; model.resetOptions()})) {
                    Text(scenarioName("standard")).tag("standard")
                    ForEach(model.scenarios.keys.sorted(),id:\.self) { key in
                        Text(scenarioName(key)).tag(key)
                            .disabled(!model.awakened && model.scenarios[key]?["awakened"] as? Bool == true)
                    }
                }
                Divider()
            }
            Picker(tr("Постановка","Direction"),selection:Binding(
                get:{model.playbackCut},set:{model.cut=$0; model.resetOptions()})) {
                Text(tr("Полная","Full")).tag("full")
                Text(tr("Короткая","Short")).tag("short")
                Text(tr("Быстрая","Fast")).tag("fast")
            }.disabled(model.speed != 1)
            Divider()
            if model.isDirected { Toggle(tr("Без тряски камеры","Steady camera"),isOn:setting(\.steady)) }
            else { Toggle(tr("Чистая постановка","Blockout"),isOn:setting(\.solo)) }
            Toggle(tr("Мобильная графика","Mobile graphics"),isOn:setting(\.mobile))
            if model.actor?["awakened"] as? Bool == true {
                Toggle(tr("Пробуждение","Awakened"),isOn:setting(\.awakened))
            }
        } label: {
            let mode = model.solo && !model.isDirected ? tr("Без эффектов","Blockout") : model.playbackCut == "fast" ? tr("Быстро","Fast") :
                       model.playbackCut == "short" ? tr("Коротко","Short") : tr("Полная","Full")
            let platform = model.mobile ? "iphone" : model.steady ? "video" : "display"
            let title = model.scenario == "standard" ? (model.steady ? tr("Без тряски","Steady") : mode) : scenarioName(model.scenario)
            Label(title + (model.awakened ? "" : tr(" · База"," · Base")),systemImage:platform)
                .lineLimit(1).truncationMode(.tail)
        }.fixedSize()
    }

    private func reviewName(_ key:String) -> String {
        let titles = ["backdrop_m":"Запас до фона, м","portrait_clipping":"Фон перекрывает героя","foot_cm":"Скольжение стопы, см","miss_cm":"Промах, см","pose_step":"Шаг поворота, °",
            "mask":"Перекрытие силуэта, доля","off_screen":"Цель за краем кадра","overlapping_targets":"Цели перекрылись",
            "highlight_clipping":"Пересвет","planted_foot_drift":"Скольжение стопы","contact_error":"Нет контакта",
            "caster_area":"Герой в кадре, %","target_area":"Цель в кадре, %","arm_travel_m":"Размах руки, м",
            "caster_glare":"Пересвет героя, %","target_glare":"Пересвет цели, %","claw_to_guard_cm":"От руки до контакта, см",
            "missing_matte":"Нет записи силуэтов","missing_pair":"В кадре не видно обоих бойцов",
            "missing_caster":"Героя не видно","hidden_primary":"Цель скрыта","unmatched_caster":"Силуэты героя не совпали",
            "unmatched_target":"Силуэты цели не совпали",
            "target_visible":"Видимая часть цели, %","target_occlusion":"Модель заслонили","joint_discontinuity":"Скачок позы"]
        if key.hasPrefix("audio_contact:") { return tr("Звук удара","Impact cue") + " · " + key.dropFirst(14) }
        return tr(titles[key] ?? key,key.replacingOccurrences(of:"_",with:" "))
    }

    private func targetRows(_ targets: [CombatObject]) -> some View {
        VStack(alignment:.leading,spacing:7) {
            ForEach(targets.indices,id:\.self) { i in
                let result = targets[i]
                let names = (result["events"] as? [String] ?? []).map { code in
                    tr(ScenePanel.captions[code] ?? code,code.replacingOccurrences(of:"_",with:" ").capitalized)
                }
                HStack(alignment:.firstTextBaseline,spacing:12) {
                    Text(tr("Цель ","Target ")+String(i+1)).foregroundStyle(p.muted)
                    Text(names.joined(separator:" · ")).fixedSize(horizontal:false,vertical:true)
                    Spacer()
                    if let frame = result["frame"] as? Int {
                        Button("#\(frame)") { model.seek(frame); model.reviewVisible=false }
                            .help(tr("Показать момент касания","Go to contact"))
                    }
                }
            }
        }
    }

    private var reviewPanel: some View {
        let report = model.review
        let stats = report["metrics"] as? [String:Double] ?? [:]
        let issues = report["alerts"] as? [CombatObject] ?? []
        let cues = report["cues"] as? [CombatObject] ?? []
        return VStack(alignment:.leading,spacing:15) {
            HStack {
                Text(tr("Проверка дубля","Take review")).font(.title2.bold())
                Spacer()
                Button(tr("Закрыть","Done")) { model.reviewVisible=false }.keyboardShortcut(.defaultAction)
            }
            Text(name + "   ·   " + tr("Контакт","Contact") + "  " + String(model.hitFrame)).foregroundStyle(p.accent)
            Divider()
            ScrollView {
              VStack(alignment:.leading,spacing:10) {
            if report.isEmpty {
                Text(tr("Для проверки запишите дубль.","Record a take to review it."))
            } else {
                if issues.isEmpty {
                    Label(tr("В проверенных кадрах нет предупреждений","No alerts in measured frames"), systemImage:"checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
                if let targets = report["outcomes"] as? [CombatObject], !targets.isEmpty {
                    targetRows(targets)
                    Divider()
                }
                ForEach(stats.keys.sorted(),id:\.self) { key in
                    HStack { Text(reviewName(key)); Spacer(); Text(String(format:"%.2f",stats[key] ?? 0)).monospacedDigit() }
                }
                if let white = report["peak_white_percent"] as? Double {
                    HStack { Text(tr("Доля пересвета, максимум","Peak clipped area")); Spacer(); Text(String(format:"%.2f%%",white)).monospacedDigit() }
                }
                ForEach(cues.indices,id:\.self) { i in
                    let cue = cues[i]
                    HStack {
                        Text(tr("Звук удара","Impact cue")+" · "+(cue["clip"] as? String ?? ""))
                        Spacer()
                        Text((cue["gap"] as? Int).map{String($0)+tr(" кадр."," frames")} ?? "—")
                    }
                }
                if !issues.isEmpty {
                    ScrollView {
                        VStack(alignment:.leading,spacing:8) {
                            ForEach(issues.indices,id:\.self) { i in
                                let frames = issues[i]["frames"] as? [Int] ?? []
                                Text(reviewName(issues[i]["check"] as? String ?? "")).foregroundStyle(.orange)
                                ScrollView(.horizontal) {
                                    HStack {
                                        ForEach(frames,id:\.self) { number in
                                            Button("#\(number)") { model.seek(number); model.reviewVisible=false }
                                        }
                                    }
                                }
                            }
                        }
                    }.frame(maxHeight:120)
                }
                Text(stats["target_visible"] != nil ?
                     tr("Видимость измерена по силуэтам. Для проверки звука используется кадр запуска.",
                        "Visibility uses silhouette masks. Audio uses cue start frames.") :
                     tr("Перекрытие оценивается по положению моделей. Для проверки звука используется кадр запуска.",
                        "Occlusion is estimated from model positions. Audio uses cue start frames."))
                    .font(.callout).foregroundStyle(p.muted).fixedSize(horizontal:false,vertical:true)
            }
              }.frame(maxWidth:.infinity,alignment:.leading).padding(.trailing,8)
            }.frame(height:420)
        }.padding(24).frame(width:455).background(p.panel).foregroundStyle(p.text)
    }


    private var transport: some View {
        HStack(spacing:12) {
            Button { model.seek(model.frame-1) } label: { Image(systemName:"backward.frame.fill") }
                .disabled(model.frame == 0).help(tr("Предыдущий кадр","Previous frame"))
            Slider(value:Binding(get:{Double(model.frame)},set:{model.seek(Int($0.rounded()))}),
                   in:0...Double(max(model.lastFrame,1)),step:1)
                .accessibilityLabel(tr("Кадр","Frame"))
            Button { model.seek(model.frame+1) } label: { Image(systemName:"forward.frame.fill") }
                .disabled(model.frame == model.lastFrame).help(tr("Следующий кадр","Next frame"))
            Button { model.seek(model.hitFrame) } label: {
                Label(tr("К удару","Impact") + "  " + String(model.hitFrame),systemImage:"scope")
                    .monospacedDigit().foregroundStyle(.orange)
            }
        }.buttonStyle(.plain).padding(.horizontal,18).frame(height:34).background(p.viewport)
    }
    private var preview: some View {
        VStack(spacing:0) {
            ZStack {
                p.viewport
                if model.busy {
                    ProgressView(tr("Обработка…","Working…"))
                } else if let image = model.showingReference ? model.referenceSheet : model.sheet {
                    contactSheet(image)
                } else {
                    ContentUnavailableView(model.project == nil ? tr("Подключите проект Unity","Connect a Unity project") :
                        tr("Снимите новый дубль","Record a new take"), systemImage:"film.stack",
                        description:Text(tr("Здесь появятся девять кадров вокруг удара.","Nine frames around the impact will appear here.")))
                }
            }
            if model.lastFrame > 0 { transport }
            GeometryReader { bounds in
                playbackTools(compact:bounds.size.width < 875)
            }.frame(height:44).background(p.panel)
        }
    }

    private func playbackTools(compact:Bool) -> some View {
        HStack(spacing:7) {
                Picker("",selection:Binding(get:{model.speed},set:{ speed in
                    model.speed = speed
                    model.resetOptions()
                })) {
                    ForEach(1...3,id:\.self) { Text("×\($0)").tag($0) }
                }.labelsHidden().pickerStyle(.segmented).frame(width:112)
                recordingOptions
                if model.isDirected {
                    Toggle(isOn:setting(\.solo)) {
                        Label(tr("Без эффектов","Blockout"),systemImage:"figure.fencing")
                    }.toggleStyle(.button).fixedSize().help(tr("Только позы, удар и камера","Only poses, contact and camera"))
                }
                Spacer(minLength:0)
                if model.referenceSheet != nil {
                    Picker("",selection:$model.inspection) {
                        Text(model.beforeLabel).tag(CombatSession.Inspection.original)
                        Image(systemName:"rectangle.split.2x1").tag(CombatSession.Inspection.split)
                        Text(model.afterLabel).tag(CombatSession.Inspection.current)
                    }.labelsHidden().pickerStyle(.segmented).frame(width:126)
                        .help(tr("В среднем режиме перетащите границу на кадре","Drag the divider across the frame in split mode"))
                }
                Button { model.perform("compare") } label: {
                    let title=model.reference == nil ? tr("Сравнить","Compare") : tr("Сравнить с ","Compare to ")+model.beforeLabel
                    if compact { Image(systemName:"rectangle.split.2x1.fill").accessibilityLabel(title) }
                    else { Text(title) }
                }.disabled(model.comparison == nil || model.take == nil)
                    .help(tr("Создать видео из двух синхронных записей","Create a side-by-side video"))
                if model.reference != nil, model.recent != nil, model.take != nil {
                    Button { model.perform("recent") } label: { Image(systemName:"arrow.left.and.right.square") }
                        .help(tr("Сравнить с прошлым дублем","Compare to previous take"))
                }
                Button { if let url = model.showingReference ? model.reference : model.take { NSWorkspace.shared.open(url.appendingPathComponent("movie.mp4")) } } label: {
                    if compact { Image(systemName:"play.fill").accessibilityLabel(tr("Смотреть","Play")) }
                    else { Label(tr("Смотреть","Play"),systemImage:"play.fill") }
                }.disabled(model.take == nil).help(tr("Открыть ролик со звуком","Open movie with audio"))
            }.padding(.horizontal,14).frame(height:44)
    }

    private var timeline: some View {
        VStack(spacing:0) {
            HStack {
                Text(tr("Дорожки","Tracks")).font(.headline)
                Text("\(model.tracks.count)").foregroundStyle(p.muted)
                Menu {
                    ForEach(CombatSession.directionKinds,id:\.self) { kind in
                        Button(kindTitle(kind)) { model.filter=""; model.add(kind) }.disabled(!model.canAdd(kind))
                    }
                    Divider()
                    ForEach(CombatSession.sceneKinds,id:\.self) { kind in
                        Button(kindTitle(kind)) { model.filter=""; model.add(kind) }.disabled(!model.canAdd(kind))
                    }
                    Divider()
                    ForEach(CombatSession.cinematicKinds,id:\.self) { kind in
                        Button(kindTitle(kind)) { model.add(kind) }.disabled(!model.canAdd(kind))
                    }
                } label: { Image(systemName:"plus") }.fixedSize()
                    .help(tr("Добавить дорожку","Add a track"))
                TextField(tr("Фильтр","Filter"),text:$model.filter)
                    .textFieldStyle(.roundedBorder).frame(minWidth:55,maxWidth:125)
                if !model.filter.isEmpty {
                    Button { model.filter="" } label: { Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain)
                }
                Spacer()
                if model.take != nil && model.isScene && !model.showingReference {
                    Button { model.reviewVisible = true } label: {
                        Label(tr("Проверка","Review"),systemImage:((model.metrics["review_count"] as? Int ?? 0)>0) ? "exclamationmark.triangle":"scope")
                    }
                }
                if let delay = model.metrics["delay_ms"] as? Double, delay > 0, !model.showingReference {
                    Text("+" + String(Int(delay.rounded())) + tr(" мс"," ms")).foregroundStyle(p.accent)
                        .help(tr("Пауза и выход из замедления","Extra time including recovery"))
                }
                if let bodies = model.metrics["peak_bodies"] as? Int, bodies > 0, !model.showingReference {
                    Label(String(bodies),systemImage:"cube.transparent").foregroundStyle(p.muted)
                        .help(tr("Максимум физических обломков","Peak rigid bodies"))
                }
                Text(tr("Удар","Hit")+"  "+String(format:tr("%.3f с","%.3f s"),hit)).foregroundStyle(.orange)
                    .help(tr("От начала умения. В записи есть кадры до начала движения.","Time from the start of the skill. The recording includes a lead-in."))
                Text(String(format:tr(" / %.2f с"," / %.2f s"),length)).foregroundStyle(p.muted)
            }.monospacedDigit().padding(.horizontal,16).frame(height:40)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing:0) {
                        ForEach(orderedTracks,id:\.self) { i in trackRow(i,model.tracks[i]).id(i) }
                    }.padding(.bottom,8)
                }.onChange(of:model.row) { _, value in reader.scrollTo(value,anchor:.center) }
                    .onChange(of:model.sourceURL) { _,_ in reader.scrollTo(model.row,anchor:.center) }
            }.frame(minHeight:174)
        }
    }
    private func trackCaption(_ kind:String) -> String {
        switch kind {
        case "director": return tr("Камера","Camera")
        case "action": return tr("Движение","Action")
        case "layers": return tr("Слои","Layers")
        default: return kindTitle(kind)
        }
    }
    private func trackRow(_ i: Int, _ track: CombatObject) -> some View {
        let start = (model.events[track["event"] as? String ?? "hit"] ?? 0) + CombatSession.offset(track)
        let duration = track["kind"] as? String == "variant" ? length-hit : CombatSession.duration(track)
        let color = Color(nsColor:NSColor(hex:track["color"] as? String ?? "#64D3BF"))
        let kind = track["kind"] as? String ?? "stream"
        return Button { model.row = i } label: {
            HStack(spacing:10) {
                Text(track["id"] as? String ?? "").lineLimit(1).frame(width:126,alignment:.leading)
                Text(trackCaption(kind)).foregroundStyle(p.muted).frame(width:92,alignment:.leading).lineLimit(1).help(kindTitle(kind))
                GeometryReader { rect in
                    let w = rect.size.width / length
                    ZStack(alignment:.leading) {
                        ForEach(0..<5,id:\.self) { tick in
                            Rectangle().fill(p.border).frame(width:1).offset(x:rect.size.width*Double(tick)/5)
                        }
                        RoundedRectangle(cornerRadius:4).fill(color.opacity(i == model.row ? 0.96 : 0.56))
                            .frame(width:max(3,duration*w),height:13).offset(x:start*w)
                        Rectangle().fill(.orange).frame(width:1.5).offset(x:hit*w)
                    }.frame(maxWidth:.infinity,alignment:.leading).clipped()
                }
            }.font(.system(size:12,weight:i == model.row ? .semibold : .regular))
            .padding(.horizontal,16).frame(height:25).background(i == model.row ? p.selected : Color.clear).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func field(_ key:String, _ title:String, _ fallback:Double) -> some View {
        let binding = Binding<Double>(get:{selected[key] as? Double ?? fallback},set:{model.update(key,$0)})
        return HStack {
            Text(title)
            Spacer()
            TextField("",value:binding,format:.number.precision(.fractionLength(0...5)))
                .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width:88).monospacedDigit()
        }
    }
    private func kindTitle(_ kind:String) -> String {
        switch kind {
        case "director": return tr("Режиссура камеры","Camera direction")
        case "action": return tr("Постановка движения","Action")
        case "layers": return tr("Скрытие слоёв","Layer control")
        case "time": return tr("Ход времени","Time remapping")
        case "world": return tr("Мир умения","Stage world")
        case "actor": return tr("Проекция","Projection")
        case "sequence": return tr("Планы","Shots")
        case "choreograph": return tr("Движение","Motion")
        case "contact": return tr("Контакт","Contact")
        case "secondary": return tr("Инерция","Inertia")
        case "force": return tr("Сила","Force")
        case "environment": return tr("Окружение","Scenery")
        case "surface": return tr("Поверхность","Surface")
        case "atmosphere": return tr("Атмосфера","Atmosphere")
        case "stylize": return tr("Акцент","Accent")
        case "audio": return tr("Микс","Mix")
        case "variant": return tr("Условие","Condition")
        case "pose": return tr("Поза","Pose")
        case "reaction": return tr("Реакция","Reaction")
        case "light": return tr("Свет","Light")
        case "sound": return tr("Звук","Sound")
        case "camera": return tr("Наезд","Dolly")
        case "stream": return tr("Поток","Stream")
        case "link": return tr("Связь","Link")
        case "seal": return tr("Печать","Seal")
        case "plume": return tr("Шлейф","Plume")
        case "blades": return tr("Клинки","Blades")
        case "nova": return tr("Вспышка","Nova")
        case "crown": return tr("Венец","Crown")
        case "shards": return tr("Искры","Shards")
        case "fracture": return tr("Трещины","Cracks")
        case "shot": return tr("Камера","Camera")
        case "tempo": return tr("Темп","Tempo")
        case "distort": return tr("Искажение","Refraction")
        case "shatter": return tr("Разрушение","Shatter")
        case "crater": return tr("Разлом","Crater")
        case "vortex": return tr("Воронка","Vortex")
        case "fan": return tr("Крылья","Wings")
        default: return kind
        }
    }
    private func optionName(_ option:String) -> String {
        if editor.language.resolved != .ru { return option }
        let names = ["plate":"Пластина","halo":"Кольцо","shell":"Сфера","obsidian":"Обсидиан","basalt":"Базальт",
            "iron":"Железо","pearl":"Перламутр","gold":"Золото","shock":"Ударная волна","heat":"Марево",
            "prism":"Призма","vortex":"Воронка","view":"Камера","feet":"Стопы","body":"Корпус",
            "floor":"Пол","origin":"Герой","center":"Центр группы","eyes":"Глаза","blade":"Клинок",
            "cast":"Точка каста","contact":"Место удара","arc":"Дуга","line":"Прямая","spiral":"Спираль",
            "bolt":"Молния","seek":"Наведение"]
        return names[option] ?? option
    }
    private func choice(_ key:String, _ title:String, _ values:[String], _ fallback:String) -> some View {
        let binding = Binding<String>(get:{selected[key] as? String ?? fallback},set:{model.update(key,$0)})
        return Picker(title, selection:binding) {
            ForEach(values,id:\.self) { Text(optionName($0)).tag($0) }
        }
    }
    private func quantity(_ count:Int, _ minimum:Int) -> some View {
        let binding = Binding<Int>(get:{selected["count"] as? Int ?? count},set:{model.update("count",$0)})
        return Stepper(value:binding,in:minimum...32) {
            HStack {
                Text(tr("Количество","Count"))
                Spacer()
                Text(String(binding.wrappedValue)).monospacedDigit()
            }
        }
    }
    @ViewBuilder private func timeFields(_ kind:String) -> some View {
        let link = selected["sync"] as? String
        if kind != "tempo" {
            choice("event",tr("Событие","Marker"),model.events.keys.sorted(),"hit")
            field("offset",tr("Сдвиг, с","Offset, s"),CombatSession.offset(selected)).disabled(link != nil)
        }
        field("duration",tr("Длительность, с","Duration, s"),CombatSession.duration(selected))
        if kind == "shatter" {
            field("split",tr("Момент раскола","Split fraction"),0)
        } else if kind == "tempo" {
            field("freeze",tr("Пауза, с","Hold, s"),0.06)
            field("rate",tr("Скорость на выходе","Release speed"),0.35)
            let freeze = selected["freeze"] as? Double ?? 0.06
            let rate = selected["rate"] as? Double ?? 0.35
            let extra = 1000*(freeze + 0.5*(1-rate)*(CombatSession.duration(selected)-freeze))
            Text(tr("От первого попадания до возврата к обычной скорости. Бой станет длиннее на ",
                    "From contact to full speed. Added time is ") + String(format:"%.1f",extra) + tr(" мс."," ms."))
                .font(.callout).foregroundStyle(p.muted).fixedSize(horizontal:false,vertical:true)
        } else if kind == "choreograph" || kind == "action" {
            field("pivot",tr("Момент контакта","Contact fraction"),0.5)
        } else if !CombatSession.directionKinds.contains(kind) && kind != "sound" && !(kind == "audio" && selected["style"] as? String == "cue") {
            field("peak",tr("Момент пика","Peak fraction"),0.55)
        }
        if let link {
            Label(tr("Привязано к ","Locked to ")+link,systemImage:"link").font(.caption).foregroundStyle(p.accent)
                .help(tr("Сдвиг пересчитывается при изменении длительности","Changing duration automatically adjusts the offset"))
        }
    }
    @ViewBuilder private var lensFields: some View {
        field("orbit",tr("Облёт, °","Orbit, °"),0)
        field("pitch",tr("Наклон, °","Pitch, °"),0)
        field("bank",tr("Крен, °","Roll, °"),0)
        field("push",tr("Наезд, м","Dolly, m"),0)
        field("zoom",tr("Сужение угла, °","FOV reduction, °"),0)
        field("look",tr("Наведение на цель","Aim weight"),0)
        field("kick",tr("Отдача, м","Kick, m"),0)
    }
    @ViewBuilder private var solidFields: some View {
        choice("form",tr("Форма","Shape"),["plate","halo","shell"],"plate")
        choice("style",tr("Материал","Material"),["obsidian","basalt","iron","pearl","gold"],"obsidian")
        quantity(20,6)
        field("width",tr("Толщина, м","Thickness, m"),0.09)
        if selected["form"] as? String == "halo" {
            field("hollow",tr("Внутренний радиус, доля","Inner radius ratio"),0.52)
        }
        field("gap",tr("Зазор, доля","Gap fraction"),0.026)
        field("burst",tr("Разлёт, м/с","Outward speed, m/s"),3)
        field("lift",tr("Подъём, м/с","Lift, m/s"),4)
        field("gravity",tr("Ускорение вниз, м/с²","Gravity, m/s²"),22)
        field("spin",tr("Вращение, рад/с","Spin, rad/s"),8)
        field("bounce",tr("Отскок","Bounce"),0.32)
        field("seed",tr("Зерно генератора","Seed"),7)
    }
    @ViewBuilder private func effectFields(_ kind:String) -> some View {
        if kind != "tempo" {
            Divider()
            if ["shot","distort","shatter","crater","vortex","fan"].contains(kind) {
                let anchors = kind == "shatter" ? ["floor","feet","center","origin"] :
                                ["origin","cast","eyes","blade","contact","floor","center","feet","body"]
                let binding = selected["from"] as? String ?? "cast"
                choice("from",tr("Привязка","Anchor"),anchors.contains(binding) ? anchors : anchors + [binding],binding)
            }
            if kind == "shot" { lensFields }
            if kind == "distort" {
                choice("style",tr("Эффект","Profile"),["shock","heat","vortex","prism"],"shock")
                field("pixels",tr("Смещение, пикс.","Displacement, px"),12)
                field("aspect",tr("Высота к ширине","Aspect ratio"),1)
                field("width",tr("Ширина волны","Wave width"),0.15)
            }
            if kind == "shatter" { solidFields }
            field("power",kind == "shatter" ? tr("Свечение","Glow") : tr("Сила","Power"),1)
            if kind != "sound" {
                let angles = ["pose","reaction"].contains(kind)
                field("height",angles ? "X, °" : tr("Высота, м","Height, m"),kind == "shatter" ? 0 : 0.65)
                if kind != "camera" && kind != "shot" {
                    field("radius",angles ? "Z, °" : tr("Радиус, м","Radius, m"),kind == "shatter" ? 1.35 : 0.4)
                }
                if angles { field("turns","Y, °",1) }
                if ["stream","blades","link"].contains(kind) {
                    choice("path",tr("Путь","Path"),["line","arc","spiral","bolt","seek"],"arc")
                }
                if ["vortex","fan","crater"].contains(kind) {
                    quantity(kind == "vortex" ? 7 : kind == "fan" ? 11 : 14,3)
                    field("width",tr("Ширина, м","Width, m"),0.08)
                    if kind == "fan" { choice("to",tr("Ориентир","Facing"),["view","origin","center","body","cast"],"body") }
                    if kind == "vortex" { field("turns",tr("Обороты","Turns"),1) }
                }
                if !angles && kind != "shot" && kind != "camera" {
                    ColorPicker(tr("Цвет","Color"),selection:Binding(
                        get:{Color(nsColor:NSColor(hex:selected["color"] as? String ?? "#FFE6A5"))},
                        set:{model.update("color",NSColor($0).hexString)}), supportsOpacity:false)
                }
            }
        }
    }
    private var inspector: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:13) {
                Text(model.id).foregroundStyle(p.accent).font(.system(size:11,weight:.semibold,design:.monospaced))
                let type = selected["kind"] as? String ?? "stream"
                Text(selected["id"] as? String ?? "").font(.title2.bold()).textSelection(.enabled)
                let binding = selected["from"] as? String ?? "cast"
                let target = selected["to"] as? String ?? "body"
                if (CombatSession.directionKinds+CombatSession.sceneKinds+CombatSession.cinematicKinds).contains(type) {
                    Text(kindTitle(type)).foregroundStyle(p.muted)
                } else {
                    Text(type == "sound" ? (selected["clip"] as? String ?? "") :
                        (["link","stream","blades"].contains(type) ? binding + "  →  " + target : binding))
                        .font(.system(size:12,design:.monospaced)).foregroundStyle(p.muted).textSelection(.enabled)
                }
                Divider()
                if type != "variant" { timeFields(type) }
                if CombatSession.sceneKinds.contains(type) {
                    ScenePanel(model:model,ru:editor.language.resolved == .ru)
                } else if !CombatSession.directionKinds.contains(type) { effectFields(type) }
                if model.isDirected {
                    DirectionPanel(model:model,ru:editor.language.resolved == .ru).id(selected["id"] as? String ?? type)
                }
                Divider()
                if type == "variant" {
                    Text(tr("Условие меняет только постановку.","The condition affects presentation only.")).foregroundStyle(p.muted)
                } else if type == "distort" {
                    Label(tr("Только на высоком качестве","Full quality only"),systemImage:"display").foregroundStyle(p.muted)
                } else {
                    Toggle(tr("Включать на мобильных","Include on mobile"),isOn:Binding(
                        get:{selected["mobile"] as? Bool ?? true},set:{model.update("mobile",$0)}))
                        .disabled((selected["guardHeight"] as? Double ?? 0)>0)
                }
                Button(role:.destructive,action:model.remove) {
                    Label(tr("Удалить дорожку","Remove track"),systemImage:"trash")
                }.disabled(model.tracks.count < 2)
            }.padding(18)
        }
    }
}
