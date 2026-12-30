import AppKit
import SceneKit
import SwiftUI
import Foundation

extension Checks {
    @MainActor static func waitStudio(_ studio: MaterialStudio) async throws {
        try await wait { !studio.busy }
        try require(studio.error == nil && studio.renderIssue == nil, "Material Studio: " + (studio.error ?? studio.renderIssue ?? ""))
    }

    @MainActor static func checkVariantCopies(_ studio: MaterialStudio) async throws {
        let original = studio.project!.kit, selected = studio.variant
        let baseline = original.materials
        for i in 1...45 {
            studio.copyVariant(name: "Try \(i)")
            let copy = studio.variant
            try require(copy != selected && studio.project!.kit.materials.count > baseline.count, "Duplicate variation \(i)")
            let cloned = studio.material!.id
            studio.brush.effect = "material"
            studio.brush.material = cloned
            studio.deleteVariant(copy)
            try require(studio.variant == selected && studio.reference.isEmpty && studio.project!.kit == original,
                        "Deleting variation \(i) recovers the original material budget")
            try require(studio.brush.material != cloned, "Brush cannot point to a deleted material")
        }
        studio.undo()
        try require(studio.reference == selected && studio.variant != selected, "Restore comparison when undoing delete")
        studio.redo()
        studio.brush.effect = "color"
        try require(!studio.dirty && studio.project?.kit == original, "Redo without leaking copies")
        try await waitStudio(studio)

        var fixture = original
        let spare = StudioMaterial(id: UUID().uuidString, recipe: Recipe(name: "Unassigned original"))
        fixture.materials.append(spare)
        let first = try fixture.duplicate(selected, name: "One")
        let other = try fixture.duplicate(selected, name: "Two")
        let retainedID = fixture.materialID(fixture.parts[0], first)
        fixture.assign(retainedID, to: fixture.parts[0], in: other)
        fixture.parts[0].layers.append(StudioLayer(kind: "smart", enabled: false, variant: other, effect: "material",
                                                  material: retainedID))
        let loaded = try StudioKit.decode(JSONEncoder().encode(fixture))
        try require(loaded == fixture, "Automatic copy provenance survives save and reopen")
        fixture = loaded
        fixture.removeVariant(first)
        try require(fixture.materialUses[retainedID]?.count == 2, "Surface and layer count as two separate uses")
        fixture.assign(fixture.parts[0].material, to: fixture.parts[0], in: other)
        try require(fixture.materialUses[retainedID]?.count == 1, "Even a disabled layer protects its material")
        try fixture.validate()
        fixture.removeVariant(other)
        try require(fixture.materials == baseline + [spare], "Keep even unassigned originals when the last layer disappears")
        print("PASS 45 duplicate/delete cycles, shared materials, hidden layers and saved provenance")
    }

    @MainActor static func checkKitValidation(_ original: StudioKit) throws {
        func invalid(_ mutate: (inout StudioKit) -> Void) throws {
            var kit = original
            mutate(&kit)
            do {
                try kit.validate()
                throw CheckFailure(description: "Malformed Studio kit accepted")
            } catch is StudioIssue {}
        }
        for name in ["Source", "RENDERS", "All"] { try invalid { $0.variants[0].id = name } }
        try invalid { $0.parts[0].layers[0].effect = "unsupported" }
        try invalid { $0.parts[0].layers[0].pattern = "unsupported" }
        try invalid { $0.parts[0].layers[0].mask = "unsupported" }
        try invalid { $0.parts[0].layers[0].points = [.init(x: 0, y: 0, z: 0, nx: 0, ny: 0, nz: 0)] }
        try invalid { $0.parts[0].layers[0].points = [.init(x: 1e6, y: 0, z: 0, nx: 1, ny: 0, nz: 0)] }
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as! [String: Any]
        object["futureField"] = true
        try require((try? StudioKit.decode(JSONSerialization.data(withJSONObject: object))) == nil,
                    "Unknown kit fields are rejected")
        object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as! [String: Any]
        var parts = object["parts"] as! [[String: Any]]
        var layers = parts[0]["layers"] as! [[String: Any]]
        layers[0]["futureField"] = true
        parts[0]["layers"] = layers
        object["parts"] = parts
        try require((try? StudioKit.decode(JSONSerialization.data(withJSONObject: object))) == nil,
                    "Unknown layer fields are rejected")
    }

