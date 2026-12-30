import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct VFXProject: Codable {
    let vfx_project: Int
    var recipe: VFXRecipe
}

struct VFXDraft: Codable {
    var recipe: VFXRecipe
    var baseline: VFXRecipe
    var project: URL?
    var dirty: Bool { recipe != baseline }
}

struct VFXSession: Codable {
    var selection: String
    var drafts: [String: VFXDraft]
}

struct VFXEntry: Identifiable {
    let id: String
    let recipe: VFXRecipe
    let custom: Bool
    let dirty: Bool
}

enum VFXEngine {
    static func write<T: Encodable>(_ value: T, to file: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(value).write(to: file, options: .atomic)
    }

    static func read(_ data: Data) throws -> VFXRecipe {
        let decoder = JSONDecoder()
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let recipe: VFXRecipe
        let content: [String: Any]?
        if object?["vfx_project"] != nil {
            guard let outer = object, Set(outer.keys) == Set(["vfx_project", "recipe"]) else { throw VFXIssue.invalid }
            let document = try decoder.decode(VFXProject.self, from: data)
            guard document.vfx_project == 1 else { throw VFXIssue.invalid }
            recipe = document.recipe
            content = object?["recipe"] as? [String: Any]
        } else {
            recipe = try decoder.decode(VFXRecipe.self, from: data)
            content = object
        }
        // Swift's decoder normally ignores unknown fields. Preserve the same
        // strict schema as Blood so opening a future version cannot erase data.
        let canonical = try JSONSerialization.jsonObject(with: JSONEncoder().encode(recipe)) as? [String: Any]
        guard recipe.isValid, let content, let canonical, Set(content.keys) == Set(canonical.keys),
              let stages = content["timeline"] as? [String: Any], stages.count == VFXStage.allCases.count
        else { throw VFXIssue.invalid }
        return recipe
    }

    static func generate(_ effect: VFXRecipe, executable: URL, temporary: URL,
                         ticket: JobTicket, destination: URL? = nil) throws -> VFXPackage {
        guard effect.isValid else { throw VFXIssue.invalid }
        let files = FileManager.default
        let scratch = temporary.appendingPathComponent("VFX-" + UUID().uuidString)
        let recipe = scratch.appendingPathComponent("input.json")
        let folder = (destination?.deletingLastPathComponent() ?? scratch)
            .appendingPathComponent(".vfx-" + UUID().uuidString)
        try files.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: scratch); try? files.removeItem(at: folder) }
        try write(effect, to: recipe)
        try ticket.check()
        do {
            try StudioEngine.run(executable, ["vfx", "export", "--recipe", recipe.path, "--out", folder.path], ticket: ticket)
        } catch let issue as StudioIssue {
            throw StudioIssue("Не удалось собрать эффект", issue.detail)
        }
        try ticket.check()
        let package = try VFXPackage(folder)
        try ticket.check()
        if let destination {
            guard !files.fileExists(atPath: destination.path) else { throw VFXIssue.output }
            try files.moveItem(at: folder, to: destination)
        }
        return package
    }

    static func copyKit(from source: URL, into parent: URL) throws -> URL {
        let files = FileManager.default
        for path in ["Runtime/ForgeEffect.cs", "Resources/TFVfxOrb.shader"] {
            guard files.fileExists(atPath: source.appendingPathComponent(path).path) else { throw VFXIssue.kit }
        }
        let dest = parent.appendingPathComponent("VFX")
        guard !files.fileExists(atPath: dest.path) else { throw VFXIssue.output }
        let work = parent.appendingPathComponent(".tf-kit-" + UUID().uuidString)
        defer { try? files.removeItem(at: work) }
        try files.copyItem(at: source, to: work)
        try files.moveItem(at: work, to: dest)
        return dest
    }
}

// Publish only transport changes to the timeline and the Metal host. Updating
// the catalogue and inspector on every animation frame is needlessly expensive.
@MainActor
final class VFXTransport: ObservableObject {
    @Published private(set) var seconds: Double = 0
    @Published private(set) var playing = false
    @Published var looping = true
    @Published var loopStage: VFXStage?
    @Published var rate: Double = 1
    @Published var timing: VFXTiming
    @Published var phase: VFXStage
    private var timer: Timer?
    private var lastTime: TimeInterval = 0

