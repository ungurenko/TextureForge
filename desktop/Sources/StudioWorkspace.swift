import SwiftUI

// Use the property wrapper. Command Line Tools may ship without SwiftUI macros.
typealias StudioState<Value> = SwiftUI.State<Value>

struct StudioWorkspace: View {
    @EnvironmentObject private var studio: MaterialStudio
    @EnvironmentObject private var editor: Editor
    @Environment(\.palette) private var p

    var body: some View {
        VStack(spacing: 0) {
            StudioHeader()
            if let project = studio.project {
                HStack(spacing: 0) {
                    StudioHierarchy(kit: project.kit)
                    StudioViewport(kit: project.kit)
                    StudioInspector(kit: project.kit)
                }
                .id(project.mesh.id)
                .disabled(studio.loading)
                .overlay { if studio.loading { loading } }
            } else if studio.loading {
                loading.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "cube.transparent").font(.system(size: 48, weight: .light)).foregroundStyle(p.accent)
                    Text("Material Studio").font(.system(size: 24, weight: .semibold, design: .rounded))
                    Text(editor.ui("Откройте проект JSON или модель с UV. Для FBX, glTF, BLEND и подготовки OBJ нужен Blender."))
                        .foregroundStyle(p.muted).multilineTextAlignment(.center).frame(width: 350)
                    HStack {
                        Button(editor.ui("Открыть пример")) { studio.open(studio.example) }.buttonStyle(ForgeButton(primary: false))
                        Button(editor.ui("Открыть…"), action: studio.chooseFile).buttonStyle(ForgeButton(primary: true))
                    }
                    Button(editor.ui("К библиотеке")) { editor.inStudio = false }.buttonStyle(.plain).foregroundStyle(p.accent)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack(spacing: 9) {
                Circle().fill(studio.busy || studio.renderIssue != nil ? Color.orange : p.accent).frame(width: 7, height: 7)
                Text(editor.ui(studio.loading ? "Загрузка модели" : studio.exporting ? "Экспорт комплекта" : studio.status)).lineLimit(1)
                if studio.busy {
                    if studio.total > 0 && !studio.loading {
                        ProgressView(value: Double(min(studio.progress, studio.total)), total: Double(studio.total))
                            .frame(width: 84).controlSize(.small)
                        Text("\(studio.progress)/\(studio.total)").monospacedDigit()
                    }
                    Button(editor.ui("Отмена"), action: studio.cancel).buttonStyle(.plain).foregroundStyle(p.accent)
                }
                Spacer()
                if let project = studio.project {
                    let count = project.kit.materials.count
                    Text(String(format: editor.ui("Материалы — %d из %d"), count, StudioKit.materialLimit))
                        .monospacedDigit().foregroundStyle(count == StudioKit.materialLimit ? Color.orange : p.muted)
                        .help(editor.ui("При удалении варианта освобождаются только его автоматические копии без связей."))
                    Divider().frame(height: 13)
                    Text("\(project.mesh.triangleCount) △").monospacedDigit().help(editor.ui("Треугольники модели"))
                    Divider().frame(height: 13)
                }
                Menu { LanguagePicker() } label: {
                    Label(editor.language.resolved == .ru ? "Русский" : "English", systemImage: "globe")
                }.menuStyle(.borderlessButton).fixedSize().help(editor.ui("Язык"))
                Divider().frame(height: 13)
                Button { editor.dark.toggle() } label: {
                    Image(systemName: editor.dark ? "sun.max" : "moon").font(.system(size: 13))
                }.buttonStyle(.plain).help(editor.ui("Сменить тему"))
            }
            .font(.system(size: 11, weight: .medium)).foregroundStyle(p.muted)
            .padding(.horizontal, 16).frame(height: 32).background(p.panel)
            .overlay(alignment: .top) { Rectangle().fill(p.border).frame(height: 1) }
        }
        .foregroundStyle(p.text).tint(p.accent)
        .alert("Material Studio", isPresented: Binding(get: { studio.error != nil }, set: { if !$0 { studio.error = nil } })) {
            Button(editor.ui("Закрыть")) { studio.error = nil }
        } message: { Text(studio.error ?? "") }
    }

