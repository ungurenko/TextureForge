import SwiftUI
import AppKit

private struct ComposerDraft: Codable {
    var doc: Composition
    var saved: Composition
    var url: URL?
}

@MainActor final class Composer: ObservableObject {
    struct Snapshot {
        var doc: Composition
        var row: Int, key: Int
    }
    let presets: Set<String>
    let examples: [Composition]
    let clock: VFXTransport
    let executable: URL
    private let recovery: URL
    private var saveTask: Task<Void,Never>?
    private var baseline: Composition
    private var lastEdit = ""
    private var timestamp = Date.distantPast
    @Published private(set) var file: URL?
    @Published private(set) var doc: Composition
    @Published private(set) var past: [Snapshot] = []
    @Published private(set) var future: [Snapshot] = []
    @Published private(set) var row = 0
    @Published private(set) var index = 0
    @Published var quality = VFXQuality.high
    @Published var channel = CurveChannel.scale
    @Published var showPath = true
    @Published var showScene = false
    @Published var zoom = 1.0
    @Published var yaw = 0.0
    @Published var pitch = 0.32
    @Published var latest: URL?
    @Published var error: String?
    @Published var ticket: JobTicket?
    @Published var language: AppLanguage
    var sourceLabel: String { language.resolved == .ru ? "Источник" : "Source" }
    var current: EffectTrack { doc.layers[min(row,doc.layers.count-1)] }
    var key: MotionKey { current.keys[min(index,current.keys.count-1)] }
    var dirty: Bool { doc != baseline }
    var start: Double { doc.start(current) }
    var snapshot: Snapshot { Snapshot(doc: doc, row: row, key: index) }
    func ui(_ key: String) -> String { language.text(key) }

    init(root: URL, support: URL, library: [VFXRecipe], language: AppLanguage) {
        let ids = Set(library.map(\.id))
        presets = ids
        self.language = language
        executable = root.appendingPathComponent("bin/textureforge")
        recovery = support.appendingPathComponent("composer-draft.json")
        let folder = root.appendingPathComponent("compositions")
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        examples = urls.filter { $0.pathExtension == "json" }.sorted { $0.path < $1.path }.compactMap { url in
            try? Composition.read(Data(contentsOf: url), presets: ids)
        }
        let restored = (try? Data(contentsOf: recovery)).flatMap { try? JSONDecoder().decode(ComposerDraft.self, from: $0) }
        let initial: Composition
        if let restored, restored.doc.valid(ids), restored.saved.valid(ids) {
            initial = restored.doc
            baseline = restored.saved
            file = restored.url
        } else {
            initial = examples.first { $0.id == "sky_chorus" } ?? examples.first ?? Composition()
            baseline = initial
        }
        doc = initial
        clock = VFXTransport(VFXTiming(appear: 0,charge: 0,hold: initial.duration,release: 0,flight: 0,impact: 0,residue: 0,fade: 0))
        focusScene()
    }