    init(_ values: VFXTiming) {
        timing = values
        seconds = values.showcase
        phase = values.stage(at: values.showcase)
    }
    func configure(_ values: VFXTiming) {
        pause()
        timing = values
        loopStage = nil
        seek(values.showcase)
    }
    func seek(_ newTime: Double) {
        seconds = min(timing.duration, max(0,newTime))
        let active = timing.stage(at: seconds)
        if active != phase { phase = active }
    }
    func select(_ stage: VFXStage) {
        pause()
        if loopStage != nil { loopStage = timing[stage] > 0 ? stage : nil }
        seek(timing.position(stage, stage == .impact ? 0.22 : 0.5))
        // Disabled phases remain editable even when they take zero time.
        phase = stage
    }
    func pause() {
        timer?.invalidate()
        timer = nil
        if playing { playing = false }
    }
    func toggle() { if playing { pause() } else { play() } }
    func replay() { seek(loopStage.map { timing.start($0) } ?? 0); play() }
    func step(_ timeline: VFXFrames, forward: Bool) {
        pause()
        seek(timeline.neighbor(seconds, forward: forward))
        if let loopStage, phase != loopStage { self.loopStage = nil }
    }
    func togglePhaseLoop() {
        if loopStage == nil && timing[phase] > 0 {
            loopStage = phase
            looping = true
        } else { loopStage = nil }
    }
    func play() {
        if let locked = loopStage, timing[locked] > 0 {
            if seconds < timing.start(locked) || seconds >= timing.position(locked,1) { seek(timing.start(locked)) }
        } else if seconds >= timing.duration { seek(0) }
        lastTime = ProcessInfo.processInfo.systemUptime
        guard !playing else { return }
        playing = true
        let timer = Timer(timeInterval: 1.0/60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.playing else { return }
                let now = ProcessInfo.processInfo.systemUptime
                self.advance(now - self.lastTime)
                self.lastTime = now
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    func advance(_ dt: Double) {
        let next = seconds + dt * rate
        if let locked = loopStage, timing[locked] > 0 {
            let start = timing.start(locked)
            let duration = timing[locked]
            let offset = max(0,next-start).truncatingRemainder(dividingBy: duration)
            // A rounded phase endpoint belongs to the next stage. Wrap it
            // explicitly before adding the start time back to the remainder.
            seek(start + (duration-offset <= duration*1e-9 ? 0 : offset))
        } else if next >= timing.duration {
            if looping { seek(next.truncatingRemainder(dividingBy: timing.duration)) }
            else { seek(timing.duration); pause() }
        } else { seek(next) }
    }
}

@MainActor
final class VFXStudio: ObservableObject {
    let root: URL
    let library: [VFXRecipe]
    let transport: VFXTransport
    let thumbnailDirectory: URL
    let kit: URL
    private let temporary: URL
    private let session: URL
    private let preferences: UserDefaults
    private var ticket: JobTicket?
    private var previewTask: Task<Void, Never>?
    private var exportTicket: JobTicket?
    private var referenceTicket: JobTicket?
    private var referenceTask: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?
    private var lastKey = ""
    private var lastChange = Date.distantPast
    private var stacks: [String: ([VFXRecipe],[VFXRecipe])] = [:]
    private var started = false
    private var firstPlayback = true
    private var thumbnailTask: Task<Void, Never>?
    @Published private(set) var draftImages: [String: NSImage] = [:]
    @Published private(set) var selection: String
    @Published private(set) var drafts: [String: VFXDraft]
    @Published private(set) var document: VFXDraft
    @Published private(set) var undoStack: [VFXRecipe] = []
    @Published private(set) var redoStack: [VFXRecipe] = []
    @Published private(set) var package: VFXPackage?
    @Published private(set) var renderer: VFXRenderer?
    @Published private(set) var originalPackage: VFXPackage?
    @Published var comparing = false
    @Published private(set) var generating = false
    @Published private(set) var exporting = false
    @Published var camera = VFXCamera()
    @Published var query = ""
    @Published var filter: VFXKind?
    @Published var favoritesOnly = false
    @Published var favorites: Set<String>
    @Published var error: String?
    @Published var renderError: String?
    @Published var status = "Готово"
    @Published var language: AppLanguage
    @Published var exportSheet = false
    @Published var latestExport: URL?
    @Published var selectedTab = 0

    var recipe: VFXRecipe { document.recipe }
    var name: String { displayName(recipe) }
    var executable: URL { root.appendingPathComponent("bin/textureforge") }
    var custom: Bool { selection.hasPrefix("user-") }
    var source: VFXRecipe { library.first { $0.id == selection } ?? document.baseline }

    init?(root: URL, temporary: URL, support: URL, preferences: UserDefaults, language: AppLanguage) {
        let items = VFXRecipe.library(at: root)
        guard let first = items.first else { return nil }
        self.root = root
        self.temporary = temporary
        self.library = items
        self.preferences = preferences
        self.language = language
        favorites = Set(preferences.stringArray(forKey: "vfxFavorites") ?? [])
        session = support.appendingPathComponent("vfx-drafts.json")
        kit = root.appendingPathComponent("integrations/unity/VFX")
        #if CAPTURE
        thumbnailDirectory = root.appendingPathComponent("desktop/.build/VFXSwatches")
        #else
        thumbnailDirectory = root.appendingPathComponent("VFXSwatches")
        #endif
        let restored = (try? Data(contentsOf: session)).flatMap { try? JSONDecoder().decode(VFXSession.self, from: $0) }
        let saved = (restored?.drafts ?? [:]).filter { $0.value.recipe.isValid && $0.value.baseline.isValid }
        var active = restored?.selection ?? first.id
        if saved[active] == nil && !items.contains(where: { $0.id == active }) { active = first.id }
        let preset = items.first { $0.id == active } ?? first
        let current = saved[active] ?? VFXDraft(recipe: preset, baseline: preset)
        drafts = saved
        selection = active
        document = current
        transport = VFXTransport(current.recipe.timeline)
        camera.fit(current.recipe)
    }

    var displayRecipe: VFXRecipe { comparing ? source : recipe }
    var displayPackage: VFXPackage? { comparing ? originalPackage : package }
    func displayTime(_ seconds: Double) -> Double {
        guard comparing || package?.recipe.timeline != recipe.timeline else { return seconds }
        let old = recipe.timeline
        let now = displayPackage?.recipe.timeline ?? old
        let stage = old.stage(at: seconds)
        let part = (seconds - old.start(stage)) / max(0.0000001,old[stage])
        return now.position(stage,part)
    }
    func ui(_ key: String) -> String { language.text(key) }
    func displayName(_ recipe: VFXRecipe) -> String { language.resolved == .ru ? recipe.nameRu : recipe.name }
    func message(_ error: Error) -> String {
        if let issue = error as? StudioIssue { return issue.message(language) }
        if error is DecodingError { return ui(VFXIssue.invalid.localizedDescription) }
        return ui(error.localizedDescription)
    }

    var entries: [VFXEntry] {
        let custom = drafts.keys.filter { $0.hasPrefix("user-") }.sorted()
        let presets = library.map(\.id)
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return (custom + presets).compactMap { key in
            guard let item = drafts[key]?.recipe ?? library.first(where: { $0.id == key }),
                  filter == nil || filter == item.generator,
                  !favoritesOnly || favorites.contains(key) else { return nil }
            let tokens = [item.id, item.name, item.nameRu, item.generator.rawValue, item.generator.title, AppLanguage.en.text(item.generator.title)]
            if !needle.isEmpty && !tokens.contains(where: { $0.localizedCaseInsensitiveContains(needle) }) { return nil }
            return VFXEntry(id: key, recipe: item, custom: key.hasPrefix("user-"), dirty: drafts[key]?.dirty == true)
        }
    }

    func clearSearch() {
        query = ""
        filter = nil
        favoritesOnly = false
    }
    func toggleFavorite(_ id: String) {
        if !favorites.insert(id).inserted { favorites.remove(id) }
        preferences.set(Array(favorites), forKey: "vfxFavorites")
    }

    func start() {
        guard !started else { return }
        started = true
        if renderer == nil {
            #if CAPTURE
            let shader = root.appendingPathComponent("desktop/Resources/VFX.metal")
            #else
            let shader = root.appendingPathComponent("bin/VFX.metal")
            #endif
            Task {
                do {
                    renderer = try await Task.detached(priority: .userInitiated) { try VFXRenderer(shader: shader) }.value
                } catch { renderError = message(error) }
            }
        }
        refresh(immediate: true)
    }

    func playOnFirstAppearance() {
        guard firstPlayback else { return }
        firstPlayback = false
        #if !CAPTURE
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { transport.play() }
        #endif
    }

    private func refreshThumbnail() {
        thumbnailTask?.cancel()
        let id = selection
        let effect = recipe
        guard custom || effect != source else {
            if draftImages[id] != nil { draftImages[id] = nil }
            return
        }
        thumbnailTask = Task {
            try? await Task.sleep(nanoseconds: 260_000_000)
            guard !Task.isCancelled, let package, let renderer, package.recipe.sharesSimulation(with: effect) else { return }
            var preview = VFXCamera()
            preview.fit(effect)
            preview.grid = false
            preview.zoom = 1.15
            guard let image = try? renderer.snapshot(package, effect: effect, clock: effect.timeline.showcase,
                                                    camera: preview, width: 144, height: 144) else { return }
            draftImages[id] = NSImage(cgImage: image, size: NSSize(width: 72,height: 72))
        }
    }

    func suspend() {
        started = false
        comparing = false
        referenceTask?.cancel()
        referenceTicket?.cancel()
        referenceTicket = nil
        thumbnailTask?.cancel()
        transport.pause()
        previewTask?.cancel()
        ticket?.cancel()
        generating = false
        persistNow()
    }

    func shutdown() {
        if started { suspend() }
        exportTicket?.cancel()
    }

    func retry() {
        renderError = nil
        started = false
        start()
    }

    private func persistSoon() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(nanoseconds: 360_000_000)
            guard !Task.isCancelled else { return }
            persistNow()
        }
    }