    @MainActor static func checkPolygon(_ studio: MaterialStudio, folder: URL) async throws {
        let points: [SIMD3<Float>] = [
            [0,0,0], [3,0,0], [3,3,0], [2,3,0], [2,1,0], [1,1,0], [1,3,0], [0,3,0]
        ]
        let ticket = JobTicket()
        for loop in [points, Array(points.reversed()), points.map({ SIMD3<Float>(0, $0.x, $0.y) })] {
            let triangles = try StudioMesh.triangulate(loop, ticket: ticket) ?? []
            let area = triangles.reduce(Float(0)) { sum, face in
                let (a,b,c) = face
                return sum + simd_length(simd_cross(loop[b] - loop[a], loop[c] - loop[a])) / 2
            }
            try require(triangles.count == 6 && area == 7, "Concave face preserves the cut-out and winding")
        }
        let file = folder.appendingPathComponent("concave.obj")
        let vertices = points.map { "v \($0.x) \($0.y) 0 0.1 0.4 0.8" }
        let uv = points.map { "vt \($0.x / 3) \($0.y / 3)" }
        let lines = vertices + uv + ["mtllib ../missing.mtl", "usemtl face", "f 1/1 2/2 3/3 4/4 5/5 6/6 7/7 8/8"]
        try lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        studio.open(file)
        try await waitStudio(studio)
        try require(studio.showsMaterialNotice && studio.project?.mesh.triangleCount == 6 &&
                    studio.project?.mesh.hasVertexColors == true, "OBJ geometry and vertex colors without reading mtllib")
        try require(studio.currentMaps["face"]?.info?.warning == false &&
                    (76...80).contains(studio.currentMaps["face"]?.info?.percent ?? 0), "Desktop and CLI agree on the U-shaped face")
    }

    /// Mount the production NSViewRepresentable as well as exercising the independent capture renderer.
    @MainActor static func checkStudioHost(_ editor: Editor) async throws {
        let rect = NSRect(x: -10000, y: -10000, width: 1050, height: 680)
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        let host = NSHostingView(rootView: MainWindow().environmentObject(editor))
        window.contentView = host
        window.setContentSize(rect.size)
        window.setFrameOrigin(rect.origin)
        window.orderBack(nil)
        defer { window.orderOut(nil); window.contentView = nil }
        func canvas(_ root: NSView) -> StudioSceneView? {
            if let view = root as? StudioSceneView { return view }
            for child in root.subviews {
                if let view = canvas(child) { return view }
            }
            return nil
        }
        try await wait { host.layoutSubtreeIfNeeded(); return canvas(host)?.bounds.width ?? 0 > 300 }
        guard let view = canvas(host) else { throw CheckFailure(description: "No live Studio viewport") }
        _ = view.snapshot()
        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        // At x == 0 both front triangles meet. The ray must not punch through to the lining or handle.
        for dx in [-0.01, 0, 0.01] {
            guard let hit = view.sample(at: CGPoint(x: center.x + dx, y: center.y)) else {
                throw CheckFailure(description: "Missing seam hit")
            }
            try require(hit.part == "shield" && hit.point.nz > 0.9 && hit.point.z > 0.17 && abs(hit.point.x) < 0.0002,
                        "Production viewport picks the closest face on both sides of the symmetry axis")
        }
        let initial = editor.studio.camera
        editor.studio.compare("moon")
        try await waitStudio(editor.studio)
        host.layoutSubtreeIfNeeded()
        try require(editor.studio.camera == initial && (canvas(host)?.bounds.width ?? 0) < 300, "Live compact comparison")
        editor.studio.compare("")
        try await waitStudio(editor.studio)
    }