    private func focusScene() {
        clock.pause()
        clock.timing.hold = doc.duration
        row = doc.layers.firstIndex(where: { $0.enabled && $0.shape != .effect }) ?? 0
        let time = doc.events.first { $0.id == "hit" }?.time ?? (start + current.duration * 0.48)
        index = current.keys.indices.min { abs(start+current.keys[$0].t*current.duration-time) < abs(start+current.keys[$1].t*current.duration-time) } ?? 0
        clock.seek(time)
        zoom = 1
        yaw = 0
        pitch = 0.32
        showScene = false
        latest = nil
    }
    func replace(_ next: Composition, file: URL? = nil) {
        if dirty {
            let alert = NSAlert()
            alert.messageText = ui("Сохранить изменения композиции?")
            alert.informativeText = doc.name
            alert.addButton(withTitle: ui("Сохранить"))
            alert.addButton(withTitle: ui("Отмена"))
            alert.addButton(withTitle: ui("Не сохранять"))
            let response = alert.runModal()
            if response == .alertSecondButtonReturn { return }
            if response == .alertFirstButtonReturn && !save() { return }
        }
        doc = next
        self.file = file
        baseline = next
        past.removeAll()
        future.removeAll()
        finishGesture()
        focusScene()
        persist()
    }
    func persist() {
        saveTask?.cancel()
        do { try VFXEngine.write(ComposerDraft(doc: doc,saved: baseline,url: file), to: recovery) }
        catch { self.error = error.localizedDescription }
    }
    func shutdown() {
        ticket?.cancel()
        clock.pause()
        if saveTask != nil { persist() }
    }
    private func changed() {
        row = min(row,doc.layers.count-1)
        index = min(index,current.keys.count-1)
        if clock.timing.hold != doc.duration {
            clock.timing.hold = doc.duration
            clock.seek(clock.seconds)
        }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            if !Task.isCancelled { self?.persist() }
        }
    }

    func edit(_ group: String = "", _ apply: (inout Composition) -> Void) {
        var next = doc
        apply(&next)
        guard next != doc else { return }
        guard next.valid(presets) else { error = ui("Проверьте слои, события и ключи композиции."); return }
        if group.isEmpty || lastEdit != group || Date().timeIntervalSince(timestamp) > 0.8 {
            past.append(snapshot)
            if past.count > 120 { past.removeFirst() }
        }
        lastEdit = group
        timestamp = Date()
        future.removeAll()
        doc = next
        changed()
    }
    func finishGesture() { lastEdit = "" }
    func undo(_ redo: Bool = false) {
        if redo ? future.isEmpty : past.isEmpty { return }
        if redo { past.append(snapshot) } else { future.append(snapshot) }
        let state = redo ? future.removeLast() : past.removeLast()
        doc = state.doc
        row = state.row
        index = state.key
        finishGesture()
        changed()
        select(row, index)
    }
    func select(_ i: Int, _ k: Int? = nil) {
        guard doc.layers.indices.contains(i) else { return }
        if row != i { row = i; index = 0; finishGesture() }
        showScene = false
        if let k, current.keys.indices.contains(k) {
            if index != k { finishGesture() }
            index = k
            seek(start + key.t * current.duration)
        }
    }
    func seek(_ t: Double) { clock.pause(); clock.seek(t) }

    func track(_ group: String = "", _ change: (inout EffectTrack) -> Void) {
        let i = row
        edit(group.isEmpty ? "" : "\(i).\(group)") { change(&$0.layers[i]) }
    }
    func bound<T>(_ path: WritableKeyPath<EffectTrack,T>, _ group: String = "") -> Binding<T> {
        let i = row
        return Binding(get: { self.current[keyPath:path] }, set: { v in
            guard i == self.row else { return }
            self.track(group) { $0[keyPath:path] = v }
        })
    }
    func changeKey(_ group: String, _ change: (inout MotionKey) -> Void) {
        let k = index
        track("\(k).\(group)") { change(&$0.keys[k]) }
        seek(start + key.t * current.duration)
    }
    func insert(_ t: Double) {
        let u = max(0,min(t,1))
        if let k = current.keys.firstIndex(where: { abs($0.t - u) < 0.00001 }) { select(row,k); return }
        guard current.keys.count < 64, let k = current.keys.firstIndex(where: { $0.t > u }) else { return }
        let sample = current.sample(u)
        track { $0.keys.insert(sample, at: k) }
        select(row,k)
    }
    func eraseKey() {
        guard index > 0, index < current.keys.count-1 else { return }
        let k = index
        track { $0.keys.remove(at:k) }
        select(row,k-1)
    }
    func keyTime(_ k: Int, _ proposed: Double) -> Double {
        let list = current.keys
        guard k > 0, k < list.count-1 else { return list[k].t }
        let lo = list[k-1].t, hi = list[k+1].t
        let gap = min((hi-lo)/3,0.0001)
        return min(hi-gap,max(lo+gap,proposed))
    }
    func moveLayer(_ from: Int, by offset: Int) {
        let to = from+offset
        guard doc.layers.indices.contains(from), doc.layers.indices.contains(to), from != to else { return }
        let k = row == from ? index : 0
        edit { scene in
            let layer = scene.layers.remove(at:from)
            scene.layers.insert(layer,at:to)
        }
        select(to,k)
    }
    func add(_ shape: TrackShape? = nil) {
        guard doc.layers.count < 32 else { return }
        var layer = current
        if let shape {
            layer = EffectTrack(id: "",name: ui(shape.title),shape: shape,anchor:"world",duration:min(doc.duration,1.5))
            layer.start = min(clock.seconds,doc.duration-layer.duration)
            if shape == .wing || shape == .jaw || shape == .burst || shape == .tendril { layer.count = 8 }
            if shape == .ribbon { layer.anchor = "source"; layer.keys = [MotionKey(t:0),MotionKey(t:1,travel:1)] }
        } else { layer.name += " · 2" }
        layer.id = layer.shape.rawValue + "_" + UUID().uuidString.prefix(6).lowercased()
        edit { $0.layers.append(layer) }
        select(doc.layers.count-1)
        seek(start+current.duration*0.5)
    }
    func moveCue(_ id: String, to time: Double) {
        guard let i = doc.events.firstIndex(where: { $0.id == id }) else { return }
        let range = doc.cueRange(id)
        let value = min(range.upperBound,max(range.lowerBound,time))
        edit("time."+id) { $0.events[i].time = value }
        seek(value)
    }

    func write(_ url: URL) throws {
        try VFXEngine.write(doc, to:url)
        baseline = doc
        file = url
        persist()
    }
    @discardableResult func save(as copy: Bool = false) -> Bool {
        NSApp.keyWindow?.makeFirstResponder(nil)
        var location = file
        if let url = location, (try? Composition.read(Data(contentsOf:url),presets:presets)) != baseline { location = nil }
        if copy || location == nil {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = doc.id + ".json"
            guard panel.runModal() == .OK else { return false }
            location = panel.url
        }
        guard let location else { return false }
        do { try write(location); return true }
        catch { self.error = error.localizedDescription; return false }
    }
    func export() {
        NSApp.keyWindow?.makeFirstResponder(nil)
        guard ticket == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.message = ui("Выберите папку для композиции Unity. В ней появится отдельный каталог.") + " " + doc.id
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        let job = JobTicket(), value = doc, exe = executable, profile = quality
        ticket = job
        Task {
            defer { ticket = nil }
            do {
                latest = try await Task.detached(priority: .userInitiated) {
                    try value.export(executable: exe, parent: parent, ticket: job, quality: profile)
                }.value
            } catch is CancellationError { }
            catch { self.error = (error as? StudioIssue)?.message(language) ?? error.localizedDescription }
        }
    }
}