    func persistNow() {
        saveTask?.cancel()
        do { try VFXEngine.write(VFXSession(selection: selection, drafts: drafts), to: session) }
        catch { self.error = message(error) }
    }

    // Keep an immutable second simulation for the original preset. Matching
    // by phase fraction permits comparison even when an edit retimes the clip.
    private func prepareReference() {
        guard started, originalPackage == nil else { return }
        let base = source
        if let package, package.recipe.sharesSimulation(with: base) {
            originalPackage = package
            return
        }
        guard !recipe.sharesSimulation(with: base), referenceTicket == nil else { return }
        let job = JobTicket()
        referenceTicket = job
        let exe = executable, tmp = temporary
        referenceTask = Task {
            defer { if referenceTicket === job { referenceTicket = nil } }
            do {
                let output = try await Task.detached(priority: .utility) {
                    try VFXEngine.generate(base, executable: exe, temporary: tmp, ticket: job)
                }.value
                guard !Task.isCancelled else { return }
                originalPackage = output
            } catch {
                if !Task.isCancelled { self.error = message(error) }
            }
        }
    }

    private func refresh(immediate: Bool) {
        guard started else { return }
        previewTask?.cancel()
        ticket?.cancel()
        let effect = recipe
        prepareReference()
        if let package, effect.sharesSimulation(with: package.recipe) {
            generating = false
            renderError = nil
            return
        }
        generating = true
        if renderer != nil { renderError = nil }
        let job = JobTicket()
        ticket = job
        let exe = executable, tmp = temporary
        previewTask = Task {
            if !immediate { try? await Task.sleep(nanoseconds: 135_000_000) }
            guard !Task.isCancelled else { return }
            do {
                let output = try await Task.detached(priority: .userInitiated) {
                    try VFXEngine.generate(effect, executable: exe, temporary: tmp, ticket: job)
                }.value
                guard !Task.isCancelled else { return }
                package = output
                prepareReference()
                refreshThumbnail()
                generating = false
            } catch {
                guard !Task.isCancelled else { return }
                generating = false
                renderError = message(error)
                transport.pause()
            }
        }
    }

