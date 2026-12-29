import SwiftUI
import AppKit

extension MaterialStudio {
    func select(_ id: String) {
        guard id != selected, parts.contains(where: { $0.id == id }) else { return }
        if channel.hasPrefix("masks/") { channel = "material" }
        layerID = ""; movingDecal = false
        selected = id
        if isolated { focus() }
    }

    func focus() {
        guard let mesh = project?.mesh, let surface = mesh.surfaces.first(where: { $0.id == selected }) else { return }
        camera.target = (surface.bounds.center - mesh.bounds.center) * (2.35 / mesh.bounds.span)
        camera.focusScale = Double(max(0.002, surface.bounds.span / mesh.bounds.span))
        camera.orbit.distance = 5.5
    }

    func resetCamera() { isolated = false; camera = StudioCamera(mesh: project?.mesh) }

    func useVariant(_ id: String) {
        guard !loading, project?.kit.variants.contains(where: { $0.id == id }) == true else { return }
        if channel.hasPrefix("masks/") { channel = "material" }
        if reference == id { reference = variant }
        variant = id; layerID = ""; movingDecal = false
        schedulePreview()
    }

    func compare(_ id: String) {
        reference = id == variant ? "" : id
        schedulePreview()
    }

    func copyVariant(name: String) {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        var copy: String?
        edit { copy = try $0.duplicate(variant, name: cleaned) }
        guard let copy else { return }
        let source = variant
        if let original = maps[source] { maps[copy] = original }
        reference = source
        useVariant(copy)
    }

    func deleteVariant(_ id: String) {
        guard !loading, let kit = project?.kit, kit.variants.contains(where: { $0.id == id }),
              let first = kit.variants.first(where: { $0.id != id }) else { return }
        edit { $0.removeVariant(id) }
        if reference == id { reference = "" }
        if variant == id {
            let next = reference.isEmpty ? first.id : reference
            reference = ""
            useVariant(next)
        } else { schedulePreview() }
        reconcileTools()
    }

    func reconcileTools() {
        guard let kit = project?.kit, let selected = material else { return }
        if brush.effect == "material" && !kit.materials.contains(where: { $0.id == brush.material }) {
            brush.material = selected.id
        }
        if stamp.effect == "material" && !kit.materials.contains(where: { $0.id == stamp.material }) {
            stamp.material = selected.id
        }
    }

    func assign(_ material: String) {
        guard let part else { return }
        edit { $0.assign(material, to: part, in: variant) }
    }

    func newMaterial(_ recipe: Recipe, input: String? = nil) {
        guard let part else { return }
        edit { kit in
            guard kit.materials.count < StudioKit.materialLimit else { throw StudioIssue("В проекте может быть до 256 материалов") }
            let item = StudioMaterial(id: UUID().uuidString, recipe: recipe, input: input)
            kit.materials.append(item)
            kit.assign(item.id, to: part, in: variant)
        }
    }

    func updateMaterial(_ key: String, _ change: (inout StudioMaterial) -> Void) {
        guard let id = material?.id else { return }
        edit(key) { kit in
            if let i = kit.materials.firstIndex(where: { $0.id == id }) { change(&kit.materials[i]) }
        }
    }

    func recipeBinding<T>(_ path: WritableKeyPath<Recipe, T>, fallback: T) -> Binding<T> {
        Binding(get: { self.material?.recipe[keyPath: path] ?? fallback },
                set: { value in self.updateMaterial(String(describing: path)) { $0.recipe[keyPath: path] = value } })
    }

    func chooseTool(_ next: StudioTool) {
        if channel.hasPrefix("masks/") { channel = "material" }
        layerID = ""; movingDecal = false
        tool = next
        if next != .pick {
            showLayers = true
            if channel == "vertex" { channel = "material" }
        }
    }

    func selectLayer(_ id: String) {
        chooseTool(.pick)
        showLayers = true
        layerID = id
    }

    func layerBinding<T>(_ path: WritableKeyPath<StudioLayer, T>, fallback: T) -> Binding<T> {
        Binding(get: { self.editing?[keyPath: path] ?? fallback },
                set: { value in self.modify(String(describing: path)) { $0[keyPath: path] = value } })
    }

    func modify(_ key: String = "", _ change: (inout StudioLayer) -> Void) {
        switch tool {
        case .paint: change(&brush)
        case .decal: change(&stamp)
        case .pick: updateLayer(layerID, key, change)
        }
    }

