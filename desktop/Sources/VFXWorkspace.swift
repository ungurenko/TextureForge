import AppKit
import SwiftUI

struct VFXWorkspace: View {
    @EnvironmentObject private var studio: VFXStudio
    @EnvironmentObject private var editor: Editor
    @Environment(\.palette) private var p

    var body: some View {
        VStack(spacing: 0) {
            VFXHeader()
            GeometryReader { geo in
                let compact = geo.size.width < 1180
                HStack(spacing: 0) {
                    VFXShelf().frame(width: compact ? 210 : 232).background(p.panel)
                    Rectangle().fill(p.border).frame(width: 1)
                    VStack(spacing: 12) {
                        VFXViewport()
                        VFXTimeline(clock: studio.transport).id(studio.selection)
                    }
                    .padding(.horizontal, compact ? 12 : 16).padding(.bottom, 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Rectangle().fill(p.border).frame(width: 1)
                    VFXInspector().id(studio.selection).frame(width: compact ? 280 : 304).background(p.panel)
                }
            }
            VFXStatus()
        }
        .foregroundStyle(p.text).tint(p.accent)
        .sheet(isPresented: $studio.exportSheet) { VFXExport().environmentObject(studio) }
        .alert("VFX Studio", isPresented: Binding(get: { studio.error != nil }, set: { if !$0 { studio.error = nil } })) {
            Button(editor.ui("Закрыть")) { studio.error = nil }
        } message: { Text(studio.error ?? "") }
        .onDisappear { studio.transport.pause() }
    }
}

private struct VFXHeader: View {
    @EnvironmentObject private var editor: Editor
    @EnvironmentObject private var studio: VFXStudio
    @Environment(\.palette) private var p
    @StudioState private var rename = false

