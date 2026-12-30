import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum StudioTool: String, CaseIterable {
    case pick = "Выбор", paint = "Кисть", decal = "Декаль"
    var symbol: String {
        switch self {
        case .pick: return "cursorarrow"
        case .paint: return "paintbrush.pointed"
        case .decal: return "seal"
        }
    }
}

struct StudioCamera: Equatable {
    var orbit = Orbit()
    var target = SIMD3<Float>.zero
    var focusScale = 1.0

    init(mesh: StudioMesh? = nil) {
        guard let mesh else { return }
        let dimensions = mesh.bounds.maximum - mesh.bounds.minimum
        if dimensions.z > mesh.bounds.span * 0.6 {
            orbit = Orbit(yaw: -0.5, pitch: 0.23, distance: 7.6)
        }
    }
}

@MainActor
final class MaterialStudio: ObservableObject {
    struct Snapshot {
        var kit: StudioKit
        var variant, reference, part, layer: String
    }

    let executable: URL
    let example: URL
    let root: URL
    let recovery: URL
    var language = AppLanguage.system
    @Published private(set) var project: StudioProject?
    @Published private(set) var url: URL?
    @Published var saved: StudioKit?
    @Published var variant = ""
    @Published var reference = ""
    @Published var selected = ""
    @Published var layerID = ""
    @Published var camera = StudioCamera()
    @Published var isolated = false
    @Published var channel = "material"
    @Published var rig = 0
    @Published var exposure = 1.0
    @Published var tool = StudioTool.pick
    @Published var showLayers = false
    @Published var movingDecal = false
    @Published var brush = StudioLayer()
    @Published var stamp = StudioLayer(kind: "decal", effect: "gild")
    @Published var shared = false
    @Published var maps: [String: [String: StudioMaps]] = [:]
    @Published var loading = false
    @Published var previewing = false
    @Published var exporting = false
    @Published var progress = 0
    @Published var total = 0
    @Published var status = "Готово"
    @Published var error: String?
    @Published var renderIssue: String?
    @Published var showsMaterialNotice = false
    @Published var undoStack: [Snapshot] = []
    @Published var redoStack: [Snapshot] = []
    private var diskContents: Data?
    private var lastKey = "", lastTime = Date.distantPast
    private var loadJob: JobTicket?
    private var previewJob: JobTicket?
    private var exportJob: JobTicket?
    private var previewTask: Task<Void, Never>?
    private var recoveryTask: Task<Void, Never>?

    init(engine: URL, temporary: URL, support: URL) {
        executable = engine.appendingPathComponent("bin/textureforge")
        example = engine.appendingPathComponent("studio/atelier.json")
        root = temporary
        recovery = support.appendingPathComponent("MaterialStudio/Recovery.json")
    }

    var dirty: Bool { project?.kit != saved }
    var busy: Bool { loading || previewing || exporting }
    var parts: [StudioPart] { project?.kit.parts ?? [] }
    var part: StudioPart? { parts.first { $0.id == selected } }
    var material: StudioMaterial? { part.flatMap { project?.kit.material($0, variant) } }
    var layers: [StudioLayer] { part?.layers.filter { $0.applies(to: variant) } ?? [] }
    var editing: StudioLayer? {
        if tool == .paint { return brush }
        if tool == .decal { return stamp }
        return layers.first { $0.id == layerID }
    }
    var span: Double { Double(project?.mesh.bounds.span ?? 1) }
    var currentMaps: [String: StudioMaps] { maps[variant] ?? [:] }

    func ui(_ key: String) -> String { language.text(key) }
    func describe(_ error: Error) -> String { (error as? StudioIssue)?.message(language) ?? error.localizedDescription }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["textureforge","json","obj","fbx","glb","gltf","blend"].compactMap { UTType(filenameExtension: $0) }
        panel.message = ui("Откройте проект JSON или модель с UV. Для FBX, glTF, BLEND и подготовки OBJ нужен Blender.")
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    func start() {
        guard project == nil, !loading else { return }
        open(FileManager.default.fileExists(atPath: recovery.path) ? recovery : example)
    }

