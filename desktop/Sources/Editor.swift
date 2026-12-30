import AppKit
import SwiftUI
import Combine
import UniformTypeIdentifiers
import SceneKit

final class JobTicket: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var process: Process?
    func start(_ p: Process) throws {
        lock.lock()
        defer { lock.unlock() }
        guard !cancelled else { throw CancellationError() }
        try p.run()
        process = p
    }
    func finish() {
        lock.lock(); process = nil; lock.unlock()
    }
    func check() throws {
        lock.lock(); defer { lock.unlock() }
        if cancelled { throw CancellationError() }
    }
    func cancel() {
        lock.lock()
        cancelled = true
        if let p = process, p.isRunning { p.terminate() }
        lock.unlock()
    }
}

struct HistoryState: Equatable {
    var recipe: Recipe
    var sourceImage: Data?
    var selectedPreset: String? = nil
    var inputMaps: [String: Data] = [:]
}

@MainActor
final class Editor: ObservableObject {
    let preferences: UserDefaults
    @Published var language: AppLanguage {
        didSet { preferences.set(language.rawValue, forKey: "interfaceLanguage"); studio.language = language; effects?.language = language; composer.language = language }
    }
    private(set) var presetLabels: [String: (source: Recipe, english: PresetCatalog.Entry)] = [:]
    let studio: MaterialStudio
    let effects: VFXStudio?
    let composer: Composer
    private enum EffectMode { case off, studio, composer }
    @Published private var effectMode: EffectMode = .off
    var inVFX: Bool { effectMode != .off }
    var inComposer: Bool { effectMode == .composer }
    @Published var inStudio = false
    let hairPreview = HairPreviewSettings()
    @Published var useGeneralEditor = false
    var showsHairStudio: Bool { recipe.isHairCard && !useGeneralEditor }
    @Published var recipe = Recipe() {
        didSet {
            if recipe.isHairCard != oldValue.isHairCard {
                useGeneralEditor = false
                maps = TextureMaps(images: [:])
                closeComparison()
            }
            markDirty()
        }
    }
    @Published var variants: [MaterialVariant] = [] {
        didSet { markDirty() }
    }
    @Published private(set) var hasUnsavedChanges = false
    @Published private(set) var unresolvedModelPath: String?
    var shouldConfirmUnsavedChanges = true
    @Published var library: [Recipe] = []
    @Published var inLibrary = false
    @Published var recentMaterials: [String] = []
    @Published var libraryFocus = ""
    var materialIndex = MaterialIndex()
    private(set) var keysByName: [String: String] = [:]
    var engineRoot: URL { root }
    @Published var selectedPreset: String?
    @Published var patterns = PatternCatalog.defaults
    @Published var favorites: Set<String> = []
    @Published var maps = TextureMaps(images: [:])
    @Published var dark = true
    @Published var shape: Surface = .sphere {
        didSet {
            if shape != .model && !suppressDirtyTracking { unresolvedModelPath = nil }
            markDirty()
            scheduleAutosave()
        }
    }
    @Published var channel: Channel = .material
    @Published var rig = 0 { didSet { scheduleAutosave() } }
    @Published var exposure = 1.0 { didSet { scheduleAutosave() } }
    @Published var orbit = Orbit() { didSet { scheduleAutosave() } }
    func resetCamera() { orbit = Orbit() }
    @Published var importedURL: URL?
    @Published var sourceImage: Data?
    @Published var inputMaps: [String: Data] = [:]
    @Published var selectedInput: MapInput = .basecolor
    @Published var pendingDrop: URL?
    @Published var dropPrompt = false
    @Published var dropTargeted = false
    @Published var batchDialog = false
    @Published var batchProgress = 0
    @Published var batchTotal = 0
    @Published var projectURL: URL?
    @Published var busy = false
    @Published var exporting = false
    @Published var filtering = false
    @Published var backend = "auto" { didSet { if backend != oldValue { schedulePreview() } } }
    @Published var status = "Готово"
    @Published var error: String?
    @Published var undoStack: [HistoryState] = []
    @Published var redoStack: [HistoryState] = []
    @Published var compare: Recipe?
    @Published var compareMaps = TextureMaps(images: [:])
    @Published var selectedSection = "Материал"
    @Published var query = ""
    @Published var favoritesOnly = false
    @Published var category = ""
    private var ticket: JobTicket?
    private var compareTicket: JobTicket?
    private var exportTicket: JobTicket?
    private var filterTicket: JobTicket?
    private var importGeneration: [MapInput: UUID] = [:]
    private var suppressDirtyTracking = false
    // Coalesce slider events while the low-resolution card is rendering.
    // Always replace an in-flight refinement immediately on the next edit.
    private var renderingCardDraft = false
    private var cardDraftQueued = false
    private var work: Task<Void, Never>?
    private var compareWork: Task<Void, Never>?
    private var exportWork: Task<Void, Never>?
    private var lastEdit = ""
    private var lastDate = Date.distantPast
    private var autosaveWork: Task<Void, Never>?
    private let root: URL
    let shaderProfiles: [UnityProfile]
    private let autosave: URL
    private let autosaveMarker: URL
    private let tmp: URL