    /// Drive the same local NSView event path as the desktop editor. No system events or user windows are involved.
    @MainActor static func stroke(_ studio: MaterialStudio, part: String) throws -> StudioPoint {
        let view = StudioSceneView(frame: NSRect(x: 0, y: 0, width: 620, height: 600))
        let window = NSWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        view.configure()
        view.studio = studio
        studio.select(part)
        studio.isolated = true
        studio.focus()
        view.studioStage.update(studio, variant: studio.variant, size: view.bounds.size)
        _ = view.snapshot()
        let count = studio.layers.count
        studio.chooseTool(.paint)
        studio.brush.color = "#D91C43"
        studio.brush.symmetry = true
        studio.brush.hardness = 0.41
        studio.brush.opacity = 0.85
        studio.brush.radius = studio.span * 0.013
        var start: NSPoint?
        for y in stride(from: 320, through: 180, by: -8) {
            for x in stride(from: 364, through: 200, by: -8) {
                let position = NSPoint(x: x, y: y)
                if view.sample(at: position)?.part == part, view.sample(at: NSPoint(x: x + 12, y: y))?.part == part {
                    start = position
                    break
                }
            }
            if start != nil { break }
        }
        guard let start, let sample = view.sample(at: start) else { throw CheckFailure(description: "Hit selected mesh") }
        try require(sample.part == part && sample.radius > 1.5, "Brush radius projects from object space")
        func event(_ type: NSEvent.EventType, _ dx: CGFloat) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: view.convert(NSPoint(x: start.x + dx, y: start.y), to: nil),
                               modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        view.mouseDown(with: event(.leftMouseDown, 0))
        view.mouseDragged(with: event(.leftMouseDragged, 6))
        view.mouseDragged(with: event(.leftMouseDragged, 12))
        view.mouseUp(with: event(.leftMouseUp, 12))
        try require(studio.layers.count == count + 1 && studio.layers.last?.points.first == sample.point,
                    "Local surface coordinates: " + (studio.error ?? ""))
        try require(studio.layers.last?.points.count == 3 && studio.layers.last?.symmetry == true, "One continuous mirrored stroke")
        studio.resetCamera()
        return sample.point
    }