    private func confirmReplace() -> Bool {
        guard dirty else { return true }
        let alert = NSAlert()
        alert.messageText = ui("Сохранить изменения проекта?")
        alert.informativeText = project?.kit.name ?? ""
        alert.addButton(withTitle: ui("Сохранить"))
        alert.addButton(withTitle: ui("Отмена"))
        alert.addButton(withTitle: ui("Не сохранять"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return save()
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    func open(_ file: URL) {
        guard !exporting, !loading, file.isFileURL else { return }
        if project == nil, file != recovery, FileManager.default.fileExists(atPath: recovery.path) {
            // A file drop can enter Studio before start() has restored the previous session.
            let alert = NSAlert()
            alert.messageText = ui("Восстановить несохранённый проект?")
            alert.informativeText = ui("При открытии другой модели резервная копия будет удалена.")
            alert.addButton(withTitle: ui("Восстановить"))
            alert.addButton(withTitle: ui("Отмена"))
            alert.addButton(withTitle: ui("Открыть другую модель"))
            switch alert.runModal() {
            case .alertFirstButtonReturn: open(recovery); return
            case .alertThirdButtonReturn: break
            default: return
            }
        }
        guard confirmReplace() else { return }
        loadJob?.cancel()
        let job = JobTicket(), work = root, cli = executable
        loadJob = job
        loading = true
        status = "Загрузка модели"
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try StudioProject.open(file, root: work, executable: cli, ticket: job) }
            }.value
            guard loadJob === job else {
                if case .success(let discarded) = result { try? FileManager.default.removeItem(at: discarded.home) }
                return
            }
            loading = false
            loadJob = nil
            switch result {
            case .success(let next):
                cancelPreview()
                recoveryTask?.cancel()
                if file != recovery { removeRecovery() }
                if let old = project { try? FileManager.default.removeItem(at: old.home) }
                project = next
                project?.sourceJSON = nil
                saved = file == recovery ? nil : next.kit
                url = ["json", "textureforge"].contains(file.pathExtension.lowercased()) && file != example && file != recovery ? file : nil
                diskContents = url == nil ? nil : next.sourceJSON
                lastKey = ""; error = nil
                showsMaterialNotice = file.pathExtension.lowercased() == "obj" && next.mesh.hasMaterialLibrary
                undoStack = []; redoStack = []; maps = [:]
                variant = next.kit.variants[0].id
                selected = next.kit.parts[0].id
                camera = StudioCamera(mesh: next.mesh); reference = ""; channel = "material"
                isolated = false; showLayers = false; shared = false; rig = 0; exposure = 1
                chooseTool(.pick)
                brush = StudioLayer(radius: min(99000, span * 0.024))
                stamp = StudioLayer(kind: "decal", effect: "gild", radius: min(99000, span * 0.1))
                schedulePreview()
            case .failure(let issue):
                error = describe(issue)
                status = "Не удалось открыть проект"
            }
        }
    }

    func newProject() {
        guard !exporting, !loading, confirmReplace() else { return }
        cancel()
        recoveryTask?.cancel()
        removeRecovery()
        if let old = project { try? FileManager.default.removeItem(at: old.home) }
        project = nil; saved = nil; url = nil; maps = [:]
        diskContents = nil; lastKey = ""; error = nil; showsMaterialNotice = false
        variant = ""; reference = ""; selected = ""; channel = "material"
        chooseTool(.pick)
        undoStack = []; redoStack = []; renderIssue = nil; status = "Готово"
    }

    func save(to destination: URL, confirmed: Bool = false) throws {
        guard let project, !loading else { throw StudioIssue("Сначала откройте модель") }
        if !confirmed && destination == url && (try? Data(contentsOf: destination)) != diskContents {
            throw StudioIssue("Проект изменился на диске. Сохраните копию через «Сохранить как…».")
        }
        if destination.pathExtension.lowercased() == "textureforge" {
            diskContents = try project.savePortable(to: destination, executable: executable)
        } else {
            diskContents = try project.save(to: destination)
        }
        lastKey = ""
        url = destination
        saved = project.kit
        recoveryTask?.cancel()
        removeRecovery()
        status = "Проект сохранён"
    }

    @discardableResult
    func save(as copy: Bool = false) -> Bool {
        guard let project, !loading else { return false }
        var target = url
        if copy || target == nil {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = project.kit.name.replacingOccurrences(of: "/", with: "-") + ".textureforge"
            panel.allowedContentTypes = [UTType(filenameExtension: "textureforge") ?? .json, .json]
            panel.message = ui("Файл .textureforge содержит модель и все карты. При сохранении в JSON они лежат рядом.")
            guard panel.runModal() == .OK else { return false }
            target = panel.url
        }
        guard let target else { return false }
        do { try save(to: target, confirmed: copy); return true }
        catch { self.error = describe(error); return false }
    }