    init(supportDirectory: URL? = nil, preferences: UserDefaults = .standard) {
        self.preferences = preferences
        let initialLanguage = AppLanguage(rawValue: preferences.string(forKey: "interfaceLanguage") ?? "") ?? .system
        language = initialLanguage
        #if CAPTURE
        let path = ProcessInfo.processInfo.environment["TEXTUREFORGE_CAPTURE_ROOT"] ?? FileManager.default.currentDirectoryPath
        root = URL(fileURLWithPath: path, isDirectory: true)
        #else
        root = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/Engine", isDirectory: true)
        #endif
        shaderProfiles = UnityProfile.load(root: root)
        let support = supportDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("TextureForge", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        autosave = support.appendingPathComponent("autosave.textureforge")
        autosaveMarker = support.appendingPathComponent("autosave.unsaved")
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("TextureForge-" + UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        studio = MaterialStudio(engine: root, temporary: tmp, support: support)
        effects = VFXStudio(root: root, temporary: tmp, support: support, preferences: preferences, language: initialLanguage)
        composer = Composer(root: root, support: support, library: effects?.library ?? [], language: initialLanguage)
        studio.language = language
        favorites = Set(preferences.stringArray(forKey: "favorites") ?? ["Орденская насечка", "Бронза причала", "Лунная печать"])
        suppressDirtyTracking = true
        patterns = PatternCatalog.load(executable: root.appendingPathComponent("bin/textureforge"))
        loadLibrary()
        recentMaterials = preferences.stringArray(forKey: "recentMaterialIDs") ?? []
        if let initial = library.first(where: { $0.name == "Орденская насечка" }) { recipe = initial }
        let marker = FileManager.default.fileExists(atPath: autosaveMarker.path)
        var recovered = false
        if let data = try? Data(contentsOf: autosave), let file = try? ProjectFile.decode(data) {
            recipe = file.recipe; sourceImage = file.sourceImage; inputMaps = file.inputMaps ?? [:]
            variants = Self.restoreVariants(file)
            restoreScene(file)
            recovered = marker
        }
        selectedPreset = library.first(where: { $0.name == (presetLabels[recipe.name]?.source.name ?? recipe.name) })?.name
        hasUnsavedChanges = recovered
        suppressDirtyTracking = false
        schedulePreview()
    }

    var cli: URL { root.appendingPathComponent("bin/textureforge") }
    var hasCLI: Bool { FileManager.default.isExecutableFile(atPath: cli.path) }
    var filtered: [Recipe] {
        let tokens = MaterialIndex.tokens(query.trimmingCharacters(in: .whitespacesAndNewlines))
        let current = language.resolved
        return library.filter { item in
            guard !favoritesOnly || favorites.contains(item.name),
                  category.isEmpty || item.category == category else { return false }
            return matches(item, tokens: tokens)
        }.sorted { a, b in
            if a.name == "Орденская насечка" { return b.name != a.name }
            if b.name == "Орденская насечка" { return false }
            return localized(a, in: current).name.localizedStandardCompare(localized(b, in: current).name) == .orderedAscending
        }
    }
    func loadLibrary() {
        let folder = root.appendingPathComponent("presets")
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let catalog = PresetCatalog.load(root: root)
        presetLabels = [:]
        keysByName = [:]
        let loaded = urls.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { url -> Recipe? in
                guard let item = try? Recipe.decode(Data(contentsOf: url), presets: folder) else { return nil }
                let id = url.deletingPathExtension().lastPathComponent
                keysByName[item.name] = id
                if let english = catalog.presets[id] {
                    keysByName[english.name] = id
                    presetLabels[item.name] = (item, english)
                    presetLabels[english.name] = (item, english)
                }
                return item
            }
        if !loaded.isEmpty {
            materialIndex = MaterialIndex(root: root, recipes: loaded, keys: keysByName, catalog: catalog)
            library = loaded
            return
        }
        let base = Recipe(name: ui("Новый материал"))
        var steel = base; steel.name = ui("Сталь"); steel.color = "#788C99"; steel.accent = "#A4ACAE"; steel.wear = 0.1
        var copper = base; copper.name = ui("Старая медь"); copper.category = "metal"; copper.color = "#9A6845"; copper.accent = "#469C91"; copper.roughness = 0.5
        var stone = base; stone.name = ui("Базальт"); stone.category = "stone"; stone.color = "#48535F"; stone.accent = "#89877E"; stone.metallic = 0.05; stone.roughness = 0.8
        var ceramic = base; ceramic.name = ui("Патина"); ceramic.category = "metal"; ceramic.color = "#397B79"; ceramic.accent = "#B7894E"
        library = [base, steel, copper, stone, ceramic]
    }
    func toggleFavorite(_ name: String) {
        if favorites.contains(name) { favorites.remove(name) } else { favorites.insert(name) }
        preferences.set(Array(favorites), forKey: "favorites")
    }
    func edit(_ key: String, _ change: (inout Recipe) -> Void) {
        var next = recipe; change(&next)
        guard next != recipe else { return }
        let now = Date()
        if key != lastEdit || now.timeIntervalSince(lastDate) > 0.7 {
            undoStack.append(snapshot)
            if undoStack.count > 80 { undoStack.removeFirst() }
        }
        lastEdit = key; lastDate = now
        recipe = next; redoStack.removeAll()
        if key != "shader" {
            if recipe.isHairCard && renderingCardDraft { cardDraftQueued = true }
            else { schedulePreview() }
        }
        scheduleAutosave()
    }
    func binding<T>(_ path: WritableKeyPath<Recipe, T>, _ key: String) -> Binding<T> {
        Binding(get: { self.recipe[keyPath: path] }, set: { value in self.edit(key) { $0[keyPath: path] = value } })
    }
    func setGenerator(_ generator: String) {
        edit("generator") {
            $0.generator = generator
            let choices = patterns[generator] ?? []
            if !choices.contains($0.pattern) {
                $0.pattern = choices.first ?? "plain"
            }
        }
    }
    var hairPresets: [Recipe] {
        Recipe.cardPatterns.compactMap { pattern in
            library.first { $0.generator == "hair" && $0.pattern == pattern }
        }
    }
    func enterComposer() {
        guard effects != nil else { error = ui("Не найдена библиотека эффектов."); return }
        inLibrary = false
        inStudio = false
        if inVFX { effects?.suspend() }
        effectMode = .composer
    }
    func enterVFX() {
        guard let effects else { error = ui("Не найдена библиотека эффектов."); return }
        inLibrary = false
        inStudio = false
        guard effectMode != .studio else { return }
        effectMode = .studio
        effects.start()
    }
    func leaveEffects() {
        guard inVFX else { return }
        effectMode = .off
        effects?.suspend()
    }
    func enterMaterialStudio() {
        leaveEffects()
        inStudio = true
        studio.start()
    }
    func enterHairStudio() {
        if !recipe.isHairCard, let first = hairPresets.first { selectPreset(first) }
        useGeneralEditor = false
    }
    func selectPreset(_ item: Recipe) {
        useGeneralEditor = false
        rememberMaterial(item)
        importGeneration.removeAll()
        if item == recipe && sourceImage == nil && inputMaps.isEmpty { selectedPreset = item.name; return }
        undoStack.append(snapshot)
        redoStack.removeAll(); lastEdit = ""
        recipe = item; sourceImage = nil; inputMaps = [:]; selectedPreset = item.name; channel = .material
        schedulePreview(); scheduleAutosave()
    }
    private var snapshot: HistoryState {
        HistoryState(recipe: recipe, sourceImage: sourceImage, selectedPreset: selectedPreset, inputMaps: inputMaps)
    }
    private func restore(_ state: HistoryState) {
        recipe = state.recipe
        sourceImage = state.sourceImage
        inputMaps = state.inputMaps
        selectedPreset = state.selectedPreset
        lastEdit = ""
        schedulePreview()
        scheduleAutosave()
    }
    func undo() {
        guard let old = undoStack.popLast() else { return }
        redoStack.append(snapshot)
        restore(old)
    }
    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(snapshot)
        restore(next)
    }
    nonisolated private static func consumePreview(_ output: URL) -> TextureMaps {
        defer { try? FileManager.default.removeItem(at: output.deletingLastPathComponent()) }
        return SurfaceRenderer.load(directory: output)
    }
    func schedulePreview() {
        work?.cancel(); ticket?.cancel()
        let current = recipe, executable = cli, temp = tmp, image = sourceImage, inputs = inputMaps, mode = backend
        renderingCardDraft = false; cardDraftQueued = false
        guard hasCLI else { busy = false; status = "Генератор не найден"; return }
        renderingCardDraft = current.isHairCard
        let job = JobTicket()
        ticket = job
        busy = true; status = "Обновление превью"
        work = Task {
            try? await Task.sleep(nanoseconds: current.isHairCard ? 40_000_000 : 220_000_000)
            guard !Task.isCancelled else { return }
            let quick = await Task.detached(priority: .userInitiated) { () -> Result<TextureMaps, Error> in
                do {
                    // Fast preview omits the hair data maps, so use a small full render.
                    let size = current.isHairCard ? min(256, current.previewSize) : 256
                    let output = try Self.runCLI(current, executable: executable, temp: temp, image: image,
                                                 size: size, full: current.isHairCard, ticket: job, inputs: inputs, backend: mode)
                    return .success(Self.consumePreview(output))
                } catch { return .failure(error) }
            }.value
            guard !Task.isCancelled else { return }
            renderingCardDraft = false
            if cardDraftQueued {
                if case .success(let draft) = quick { maps = draft }
                schedulePreview()
                return
            }
            switch quick {
            case .success(let result):
                maps = result
                if current.isHairCard && current.previewSize <= 256 {
                    busy = false; status = "Превью обновлено · " + result.backend
                    return
                }
                status = "Уточнение карт"
            case .failure(let e):
                if current.isHairCard { maps = TextureMaps(images: [:]) }
                busy = false; status = "Ошибка превью · \(e.localizedDescription)"
                return
            }
            try? await Task.sleep(nanoseconds: current.isHairCard ? 280_000_000 : 500_000_000)
            guard !Task.isCancelled else { return }
            let full = await Task.detached(priority: .userInitiated) { () -> Result<TextureMaps, Error> in
                do {
                    let output = try Self.runCLI(current, executable: executable, temp: temp, image: image, size: current.previewSize, full: true, ticket: job, inputs: inputs, backend: mode)
                    return .success(Self.consumePreview(output))
                } catch { return .failure(error) }
            }.value
            guard !Task.isCancelled else { return }
            busy = false
            switch full {
            case .success(let result): maps = result; status = "Превью обновлено · " + result.backend
            case .failure(let e): status = "Ошибка карт · \(e.localizedDescription)"
            }
        }
    }
    nonisolated static func runCLI(_ recipe: Recipe, executable: URL, temp: URL, image: Data?, size: Int, full: Bool = false, unity: Bool = false, ticket: JobTicket? = nil, inputs: [String: Data] = [:], backend: String = "auto") throws -> URL {
        let fm = FileManager.default
        let job = temp.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: job, withIntermediateDirectories: true)
        let input = job.appendingPathComponent("recipe.json"), output = job.appendingPathComponent("maps", isDirectory: true)
        try JSONEncoder().encode(recipe).write(to: input, options: .atomic)
        var args = [full ? "generate" : "preview", "--recipe", input.path, "--out", output.path, "--size", String(size), "--seed", String(recipe.seed), "--backend", backend]
        if unity { args += ["--target", "unity"] }
        if let image = image {
            let path = job.appendingPathComponent("source.png")
            try image.write(to: path); args += ["--input", path.path]
        }
        for key in ["height", "roughness", "mask"] {
            if let data = inputs[key] {
                let path = job.appendingPathComponent(key + ".png")
                try data.write(to: path); args += ["--" + key + "-input", path.path]
            }
        }
        let process = Process(); process.executableURL = executable; process.arguments = args
        let pipe = Pipe(); process.standardOutput = pipe; process.standardError = pipe
        do {
            if let ticket = ticket { try ticket.start(process) } else { try process.run() }
        } catch {
            try? fm.removeItem(at: job)
            throw error
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        ticket?.finish()
        guard process.terminationStatus == 0 else {
            let message = String(data: data, encoding: .utf8) ?? "Generation failed"
            try? fm.removeItem(at: job)
            throw NSError(domain: "TextureForge", code: Int(process.terminationStatus), userInfo: [NSLocalizedDescriptionKey: message])
        }
        return output
    }
    func cancelPreview() {
        renderingCardDraft = false; cardDraftQueued = false
        work?.cancel(); ticket?.cancel(); busy = false; status = "Обновление отменено"
    }
    private func markDirty() {
        if !suppressDirtyTracking { hasUnsavedChanges = true }
    }
    private func withoutDirtyTracking<T>(_ body: () -> T) -> T {
        let previous = suppressDirtyTracking
        suppressDirtyTracking = true
        defer { suppressDirtyTracking = previous }
        return body()
    }
    private func persistAutosave() {
        try? writeProject(to: autosave)
        if hasUnsavedChanges {
            try? Data().write(to: autosaveMarker, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: autosaveMarker)
        }
    }
    func shutdown() {
        composer.shutdown()
        effects?.shutdown()
        studio.shutdown()
        autosaveWork?.cancel()
        persistAutosave()
        work?.cancel(); ticket?.cancel(); compareWork?.cancel(); compareTicket?.cancel()
        exportWork?.cancel(); exportTicket?.cancel(); filterTicket?.cancel()
        try? FileManager.default.removeItem(at: tmp)
    }
    func scheduleAutosave() {
        autosaveWork?.cancel()
        autosaveWork = Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            persistAutosave()
        }
    }
    func writeProject(to url: URL) throws {
        let data = try JSONEncoder().encode(ProjectFile(recipe: recipe, variants: variants, sourceImage: sourceImage, inputMaps: inputMaps, modelPath: importedURL?.path ?? unresolvedModelPath, surface: shape.rawValue, orbit: orbit, rig: rig, exposure: exposure))
        try data.write(to: url, options: .atomic)
    }
    @discardableResult
    private func saveChanges() -> Bool {
        guard let url = projectURL else { return saveAsChanges() }
        do {
            try writeProject(to: url)
            hasUnsavedChanges = false
            try? FileManager.default.removeItem(at: autosaveMarker)
            scheduleAutosave()
            status = "Проект сохранён"
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
    func save() { _ = saveChanges() }
    private func confirmDiscardChanges() -> Bool {
        guard shouldConfirmUnsavedChanges, hasUnsavedChanges else { return true }
        let alert = NSAlert()
        alert.messageText = ui("Сохранить изменения?")
        alert.informativeText = ui("Текущий материал изменится. Сохраните проект, чтобы вернуться к нему позже.")
        alert.addButton(withTitle: ui("Сохранить"))
        alert.addButton(withTitle: ui("Отмена"))
        alert.addButton(withTitle: ui("Не сохранять"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return saveChanges()
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }
    func open() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.textureForge, .json]; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openURL(url)
    }
    func openURL(_ url: URL) {
        inLibrary = false
        let ext = url.pathExtension.lowercased()
        if inStudio && !["json","textureforge"].contains(ext) {
            if ["png", "svg"].contains(ext) { studio.importImage(url, asDecal: true) }
            else { studio.open(url) }
            return
        }
        importGeneration.removeAll()
        do {
            let data = try Data(contentsOf: url)
            if let document = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if document["layers"] != nil && document["events"] != nil {
                    do {
                        let value = try Composition.read(data, presets: composer.presets)
                        // Blood also rejects duplicate fields and oversized inputs.
                        try StudioEngine.run(composer.executable,["compose","validate","--recipe",url.path],ticket:JobTicket())
                        composer.replace(value, file: url)
                        enterComposer()
                    } catch { self.error = ui("Проверьте слои, события и ключи композиции.") }
                    return
                }
                if document["vfx_project"] != nil || (document["timeline"] != nil && document["generator"] != nil) {
                    guard let effects else { error = ui("Не найдена библиотека эффектов."); return }
                    do {
                        try effects.open(url, data: data)
                        enterVFX()
                    } catch { self.error = effects.message(error) }
                    return
                }
                if document["studio_bundle"] != nil || (document["parts"] != nil && document["materials"] != nil) {
                    leaveEffects()
                    inStudio = true
                    studio.open(url)
                    return
                }
            }
            if inStudio && ext == "json" { studio.open(url); return }
            var loadedProject: ProjectFile?
            var loadedRecipe: Recipe?
            if let file = try? ProjectFile.decode(data) {
                guard file.format == 1, file.recipe.version == 1 else { throw CocoaError(.fileReadCorruptFile) }
                loadedProject = file
            } else {
                loadedRecipe = try Recipe.decode(data, presets: root.appendingPathComponent("presets"))
            }
            guard confirmDiscardChanges() else { return }
            withoutDirtyTracking {
                if let file = loadedProject {
                    recipe = file.recipe; sourceImage = file.sourceImage; inputMaps = file.inputMaps ?? [:]
                    variants = Self.restoreVariants(file)
                    restoreScene(file); projectURL = url
                } else if let next = loadedRecipe {
                    recipe = next; variants = []; sourceImage = nil; inputMaps = [:]; projectURL = nil
                    importedURL = nil; unresolvedModelPath = nil; shape = .sphere
                }
            }
            hasUnsavedChanges = false
            try? FileManager.default.removeItem(at: autosaveMarker)
            selectedPreset = library.first(where: { $0.name == (presetLabels[recipe.name]?.source.name ?? recipe.name) })?.name
            leaveEffects(); inStudio = false; useGeneralEditor = false
            undoStack.removeAll(); redoStack.removeAll(); closeComparison(); schedulePreview(); scheduleAutosave()
            status = unresolvedModelPath == nil ? ui("Проект открыт") : ui("Проект открыт") + " · " + ui("Файл модели недоступен")
        } catch { self.error = error.localizedDescription }
    }
    func writeRecipe(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(recipe).write(to: url, options: .atomic)
    }
    func saveRecipe() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = displayName.replacingOccurrences(of: "/", with: "-") + ".json"
        panel.allowedContentTypes = [.json]
        panel.message = ui("В JSON сохранятся настройки материала. Для вариантов и исходных карт сохраните проект.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try writeRecipe(to: url); status = "Рецепт сохранён" }
        catch { self.error = error.localizedDescription }
    }
    @discardableResult
    private func saveAsChanges() -> Bool {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = displayName + ".textureforge"
        panel.allowedContentTypes = [.textureForge]
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            try writeProject(to: url)
            projectURL = url
            hasUnsavedChanges = false
            try? FileManager.default.removeItem(at: autosaveMarker)
            scheduleAutosave()
            status = "Проект сохранён"
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
    func saveAs() { _ = saveAsChanges() }
    func newProject() {
        guard confirmDiscardChanges() else { return }
        importGeneration.removeAll()
        withoutDirtyTracking {
            recipe = Recipe(name: ui("Новый материал")); variants = []; sourceImage = nil; inputMaps = [:]; projectURL = nil
            importedURL = nil; unresolvedModelPath = nil; shape = .sphere; channel = .material; selectedPreset = nil
        }
        hasUnsavedChanges = false
        try? FileManager.default.removeItem(at: autosaveMarker)
        undoStack.removeAll(); redoStack.removeAll(); closeComparison()
        schedulePreview(); scheduleAutosave()
    }
    func importImage() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importImage(at: url, kind: selectedInput)
    }
    nonisolated static func restoreVariants(_ file: ProjectFile) -> [MaterialVariant] {
        file.variants.map { variant in
            guard variant.legacy else { return variant }
            return MaterialVariant(recipe: variant.recipe, sourceImage: file.sourceImage, inputMaps: file.inputMaps ?? [:])
        }
    }
    func setImage(_ image: Data?, kind: MapInput = .basecolor) {
        importGeneration[kind] = UUID()
        if kind == .basecolor && sourceImage == image { return }
        if kind != .basecolor && inputMaps[kind.rawValue] == image { return }
        undoStack.append(snapshot)
        redoStack.removeAll(); lastEdit = ""
        if kind == .basecolor { sourceImage = image }
        else { inputMaps[kind.rawValue] = image }
        markDirty()
        schedulePreview(); scheduleAutosave()
    }
    func removeImage(_ kind: MapInput = .basecolor) { setImage(nil, kind: kind) }
    func importImage(at url: URL, kind: MapInput) {
        let generation = UUID()
        importGeneration[kind] = generation
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<Data, Error> in
                do {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                            kCGImageSourceCreateThumbnailFromImageAlways: true,
                            kCGImageSourceCreateThumbnailWithTransform: true,
                            kCGImageSourceThumbnailMaxPixelSize: 8192
                          ] as CFDictionary),
                          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    return .success(png)
                } catch { return .failure(error) }
            }.value
            guard importGeneration[kind] == generation else { return }
            switch result {
            case .success(let data): setImage(data, kind: kind)
            case .failure(let e): self.error = e.localizedDescription
            }
        }
    }
    func receiveDrop(_ urls: [URL]) {
        guard let url = urls.first, url.isFileURL else { return }
        let ext = url.pathExtension.lowercased()
        if inVFX {
            if ["textureforge", "json"].contains(ext) { openURL(url) }
            else { error = ui("Откройте проект .textureforge или рецепт .json.") }
            return
        }
        if inStudio {
            if ["obj", "json", "fbx", "glb", "gltf", "blend", "textureforge", "svg", "png"].contains(ext) { openURL(url) }
            else { error = ui("Формат файла не поддерживается") }
            return
        }
        if ["obj", "dae", "scn", "usdz", "usd", "usdc", "usda"].contains(ext) { importModel(at: url) }
        else if ["textureforge", "json"].contains(ext) { openURL(url) }
        else if UTType(filenameExtension: ext)?.conforms(to: .image) == true {
            pendingDrop = url; dropPrompt = true
        } else { error = ui("Формат файла не поддерживается") }
        if urls.count > 1 { status = String(format: ui("Обработан первый файл из %d"), urls.count) }
    }
    func assignDrop(_ kind: MapInput) {
        guard let url = pendingDrop else { return }
        pendingDrop = nil; dropPrompt = false
        selectedInput = kind; importImage(at: url, kind: kind)
    }
    func filterImage(_ filter: String) {
        guard let image = sourceImage, hasCLI else { return }
        filterTicket?.cancel()
        let job = JobTicket(), executable = cli, temp = tmp, mode = backend
        let imageSize: Int = {
            guard let source = CGImageSourceCreateWithData(image as CFData, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int else { return 512 }
            return min(8192, max(32, max(width, height)))
        }()
        filterTicket = job; filtering = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<Data, Error> in
                let folder = temp.appendingPathComponent(UUID().uuidString, isDirectory: true)
                defer { try? FileManager.default.removeItem(at: folder) }
                do {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let source = folder.appendingPathComponent("source.png")
                    try image.write(to: source)
                    let process = Process(), pipe = Pipe()
                    process.executableURL = executable
                    process.arguments = ["process", "--backend", mode, "--input", source.path, "--filter", filter, "--size", String(imageSize), "--out", folder.appendingPathComponent("result").path]
                    process.standardOutput = pipe; process.standardError = pipe
                    try job.start(process)
                    let message = pipe.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit(); job.finish()
                    guard process.terminationStatus == 0 else {
                        throw NSError(domain: "TextureForge", code: Int(process.terminationStatus), userInfo: [NSLocalizedDescriptionKey: String(data: message, encoding: .utf8) ?? "Filter failed"])
                    }
                    return .success(try Data(contentsOf: folder.appendingPathComponent("result/result.png")))
                } catch { return .failure(error) }
            }.value
            guard filterTicket === job else { return }
            filtering = false
            switch result {
            case .success(let data): if sourceImage == image { setImage(data) }
            case .failure(let e): self.error = e.localizedDescription
            }
        }
    }
    func restoreScene(_ file: ProjectFile) {
        orbit = file.orbit ?? Orbit()
        rig = file.rig ?? 0
        exposure = file.exposure ?? 1
        importedURL = nil
        unresolvedModelPath = nil
        var availableModel: URL?
        if let path = file.modelPath {
            let url = URL(fileURLWithPath: path)
            if FileManager.default.fileExists(atPath: path),
               (try? SCNScene(url: url, options: [.checkConsistency: true])) != nil {
                availableModel = url
            } else {
                unresolvedModelPath = path
            }
        }
        importedURL = availableModel
        let wanted = Surface(rawValue: file.surface ?? "") ?? .sphere
        if wanted == .model, availableModel == nil {
            shape = .sphere
            if unresolvedModelPath != nil { status = "Файл модели недоступен" }
        } else {
            shape = wanted
        }
    }
    func importModel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["obj", "dae", "scn", "usdz", "usd", "usdc", "usda"].compactMap { UTType(filenameExtension: $0) }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importModel(at: url)
    }
    func importModel(at url: URL) {
        do {
            _ = try SCNScene(url: url, options: [.checkConsistency: true])
            importedURL = url; unresolvedModelPath = nil; shape = .model; resetCamera(); markDirty(); scheduleAutosave()
            if recipe.isHairCard { useGeneralEditor = true }
        } catch { self.error = error.localizedDescription }
    }
    func addVariant() {
        variants.append(MaterialVariant(recipe: recipe, sourceImage: sourceImage, inputMaps: inputMaps))
        if variants.count > 12 { variants.removeFirst() }
        scheduleAutosave(); status = "Вариант сохранён"
    }
    func applyVariant(_ item: MaterialVariant) {
        importGeneration.removeAll()
        undoStack.append(snapshot)
        redoStack.removeAll(); lastEdit = ""
        recipe = item.recipe; sourceImage = item.sourceImage; inputMaps = item.inputMaps
        selectedPreset = nil; channel = .material
        schedulePreview(); scheduleAutosave()
    }
    func compareVariant(_ item: MaterialVariant) {
        compare = item.recipe
        compareMaps = TextureMaps(images: [:])
        compareWork?.cancel(); compareTicket?.cancel()
        let executable = cli, temp = tmp, image = item.sourceImage, inputs = item.inputMaps, job = JobTicket(), mode = backend
        compareTicket = job
        compareWork = Task {
            let result = await Task.detached(priority: .userInitiated) { () -> TextureMaps in
                if let output = try? Self.runCLI(item.recipe, executable: executable, temp: temp, image: image, size: item.recipe.isHairCard ? item.recipe.previewSize : 512, full: true, ticket: job, inputs: inputs, backend: mode) {
                    return Self.consumePreview(output)
                }
                return TextureMaps(images: [:])
            }.value
            guard !Task.isCancelled else { return }
            if result.images.isEmpty { error = ui("Не удалось построить вариант"); compare = nil }
            else { compareMaps = result }
        }
    }
    func closeComparison() {
        compareWork?.cancel(); compareTicket?.cancel(); compare = nil
    }
    func cancelExport() {
        exportWork?.cancel(); exportTicket?.cancel(); exporting = false; batchTotal = 0; status = "Экспорт отменён"
    }
    func revealUnityKit() {
        let kit = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/Engine/integrations/unity")
        NSWorkspace.shared.activateFileViewerSelecting(["Editor", "Shaders"].map { kit.appendingPathComponent($0) })
    }

    func export() { chooseExportFolder(unity: false) }
    func exportUnity() { chooseExportFolder(unity: true) }

    private func chooseExportFolder(unity: Bool) {
        guard !exporting else { return }
        guard hasCLI else { error = ui("Генератор не найден по пути") + " " + cli.path; return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = ui("Экспортировать сюда"); panel.message = ui("Будет создана новая папка с картами материала.")
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        exportMaps(to: folder, unity: unity) { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
    }

    func exportMaps(to folder: URL, unity: Bool, onSuccess: @escaping (URL) -> Void) {
        guard !exporting else { return }
        let current = localized(recipe), executable = cli, temp = tmp, image = sourceImage, inputs = inputMaps, mode = backend
        exporting = true; status = "Экспорт карт"
        let job = JobTicket()
        exportTicket = job
        exportWork = Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                do {
                    let output = try Self.runCLI(current, executable: executable, temp: temp, image: image, size: current.resolution, full: true, unity: unity, ticket: job, inputs: inputs, backend: mode)
                    defer { try? FileManager.default.removeItem(at: output.deletingLastPathComponent()) }
                    try job.check()
                    let staging = folder.appendingPathComponent(".TextureForge-" + UUID().uuidString, isDirectory: true)
                    defer { try? FileManager.default.removeItem(at: staging) }
                    try FileManager.default.copyItem(at: output, to: staging)
                    try job.check()
                    var safe = current.name.replacingOccurrences(of: "/", with: "-")
                    if safe.isEmpty || safe == "." || safe == ".." { safe = "TextureForge" }
                    var destination = folder.appendingPathComponent(safe, isDirectory: true)
                    if FileManager.default.fileExists(atPath: destination.path) {
                        destination = folder.appendingPathComponent(safe + "-" + String(UUID().uuidString.prefix(6)), isDirectory: true)
                    }
                    try FileManager.default.moveItem(at: staging, to: destination)
                    return .success(destination)
                } catch { return .failure(error) }
            }.value
            guard !Task.isCancelled else { return }
            exporting = false
            switch result {
            case .success(let url):
                status = "Экспорт завершён · " + SurfaceRenderer.backend(url)
                onSuccess(url)
            case .failure(let e): self.error = e.localizedDescription; status = "Ошибка экспорта"
            }
        }
    }
    func chooseBatchFolder(count: Int) {
        guard !exporting, hasCLI else { return }
        guard count >= 2 && count <= 1000 && recipe.seed >= 0 && recipe.seed + count <= 1_000_000_001 else {
            error = ui("Число вариантов или начальный seed выходит за допустимые пределы."); return
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.prompt = ui("Экспортировать сюда"); panel.message = ui("Будет создана новая папка с вариантами.")
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        exportBatch(to: folder, count: count)
    }
    func exportBatch(to folder: URL, count: Int) {
        guard !exporting, hasCLI, count >= 2, count <= 1000,
              recipe.seed >= 0, recipe.seed + count <= 1_000_000_001 else { return }
        let current = localized(recipe), executable = cli, temp = tmp, image = sourceImage, inputs = inputMaps, mode = backend
        let job = JobTicket()
        exportTicket = job; exporting = true; batchProgress = 0; batchTotal = count
        let suffix = ui("варианты")
        status = "Пакетный экспорт"
        exportWork = Task { [weak self] in
            guard let self = self else { return }
            let result = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                do {
                    let output = try Self.runVariations(current, executable: executable, temp: temp, folder: folder,
                                                        image: image, inputs: inputs, count: count, ticket: job, backend: mode, suffix: suffix) { progress in
                        Task { @MainActor [weak self = self] in
                            guard let self = self, self.exportTicket === job, self.exporting else { return }
                            self.batchProgress = progress
                        }
                    }
                    return .success(output)
                } catch { return .failure(error) }
            }.value
            guard !Task.isCancelled, exportTicket === job else { return }
            exporting = false; batchTotal = 0
            switch result {
            case .success(let url): status = "Варианты экспортированы · " + SurfaceRenderer.backend(url.appendingPathComponent("0")); NSWorkspace.shared.activateFileViewerSelecting([url])
            case .failure(let e): self.error = e.localizedDescription; status = "Ошибка экспорта"
            }
        }
    }
    nonisolated static func runVariations(_ recipe: Recipe, executable: URL, temp: URL, folder: URL,
                                         image: Data?, inputs: [String: Data], count: Int, ticket: JobTicket, backend: String = "auto", suffix: String = "variations",
                                         progress: @escaping @Sendable (Int) -> Void) throws -> URL {
        let fm = FileManager.default, id = UUID().uuidString
        let work = temp.appendingPathComponent(id, isDirectory: true)
        let staging = folder.appendingPathComponent(".TextureForge-" + id, isDirectory: true)
        defer {
            try? fm.removeItem(at: work)
            // A Metal worker may still be finishing a PNG when the CLI exits.
            // Rename the failed batch first so new writes cannot race directory removal.
            if fm.fileExists(atPath: staging.path) {
                let discarded = folder.appendingPathComponent(".TextureForge-" + UUID().uuidString, isDirectory: true)
                do {
                    try fm.moveItem(at: staging, to: discarded)
                    try? fm.removeItem(at: discarded)
                } catch {
                    try? fm.removeItem(at: staging)
                }
            }
        }
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        let recipeURL = work.appendingPathComponent("recipe.json")
        try JSONEncoder().encode(recipe).write(to: recipeURL, options: .atomic)
        var args = ["variations", "--recipe", recipeURL.path, "--out", staging.path,
                    "--size", String(recipe.resolution), "--seed", String(recipe.seed), "--count", String(count), "--backend", backend]
        if let image = image {
            let url = work.appendingPathComponent("basecolor.png")
            try image.write(to: url); args += ["--input", url.path]
        }
        for key in ["height", "roughness", "mask"] {
            if let data = inputs[key] {
                let url = work.appendingPathComponent(key + ".png")
                try data.write(to: url); args += ["--" + key + "-input", url.path]
            }
        }
        let process = Process(), stdout = Pipe(), stderr = Pipe()
        process.executableURL = executable; process.arguments = args
        process.standardOutput = stdout; process.standardError = stderr
        try ticket.start(process)
        var pending = "", diagnostic = ""
        while true {
            let chunk = stderr.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            pending += String(decoding: chunk, as: UTF8.self)
            while let newline = pending.firstIndex(of: "\n") {
                let line = String(pending[..<newline])
                pending.removeSubrange(...newline)
                let parts = line.split(separator: "/")
                if parts.count == 2, let completed = Int(parts[0]), Int(parts[1]) == count {
                    progress(min(count, completed))
                } else { diagnostic += line + "\n" }
            }
        }
        let output = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit(); ticket.finish()
        try ticket.check()
        guard process.terminationStatus == 0 else {
            let message = diagnostic + pending + String(decoding: output, as: UTF8.self)
            throw NSError(domain: "TextureForge", code: Int(process.terminationStatus), userInfo: [NSLocalizedDescriptionKey: message])
        }
        var name = recipe.name.replacingOccurrences(of: "/", with: "-")
        if name.isEmpty || name == "." || name == ".." { name = "TextureForge" }
        var destination = folder.appendingPathComponent(name + " — " + suffix, isDirectory: true)
        if fm.fileExists(atPath: destination.path) {
            destination = folder.appendingPathComponent(name + " — " + suffix + "-" + String(id.prefix(6)), isDirectory: true)
        }
        try ticket.check()
        try fm.moveItem(at: staging, to: destination)
        progress(count)
        return destination
    }

}