    @MainActor static func checkStudio(_ editor: Editor, folder: URL) async throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let studio = editor.studio, previous = editor.recipe
        let fm = FileManager.default
        let env = ProcessInfo.processInfo.environment
        if let file = env["TF_TEST_KIT"], let part = env["TF_TEST_PART"] {
            studio.open(URL(fileURLWithPath: file))
            try await waitStudio(studio)
            _ = try stroke(studio, part: part)
            try await waitStudio(studio)
            let key = "masks/" + studio.layers.last!.id
            let pixels = studio.currentMaps[part]?.textures.images[key]?.dataProvider?.data
            try require((pixels as Data?)?.contains(where: { $0 > 100 }) == true, "Coverage on the imported mesh")
            print("PASS imported kit: \(studio.parts.count) surfaces, \(studio.project!.mesh.triangleCount) triangles, live brush hit and mask")
            studio.undo()
        }
        editor.enterMaterialStudio()
        if studio.project != nil { studio.open(studio.example) }
        try await waitStudio(studio)
        try require(editor.inStudio && studio.currentMaps.count == 6 && studio.variant == "sun", "Example surfaces")
        try require(studio.project?.mesh.triangleCount == 7296, "OBJ tessellation")
        try require(studio.currentMaps["shield"]?.info?.warning == false, "UV stats")
        try checkKitValidation(studio.project!.kit)
        try await checkVariantCopies(studio)
        try await checkStudioHost(editor)
        let start = studio.currentMaps
        let point = try stroke(studio, part: "shield")
        try await waitStudio(studio)
        try require(studio.currentMaps["rim"]?.textures.id == start["rim"]?.textures.id, "Reuse unaffected maps")
        try require(studio.currentMaps["shield"]?.textures.id != start["shield"]?.textures.id, "Refresh painted surface")
        let strokeID = studio.layers.last!.id
        let key = "masks/" + strokeID
        guard let image = studio.currentMaps["shield"]?.textures.images[key] else { throw CheckFailure(description: "No stroke mask") }
        let mask = NSBitmapImageRep(cgImage: image)
        let x = Int((0.5 + 0.66 * point.x) * Double(mask.pixelsWide))
        let y = Int((0.5 - 0.48 * point.y) * Double(mask.pixelsHigh))
        for column in [x, mask.pixelsWide - 1 - x] {
            let value = mask.colorAt(x: column, y: y)?.usingColorSpace(.sRGB)?.redComponent ?? 0
            try require(value > 0.7, "Mask at the actual hit and its mirror")
        }
        studio.undo()
        try require(!studio.layers.contains(where: { $0.id == strokeID }), "Undo stroke")
        studio.redo()
        try require(studio.layers.last?.id == strokeID, "Redo stroke")
        studio.addSmart("border")
        let borderID = studio.layerID
        studio.moveLayer(borderID, by: -1)
        try require(studio.layers.last?.id == strokeID, "Move layer")
        studio.updateLayer(borderID) { $0.enabled = false }
        studio.removeLayer(strokeID)
        try require(studio.layers.last?.enabled == false, "Disable and delete layers")
        studio.undo()
        try require(studio.layers.last?.id == strokeID, "Recover deleted stroke")
        let svg = folder.appendingPathComponent("stamp.svg")
        try #"<svg xmlns="http://www.w3.org/2000/svg" width="32" height="16"><circle cx="16" cy="8" r="6" fill="white"/></svg>"#
            .write(to: svg, atomically: true, encoding: .utf8)
        let unsafeSVG = folder.appendingPathComponent("unsafe.svg")
        try #"<svg xmlns="http://www.w3.org/2000/svg"><image href="file:///not-an-import.png"/></svg>"#
            .write(to: unsafeSVG, atomically: true, encoding: .utf8)
        let rejected = try? StudioProject.importImage(unsafeSVG, into: folder)
        try require(rejected == nil, "Reject SVG with an external reference")
        editor.receiveDrop([svg])
        try require(studio.tool == .decal && studio.stamp.aspect == 2 && studio.stamp.pattern == "image", "SVG to PNG stencil")
        studio.draw(on: "shield", segments: [[point]])
        try await waitStudio(studio)
        let decal = studio.layers.last!
        try require(decal.file.hasSuffix(".png") && decal.variant == "sun", "Scoped PNG decal")
        let stampMap = NSBitmapImageRep(cgImage: studio.currentMaps["shield"]!.textures.images["masks/" + decal.id]!)
        try require((stampMap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.redComponent ?? 0) > 0.9, "Stencil opacity")
        studio.selectLayer(decal.id); studio.movingDecal = true
        var target = point; target.x -= 0.1
        studio.draw(on: "shield", segments: [[target]])
        try require(studio.layers.last?.points.first == target && !studio.movingDecal, "Reposition decal")
        studio.compare("moon")
        try await waitStudio(studio)
        let orbit = studio.camera
        try require(studio.maps["moon"]?["shield"]?.textures.images[key] == nil, "Variant masks stay local")
        studio.useVariant("moon")
        try require(studio.reference == "sun" && studio.camera == orbit, "Swap with common camera")
        studio.select("rim")
        studio.copyVariant(name: "Copper pass")
        try require(studio.reference == "moon", "Compare duplicate")
        let copy = studio.variant
        studio.updateMaterial("color") { $0.recipe.color = "#993302" }
        studio.select("studs")
        try require(studio.material?.recipe.color == "#993302", "Linked parts within duplicate")
        studio.useVariant("moon")
        try require(studio.material?.recipe.color != "#993302", "Independent variants")
        studio.useVariant(copy)
        studio.newMaterial(editor.library[0])
        try require(studio.material?.recipe == editor.library[0], "Assign a preset")
        studio.assign("gold")
        try require(studio.material?.id == "gold", "Relink a part")
        studio.compare("")
        studio.useVariant("sun")
        studio.select("shield")
        let restoredKit = studio.project!.kit
        studio.deleteVariant(copy)
        try require(studio.project?.kit.variants.count == 2, "Remove variant")
        studio.undo()
        try require(studio.project?.kit == restoredKit, "Restore variant")
        let originalName = studio.project!.kit.model
        let destination = folder.appendingPathComponent("Saved kit")
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let portable = destination.appendingPathComponent("single.textureforge")
        try studio.save(to: portable)
        let single = try fm.contentsOfDirectory(atPath: destination.path)
        try require(single == ["single.textureforge"], "One portable file without sidecars")
        let reopened = try StudioProject.open(portable, root: folder, executable: studio.executable, ticket: JobTicket())
        try require(reopened.kit == studio.project?.kit, "Preserve every setting in portable projects")
        for resource in reopened.kit.images.union([reopened.kit.model]) {
            try require(fm.contentsEqual(atPath: reopened.home.appendingPathComponent(resource).path,
                                         andPath: studio.project!.home.appendingPathComponent(resource).path),
                        "Embedded resources round-trip")
        }
        let json = destination.appendingPathComponent("project.json")
        let collision = destination.appendingPathComponent(originalName)
        try Data([1,2,3]).write(to: collision)
        try studio.save(to: json)
        let saved = try StudioKit.decode(Data(contentsOf: json))
        let preserved = try Data(contentsOf: collision)
        try require(preserved == Data([1,2,3]) && saved.model != originalName, "Keep existing sidecars")
        let outputFiles = try fm.contentsOfDirectory(atPath: destination.path)
        try require(outputFiles.contains(decal.file) && outputFiles.contains(saved.model), "Portable adjacent OBJ + PNG")
        try studio.save(to: json)
        let again = try fm.contentsOfDirectory(atPath: destination.path)
        try require(again.sorted() == outputFiles.sorted(), "Repeated save reuses the sidecars")
        var external = saved
        external.name = "External edits"
        try external.write(to: json)
        do {
            try studio.save(to: json)
            throw CheckFailure(description: "Detected changes on disk")
        } catch is StudioIssue {}
        let externalResult = try StudioKit.decode(Data(contentsOf: json))
        try require(externalResult.name == external.name, "Preserve external edits")
        try studio.save(to: json, confirmed: true)
        let previousColor = studio.material!.recipe.color
        studio.updateMaterial("color") { $0.recipe.color = "#098765" }
        try studio.save(to: json)
        studio.updateMaterial("color") { $0.recipe.color = "#123456" }
        studio.undo()
        try require(!studio.dirty && studio.material?.recipe.color == "#098765", "Undo stops at the last save")
        studio.undo()
        try require(studio.material?.recipe.color == previousColor, "Pre-save edit is still undoable")
        try studio.save(to: json)
        studio.chooseTool(.decal)
        studio.isolated = true
        studio.shared = true
        let id = studio.project?.mesh.id
        studio.open(studio.example)
        studio.updateMaterial("color") { $0.recipe.color = "#123456" }
        studio.cancel()
        try await Task.sleep(nanoseconds: 120_000_000)
        try require(studio.project?.mesh.id == id && studio.tool == .decal && studio.isolated && studio.shared &&
                    studio.material?.recipe.color == previousColor && !studio.dirty, "Cancelled load leaves the current document intact")
        editor.inStudio = false
        editor.receiveDrop([json])
        try await waitStudio(studio)
        try require(editor.inStudio && studio.project?.kit == saved && !studio.dirty, "Reload studio JSON by drop")
        try require(studio.tool == .pick && !studio.isolated && !studio.shared && studio.layerID.isEmpty &&
                    studio.undoStack.isEmpty && studio.redoStack.isEmpty, "A new document starts with clean tools and history")
        studio.importImage(destination.appendingPathComponent(decal.file), asDecal: false)
        try require(studio.material?.recipe.generator == "source" && studio.material?.recipe.color == "#ffffff", "PNG imports without a tint")
        try await waitStudio(studio)
        studio.undo()
        editor.language = .ru
        try require(studio.ui("Умная маска") == "Умная маска", "Russian Studio")
        editor.language = .en
        try require(studio.ui("Умная маска") == "Smart Mask", "English Studio")
        studio.edit { $0.resolution = 128 }
        try await waitStudio(studio)
        var published: URL?
        studio.export(to: folder) { published = $0 }
        try await waitStudio(studio)
        guard let published else { throw CheckFailure(description: "Kit export") }
        for item in saved.variants {
            for part in saved.parts {
                let out = published.appendingPathComponent(item.id + "/" + part.id)
                try require(fm.fileExists(atPath: out.appendingPathComponent("basecolor.png").path), "All variants, all parts")
            }
        }
        try require(fm.fileExists(atPath: published.appendingPathComponent("sun/shield/masks/" + decal.id + ".png").path),
                    "Export layer masks")
        studio.export(to: folder) { _ in fatalError("Cancelled job published") }
        studio.cancel()
        try await Task.sleep(nanoseconds: 300_000_000)
        let remains = try fm.contentsOfDirectory(atPath: folder.path)
        try require(!studio.exporting && !remains.contains { $0.hasPrefix(".TextureForge-") }, "Cancel and clean staging")
        var unsafe = saved
        unsafe.model = "../model.obj"
        let bad = folder.appendingPathComponent("bad.json")
        try unsafe.write(to: bad)
        studio.undo()
        studio.open(bad)
        try await wait { !studio.loading }
        try require(studio.error != nil && studio.project?.kit == saved, "Reject external paths without losing current work")
        studio.error = nil
        studio.open(studio.example.deletingLastPathComponent().appendingPathComponent("atelier.obj"))
        try await waitStudio(studio)
        try require(studio.project?.kit.parts.count == 6 && studio.url == nil, "Direct OBJ import")
        try await checkPolygon(studio, folder: folder)
        if env["TF_TEST_PREPARE"] == "1" {
            let unwrapped = folder.appendingPathComponent("no_uv.obj")
            try "v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n".write(to: unwrapped, atomically: true, encoding: .utf8)
            studio.open(unwrapped)
            try await waitStudio(studio)
            try require(studio.project?.kit.parts.count == 1, "Blender preparation")
            print("PASS Blender preparation for model without UVs")
        }
        studio.newProject()
        editor.inStudio = false
        try require(editor.recipe == previous, "Keep standalone edits")
        print("PASS Material Studio: OBJ, surface hits, stroke and mirror masks, SVG decal, layers, links, comparison, undo/redo, save, export and cancel")
    }
}
