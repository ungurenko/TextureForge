import SwiftUI

struct StudioInspector: View {
    @EnvironmentObject private var studio: MaterialStudio
    @EnvironmentObject private var editor: Editor
    @Environment(\.palette) private var p
    @StudioState private var rename = false
    var kit: StudioKit

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button { rename = true } label: {
                    HStack {
                        Text(studio.part?.name ?? "").lineLimit(1).truncationMode(.middle).font(.system(size: 17, weight: .semibold))
                        Image(systemName: "pencil").foregroundStyle(p.muted)
                    }
                }
                .buttonStyle(.plain).help(editor.ui("Переименовать поверхность"))
                .popover(isPresented: $rename) {
                    StudioNameField(title: editor.ui("Переименовать поверхность"), value: studio.part?.name ?? "") { name in
                        studio.edit { kit in
                            if let i = kit.parts.firstIndex(where: { $0.id == studio.selected }) { kit.parts[i].name = name }
                        }
                    }
                }
                Spacer()
                if let info = studio.currentMaps[studio.selected]?.info {
                    Text("UV \(info.percent)%").foregroundStyle(info.warning ? .orange : p.muted)
                        .font(.caption.monospacedDigit()).help(info.description(editor.language))
                }
            }.frame(height: 32).padding(.horizontal, 15).padding(.top, 12)
            HStack(spacing: 2) {
                ForEach([false, true], id: \.self) { layers in
                    let selected = studio.showLayers == layers
                    let title = layers ? editor.ui("Слои") + " · \(studio.layers.count)" : editor.ui("Материал")
                    Button {
                        studio.showLayers = layers
                        if !layers { studio.chooseTool(.pick) }
                    } label: {
                        Text(title).fontWeight(.semibold).frame(maxWidth: .infinity).frame(height: 27)
                            .foregroundStyle(selected ? p.accent : p.muted)
                            .background(selected ? p.selected : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                }
            }.padding(3).background(p.raised, in: RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 14).padding(.vertical, 9)
            Divider()
            if studio.showLayers {
                StudioLayers(kit: kit)
            } else if let item = studio.material {
                ScrollView {
                    StudioMaterialControls(kit: kit, item: item).padding(15)
                }
                .id(studio.selected)
            }
            Divider()
            Picker(editor.ui("Размер экспорта"), selection: Binding(
                get: { kit.resolution }, set: { size in studio.edit { $0.resolution = size } }
            )) {
                ForEach(Array(Set([128, 256, 512, 1024, 2048, 4096, kit.resolution])).sorted(), id: \.self) { size in
                    Text("\(String(size)) × \(String(size))").tag(size)
                }
            }.padding(.horizontal, 15).frame(height: 48)
        }
        .font(.system(size: 12, weight: .medium)).frame(width: 306).background(p.panel)
        .overlay(alignment: .leading) { Rectangle().fill(p.border).frame(width: 1) }
    }
}

private struct StudioMaterialControls: View {
    @EnvironmentObject private var studio: MaterialStudio
    @EnvironmentObject private var editor: Editor
    @Environment(\.palette) private var p
    @StudioState private var browser = false
    @StudioState private var rename = false
    let kit: StudioKit
    let item: StudioMaterial