    private func cleanupRecoveryAssets(keeping: Set<String>) {
        let folder = recovery.deletingLastPathComponent()
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])) ?? []
        for file in files {
            guard ["obj", "png"].contains(file.pathExtension.lowercased()),
                  !keeping.contains(file.lastPathComponent),
                  let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                  info.isRegularFile == true, info.isSymbolicLink != true else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }
    private func removeRecovery() {
        try? FileManager.default.removeItem(at: recovery)
        cleanupRecoveryAssets(keeping: [])
    }

    private func scheduleRecovery() {
        recoveryTask?.cancel()
        recoveryTask = Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            recoverableCopy()
        }
    }

    private func recoverableCopy() {
        guard let project else { return }
        if !dirty { removeRecovery(); return }
        do {
            try FileManager.default.createDirectory(at: recovery.deletingLastPathComponent(), withIntermediateDirectories: true)
            try project.save(to: recovery)
            if let data = try? Data(contentsOf: recovery), let saved = try? StudioKit.decode(data) {
                cleanupRecoveryAssets(keeping: saved.images.union([saved.model]))
            }
        } catch { status = "Не удалось создать резервную копию" }
    }

    func shutdown() {
        recoveryTask?.cancel()
        recoverableCopy()
        exportJob?.cancel()
        loadJob?.cancel()
        cancelPreview()
    }

    func chooseExport() {
        guard let project, !loading, !exporting else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = ui("Экспортировать сюда")
        panel.message = String(format: ui("Будет создана новая папка. Поверхностей — %d, вариантов — %d, размер карт — %d пикс."),
                               project.kit.parts.count, project.kit.variants.count, project.kit.resolution)
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        export(to: folder) { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
    }

    func export(to folder: URL, onSuccess: @escaping (URL) -> Void) {
        guard let project, !loading, !exporting else { return }
        let job = JobTicket(), cli = executable
        exportJob = job
        exporting = true
        progress = 0; total = project.kit.parts.count * project.kit.variants.count
        status = "Экспорт комплекта"
        let report = reporter(job)
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try StudioEngine.export(project, executable: cli, folder: folder, ticket: job, progress: report) }
            }.value
            guard exportJob === job else { return }
            exporting = false
            exportJob = nil
            switch result {
            case .success(let output): status = "Экспорт завершён"; onSuccess(output)
            case .failure(let issue): error = describe(issue); status = "Ошибка экспорта"
            }
        }
    }

    private func reporter(_ job: JobTicket) -> StudioEngine.Progress {
        { [weak self] done, count in
            Task { @MainActor in
                guard let self, (self.exportJob ?? self.previewJob) === job else { return }
                self.progress = done; self.total = count
            }
        }
    }

    func schedulePreview() {
        cancelPreview()
        guard let project else { return }
        let job = JobTicket(), cli = executable
        let ids = [variant, reference].filter { !$0.isEmpty }
        maps = maps.filter { ids.contains($0.key) }
        let previous = maps
        previewing = true; previewJob = job; renderIssue = nil
        if !exporting { total = 0; progress = 0; status = "Обновление превью" }
        let report = reporter(job)
        previewTask = Task {
            try? await Task.sleep(nanoseconds: 100_000_000)
            guard !Task.isCancelled else { return }
            for id in ids {
                let result = await Task.detached(priority: .userInitiated) {
                    Result { try StudioEngine.preview(project, executable: cli, variant: id, previous: previous[id] ?? [:],
                                                      ticket: job, progress: report) }
                }.value
                guard !Task.isCancelled, previewJob === job else { return }
                switch result {
                case .success(let updated): maps[id] = updated
                case .failure(let issue): renderIssue = describe(issue)
                }
            }
            previewing = false; previewJob = nil
            if !exporting { status = renderIssue == nil ? "Превью обновлено" : "Ошибка превью" }
        }
    }

    private func cancelPreview() {
        previewTask?.cancel()
        previewJob?.cancel()
        previewJob = nil; previewing = false
    }

    func cancel() {
        if exporting {
            exportJob?.cancel()
            exportJob = nil; exporting = false; status = "Экспорт отменён"
        } else if loading {
            loadJob?.cancel()
            loadJob = nil; loading = false; status = "Загрузка отменена"
        } else {
            cancelPreview()
            renderIssue = ui("Обновление отменено")
            status = "Обновление отменено"
        }
    }

    private var snapshot: Snapshot? {
        project.map { .init(kit: $0.kit, variant: variant, reference: reference, part: selected, layer: layerID) }
    }

    func edit(_ key: String = "", _ change: (inout StudioKit) throws -> Void) {
        guard let before = snapshot, !loading else { return }
        var kit = before.kit
        do { try change(&kit) } catch { self.error = describe(error); return }
        guard before.kit != kit else { return }
        let now = Date(), group = [variant, selected, layerID, key].joined(separator: "/")
        if key.isEmpty || group != lastKey || now.timeIntervalSince(lastTime) >= 0.7 {
            undoStack.append(before)
            if undoStack.count > 80 { undoStack.removeFirst() }
        }
        lastKey = group; lastTime = now
        redoStack.removeAll()
        project?.kit = kit
        schedulePreview()
        scheduleRecovery()
    }

    private func restore(_ snapshot: Snapshot) {
        project?.kit = snapshot.kit
        variant = snapshot.variant
        reference = snapshot.reference
        selected = snapshot.part
        chooseTool(.pick)
        reconcileTools()
        layerID = snapshot.layer
        if !layerID.isEmpty { showLayers = true }
        if reference == variant || !snapshot.kit.variants.contains(where: { $0.id == reference }) { reference = "" }
        lastKey = ""
        schedulePreview()
        scheduleRecovery()
    }

    func undo() {
        guard !loading, let current = snapshot, let before = undoStack.popLast() else { return }
        redoStack.append(current)
        restore(before)
    }
    func redo() {
        guard !loading, let current = snapshot, let after = redoStack.popLast() else { return }
        undoStack.append(current)
        restore(after)
    }
}