    func updateLayer(_ id: String, _ key: String = "", _ change: (inout StudioLayer) -> Void) {
        edit(key) { kit in
            guard let i = kit.parts.firstIndex(where: { $0.id == selected }),
                  let j = kit.parts[i].layers.firstIndex(where: { $0.id == id }) else { return }
            change(&kit.parts[i].layers[j])
        }
    }

    func moveLayer(_ id: String, by offset: Int) {
        guard let index = layers.firstIndex(where: { $0.id == id }), layers.indices.contains(index + offset) else { return }
        let other = layers[index + offset].id
        edit { kit in
            guard let i = kit.parts.firstIndex(where: { $0.id == selected }),
                  let from = kit.parts[i].layers.firstIndex(where: { $0.id == id }),
                  let to = kit.parts[i].layers.firstIndex(where: { $0.id == other }) else { return }
            kit.parts[i].layers.swapAt(from, to)
        }
    }

    func removeLayer(_ id: String) {
        edit { kit in
            if let i = kit.parts.firstIndex(where: { $0.id == selected }) {
                kit.parts[i].layers.removeAll { $0.id == id }
            }
        }
        if layerID == id { chooseTool(.pick) }
    }

    func addSmart(_ mask: String) {
        var next = StudioLayer(kind: "smart", variant: shared ? "" : variant, effect: "dirt",
                               color: "#79503B", opacity: 0.72, radius: min(99000, span * 0.018), mask: mask)
        switch mask {
        case "edge", "scratches": next.effect = "wear"; next.color = "#D5C6AE"
        case "border": next.effect = "gild"; next.radius *= 0.5
        case "snow": next.effect = "color"; next.color = "#E8F4FF"
        case "dust": next.color = "#CAB797"
        case "rust": next.color = "#B65E30"
        case "moss": next.color = "#667C45"
        case "wet": next.effect = "roughness"; next.value = 0.12
        case "all": next.effect = "color"; next.color = "#3C7697"
        default: break
        }
        if append([next]) {
            if channel == "vertex" { channel = "material" }
            selectLayer(next.id)
        }
    }

    @discardableResult
    private func append(_ marks: [StudioLayer]) -> Bool {
        if currentMaps[selected]?.info?.blocked == true {
            error = ui("UV перекрываются. Разверните эту поверхность заново перед рисованием.")
            return false
        }
        guard let part, part.layers.count + marks.count <= 128 else {
            error = ui("На поверхности может быть до 128 слоёв")
            return false
        }
        edit { kit in
            guard let i = kit.parts.firstIndex(where: { $0.id == selected }) else { return }
            kit.parts[i].layers.append(contentsOf: marks)
        }
        return true
    }

    func draw(on surface: String, segments: [[StudioPoint]]) {
        guard let mark = editing, let point = segments.last?.last else { return }
        if movingDecal {
            guard surface == selected else { status = "Выберите точку на той же поверхности"; return }
            updateLayer(layerID) { $0.points = [point] }
            movingDecal = false
            return
        }
        guard tool != .pick else { return }
        select(surface)
        let strokes = tool == .decal ? [[point]] : segments
        let marks = strokes.filter { !$0.isEmpty }.map { points -> StudioLayer in
            var next = mark
            next.id = UUID().uuidString
            next.variant = shared ? "" : variant
            next.points = points
            return next
        }
        append(marks)
    }

    func chooseImage(asDecal: Bool, replace: Bool = false) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .svg]
        if panel.runModal() == .OK, let url = panel.url { importImage(url, asDecal: asDecal, replace: replace) }
    }

    func importImage(_ url: URL, asDecal: Bool, replace: Bool = false) {
        guard let project, !loading else { error = ui("Сначала откройте модель"); return }
        do {
            let image = try StudioProject.importImage(url, into: project.home)
            if asDecal {
                if !replace || editing?.kind != "decal" { chooseTool(.decal) }
                modify { $0.pattern = "image"; $0.file = image.file; $0.aspect = image.aspect }
            } else {
                var recipe = Recipe(name: url.deletingPathExtension().lastPathComponent, category: "source", generator: "source")
                recipe.color = "#ffffff"
                recipe.roughness = 0.55
                newMaterial(recipe, input: image.file)
            }
        } catch { self.error = describe(error) }
    }
}