    func select(_ id: String) {
        guard selection != id else { return }
        let base = library.first { $0.id == id }
        guard let next = drafts[id] ?? base.map({ VFXDraft(recipe: $0, baseline: $0) }) else { return }
        stacks[selection] = (undoStack, redoStack)
        selection = id
        document = next
        undoStack = stacks[id]?.0 ?? []
        redoStack = stacks[id]?.1 ?? []
        lastKey = ""
        status = "Готово"
        let moving = transport.playing
        transport.configure(next.recipe.timeline)
        camera.fit(next.recipe)
        if moving { transport.play() }
        referenceTask?.cancel()
        referenceTicket?.cancel()
        referenceTicket = nil
        originalPackage = nil
        comparing = false
        package = nil
        refresh(immediate: true)
        persistSoon()
    }

    private func apply(_ value: VFXRecipe) {
        let previous = recipe
        document.recipe = value
        if custom || document.dirty || document.project != nil { drafts[selection] = document }
        else { drafts[selection] = nil }
        if previous.timeline != value.timeline {
            let stage = transport.phase
            transport.timing = value.timeline
            transport.select(stage)
        }
        if !previous.sharesSimulation(with: value) { refresh(immediate: false) }
        else { refreshThumbnail() }
        status = document.dirty ? "Есть изменения" : "Готово"
        persistSoon()
    }