    var body: some View {
        HStack(spacing: 12) {
            ForgeMark().frame(width: 30, height: 34)
            Text("TextureForge").font(.system(size: 20, weight: .semibold, design: .rounded))
            Divider().frame(height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text("VFX STUDIO").font(.system(size: 9, weight: .semibold)).tracking(1.6).foregroundStyle(p.accent)
                HStack(spacing: 6) {
                    Text(studio.document.project?.deletingPathExtension().lastPathComponent ?? studio.recipe.id)
                        .font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    if studio.document.dirty { Circle().fill(p.accent).frame(width: 6, height: 6).help(editor.ui("Есть изменения")) }
                }
            }
            Spacer(minLength: 4)
            HStack(spacing: 1) {
                IconButton(icon: "arrow.uturn.backward", title: editor.ui("Отменить ⌘Z"), action: studio.undo)
                    .disabled(studio.undoStack.isEmpty).opacity(studio.undoStack.isEmpty ? 0.35 : 1)
                IconButton(icon: "arrow.uturn.forward", title: editor.ui("Повторить ⇧⌘Z"), action: studio.redo)
                    .disabled(studio.redoStack.isEmpty).opacity(studio.redoStack.isEmpty ? 0.35 : 1)
            }
            Divider().frame(height: 24)
            Menu {
                Button(editor.ui("Открыть…"), action: editor.open)
                Button(editor.ui("Создать копию эффекта"), action: studio.duplicate)
                Button(editor.ui("Переименовать эффект")) { rename = true }
                Divider()
                Button(editor.ui("Сохранить как…")) { studio.save(as: true) }
                Button(editor.ui("Сохранить рецепт JSON…")) { studio.save(json: true) }
                Button(editor.ui("Сохранить комплект Unity…"), action: studio.chooseKit)
                Divider()
                Button(editor.ui("К материалам")) { editor.leaveEffects() }
            } label: {
                Label(editor.ui("Файл"), systemImage: "folder").font(.system(size: 13, weight: .medium))
            }.menuStyle(.borderlessButton).fixedSize()
            .popover(isPresented: $rename) { VFXNameField() }
            Button { studio.save() } label: { Label(editor.ui("Сохранить"), systemImage: "square.and.arrow.down") }
                .buttonStyle(ForgeButton(primary: false))
            Button { studio.exportSheet = true } label: {
                Label(editor.ui("Экспорт для Unity"), systemImage: "square.and.arrow.up")
                    .foregroundStyle(p.dark ? Color(nsColor: NSColor(hex: "#092D2A")) : .white)
            }.buttonStyle(ForgeButton(primary: true)).disabled(studio.exporting)
        }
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

struct VFXNameField: View {
    @EnvironmentObject private var studio: VFXStudio
    var body: some View {
        StudioNameField(title: studio.ui("Переименовать эффект"), value: studio.name) { name in
            studio.edit("") { $0.name = name; $0.nameRu = name }
        }
    }
}

private struct VFXShelf: View {
    @EnvironmentObject private var editor: Editor
    @EnvironmentObject private var studio: VFXStudio
    @Environment(\.palette) private var p
    @FocusState private var searching: Bool

    var body: some View {
        let entries = studio.entries
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                Button { editor.leaveEffects() } label: {
                    Label(editor.ui("К материалам"), systemImage: "chevron.left")
                }.font(.system(size: 12, weight: .medium)).buttonStyle(.plain).foregroundStyle(p.accent)
                Button(action: editor.enterComposer) {
                    Label("VFX Composer", systemImage: "rectangle.stack.badge.play")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(p.accent)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(p.selected, in: RoundedRectangle(cornerRadius: 8))
                }.buttonStyle(.plain)
                HStack {
                    Text(editor.ui("Эффекты")).font(.system(size: 18, weight: .semibold))
                    Spacer()
                    Text("\(entries.count)").font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(p.muted).padding(.horizontal, 7).padding(.vertical, 3).background(p.raised, in: Capsule())
                }
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").foregroundStyle(p.muted)
                    TextField(editor.ui("Поиск эффектов"), text: $studio.query)
                        .textFieldStyle(.plain).focused($searching).font(.system(size: 12))
                        .onExitCommand { studio.query = ""; searching = false }
                    if !studio.query.isEmpty {
                        Button { studio.query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(p.muted)
                        }.buttonStyle(.plain).help(editor.ui("Очистить поиск"))
                    }
                }
                .padding(.horizontal, 9).frame(height: 30)
                .background(p.raised, in: RoundedRectangle(cornerRadius: 7))
                .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(searching ? p.accent : .clear) }
                HStack(spacing: 8) {
                    Menu {
                        Button(editor.ui("Все категории")) { studio.filter = nil }
                        Divider()
                        ForEach(VFXKind.allCases, id: \.self) { kind in
                            Button {
                                studio.filter = kind
                            } label: {
                                if studio.filter == kind { Label(editor.ui(kind.title), systemImage: "checkmark") }
                                else { Text(editor.ui(kind.title)) }
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "line.3.horizontal.decrease")
                            Text(editor.ui(studio.filter?.title ?? "Все категории")).lineLimit(1)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                        }.font(.system(size: 12, weight: .medium)).foregroundStyle(studio.filter == nil ? p.muted : p.accent)
                        .frame(maxWidth: .infinity, minHeight: 20).contentShape(Rectangle())
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden)
                    Button { studio.favoritesOnly.toggle() } label: {
                        Image(systemName: studio.favoritesOnly ? "star.fill" : "star")
                            .foregroundStyle(studio.favoritesOnly ? Color.orange : p.muted)
                            .frame(width: 23, height: 22).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(editor.ui("Избранное"))
                }
            }
            .padding(.horizontal, 15).padding(.top, 16).padding(.bottom, 10)
            Divider()
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(entries) { item in
                            VFXLibraryRow(entry: item).id(item.id)
                        }
                        if entries.isEmpty {
                            VStack(spacing: 9) {
                                Text(editor.ui("Эффекты не найдены")).foregroundStyle(p.muted)
                                Button(editor.ui("Сбросить фильтры"), action: studio.clearSearch).buttonStyle(.plain).foregroundStyle(p.accent)
                            }.font(.system(size: 12)).frame(maxWidth: .infinity).padding(.top, 26)
                        }
                    }.padding(8)
                }
                .onAppear { reader.scrollTo(studio.selection) }
                .onChange(of: studio.selection) { reader.scrollTo(studio.selection) }
                .onChange(of: studio.filter) { if let first = entries.first { reader.scrollTo(first.id, anchor: .top) } }
                .onChange(of: studio.query) { if let first = entries.first { reader.scrollTo(first.id, anchor: .top) } }
            }
            Divider()
            Button(action: editor.open) {
                Label(editor.ui("Открыть…"), systemImage: "folder").font(.system(size: 12, weight: .medium))
            }.buttonStyle(.plain).foregroundStyle(p.accent).padding(.horizontal, 16).frame(height: 43)
        }
        .background(Button("") { searching = true }.keyboardShortcut("f").hidden())
    }
}

private struct VFXLibraryRow: View {
    @EnvironmentObject private var studio: VFXStudio
    @Environment(\.palette) private var p
    @StudioState private var hover = false
    let entry: VFXEntry
    private static let previews = NSCache<NSURL,NSImage>()

    private var image: NSImage? {
        if let live = studio.draftImages[entry.id] { return live }
        let file = studio.thumbnailDirectory.appendingPathComponent(entry.recipe.id + ".png")
        if let result = Self.previews.object(forKey: file as NSURL) { return result }
        guard let value = NSImage(contentsOf: file) else { return nil }
        Self.previews.setObject(value, forKey: file as NSURL)
        return value
    }

