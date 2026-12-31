import Foundation
import AppKit

struct CheckFailure: Error, CustomStringConvertible {
    let description: String
}

final class ProgressLog: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Int] = []
    func record(_ value: Int) { lock.lock(); values.append(value); lock.unlock() }
    func contains(_ expected: Set<Int>) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return expected.isSubset(of: Set(values))
    }
}

@main
struct Checks {
    @MainActor static func require(_ value: @autoclosure () -> Bool, _ message: String) throws {
        if !value() { throw CheckFailure(description: message) }
    }
    @MainActor static func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<300 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        throw CheckFailure(description: "Timeout")
    }
    @MainActor static func checkHairStudio(_ editor: Editor, folder: URL) async throws {
        let previous = editor.recipe
        let legacy = try Recipe.decode(Data(#"{"version":1,"name":"Old hair","generator":"hair","pattern":"hair"}"#.utf8))
        let oldData = try JSONEncoder().encode(ProjectFile(recipe: legacy, variants: [], sourceImage: nil))
        let oldProject = try JSONDecoder().decode(ProjectFile.self, from: oldData)
        try require(!oldProject.recipe.isHairCard && oldProject.recipe.thickness == nil, "Legacy project")
        try require(editor.hairPresets.map(\.pattern) == Recipe.cardPatterns, "All five card presets")
        editor.enterHairStudio()
        try require(editor.showsHairStudio && editor.recipe.pattern == "locks", "Open Hair Studio")
        editor.undo()
        try require(!editor.showsHairStudio && editor.recipe == previous, "Return to previous material")
        editor.redo()
        try await wait { !editor.busy }
        try require(editor.showsHairStudio && HairMap.allCases.allSatisfy { editor.maps.images[$0.rawValue] != nil },
                    "Hair channels: " + editor.statusText)
        let initial = editor.recipe
        editor.useGeneralEditor = true
        editor.enterHairStudio()
        try require(editor.recipe == initial && editor.showsHairStudio, "3D round trip")
        editor.addVariant()
        editor.edit("color") { $0.color = "#002233"; $0.accent = "#EE7929" }
        editor.edit("card") {
            $0.thickness = 0.63; $0.clump = 0.12; $0.curl = 0.91; $0.taper = 0.37
            $0.flyaway = 0.63; $0.grayness = 0.38; $0.spread = 0.43; $0.seed = 270; $0.mirror = true
            $0.resolution = 256
        }
        for i in 1...23 { editor.edit("density") { $0.scale = i } }
        try await wait { !editor.busy }
        let card = editor.recipe
        let liveMaps = editor.maps
        try require(card.scale == 23 && editor.maps.images["flow"]?.width == 256, "Refine latest draft")
        editor.compareVariant(editor.variants.last!)
        try await wait { editor.compareMaps.images["strand"] != nil || editor.compare == nil }
        try require(editor.compare == initial && editor.compareMaps.images["strand"] != nil, "Compare cards")
        editor.closeComparison()
        let projectFile = folder.appendingPathComponent("card.textureforge")
        let recipeFile = folder.appendingPathComponent("card.json")
        try editor.writeProject(to: projectFile)
        try editor.writeRecipe(to: recipeFile)
        editor.selectPreset(legacy)
        editor.openURL(projectFile)
        try require(editor.showsHairStudio && editor.recipe == card && editor.variants.last?.recipe == initial, "Card project round trip")
        editor.useGeneralEditor = true
        editor.receiveDrop([recipeFile])
        try await wait { !editor.busy }
        try require(editor.showsHairStudio && editor.recipe == card && editor.variants.isEmpty, "Card JSON round trip")
        var output: URL?
        editor.exportMaps(to: folder, unity: false) { output = $0 }
        try await wait { !editor.exporting }
        guard let output else { throw CheckFailure(description: "Hair export: " + (editor.error ?? "")) }
        let result = SurfaceRenderer.load(directory: output)
        let exported = try Recipe.decode(Data(contentsOf: output.appendingPathComponent("recipe.json")))
        try require(exported.scale == card.scale && exported.curl == card.curl && exported.grayness == card.grayness && exported.mirror == true, "Export settings")
        for file in ["card.obj", "card_lod1.obj", "card_lod2.obj", "card.mtl"] {
            try require(FileManager.default.fileExists(atPath: output.appendingPathComponent(file).path), "Missing " + file)
        }
        for map in HairMap.allCases {
            let key = map.rawValue
            guard let actual = result.images[key], let expected = editor.maps.images[key],
                  let a = actual.dataProvider?.data, let b = expected.dataProvider?.data,
                  let live = liveMaps.images[key]?.dataProvider?.data else {
                throw CheckFailure(description: "Missing preview/export: " + key)
            }
            try require(actual.width == 256 && (a as Data) == (b as Data), "Preview/export mismatch: " + key)
            try require((live as Data) == (a as Data), "Stale draft after rapid edits: " + key)
        }
        print("PASS Hair Studio: entry, undo/redo, editing, rapid changes, comparison, v1, project, JSON, seven preview/export matches")
    }
    @MainActor static func checkDocumentLifecycle(_ root: URL, folder: URL) async throws {
        let support = folder.appendingPathComponent("lifecycle", isDirectory: true)
        let suite = "TextureForgeLifecycle-" + UUID().uuidString
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: support) }
        let editor = Editor(supportDirectory: support, preferences: preferences)
        editor.shouldConfirmUnsavedChanges = false
        try require(!editor.hasUnsavedChanges, "Fresh editor is clean")
        editor.edit("lifecycle") { $0.roughness = 0.73 }
        try require(editor.hasUnsavedChanges, "Edit marks the document dirty")
        // Shutdown must flush the debounced autosave without waiting one second.
        editor.shutdown()
        let restored = Editor(supportDirectory: support, preferences: preferences)
        defer { restored.shutdown() }
        restored.shouldConfirmUnsavedChanges = false
        try require(abs(restored.recipe.roughness - 0.73) < 0.0001, "Shutdown flushed autosave")
        try require(restored.hasUnsavedChanges, "Recovered autosave stays marked unsaved")
        let missing = folder.appendingPathComponent("missing-model.obj").path
        let project = ProjectFile(recipe: restored.recipe, variants: [], sourceImage: nil, inputMaps: nil,
                                  modelPath: missing, surface: Surface.model.rawValue)
        let projectFile = folder.appendingPathComponent("missing-model.textureforge")
        try JSONEncoder().encode(project).write(to: projectFile, options: .atomic)
        restored.openURL(projectFile)
        try require(restored.shape == .sphere && restored.unresolvedModelPath == missing && !restored.hasUnsavedChanges,
                    "Missing model falls back without discarding its path")
        restored.save()
        let saved = try ProjectFile.decode(Data(contentsOf: projectFile))
        try require(saved.modelPath == missing, "Saving preserves an unavailable model path")
        let invalidRecipe = Data(#"{"version":1,"name":"Future","generator":"metal","pattern":"plain","futureField":true}"#.utf8)
        try require((try? Recipe.decode(invalidRecipe)) == nil, "Unknown recipe fields are rejected")
        var invalidProject = try JSONSerialization.jsonObject(with: Data(contentsOf: projectFile)) as! [String: Any]
        invalidProject["futureField"] = true
        try require((try? ProjectFile.decode(JSONSerialization.data(withJSONObject: invalidProject))) == nil,
                    "Unknown project fields are rejected")
        print("PASS document lifecycle: dirty state, shutdown autosave flush, unresolved model path, strict project fields")
    }

    @MainActor static func main() async {
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TEXTUREFORGE_CAPTURE_ROOT"]!)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("TextureForgeChecks-" + UUID().uuidString)
        let suite = "TextureForgeTests-" + UUID().uuidString
        let preferences = UserDefaults(suiteName: suite)!
        let editor = Editor(supportDirectory: folder, preferences: preferences)
        editor.shouldConfirmUnsavedChanges = false
        defer { preferences.removePersistentDomain(forName: suite); editor.shutdown(); try? FileManager.default.removeItem(at: folder) }
        do {
            try await checkCombat(editor.composer.executable, folder:folder)
            if ProcessInfo.processInfo.environment["TF_CHECK_VFX_ONLY"] == "1" {
                try await checkVFX(folder)
                try checkComposer(folder)
                return
            }
            try require(editor.library.count == 150, "Library")
            try require(editor.materialIndex.images.count == editor.library.count, "All swatches available")
            for url in editor.materialIndex.images.values {
                try require(NSImage(contentsOf: url)?.isValid == true, "Unreadable swatch " + url.lastPathComponent)
            }
            try require(editor.browse(scope: .fresh, category: "", text: "", alphabetical: false).count == 93, "New in 0.5")
            let featured = editor.browse(scope: .all, category: "", text: "", alphabetical: false)
            try require(featured.prefix(MaterialIndex.showcase.count).compactMap { editor.keysByName[$0.name] } == MaterialIndex.showcase, "Showcase IDs")
            let feathers = editor.browse(scope: .all, category: "feather", text: "FLIGHT перья", alphabetical: true)
            try require(feathers.count == 1, "Bilingual token search")
            editor.toggleLibrary()
            try require(editor.inLibrary && editor.libraryFocus == MaterialIndex.showcase[0], "Open gallery")
            editor.toggleLibrary()
            editor.rememberMaterial(feathers[0])
            editor.rememberMaterial(featured[0])
            editor.rememberMaterial(feathers[0])
            try require(!editor.inLibrary && editor.browse(scope: .recent, category: "", text: "", alphabetical: false) == [feathers[0], featured[0]], "Recent materials")
            print("PASS Material Library: 150 previews, 93 new, showcase, bilingual search, history")
            try await wait { !editor.busy }
            try require(editor.maps.images["basecolor"] != nil && editor.maps.images["height"] != nil, "Full maps")
            let originalRecipe = editor.recipe
            let initialFavorites = editor.favorites
            try require(AppLanguage.systemLanguage(["en-GB"]) == .en && AppLanguage.systemLanguage(["ru-RU"]) == .ru, "System language")
            try require(AppLanguage.systemLanguage(["es-ES"]) == .en, "Unsupported locale fallback")
            editor.language = .en
            try require(editor.ui("Библиотека") == "Library" && editor.displayName == "Order’s Gold Inlay", "English labels")
            try require(editor.statusText.hasPrefix("Preview updated"), "Translated live status")
            let catalog = PresetCatalog.load(root: root)
            try require(catalog.presets.count == editor.library.count, "All presets translated")
            let english = editor.library.map { editor.localized($0) }
            try require(Set(english.map(\.name)).count == english.count, "Distinct English names")
            for item in english {
                try require(!item.description.isEmpty && (item.description + item.name).range(of: "[А-Яа-яЁё]",options: .regularExpression) == nil, "English metadata")
                try require(editor.library.contains(editor.localized(item, in: .ru)), "Bilingual recipe roundtrip")
            }
            for (generator, patterns) in editor.patterns {
                for pattern in patterns {
                    let english = editor.patternLabel(generator, pattern)
                    let key = editor.materialIndex.title(generator + "." + pattern, .ru) ?? PatternCatalog.title(pattern)
                    try require(key != pattern && (key == "OpenSimplex" || english != key), "Pattern label: " + pattern)
                }
            }
            editor.category = "metal"
            editor.query = "лунная печать"
            try require(editor.filtered.count == 1, "Russian search in English")
            editor.query = "Moon Sigil"
            editor.favoritesOnly = true
            editor.language = .ru
            try require(editor.filtered.count == 1 && editor.displayName == originalRecipe.name, "Favorites and search survive switch")
            try require(editor.recipe == originalRecipe && editor.favorites == initialFavorites && editor.undoStack.isEmpty, "Switch preserves user data")
            editor.language = .en
            editor.category = ""; editor.query = ""; editor.favoritesOnly = false
            let restored = Editor(supportDirectory: folder, preferences: preferences)
            try require(restored.language == .en, "Saved language")
            restored.shutdown()
            try require(editor.shaderProfiles.count == 17, "Unity catalog")
            try require(editor.shaderProfiles.allSatisfy { $0.name(in: .en) != $0.name(in: .ru) }, "Profile labels")
            editor.edit("shader") { $0.shader = "metal" }
            let encodedProfile = try JSONEncoder().encode(editor.recipe)
            let unityRecipe = try JSONDecoder().decode(Recipe.self, from: encodedProfile)
            try require(unityRecipe.shader == "metal", "Preserve profile across a save")
            var outputs = [URL]()
            for unity in [true, false] {
                editor.exportMaps(to: folder, unity: unity) { outputs.append($0) }
                try await wait { !editor.exporting }
                try require(editor.error == nil, "Material export: " + (editor.error ?? ""))
            }
            try require(outputs.count == 2 && outputs[0] != outputs[1], "Export must keep the previous material")
            let unity = outputs[0]
            let sidecar = try JSONSerialization.jsonObject(with: Data(contentsOf: unity.appendingPathComponent("shader.json"))) as? [String:Any]
            try require(sidecar?["id"] as? String == "metal" && !FileManager.default.fileExists(atPath: unity.appendingPathComponent("roughness.png").path), "Compact Unity export")
            try require(FileManager.default.fileExists(atPath: outputs[1].appendingPathComponent("roughness.png").path), "Full export keeps editable maps")
            let published = try Recipe.decode(Data(contentsOf: unity.appendingPathComponent("recipe.json")))
            try require(published.shader == unityRecipe.shader && published.seed == unityRecipe.seed, "Published recipe")
            editor.undo()
            try require(editor.recipe == originalRecipe, "Undo shader choice")
            editor.nameBinding.wrappedValue = "Шёлк / Custom"
            editor.language = .ru
            try require(editor.displayName == "Шёлк / Custom", "Custom name in Russian")
            editor.language = .en
            try require(editor.displayName == "Шёлк / Custom", "Custom name in English")
            editor.undo()
            try require(editor.recipe == originalRecipe, "Undo after switching")
            print("PASS English and Russian, system fallback, preset translations, search, favorites, persistence and undo")
            for mode in ["metal", "cpu"] {
                editor.backend = mode
                try await wait { !editor.busy }
                try require(editor.maps.backend.lowercased() == mode, "Preview backend " + mode)
            }
            editor.backend = "auto"
            let original = editor.recipe
            editor.edit("roughness") { $0.roughness = 0.76 }
            try require(editor.recipe.roughness == 0.76, "Edit")
            editor.undo(); try require(editor.recipe == original, "Undo")
            editor.redo(); try require(editor.recipe.roughness == 0.76, "Redo")
            editor.setGenerator("wood")
            try require(editor.recipe.generator == "wood" && (editor.patterns["wood"] ?? []).contains(editor.recipe.pattern), "Pattern selection")
            for i in 0..<12 { editor.edit("rapid") { $0.seed = i } }
            try await wait { !editor.busy }
            try require(editor.maps.images["normal"] != nil, "Cancelled preview recovery")
            let png = NSBitmapImageRep(cgImage: editor.maps.images["basecolor"]!).representation(using: .png, properties: [:])!
            editor.setImage(png)
            editor.filterImage("seamless")
            try await wait { !editor.filtering && !editor.busy }
            try require(editor.sourceImage != nil, "Image filter")
            let imageFile = folder.appendingPathComponent("map.png")
            try png.write(to: imageFile)
            editor.receiveDrop([imageFile])
            try require(editor.dropPrompt && editor.pendingDrop == imageFile, "Image drop")
            editor.assignDrop(.height)
            try await wait { editor.inputMaps["height"] != nil && !editor.busy }
            editor.setImage(png, kind: .roughness)
            editor.setImage(png, kind: .mask)
            try await wait { !editor.busy }
            editor.addVariant()
            let variant = editor.variants[0]
            try require(variant.inputMaps.count == 3 && variant.sourceImage != nil, "Variant maps")
            editor.removeImage(.basecolor)
            editor.removeImage(.height)
            editor.removeImage(.roughness)
            editor.importImage(at: imageFile, kind: .height)
            editor.importImage(at: imageFile, kind: .roughness)
            try await wait { editor.inputMaps["height"] != nil && editor.inputMaps["roughness"] != nil }
            let file = folder.appendingPathComponent("test.textureforge")
            try editor.writeProject(to: file)
            let saved = try JSONDecoder().decode(ProjectFile.self, from: Data(contentsOf: file))
            try require(saved.recipe == editor.recipe && saved.sourceImage == editor.sourceImage && saved.variants.count == 1 && saved.variants[0].inputMaps.count == 3, "Project roundtrip")
            editor.openURL(file)
            try require(editor.recipe == saved.recipe, "Open")
            editor.compareVariant(variant)
            try await wait { editor.compareMaps.images["basecolor"] != nil }
            editor.closeComparison()
            try require(editor.compare == nil, "Close comparison")
            editor.applyVariant(variant)
            try require(editor.sourceImage != nil && editor.inputMaps.count == 3, "Apply variant sources")
            editor.undo()
            try require(editor.recipe == saved.recipe && editor.sourceImage == saved.sourceImage &&
                        editor.inputMaps == saved.inputMaps, "Undo restores all previous inputs")
            editor.redo()
            try require(editor.recipe == variant.recipe && editor.sourceImage == variant.sourceImage &&
                        editor.inputMaps == variant.inputMaps, "Redo restores all variant inputs")
            editor.save()
            let updated = try JSONDecoder().decode(ProjectFile.self, from: Data(contentsOf: file))
            try require(editor.projectURL == file && updated.inputMaps == variant.inputMaps &&
                        updated.sourceImage == variant.sourceImage, "Save reuses the open project path")
            let obj = folder.appendingPathComponent("triangle.obj")
            try "v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n".write(to: obj, atomically: true, encoding: .utf8)
            editor.receiveDrop([obj])
            try require(editor.shape == .model && editor.importedURL == obj, "Scene drop")
            let stage = SceneStage()
            try stage.loadModel(obj)
            try require(stage.loadedURL == obj, "Scene geometry")
            let executableForBatch = root.appendingPathComponent("bin/textureforge")
            var small = editor.localized(original, in: .en); small.resolution = 32; small.seed = 100
            let progress = ProgressLog()
            let batchFolder = try await Task.detached {
                try Editor.runVariations(small, executable: executableForBatch, temp: folder, folder: folder,
                                         image: png, inputs: ["height": png], count: 3, ticket: JobTicket()) { progress.record($0) }
            }.value
            try require(batchFolder.lastPathComponent == small.name + " — variations", "English batch name")
            try require(progress.contains([1, 2, 3]), "Batch progress")
            for index in 0..<3 {
                let output = batchFolder.appendingPathComponent(String(index))
                let r = try Recipe.decode(Data(contentsOf: output.appendingPathComponent("recipe.json")))
                try require(r.name == small.name && r.seed == 100 + index && FileManager.default.fileExists(atPath: output.appendingPathComponent("normal.png").path), "Batch output")
            }
            for delay: UInt64 in [5_000_000, 150_000_000, 290_000_000] {
                let ticket = JobTicket()
                var heavy = small; heavy.resolution = 2048
                let cancelled = Task.detached { () -> Bool in
                    do {
                        _ = try Editor.runVariations(heavy, executable: executableForBatch, temp: folder, folder: folder,
                                                     image: nil, inputs: [:], count: 100, ticket: ticket) { _ in }
                        return false
                    } catch { return true }
                }
                try await Task.sleep(nanoseconds: delay)
                ticket.cancel()
                let didCancel = await cancelled.value
                try require(didCancel, "Batch cancellation")
                let staging = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix(".TextureForge-") }
                try require(staging.isEmpty, "Batch cleanup after \(delay) ns")
            }
            let executable = root.appendingPathComponent("bin/textureforge")
            let presets = root.appendingPathComponent("presets")
            let inherited = try Recipe.decode(Data("{\"extends\":\"ash\",\"name\":\"Inherited\",\"seed\":123}".utf8), presets: presets)
            try require(inherited.name == "Inherited" && inherited.seed == 123 && inherited.generator == "wood", "Inherited recipe")
            var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(inherited)) as! [String: Any]
            old["version"] = 0; old["size"] = old.removeValue(forKey: "resolution")
            let upgraded = try Recipe.decode(JSONSerialization.data(withJSONObject: old))
            try require(upgraded == inherited, "Version zero migration")
            let files = try FileManager.default.contentsOfDirectory(at: presets, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
            for file in files {
                let recipe = try Recipe.decode(Data(contentsOf: file))
                let roundTrip = try Recipe.decode(JSONEncoder().encode(recipe))
                try require(recipe == roundTrip, "Recipe roundtrip: " + file.lastPathComponent)
                let output = try Editor.runCLI(recipe, executable: executable, temp: folder, image: nil, size: 32)
                try require(FileManager.default.fileExists(atPath: output.appendingPathComponent("normal.png").path), "Preview: " + file.lastPathComponent)
                try? FileManager.default.removeItem(at: output.deletingLastPathComponent())
            }
            try await checkDocumentLifecycle(root, folder: folder)
            try await checkHairStudio(editor, folder: folder)
            try await checkStudio(editor, folder: folder)
            try await checkVFX(folder)
            try checkComposer(folder)
            print("PASS: \(files.count) presets, full maps, editing, undo/redo, map/scene drop, image filter, save/open, comparison, batch export/cancellation")
        } catch {
            print("FAIL: \(error)")
            exit(1)
        }
    }
}