    func edit(_ key: String, _ change: (inout VFXRecipe) -> Void) {
        var next = recipe
        change(&next)
        guard next != recipe else { return }
        guard next.isValid else { error = ui(VFXIssue.invalid.localizedDescription); return }
        let now = Date()
        if key.isEmpty || lastKey != key || now.timeIntervalSince(lastChange) > 0.6 {
            undoStack.append(recipe)
            if undoStack.count > 120 { undoStack.removeFirst() }
        }
        lastChange = now
        lastKey = key
        redoStack.removeAll()
        apply(next)
    }

    func binding<T>(_ path: WritableKeyPath<VFXRecipe,T>, _ label: String) -> Binding<T> {
        Binding(get: { self.recipe[keyPath: path] }, set: { v in self.edit(label) { $0[keyPath: path] = v } })
    }

    func undo() {
        guard let value = undoStack.popLast() else { return }
        lastKey = ""
        redoStack.append(recipe)
        apply(value)
    }

    func redo() {
        guard let value = redoStack.popLast() else { return }
        lastKey = ""
        undoStack.append(recipe)
        apply(value)
    }

    func reset() {
        let value = source
        edit("") { $0 = value }
        camera.fit(value)
    }

    func duplicate() {
        var next = recipe
        next.name += " · Copy"
        next.nameRu += " · Копия"
        next.id = String(next.id.prefix(55)) + "_" + UUID().uuidString.prefix(8).lowercased()
        addDocument(VFXDraft(recipe: next, baseline: recipe))
    }

    private func addDocument(_ doc: VFXDraft) {
        let key = "user-" + UUID().uuidString
        clearSearch()
        drafts[key] = doc
        select(key)
        persistNow()
    }

    func open(_ url: URL, data: Data) throws {
        let value = try VFXEngine.read(data)
        let file = url.pathExtension.lowercased() == "textureforge" ? url : nil
        if let file, let match = drafts.first(where: { $0.value.project == file && $0.value.recipe == value }) {
            clearSearch()
            select(match.key)
        } else {
            addDocument(VFXDraft(recipe: value, baseline: value, project: file))
        }
        status = "Проект открыт"
    }