    var body: some View {
        let selected = entry.id == studio.selection
        let favorite = studio.favorites.contains(entry.id)
        HStack(spacing: 9) {
            Button { studio.select(entry.id) } label: {
                HStack(spacing: 9) {
                    Group {
                        if let image { Image(nsImage: image).resizable().interpolation(.high) }
                        else {
                            ZStack {
                                Color(nsColor: NSColor(hex: "#0D1420"))
                                Image(systemName: "sparkles").foregroundStyle(Color(nsColor: NSColor(hex: entry.recipe.accent)))
                            }
                        }
                    }.frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 7))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(studio.displayName(entry.recipe)).font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(selected ? p.accent : p.text).lineLimit(2).minimumScaleFactor(0.94)
                        HStack(spacing: 5) {
                            if entry.custom { Image(systemName: "doc") }
                            Text(studio.ui(entry.recipe.generator.title))
                            if entry.dirty { Circle().fill(p.accent).frame(width: 5, height: 5) }
                        }.font(.system(size: 11)).foregroundStyle(p.muted)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(studio.displayName(entry.recipe) + " · " + entry.recipe.id)
            .accessibilityAddTraits(selected ? [.isSelected] : [])
            if favorite || hover {
                Button { studio.toggleFavorite(entry.id) } label: {
                    Image(systemName: favorite ? "star.fill" : "star").font(.system(size: 12))
                        .foregroundStyle(favorite ? Color.orange : p.muted)
                }.buttonStyle(.plain).help(studio.ui("Избранное"))
            }
        }
        .padding(6).frame(minHeight: 56)
        .background(selected ? p.selected : hover ? p.raised : .clear, in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? p.accent.opacity(0.84) : .clear) }
        .onHover { hover = $0 }
        .contextMenu {
            Button(studio.ui("Создать копию эффекта")) { studio.select(entry.id); studio.duplicate() }
            Button(studio.ui(favorite ? "Убрать из избранного" : "Добавить в избранное")) { studio.toggleFavorite(entry.id) }
            Button(studio.ui("Скопировать ID")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.recipe.id, forType: .string)
            }
        }
    }
}

private struct VFXStatus: View {
    @EnvironmentObject private var editor: Editor
    @EnvironmentObject private var studio: VFXStudio
    @Environment(\.palette) private var p
    var body: some View {
        HStack(spacing: 9) {
            Circle().fill(studio.renderError == nil && !studio.generating ? p.accent : Color.orange).frame(width: 7, height: 7)
            Text(editor.ui(studio.generating ? "Расчёт эффекта" : studio.status)).lineLimit(1)
            if studio.exporting { Button(editor.ui("Отмена"), action: studio.cancelExport).buttonStyle(.plain).foregroundStyle(p.accent) }
            if let url = studio.latestExport {
                Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                    Label(url.lastPathComponent, systemImage: "folder").lineLimit(1).truncationMode(.middle)
                }.buttonStyle(.plain).foregroundStyle(p.accent).help(editor.ui("Показать в Finder"))
            }
            Spacer()
            if let package = studio.package {
                Text("Blood · \(package.field.width) × \(package.field.width)").monospacedDigit()
                Divider().frame(height: 13)
                Text(String(format: editor.ui("Частиц — %d   Осколков — %d"), package.seeds.particles.count, package.seeds.shards.count))
                    .monospacedDigit().help(editor.ui("С учётом качества экспорта"))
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
}

private struct VFXExport: View {
    @EnvironmentObject private var studio: VFXStudio
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(studio.ui("Экспорт для Unity")).font(.system(size: 20, weight: .semibold))
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(studio.name).fontWeight(.semibold)
                    Text(studio.recipe.id).font(.system(size: 11, design: .monospaced)).foregroundStyle(p.muted)
                }
                Spacer()
                Text(studio.ui(studio.recipe.quality.title)).font(.system(size: 12, weight: .medium)).foregroundStyle(p.accent)
            }
            Divider()
            Text(studio.ui("Сохраните эффект в Assets. Программа создаст отдельную папку с рецептом, картой, частицами и фазами."))
            Text(studio.ui("Один раз добавьте папку VFX со скриптами и шейдерами в Assets/TextureForge. Если комплект уже есть, повторно копировать его не нужно."))
            Button(studio.ui("Сохранить комплект Unity…")) {
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now()+0.22) { studio.chooseKit() }
            }.buttonStyle(ForgeButton(primary: false))
            VStack(alignment: .leading, spacing: 5) {
                Text(studio.ui("Выберите effect.json в Unity и запустите команду"))
                Text("Tools → TextureForge → Create VFX Prefab").fontWeight(.semibold).textSelection(.enabled)
            }
            HStack {
                Spacer()
                Button(studio.ui("Отмена")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(studio.ui("Сохранить эффект…")) {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now()+0.22) { studio.chooseExport() }
                }.buttonStyle(ForgeButton(primary: true)).keyboardShortcut(.defaultAction)
            }
        }.font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
        .padding(24).frame(width: 450).background(p.panel).foregroundStyle(p.text)
    }
}