    private var loading: some View {
        HStack(spacing: 12) {
            ProgressView().controlSize(.small)
            Text(editor.ui("Загрузка модели"))
            Button(editor.ui("Отмена"), action: studio.cancel)
        }.padding(16).background(p.panel, in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct StudioHeader: View {
    @EnvironmentObject private var studio: MaterialStudio
    @EnvironmentObject private var editor: Editor
    @Environment(\.palette) private var p
    @StudioState private var rename = false

    var body: some View {
        HStack(spacing: 12) {
            ForgeMark().frame(width: 30, height: 34)
            Text("TextureForge").font(.system(size: 20, weight: .semibold, design: .rounded))
            Divider().frame(height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text("MATERIAL STUDIO").font(.system(size: 9, weight: .semibold)).tracking(1.6).foregroundStyle(p.accent)
                Button { rename = true } label: {
                    HStack(spacing: 5) {
                        Text(studio.project?.kit.name ?? editor.ui("Новый проект")).lineLimit(1).truncationMode(.middle)
                        if studio.dirty { Circle().fill(p.accent).frame(width: 5, height: 5) }
                    }
                }.buttonStyle(.plain).font(.system(size: 12, weight: .medium))
                .disabled(studio.project == nil).help(editor.ui("Переименовать проект"))
                .popover(isPresented: $rename) {
                    StudioNameField(title: editor.ui("Переименовать проект"), value: studio.project?.kit.name ?? "") { name in
                        studio.edit { $0.name = name }
                    }
                }
            }.layoutPriority(1)
            Spacer(minLength: 0)
            HStack(spacing: 1) {
                IconButton(icon: "arrow.uturn.backward", title: editor.ui("Отменить ⌘Z"), action: studio.undo)
                    .disabled(studio.undoStack.isEmpty).opacity(studio.undoStack.isEmpty ? 0.4 : 1)
                IconButton(icon: "arrow.uturn.forward", title: editor.ui("Повторить ⇧⌘Z"), action: studio.redo)
                    .disabled(studio.redoStack.isEmpty).opacity(studio.redoStack.isEmpty ? 0.4 : 1)
            }
            Divider().frame(height: 24)
            Menu {
                Button(editor.ui("Новый проект"), action: studio.newProject)
                Button(editor.ui("Открыть…"), action: studio.chooseFile)
                Button(editor.ui("Открыть пример")) { studio.open(studio.example) }
                Divider()
                Button(editor.ui("Переименовать проект")) { rename = true }.disabled(studio.project == nil)
                Button(editor.ui("Сохранить как…")) { studio.save(as: true) }.disabled(studio.project == nil)
                Divider()
                Button(editor.ui("К библиотеке")) { editor.inStudio = false }
            } label: {
                Label(editor.ui("Файл"), systemImage: "folder").font(.system(size: 13, weight: .medium))
            }.menuStyle(.borderlessButton).fixedSize().disabled(studio.exporting)
            Button { studio.save() } label: { Label(editor.ui("Сохранить"), systemImage: "square.and.arrow.down") }
                .buttonStyle(ForgeButton(primary: false)).disabled(studio.project == nil)
            Button(action: studio.chooseExport) {
                Label(editor.ui("Экспорт комплекта"), systemImage: "square.and.arrow.up")
            }.buttonStyle(ForgeButton(primary: true)).disabled(studio.project == nil || studio.exporting)
        }
        .disabled(studio.loading)
        .padding(.leading, 84).padding(.trailing, 20).frame(height: 60).background(p.panel)
        .overlay(alignment: .topLeading) {
            if CaptureMode.enabled {
                HStack(spacing: 7) {
                    ForEach(["#FF6058","#FFBD44","#28C840"], id: \.self) {
                        Circle().fill(Color(nsColor: NSColor(hex: $0))).frame(width: 11, height: 11)
                    }
                }.padding(.leading, 17).padding(.top, 14)
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(p.border).frame(height: 1) }
    }
}

struct StudioNameField: View {
    @EnvironmentObject private var editor: Editor
    @Environment(\.dismiss) private var dismiss
    var title: String
    @StudioState var value: String
    var save: (String) -> Void
    @FocusState private var focus: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            TextField(title, text: $value).focused($focus)
            HStack {
                Spacer()
                Button(editor.ui("Отмена")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(editor.ui("Сохранить")) {
                    save(value.trimmingCharacters(in: .whitespacesAndNewlines)); dismiss()
                }.keyboardShortcut(.defaultAction).disabled(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(16).frame(width: 270).onAppear { focus = true }
    }
}

private struct StudioHierarchy: View {
    @EnvironmentObject private var studio: MaterialStudio
    @EnvironmentObject private var editor: Editor
    @Environment(\.palette) private var p
    @StudioState private var query = ""
    @StudioState private var adding = false
    var kit: StudioKit

    private var visible: [StudioPart] {
        let items = kit.parts.filter { part in
            query.isEmpty || [part.name, part.id, part.group, kit.material(part, studio.variant)?.recipe.name ?? ""]
                .contains(where: { $0.localizedCaseInsensitiveContains(query) })
        }
        let grouped = Dictionary(grouping: items, by: \.group)
        var seen = Set<String>()
        return items.flatMap { part in seen.insert(part.group).inserted ? grouped[part.group] ?? [] : [] }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { editor.inStudio = false } label: {
                Label(editor.ui("К библиотеке"), systemImage: "chevron.left").font(.system(size: 12, weight: .medium))
            }.buttonStyle(.plain).foregroundStyle(p.accent).padding(16)
            HStack {
                Text(editor.ui("Поверхности")).font(.system(size: 17, weight: .semibold))
                Spacer()
                Text(String(kit.parts.count)).font(.caption.monospacedDigit()).foregroundStyle(p.muted)
                    .padding(.horizontal, 7).padding(.vertical, 3).background(p.raised, in: Capsule())
            }.padding(.horizontal, 16).padding(.bottom, 8)
            if kit.parts.count > 8 {
                TextField(editor.ui("Найти поверхность"), text: $query).textFieldStyle(.roundedBorder)
                    .padding(.horizontal, 12).padding(.bottom, 6)
            }
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        let list = visible
                        ForEach(list, id: \.id) { part in
                            if !part.group.isEmpty && list.first(where: { $0.group == part.group })?.id == part.id {
                                Text(part.group.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(1.1)
                                    .lineLimit(1).foregroundStyle(p.muted).padding(.horizontal, 7).padding(.vertical, 6)
                            }
                            row(part).id(part.id)
                        }
                        if list.isEmpty { Text(editor.ui("Нет совпадений")).foregroundStyle(p.muted).padding(6) }
                    }.padding(.horizontal, 9).padding(.bottom, 10)
                }
                .onChange(of: studio.selected) {
                    if !visible.contains(where: { $0.id == studio.selected }) { query = "" }
                    reader.scrollTo(studio.selected)
                }
            }
            Divider()
            HStack {
                Text(editor.ui("Варианты")).font(.system(size: 15, weight: .semibold))
                Spacer()
                IconButton(icon: "plus", title: editor.ui("Создать копию варианта")) { adding = true }
                    .popover(isPresented: $adding) {
                        StudioNameField(title: editor.ui("Создать копию варианта"),
                                        value: editor.ui("Вариант") + " \(kit.variants.count + 1)") { studio.copyVariant(name: $0) }
                    }
            }.padding(.leading, 16).padding(.trailing, 9).padding(.top, 5)
            ScrollView {
                VStack(spacing: 3) {
                    ForEach(kit.variants) { item in variantRow(item) }
                }.padding(.horizontal, 10)
            }.frame(height: CGFloat(min(kit.variants.count, 3) * 35)).padding(.bottom, 10)
            Divider()
            Button(action: studio.chooseFile) {
                Label(editor.ui("Открыть модель…"), systemImage: "folder.badge.plus")
            }.buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(p.accent)
                .padding(16).disabled(studio.exporting)
        }
        .onChange(of: studio.project?.mesh.id) { query = "" }
        .frame(width: 224).background(p.panel)
        .overlay(alignment: .trailing) { Rectangle().fill(p.border).frame(width: 1) }
    }

    private func row(_ part: StudioPart) -> some View {
        let active = part.id == studio.selected
        let mat = kit.material(part, studio.variant)
        return Button { studio.select(part.id) } label: {
            HStack(spacing: 9) {
                StudioChip(color: mat?.recipe.color ?? "#748788", image: studio.currentMaps[part.id]?.textures.images["basecolor"])
                VStack(alignment: .leading, spacing: 3) {
                    Text(part.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(active ? p.accent : p.text)
                    if let mat {
                        Text(editor.localized(mat.recipe).name).font(.system(size: 11)).foregroundStyle(p.muted)
                    }
                }.lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 1)
                let count = part.layers.filter { $0.enabled && $0.applies(to: studio.variant) }.count
                if count > 0 {
                    Label(String(count), systemImage: "square.stack").font(.system(size: 10)).foregroundStyle(p.muted)
                }
            }
            .padding(.horizontal, 8).frame(height: 41).contentShape(Rectangle())
            .background(active ? p.selected : Color.clear, in: RoundedRectangle(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).stroke(active ? p.accent.opacity(0.75) : .clear) }
        }
        .buttonStyle(.plain).help(part.name + " · " + part.id)
        .accessibilityAddTraits(active ? .isSelected : [])
        .contextMenu {
            Button(editor.ui("Приблизить поверхность")) { studio.select(part.id); studio.focus() }
            Button(editor.ui("Показать только эту поверхность")) { studio.select(part.id); studio.isolated = true; studio.focus() }
        }
    }

    private func variantRow(_ item: StudioVariant) -> some View {
        let active = item.id == studio.variant
        let comparing = item.id == studio.reference
        return HStack(spacing: 4) {
            Button { studio.useVariant(item.id) } label: {
                HStack(spacing: 7) {
                    HStack(spacing: -3) {
                        let ids = kit.parts.reduce(into: [String]()) { result, part in
                            let id = kit.materialID(part, item.id)
                            if !result.contains(id) && result.count < 3 { result.append(id) }
                        }
                        ForEach(ids, id: \.self) { id in
                            let color = kit.materials.first(where: { $0.id == id })?.recipe.color ?? "#788C99"
                            Circle().fill(Color(nsColor: NSColor(hex: color))).overlay { Circle().stroke(p.panel) }.frame(width: 12)
                        }
                    }
                    Text(item.name).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 1)
                    if active { Image(systemName: "checkmark").font(.caption.bold()) }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            if !active {
                Button { studio.compare(comparing ? "" : item.id) } label: {
                    Image(systemName: comparing ? "rectangle.split.2x1.fill" : "rectangle.split.2x1")
                        .foregroundStyle(comparing ? p.accent : p.muted).frame(width: 22, height: 26)
                }.buttonStyle(.plain).help(editor.ui(comparing ? "Закрыть сравнение" : "Сравнить с вариантом"))
            }
        }
        .contextMenu {
            Button(editor.ui("Удалить вариант"), role: .destructive) { studio.deleteVariant(item.id) }
                .disabled(kit.variants.count < 2)
        }
        .padding(.horizontal, 8).frame(height: 32)
        .foregroundStyle(active ? p.accent : p.text).font(.system(size: 12, weight: .medium))
        .background(active ? p.selected : Color.clear, in: RoundedRectangle(cornerRadius: 7))
    }
}

struct StudioChip: View {
    var color: String
    var image: CGImage?
    var body: some View {
        ZStack {
            Color(nsColor: NSColor(hex: color))
            if let image { Image(decorative: image, scale: 1).resizable().interpolation(.medium) }
        }.frame(width: 28, height: 28).clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.12)) }
    }
}