    private var isSource: Bool { item.recipe.generator == "source" }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            let links = kit.materialUses[item.id] ?? []
            Button { browser = true } label: {
                HStack(spacing: 9) {
                    StudioChip(color: item.recipe.color, image: studio.currentMaps[studio.selected]?.textures.images["basecolor"])
                    VStack(alignment: .leading, spacing: 2) {
                        Text(editor.localized(item.recipe).name).lineLimit(2).multilineTextAlignment(.leading).fontWeight(.semibold)
                        Text(editor.ui("Выбрать материал")).font(.system(size: 11)).foregroundStyle(p.accent)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down").foregroundStyle(p.muted)
                }.padding(9).background(p.raised, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $browser, arrowEdge: .leading) {
                StudioMaterialBrowser(kit: kit, linked: links.count > 1)
            }
            WorkspaceButton.library(editor)
            HStack(spacing: 6) {
                Label(String(format: editor.ui("Связей в проекте — %d"), links.count), systemImage: "link")
                    .foregroundStyle(p.muted).help(links.joined(separator: "\n"))
                Spacer(minLength: 0)
                if links.count > 1 {
                    Button(editor.ui("Отвязать")) { studio.newMaterial(item.recipe, input: item.input) }
                        .buttonStyle(.plain).foregroundStyle(p.accent)
                        .help(editor.ui("Создать независимый материал для этой поверхности и варианта"))
                }
                Button { rename = true } label: { Image(systemName: "pencil").frame(width: 22) }
                    .buttonStyle(.plain).foregroundStyle(p.muted).help(editor.ui("Название материала"))
                    .popover(isPresented: $rename) {
                        StudioNameField(title: editor.ui("Название материала"), value: editor.localized(item.recipe).name) { name in
                            studio.updateMaterial("") { $0.recipe.name = name }
                        }
                    }
            }.font(.system(size: 11, weight: .medium))
            if links.count > 1 {
                Text(editor.ui("Правки изменят все связанные поверхности и варианты."))
                    .font(.caption).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            ColorField(title: editor.ui(isSource ? "Тонирование PNG" : "Базовый цвет"), hex: bind(\.color))
            if isSource && item.recipe.color.lowercased() != "#ffffff" {
                Button(editor.ui("Убрать тонировку")) { bind(\.color).wrappedValue = "#ffffff" }
                    .buttonStyle(.plain).foregroundStyle(p.accent)
            }
            if !isSource || item.recipe.glow > 0 {
                ColorField(title: editor.ui(isSource ? "Цвет свечения" : "Акцент"), hex: bind(\.accent))
            }
            if studio.project?.mesh.surfaces.first(where: { $0.id == studio.selected })?.vertexGeometry != nil {
                CompactSlider(title: editor.ui("Цвет вершин"), value: Binding(
                    get: { studio.part?.vertex_mix ?? 0 }, set: { value in
                        studio.edit("vertex_mix") { kit in
                            if let i = kit.parts.firstIndex(where: { $0.id == studio.selected }) { kit.parts[i].vertex_mix = value }
                        }
                    }
                )).help(editor.ui("Влияние исходного цвета модели на эту поверхность во всех вариантах"))
            }
            CompactSlider(title: editor.ui("Шероховатость"), value: bind(\.roughness))
            CompactSlider(title: editor.ui("Металличность"), value: bind(\.metallic))
            CompactSlider(title: editor.ui("Рельеф"), value: bind(\.depth))
            if !isSource { CompactSlider(title: editor.ui("Износ"), value: bind(\.wear)) }
            CompactSlider(title: editor.ui("Микродетали"), value: bind(\.micro))
            CompactSlider(title: editor.ui("Свечение"), value: bind(\.glow))
            Divider()
            StudioSmartMenu()
            DisclosureGroup(editor.ui(isSource ? "Микродетали" : "Генератор и узор")) {
                VStack(alignment: .leading, spacing: 10) {
                    if !isSource {
                        Picker(editor.ui("Узор"), selection: bind(\.pattern)) {
                            ForEach(editor.patterns[item.recipe.generator] ?? [], id: \.self) { pattern in
                                Text(editor.patternLabel(item.recipe.generator, pattern)).tag(pattern)
                            }
                        }
                        CompactSlider(title: editor.shapeLabel(item.recipe.generator), value: bind(\.shape))
                    }
                    CompactSlider(title: editor.ui("Масштаб"), value: Binding(
                        get: { Double(item.recipe.scale) }, set: { bind(\.scale).wrappedValue = Int($0) }
                    ), range: 1...128)
                    Picker(editor.ui("Поворот"), selection: bind(\.rotation)) {
                        ForEach([0,90,180,270], id: \.self) { Text("\($0)°").tag($0) }
                    }
                    StudioSeed(value: bind(\.seed))
                }.padding(.top, 8)
            }
            Picker(editor.ui("Шейдер Unity"), selection: Binding(
                get: { item.recipe.shader ?? "lit" }, set: { value in bind(\.shader).wrappedValue = value }
            )) {
                Text("URP Lit").tag("lit")
                Text(editor.ui("Авто")).tag("auto")
                Divider()
                ForEach(editor.shaderProfiles) { profile in Text(profile.name(in: editor.language)).tag(profile.id) }
            }
        }
    }

    private func bind<T>(_ path: WritableKeyPath<Recipe,T>) -> Binding<T> {
        studio.recipeBinding(path, fallback: item.recipe[keyPath: path])
    }
}

struct StudioSeed: View {
    @EnvironmentObject private var editor: Editor
    @Binding var value: Int
    var body: some View {
        HStack {
            Text("Seed")
            Spacer()
            TextField("Seed", value: Binding(get: { value }, set: { value = min(1_000_000_000, max(0, $0)) }),
                      format: .number.grouping(.never)).textFieldStyle(.roundedBorder).monospacedDigit().frame(width: 100)
            IconButton(icon: "dice", title: editor.ui("Случайный seed")) { value = Int.random(in: 0...1_000_000_000) }
        }
    }
}

private struct StudioMaterialBrowser: View {
    @EnvironmentObject private var studio: MaterialStudio
    @EnvironmentObject private var editor: Editor
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @StudioState private var query = ""
    @StudioState private var project = false
    @StudioState private var replaceLinked = false
    var kit: StudioKit
    var linked: Bool

