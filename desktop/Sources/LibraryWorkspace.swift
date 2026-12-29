import AppKit
import SwiftUI

struct WorkspaceButton: View {
    @Environment(\.palette) private var p
    let title: String
    let icon: String
    var shortcut: String? = nil
    let hint: String
    var spacing: CGFloat? = nil
    var minSpace: CGFloat? = nil
    let action: () -> Void

    @MainActor static func library(_ editor: Editor) -> Self {
        Self(title: "Material Library", icon: "square.grid.2x2", shortcut: "⌘L",
             hint: editor.ui("Открыть каталог материалов"), spacing: 8, minSpace: 0, action: editor.toggleLibrary)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: spacing) {
                Image(systemName: icon)
                Text(title).fontWeight(.semibold)
                Spacer(minLength: minSpace)
                if let shortcut { Text(shortcut).font(.caption.monospaced()) }
                else { Image(systemName: "chevron.right").font(.caption) }
            }
            .foregroundStyle(p.accent).padding(10)
            .background(p.selected, in: RoundedRectangle(cornerRadius: 8))
        }.buttonStyle(.plain).help(hint)
    }
}

private struct RenderedSwatch: View {
    @EnvironmentObject private var editor: Editor
    let material: Recipe

    private static let previews: NSCache<NSURL, NSImage> = {
        let cache = NSCache<NSURL, NSImage>()
        cache.countLimit = 48
        return cache
    }()

    private func image(_ url: URL) -> NSImage? {
        if let result = Self.previews.object(forKey: url as NSURL) { return result }
        guard let result = NSImage(contentsOf: url) else { return nil }
        Self.previews.setObject(result, forKey: url as NSURL)
        return result
    }