    func writeProject(to url: URL) throws {
        try VFXEngine.write(VFXProject(vfx_project: 1, recipe: recipe), to: url)
        // A path belongs to one open draft. Keep divergent in-memory edits
        // from silently replacing a file that has since been opened again.
        for key in Array(drafts.keys) where key != selection && drafts[key]?.project == url {
            drafts[key]?.project = nil
        }
        document.project = url
        document.baseline = recipe
        if custom {
            referenceTask?.cancel()
            referenceTicket?.cancel()
            referenceTicket = nil
            originalPackage = nil
            prepareReference()
        }
        drafts[selection] = document
        status = "Проект сохранён"
        persistNow()
    }

    func save(as saveAs: Bool = false, json: Bool = false) {
        var target = document.project
        if let file = target, !saveAs, !json {
            let saved = (try? Data(contentsOf: file)).flatMap { try? VFXEngine.read($0) }
            if saved != document.baseline { target = nil }
        }
        if saveAs || json || target == nil {
            let panel = NSSavePanel()
            panel.allowedContentTypes = json ? [.json] : [.textureForge]
            panel.nameFieldStringValue = json ? recipe.id + ".json" : name.replacingOccurrences(of: "/", with: "-") + ".textureforge"
            guard panel.runModal() == .OK else { return }
            target = panel.url
        }
        guard let target else { return }
        do {
            if json { try VFXEngine.write(recipe, to: target); status = "Рецепт сохранён" }
            else { try writeProject(to: target) }
        } catch { self.error = message(error) }
    }

    private func chooseDirectory(_ title: String) -> URL? {
        let panel = NSOpenPanel()
        panel.title = ui(title)
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    func chooseKit() {
        guard let parent = chooseDirectory("Куда скопировать папку VFX?") else { return }
        do {
            latestExport = try VFXEngine.copyKit(from: kit, into: parent)
            status = "Комплект Unity сохранён"
        } catch { self.error = message(error) }
    }

    func chooseExport() {
        guard let parent = chooseDirectory("Куда сохранить эффект для Unity?") else { return }
        export(to: parent)
    }

    func export(to parent: URL) {
        guard !exporting else { return }
        let job = JobTicket(), effect = recipe, exe = executable, tmp = temporary
        exportTicket = job
        let destination = parent.appendingPathComponent(effect.id)
        let newPath = FileManager.default.fileExists(atPath: destination.path)
            ? parent.appendingPathComponent(effect.id + "-" + UUID().uuidString.prefix(6))
            : destination
        exporting = true
        status = "Экспорт для Unity…"
        Task {
            defer { exporting = false; exportTicket = nil }
            do {
                _ = try await Task.detached(priority: .userInitiated) {
                    try VFXEngine.generate(effect, executable: exe, temporary: tmp, ticket: job, destination: newPath)
                }.value
                latestExport = newPath
                status = "Эффект сохранён"
            } catch is CancellationError { status = "Экспорт отменён" }
            catch { self.error = message(error); status = "Ошибка экспорта" }
        }
    }
    func cancelExport() { exportTicket?.cancel() }
}

struct VFXSaveCommands: View {
    @ObservedObject var studio: VFXStudio
    var body: some View {
        Button(studio.ui("Сохранить")) { studio.save() }.keyboardShortcut("s")
        Button(studio.ui("Сохранить как…")) { studio.save(as: true) }.keyboardShortcut("s", modifiers: [.command, .shift])
        Button(studio.ui("Сохранить рецепт JSON…")) { studio.save(json: true) }
        Button(studio.ui("Экспорт для Unity…")) { studio.exportSheet = true }
            .keyboardShortcut("e", modifiers: [.command, .shift]).disabled(studio.exporting)
        Button(studio.ui("Сохранить комплект Unity…"), action: studio.chooseKit)
    }
}

struct VFXUndoCommands: View {
    @ObservedObject var studio: VFXStudio
    var body: some View {
        Button(studio.ui("Отменить"), action: studio.undo).keyboardShortcut("z").disabled(studio.undoStack.isEmpty)
        Button(studio.ui("Повторить"), action: studio.redo).keyboardShortcut("z", modifiers: [.command, .shift]).disabled(studio.redoStack.isEmpty)
    }
}
