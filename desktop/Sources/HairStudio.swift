import AppKit
import SwiftUI

struct HairShelf: View {
    @EnvironmentObject private var editor: Editor
    @Environment(\.palette) private var p

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { editor.useGeneralEditor = true } label: {
                Label(editor.ui("Библиотека и 3D"), systemImage: "chevron.left")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(p.accent)
            }
            .buttonStyle(.plain).padding(16)
            Text("Hair Studio").font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundStyle(p.text).padding(.horizontal, 16).padding(.bottom, 12)
            ScrollView {
                VStack(spacing: 5) {
                    ForEach(editor.hairPresets, id: \.pattern) { item in
                        presetButton(item)
                    }
                    Divider().padding(.vertical, 10)
                    VariantsEditor().padding(.horizontal, 6)
                }.padding(.horizontal, 10).padding(.bottom, 16)
            }
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                Button(action: editor.open) {
                    Label(editor.ui("Открыть рецепт…"), systemImage: "folder")
                }
                Button(action: editor.saveRecipe) {
                    Label(editor.ui("Сохранить рецепт JSON…"), systemImage: "doc.badge.arrow.up")
                }
            }
            .buttonStyle(.plain).font(.system(size: 12, weight: .medium))
            .foregroundStyle(p.accent).padding(16)
        }
        .frame(width: 220).background(p.panel)
        .overlay(alignment: .trailing) { Rectangle().fill(p.border).frame(width: 1) }
    }

    private func presetButton(_ item: Recipe) -> some View {
        let active = item.pattern == editor.recipe.pattern
        let localized = editor.localized(active ? editor.recipe : item)
        return Button {
            if !active { editor.selectPreset(item) }
        } label: {
            HStack(spacing: 10) {
                if active, let image = editor.maps.images["basecolor"] {
                    Image(decorative: image, scale: 1)
                        .resizable().interpolation(.high).frame(width: 46, height: 46)
                        .background(Color(nsColor: NSColor(hex: "#BCC9CC")))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .accessibilityHidden(true)
                } else {
                    MaterialSwatch(recipe: item, executable: editor.cli, size: 46)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(editor.ui(PatternCatalog.title(item.pattern)))
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(active ? p.accent : p.text)
                    if localized.name != editor.ui(PatternCatalog.title(item.pattern)) {
                        Text(localized.name).font(.system(size: 11)).foregroundStyle(p.muted).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                if active {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(p.accent)
                }
            }
            .padding(8).contentShape(Rectangle())
            .background(active ? p.selected : Color.clear, in: RoundedRectangle(cornerRadius: 9))
            .overlay { RoundedRectangle(cornerRadius: 9).stroke(active ? p.accent : .clear) }
        }
        .buttonStyle(.plain).help(localized.description)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct HairInspector: View {
    @EnvironmentObject private var editor: Editor
    @Environment(\.palette) private var p

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(editor.ui("Параметры")).font(.system(size: 17, weight: .semibold))
                Spacer()
                if let original = editor.hairPresets.first(where: { $0.pattern == editor.recipe.pattern }) {
                    Button { editor.selectPreset(original) } label: {
                        Label(editor.ui("Сбросить"), systemImage: "arrow.counterclockwise")
                            .font(.system(size: 11, weight: .medium))
                    }.buttonStyle(.plain).foregroundStyle(p.accent)
                        .disabled(editor.recipe == original && editor.sourceImage == nil && editor.inputMaps.isEmpty)
                        .help(editor.ui("Вернуться к исходному рецепту"))
                }
            }.padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 12)
            GeometryReader { area in
                ScrollView {
                    parameters(compact: area.size.height < 620)
                }
            }
            Divider()
            Picker(editor.ui("Размер экспорта"), selection: editor.binding(\.resolution, "resolution")) {
                ForEach(Array(Set([256, 512, 1024, 2048, 4096, editor.recipe.resolution])).sorted(), id: \.self) { size in
                    Text("\(String(size)) × \(String(size))").tag(size)
                }
            }.padding(16)
        }
        .font(.system(size: 12, weight: .medium)).foregroundStyle(p.text)
        .frame(width: 310).background(p.panel)
        .overlay(alignment: .leading) { Rectangle().fill(p.border).frame(width: 1) }
    }

    private func parameters(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 3 : 10) {
            TextField(editor.ui("Название материала"), text: editor.nameBinding)
                .textFieldStyle(.roundedBorder)
            SectionTitle(title: editor.ui("Форма"), icon: "waveform.path").padding(.top, compact ? 0 : 6)
            CompactSlider(title: editor.ui("Плотность"), value: Binding(
                get: { Double(editor.recipe.scale) },
                set: { value in editor.edit("scale") { $0.scale = Int(value.rounded()) } }
            ), range: 1...128)
            if editor.recipe.pattern == "brows" {
                CompactSlider(title: editor.ui("Высота изгиба"), value: editor.binding(\.shape, "shape"))
            }
            hairParameter("Толщина", "thickness", \.thickness, 0.46)
            hairParameter("Группировка", "clump", \.clump, 0.55)
            hairParameter("Волнистость", "curl", \.curl, 0.18)
            hairParameter("Разброс", "spread", \.spread, 0.35)
            hairParameter("Сужение кончика", "taper", \.taper, 0.70).help(editor.ui("Чем выше значение, тем тоньше кончики"))
            hairParameter("Пушок", "flyaway", \.flyaway, 0.18)
            Toggle(editor.ui("Отразить по горизонтали"), isOn: Binding(
                get: { editor.recipe.mirror ?? false },
                set: { value in editor.edit("mirror") { $0.mirror = value } }
            )).toggleStyle(.switch).controlSize(.small)
            Divider().padding(.vertical, compact ? 0 : 3)
            SectionTitle(title: editor.ui("Цвет"), icon: "paintpalette")
            if !compact {
                LinearGradient(colors: [Color(nsColor: NSColor(hex: editor.recipe.color)),
                                        Color(nsColor: NSColor(hex: editor.recipe.accent))],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(height: 10).clipShape(Capsule()).accessibilityHidden(true)
            }
            ColorField(title: editor.ui("У корней"), hex: editor.binding(\.color, "color"))
            ColorField(title: editor.ui("На концах"), hex: editor.binding(\.accent, "accent"))
            hairParameter("Седина", "grayness", \.grayness, 0)
            Divider().padding(.vertical, compact ? 0 : 3)
            SectionTitle(title: editor.ui("Поверхность"), icon: "square.stack.3d.up")
            CompactSlider(title: editor.ui("Шероховатость"), value: editor.binding(\.roughness, "roughness"))
            CompactSlider(title: editor.ui("Рельеф"), value: editor.binding(\.depth, "depth"))
            HStack {
                Text("Seed")
                Spacer()
                TextField("Seed", value: Binding(get: { editor.recipe.seed }, set: { value in
                    editor.edit("seed") { $0.seed = min(1_000_000_000, max(0, value)) }
                }), format: .number.grouping(.never))
                    .textFieldStyle(.roundedBorder).monospacedDigit().frame(width: 100)
                IconButton(icon: "dice", title: editor.ui("Случайный seed")) {
                    editor.edit("random") { $0.seed = Int.random(in: 0...1_000_000_000) }
                }
            }
        }.padding(.horizontal, 16).padding(.bottom, 12)
    }

    private func hairParameter(_ title: String, _ key: String, _ path: WritableKeyPath<Recipe, Double?>, _ fallback: Double) -> some View {
        let parameter = editor.binding(path, key)
        return CompactSlider(title: editor.ui(title), value: Binding(
            get: { parameter.wrappedValue ?? fallback },
            set: { parameter.wrappedValue = $0 }
        ))
    }
}

struct CompactSlider: View {
    @Environment(\.palette) private var p
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1

    var body: some View {
        let factor = range.upperBound == 1 ? 100.0 : 1.0
        let integer = Binding<Int>(
            get: { Int((min(range.upperBound, max(range.lowerBound, value)) * factor).rounded()) },
            set: { value = min(range.upperBound, max(range.lowerBound, Double($0) / factor)) }
        )
        HStack(spacing: 6) {
            Text(title).lineLimit(1).minimumScaleFactor(0.9).frame(width: 103, alignment: .leading)
            Slider(value: Binding(get: { value }, set: { value = ($0 * factor).rounded() / factor }), in: range)
                .tint(p.accent).accessibilityLabel(title)
            HStack(spacing: 0) {
                TextField(title, value: integer, format: .number.grouping(.never))
                    .textFieldStyle(.plain).multilineTextAlignment(.center).accessibilityLabel(title)
                if factor == 100 { Text("%").foregroundStyle(p.muted) }
            }
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .padding(.horizontal, 5).frame(width: 46, height: 22)
            .background(p.raised, in: RoundedRectangle(cornerRadius: 5))
        }
    }
}