    var body: some View {
        Color.clear.aspectRatio(1, contentMode: .fit).overlay {
            if let url = editor.materialIndex.images[material.name], let preview = image(url) {
                Image(nsImage: preview).resizable().interpolation(.high).scaledToFill()
            } else {
                GeometryReader { geo in
                    MaterialSwatch(recipe: material, executable: editor.cli, size: geo.size.width)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .accessibilityHidden(true)
    }
}

private struct MaterialCard: View {
    @EnvironmentObject private var editor: Editor
    @Environment(\.palette) private var p
    let material: Recipe
    let selected: Bool
    let choose: () -> Void
    let open: () -> Void
    @StudioState private var hovering = false

    var body: some View {
        let favorite = editor.favorites.contains(material.name)
        let labels = editor.localized(material)
        VStack(alignment: .leading, spacing: 0) {
            RenderedSwatch(material: material)
                .overlay(alignment: .topTrailing) {
                    if hovering || favorite {
                        Button { editor.toggleFavorite(material.name) } label: {
                            Image(systemName: favorite ? "star.fill" : "star")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(favorite ? Color(red: 1, green: 0.84, blue: 0.39) : .white)
                                .frame(width: 26, height: 26).background(.black.opacity(0.58), in: Circle())
                        }.buttonStyle(.plain).padding(6).help(editor.ui("Избранное"))
                    }
                }
            VStack(alignment: .leading, spacing: 3) {
                Text(labels.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(p.text)
                    .lineLimit(2).minimumScaleFactor(0.9).fixedSize(horizontal: false, vertical: true)
                Text(editor.generatorLabel(material.generator)).font(.system(size: 11)).foregroundStyle(p.muted)
                    .lineLimit(1).minimumScaleFactor(0.88)
            }
            .frame(maxWidth: .infinity, minHeight: 47, alignment: .leading)
            .padding(.horizontal, 6).padding(.vertical, 4)
        }
        .padding(4)
        .background(selected ? p.selected : hovering ? p.raised : p.panel, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? p.accent : p.border.opacity(0.65), lineWidth: selected ? 2 : 1)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2, perform: open)
        .onTapGesture(perform: choose)
        .contextMenu {
            Button(editor.ui(editor.inStudio ? "Применить к поверхности" : "Открыть в редакторе"), action: open)
            Button(editor.ui(favorite ? "Убрать из избранного" : "Добавить в избранное")) { editor.toggleFavorite(material.name) }
            Button(editor.ui("Скопировать ID")) { editor.copyMaterialID(material) }
        }
        .help(labels.name + "\n" + labels.description)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { choose() }
    }
}

struct LibraryWorkspace: View {
    @EnvironmentObject private var editor: Editor
    @Environment(\.palette) private var p
    @ObservedObject var studio: MaterialStudio
    @StudioState private var scope = LibraryScope.all
    @StudioState private var filter = ""
    @StudioState private var query = ""
    @StudioState private var alphabetical = false
    @StudioState private var compact = false
    @StudioState private var columns = 1
    @StudioState private var replaceLinked = false
    @FocusState private var focusSearch: Bool

    private var displayed: [Recipe] {
        editor.browse(scope: scope, category: filter, text: query, alphabetical: alphabetical)
    }

    private func pick(_ item: Recipe) {
        editor.libraryFocus = editor.keysByName[item.name] ?? ""
    }

    private var linked: Bool {
        guard editor.inStudio, let id = studio.material?.id else { return false }
        return (studio.project?.kit.materialUses[id]?.count ?? 0) > 1
    }

    private var canApply: Bool {
        !editor.exporting && !editor.filtering && (!editor.inStudio ||
            (!studio.loading && !studio.exporting && studio.part != nil && studio.material != nil))
    }

    private func apply(_ item: Recipe) {
        guard canApply else { return }
        pick(item)
        if editor.inStudio {
            editor.applyToStudio(item, linked: linked, all: replaceLinked)
        } else {
            editor.selectPreset(item)
        }
        editor.inLibrary = false
    }

    var body: some View {
        let entries = displayed
        let current = entries.first { editor.keysByName[$0.name] == editor.libraryFocus } ?? entries.first
        VStack(spacing: 0) {
            header
            Divider()
            HStack(spacing: 0) {
                sidebar
                Divider()
                VStack(spacing: 0) {
                    gridHeader(entries.count)
                    if let current {
                        grid(entries, current: current)
                    } else { empty }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                if let current {
                    Divider()
                    inspector(current)
                }
            }
        }
        .foregroundStyle(p.text)
        .onExitCommand {
            if !query.isEmpty { query = "" }
            else { editor.inLibrary = false }
        }
        .onChange(of: studio.selected) { _, _ in replaceLinked = false }
        .background(Button("") { focusSearch = true }.keyboardShortcut("f").hidden())
    }

    private var header: some View {
        HStack(spacing: 13) {
            Button { editor.inLibrary = false } label: {
                Image(systemName: "chevron.left").font(.system(size: 14, weight: .semibold))
                    .frame(width: 28, height: 28).background(p.raised, in: RoundedRectangle(cornerRadius: 7))
            }.buttonStyle(.plain).help(editor.ui("Вернуться к проекту"))
            ForgeMark().frame(width: 24, height: 28)
            Text("Material Library").font(.system(size: 18, weight: .semibold, design: .rounded))
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(p.muted)
                TextField(editor.ui("Найти материал, узор или тег"), text: $query)
                    .focused($focusSearch).textFieldStyle(.plain).font(.system(size: 13))
                if query.isEmpty {
                    Text("⌘F").font(.caption.monospaced()).foregroundStyle(p.muted)
                        .onTapGesture { focusSearch = true }
                } else {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(p.muted) }
                        .buttonStyle(.plain).help(editor.ui("Очистить поиск"))
                }
            }.padding(.horizontal, 10).frame(minWidth: 252, maxWidth: 420, minHeight: 34)
                .background(p.raised, in: RoundedRectangle(cornerRadius: 9))
                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(focusSearch ? p.accent : .clear) }
            Spacer(minLength: 12)
            Menu {
                LanguagePicker()
            } label: { Image(systemName: "globe").font(.system(size: 15)) }
                .menuStyle(.borderlessButton).fixedSize().help(editor.ui("Язык"))
            IconButton(icon: editor.dark ? "sun.max" : "moon", title: editor.ui("Сменить тему")) { editor.dark.toggle() }
            Button(editor.ui(editor.inStudio ? "К модели" : "К редактору")) { editor.inLibrary = false }
                .buttonStyle(ForgeButton())
        }
        .padding(.leading, 84).padding(.trailing, 16).frame(height: 60).background(p.panel)
    }

    private func choice(_ label: String, _ symbol: String, _ count: Int, _ active: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol).frame(width: 17).font(.system(size: 13, weight: .medium))
                Text(label).font(.system(size: 12, weight: active ? .semibold : .medium))
                    .lineLimit(1).minimumScaleFactor(0.83).allowsTightening(true)
                Spacer(minLength: 1)
                Text(String(count)).font(.system(size: 11).monospacedDigit()).foregroundStyle(active ? p.accent : p.muted)
            }
            .foregroundStyle(active ? p.accent : p.text)
            .padding(.horizontal, 9).frame(height: 32).contentShape(Rectangle())
            .background(active ? p.selected : .clear, in: RoundedRectangle(cornerRadius: 7))
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : []).help(label)
    }

    private var sidebar: some View {
        let count = Dictionary(grouping: editor.library, by: \.category).mapValues(\.count)
        let categories = count.keys.sorted {
            if count[$0] != count[$1] { return count[$0, default: 0] > count[$1, default: 0] }
            return editor.generatorLabel($0).localizedStandardCompare(editor.generatorLabel($1)) == .orderedAscending
        }
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(LibraryScope.allCases, id: \.self) { s in
                choice(editor.ui(s.rawValue),s.icon,editor.library.filter { editor.includes($0, in: s) }.count,filter.isEmpty && scope == s) {
                    scope = s; filter = ""
                }
            }
            Divider().padding(.vertical, 11)
            Text(editor.ui("Категории").uppercased()).tracking(1.3).foregroundStyle(p.muted)
                .font(.system(size: 10, weight: .semibold)).padding(.horizontal, 10).padding(.bottom, 5)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(categories, id: \.self) { key in
                        choice(editor.generatorLabel(key), LibraryWorkspace.symbols[key] ?? "cube", count[key] ?? 0, filter == key) {
                            filter = key; scope = .all
                        }
                    }
                }
            }
        }
        .frame(width: 190)
        .padding(.horizontal, 10).padding(.top, 14)
        .background(p.panel)
    }

    static let symbols = ["metal":"shield", "leather":"bag", "fabric":"square.grid.3x3", "stone":"mountain.2",
        "wood":"tree", "nature":"sun.haze", "skin":"person.crop.circle", "hair":"comb", "eye":"eye",
        "fantasy":"wand.and.stars", "shell":"water.waves", "leaf":"leaf", "pearl":"circle.hexagongrid",
        "bone":"cross", "chitin":"ladybug", "bark":"tree", "crystal_growth":"diamond", "gemstone":"hexagon",
        "masonry":"square.grid.3x2", "feather":"bird", "horn":"tornado", "porcelain":"cup.and.saucer", "terrain":"map"]

    private func gridHeader(_ count: Int) -> some View {
        HStack(spacing: 10) {
            Text(filter.isEmpty ? editor.ui(scope.rawValue) : editor.generatorLabel(filter))
                .font(.system(size: 18, weight: .semibold)).lineLimit(1)
            Text(String(count)).font(.system(size: 12).monospacedDigit()).foregroundStyle(p.muted)
            Spacer(minLength: 4)
            Menu {
                Button(editor.ui("По подборке")) { alphabetical = false }
                Button(editor.ui("По названию")) { alphabetical = true }
            } label: {
                Label(editor.ui(alphabetical ? "По названию" : "По подборке"), systemImage: "arrow.up.arrow.down")
                    .font(.system(size: 12)).foregroundStyle(p.muted)
            }.menuStyle(.borderlessButton).fixedSize()
            IconButton(icon: compact ? "square.grid.2x2" : "square.grid.3x3", title: editor.ui("Размер образцов")) { compact.toggle() }
        }.padding(.horizontal, 18).frame(height: 55)
    }

    private func grid(_ entries: [Recipe], current: Recipe) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: compact ? 109 : 148), spacing: 12)], spacing: 14) {
                    ForEach(entries, id: \.name) { item in
                        MaterialCard(material: item, selected: item.name == current.name,
                                     choose: { pick(item) }, open: { apply(item) }).id(item.name)
                    }
                }.onGeometryChange(for: Int.self) { proxy in
                    max(1, Int((proxy.size.width + 12) / (compact ? 121 : 160)))
                } action: { count in columns = count }
                .padding(.horizontal, 17).padding(.bottom, 18)
            }
            .onAppear { reader.scrollTo(current.name, anchor: .center) }
            .onChange(of: entries.map(\.name)) { _, _ in
                reader.scrollTo(current.name, anchor: .center)
            }
            .onMoveCommand { direction in
                guard !focusSearch, let index = entries.firstIndex(where: { $0.name == current.name }) else { return }
                let stride = columns
                let move: Int
                switch direction {
                case .left: move = -1
                case .right: move = 1
                case .down: move = stride
                case .up: move = -stride
                @unknown default: return
                }
                guard entries.indices.contains(index + move) else { return }
                let item = entries[index + move]
                pick(item)
                reader.scrollTo(item.name)
            }
        }
    }

    private var empty: some View {
        VStack(spacing: 16) {
            Image(systemName: "magnifyingglass").font(.system(size: 30)).foregroundStyle(p.muted)
            Text(editor.ui("Материалы не найдены")).font(.headline)
            Button(editor.ui("Все материалы")) { query = ""; filter = ""; scope = .all }.buttonStyle(ForgeButton())
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func detail(_ title: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            Text(editor.ui(title)).font(.system(size: 12)).foregroundStyle(p.muted)
            Spacer(minLength: 0)
            Text(value).font(.system(size: 12, weight: .medium)).multilineTextAlignment(.trailing).lineLimit(2)
        }
    }

    private func inspector(_ item: Recipe) -> some View {
        let labels = editor.localized(item)
        let starred = editor.favorites.contains(item.name)
        let id = editor.keysByName[item.name] ?? ""
        return VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    RenderedSwatch(material: item)
                        .overlay(alignment: .topTrailing) {
                            Button { editor.toggleFavorite(item.name) } label: {
                                Image(systemName: starred ? "star.fill" : "star")
                                    .foregroundStyle(starred ? Color(red: 1, green: 0.84, blue: 0.39) : .white)
                                    .frame(width: 30, height: 30).background(.black.opacity(0.60), in: Circle())
                            }.buttonStyle(.plain).padding(10).help(editor.ui("Избранное"))
                        }
                    Text(labels.name).font(.system(size: 19, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                    Text(labels.description).font(.system(size: 12)).lineSpacing(3).foregroundStyle(p.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 12) {
                        ForEach([item.color,item.accent].indices, id:\.self) { index in
                            let hex = [item.color,item.accent][index]
                            HStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: NSColor(hex: hex)))
                                    .frame(width: 21, height: 19)
                                    .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(p.border.opacity(0.5)) }
                                Text(hex.uppercased()).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                            }
                        }
                    }
                    Divider()
                    detail("Генератор", editor.generatorLabel(item.generator))
                    detail("Узор", editor.patternLabel(item.generator, item.pattern))
                    detail("Шероховатость", item.roughness.formatted(.number.precision(.fractionLength(2))))
                    detail("Металличность", item.metallic.formatted(.number.precision(.fractionLength(2))))
                    detail("Размер тайла", item.tile_size.formatted(.number.precision(.fractionLength(0...3))) + editor.ui(" м"))
                    detail("Seed", String(item.seed))
                    Button { editor.copyMaterialID(item) } label: {
                        HStack(spacing: 7) {
                            Text(id).lineLimit(1).font(.system(size: 11, design: .monospaced))
                            Spacer(minLength: 0)
                            Image(systemName: "doc.on.doc")
                        }.padding(9).background(p.raised, in: RoundedRectangle(cornerRadius: 7))
                    }.buttonStyle(.plain).help(editor.ui("Скопировать ID"))
                }.padding(16)
            }.id(item.name)
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                if editor.inStudio {
                    Text(studio.part?.name ?? editor.ui("Выберите поверхность")).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    if linked {
                        Toggle(editor.ui("Заменить на всех связанных поверхностях"), isOn: $replaceLinked)
                            .font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Button { apply(item) } label: {
                    HStack {
                        Text(editor.ui(editor.inStudio ? "Применить к поверхности" : "Открыть в редакторе"))
                        Spacer()
                        Image(systemName: "return")
                    }
                }.buttonStyle(ForgeButton(primary: true)).disabled(!canApply).keyboardShortcut(.defaultAction)
            }.padding(16)
        }.frame(width: 285).background(p.panel)
    }
}

extension Editor {
    func copyMaterialID(_ item: Recipe) {
        guard let id = keysByName[item.name] else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(id, forType: .string)
    }
}