    var body: some View {
        let tokens = MaterialIndex.tokens(query)
        let match = { (item: Recipe) in editor.matches(item, tokens: tokens) }
        VStack(alignment: .leading, spacing: 12) {
            Picker(editor.ui("Выбрать материал"), selection: $project) {
                Text(editor.ui("Библиотека")).tag(false)
                Text(editor.ui("Связать с материалом")).tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            TextField(editor.ui("Поиск материалов"), text: $query).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if project {
                        let uses = kit.materialUses
                        ForEach(kit.materials.filter { match($0.recipe) || (!query.isEmpty && $0.id.localizedCaseInsensitiveContains(query)) }) { item in
                            button(item.recipe, subtitle: item.id, active: item.id == studio.material?.id, links: uses[item.id] ?? []) {
                                studio.assign(item.id)
                                dismiss()
                            }
                        }
                    } else {
                        if match(editor.recipe) && editor.sourceImage == nil && editor.inputMaps.isEmpty && editor.recipe.generator != "source" {
                            button(editor.recipe, subtitle: editor.ui("Из редактора")) { assign(editor.recipe) }
                            Divider()
                        }
                        ForEach(editor.library.filter(match), id: \.name) { recipe in
                            button(recipe, subtitle: editor.generatorLabel(recipe.category)) { assign(recipe) }
                        }
                    }
                }
            }.frame(height: 310)
            if !project {
                if linked {
                    Toggle(editor.ui("Заменить на всех связанных поверхностях"), isOn: $replaceLinked)
                }
                Button(editor.ui("Текстура из PNG или SVG…")) {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { studio.chooseImage(asDecal: false) }
                }
            } else {
                Text(editor.ui("Правки изменят все связанные поверхности и варианты."))
                    .font(.caption).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(16).frame(width: 350)
    }

    private func button(_ item: Recipe, subtitle: String, active: Bool = false, links: [String]? = nil,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if project { StudioChip(color: item.color) }
                else { MaterialSwatch(recipe: item, executable: editor.cli, size: 33) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(editor.localized(item).name).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                    Text(subtitle).font(.caption).foregroundStyle(p.muted).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                if let links {
                    Label(String(links.count), systemImage: "link").font(.caption.monospacedDigit())
                        .foregroundStyle(p.muted).help(links.joined(separator: "\n"))
                }
                if active { Image(systemName: "checkmark").foregroundStyle(p.accent) }
            }.padding(6).contentShape(Rectangle())
                .background(active ? p.selected : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        }.buttonStyle(.plain)
    }

    private func assign(_ recipe: Recipe) {
        editor.applyToStudio(recipe, linked: linked, all: replaceLinked)
        dismiss()
    }
}
