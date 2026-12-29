import SwiftUI
import AppKit

struct SectionTitle: View {
    @Environment(\.palette) private var p
    var title: String
    var icon: String
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(p.accent)
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(p.text)
        }
    }
}

struct ParameterSlider: View {
    @Environment(\.palette) private var p
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(p.text)
                Spacer()
                Text(String(format: "%.2f", value))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(p.muted)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(p.raised, in: RoundedRectangle(cornerRadius: 5))
            }
            Slider(value: $value, in: range).tint(p.accent)
                .accessibilityLabel(title)
        }
    }
}

@MainActor
final class HexDraft: ObservableObject {
    @Published var value = ""
}

struct ColorField: View {
    @EnvironmentObject var editor: Editor
    @Environment(\.palette) private var p
    @StateObject private var draft = HexDraft()
    var title: String
    @Binding var hex: String
    private func normalized(_ value: String) -> String? {
        let digits = value.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard digits.count == 6, digits.unicodeScalars.allSatisfy({ CharacterSet(charactersIn: "0123456789abcdefABCDEF").contains($0) }) else { return nil }
        return "#" + digits.uppercased()
    }
    var body: some View {
        HStack {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(p.text)
            Spacer()
            TextField("HEX", text: $draft.value)
                .textFieldStyle(.plain).font(.system(size: 11, weight: .medium, design: .monospaced))
                .frame(width: 65).foregroundStyle(draft.value.isEmpty || normalized(draft.value) != nil ? p.muted : .orange)
                .help(editor.ui("Введите шесть шестнадцатеричных цифр"))
                .onSubmit {
                    if let valid = normalized(draft.value) { hex = valid; draft.value = valid }
                    else { draft.value = hex }
                }
            ColorPicker(title, selection: Binding(
                get: { Color(nsColor: NSColor(hex: hex)) },
                set: { hex = NSColor($0).hexString }
            ), supportsOpacity: false).labelsHidden()
        }
        .onAppear { draft.value = hex }
        .onChange(of: hex) { draft.value = hex }
        .onChange(of: draft.value) {
            if let valid = normalized(draft.value), valid != hex.uppercased() { hex = valid }
        }
    }
}

struct Inspector: View {
    @EnvironmentObject var editor: Editor
    @Environment(\.palette) private var p
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(editor.ui("Инспектор")).font(.system(size: 17, weight: .semibold)).foregroundStyle(p.text)
                Spacer()
                Image(systemName: "slider.horizontal.3").font(.system(size: 14)).foregroundStyle(p.muted)
            }.padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 14)
            HStack(spacing: 2) {
                ForEach(["Материал", "Слои", "Граф"], id: \.self) { section in
                    Button { editor.selectedSection = section } label: {
                        Text(editor.ui(section)).font(.system(size: 11, weight: .semibold))
                            .frame(maxWidth: .infinity).padding(.vertical, 7)
                            .foregroundStyle(editor.selectedSection == section ? p.accent : p.muted)
                            .background(editor.selectedSection == section ? p.selected : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                    }.buttonStyle(.plain)
                }
            }.padding(3).background(p.raised, in: RoundedRectangle(cornerRadius: 8)).padding(.horizontal, 15).padding(.bottom, 14)
            Rectangle().fill(p.border).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch editor.selectedSection {
                    case "Слои": LayerEditor()
                    case "Граф": GraphEditor()
                    default: MaterialEditor()
                    }
                    Rectangle().fill(p.border).frame(height: 1)
                    StudioControls()
                    Rectangle().fill(p.border).frame(height: 1)
                    VariantsEditor()
                }.padding(16)
            }
        }.frame(width: 286).background(p.panel)
        .overlay(alignment: .leading) { Rectangle().fill(p.border).frame(width: 1) }
    }
}

struct MaterialEditor: View {
    @EnvironmentObject var editor: Editor
    @Environment(\.palette) private var p
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: editor.ui("Основные свойства"), icon: "circle.lefthalf.filled")
            TextField(editor.ui("Название материала"), text: editor.nameBinding).textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
            Picker(editor.ui("Шейдер Unity"), selection: Binding(
                get: { editor.recipe.shader ?? "lit" },
                set: { id in editor.edit("shader") { $0.shader = id == "lit" ? nil : id } }
            )) {
                Text("URP Lit").tag("lit")
                Text(editor.ui("Авто")).tag("auto")
                Divider()
                ForEach(editor.shaderProfiles) { profile in
                    Text(profile.name(in: editor.language)).tag(profile.id)
                }
            }.font(.system(size: 12))
            if let shader = editor.recipe.shader, shader != "lit" {
                Text(editor.ui("Здесь видны карты. Эффект шейдера появится в Unity."))
                    .font(.system(size: 11)).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
            ColorField(title: editor.ui("Базовый цвет"), hex: editor.binding(\.color, "color"))
            ColorField(title: editor.ui("Акцент"), hex: editor.binding(\.accent, "accent"))
            ParameterSlider(title: editor.ui("Шероховатость"), value: editor.binding(\.roughness, "roughness"))
            ParameterSlider(title: editor.ui("Металличность"), value: editor.binding(\.metallic, "metallic"))
            Rectangle().fill(p.border).frame(height: 1)
            SectionTitle(title: editor.ui("Поверхность"), icon: "square.stack.3d.up")
            ParameterSlider(title: editor.ui("Глубина рельефа"), value: editor.binding(\.depth, "depth"))
            ParameterSlider(title: editor.recipe.generator == "skin" ? editor.ui("Веснушки") : editor.ui("Износ"), value: editor.binding(\.wear, "wear"))
            ParameterSlider(title: editor.ui("Микродетали"), value: editor.binding(\.micro, "micro"))
            ParameterSlider(title: editor.ui("Свечение"), value: editor.binding(\.glow, "glow"))
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 10) {
                    Picker(editor.ui("Тип"), selection: Binding(get: { editor.recipe.generator }, set: editor.setGenerator)) {
                        ForEach(editor.patterns.keys.sorted(), id: \.self) { value in
                            Text(editor.ui(categoryTitle(value))).tag(value)
                        }
                    }.font(.system(size: 12))
                    Picker(editor.ui("Узор"), selection: editor.binding(\.pattern, "pattern")) {
                        let generator = editor.recipe.generator
                        let choices = editor.patterns[generator] ?? []
                        let allowed = generator == "noise" || generator == "pattern" || choices.contains("plain") ? choices : ["plain"] + choices
                        ForEach(Array(Set(allowed + [editor.recipe.pattern])).sorted(), id: \.self) { value in
                            Text(editor.ui(PatternCatalog.title(value))).tag(value)
                        }
                    }.font(.system(size: 12))
                    ParameterSlider(title: editor.recipe.generator == "skin" ? editor.ui("Складки") : editor.ui("Форма"), value: editor.binding(\.shape, "shape"))
                    Picker(editor.ui("Поворот"), selection: editor.binding(\.rotation, "rotation")) {
                        ForEach([0, 90, 180, 270], id: \.self) { Text("\($0)°").tag($0) }
                    }.font(.system(size: 12))
                }.padding(.top, 8)
            } label: {
                Text(editor.ui("Генератор и узор")).font(.system(size: 12, weight: .semibold)).foregroundStyle(p.text)
            }
            HStack {
                Text(editor.ui("Масштаб")).font(.system(size: 12, weight: .medium)).foregroundStyle(p.text)
                Spacer()
                Stepper("\(editor.recipe.scale)×", value: editor.binding(\.scale, "scale"), in: 1...128)
                    .font(.system(size: 11, design: .monospaced)).fixedSize()
            }
            HStack {
                Text("Seed").font(.system(size: 12, weight: .medium)).foregroundStyle(p.text)
                Spacer()
                TextField("Seed", value: Binding(get: { editor.recipe.seed }, set: { value in
                    editor.edit("seed") { $0.seed = min(1_000_000_000, max(0, value)) }
                }), format: .number.grouping(.never))
                    .textFieldStyle(.roundedBorder).frame(width: 85).font(.system(size: 11, design: .monospaced))
                IconButton(icon: "dice", title: editor.ui("Случайный seed")) { editor.edit("random") { $0.seed = Int.random(in: 0...1_000_000_000) } }
            }
        }
    }
}

private let layerTypes = ["scratches", "engraving", "dirt", "edge_wear", "rust", "emission", "color", "noise", "dust", "snow", "moss", "burn", "blood", "water", "corruption", "paint_damage"]
private let blendTypes = ["normal", "multiply", "screen", "overlay", "soft_light", "add", "subtract", "difference", "min", "max", "height", "mask"]
private func layerTitle(_ type: String) -> String {
    ["scratches": "Царапины", "engraving": "Гравировка", "dirt": "Грязь", "edge_wear": "Износ краёв",
     "rust": "Окисление", "emission": "Свечение", "color": "Цвет", "noise": "Шум", "dust": "Пыль", "snow": "Снег", "moss": "Мох", "burn": "Обугливание", "blood": "Кровь", "water": "Вода", "corruption": "Порча", "paint_damage": "Повреждение краски"][type] ?? type
}

private func operationTitle(_ id: String) -> String {
    ["normal": "Обычный", "multiply": "Умножение", "screen": "Экран", "overlay": "Перекрытие",
     "soft_light": "Мягкий свет", "add": "Сложение", "subtract": "Вычитание", "difference": "Разница",
     "min": "Минимум", "max": "Максимум", "height": "По высоте", "mask": "По маске",
     "invert": "Инверсия", "constant": "Константа"][id] ?? PatternCatalog.title(id)
}

struct LayerEditor: View {
    @EnvironmentObject var editor: Editor
    @Environment(\.palette) private var p
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionTitle(title: editor.ui("Слои"), icon: "square.stack.3d.up")
                Spacer()
                Menu {
                    ForEach(layerTypes, id: \.self) { type in
                        Button(editor.ui(layerTitle(type))) {
                            editor.edit("add-layer-" + UUID().uuidString) {
                                $0.layers.append(Layer(id: UUID().uuidString, type: type, color: $0.accent, opacity: 0.5, enabled: true, blend: "normal", seed: $0.seed, mask: ""))
                            }
                        }
                    }
                } label: { Image(systemName: "plus.circle.fill").foregroundStyle(p.accent) }
                    .menuStyle(.borderlessButton).fixedSize().help(editor.ui("Добавить слой")).disabled(editor.recipe.layers.count >= 64)
            }
            if editor.recipe.layers.isEmpty {
                Text(editor.ui("Добавьте слой для обработки поверхности.")).font(.system(size: 12)).foregroundStyle(p.muted)
            }
            ForEach(Array(editor.recipe.layers.enumerated()), id: \.element.id) { index, layer in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Toggle(isOn: layerBinding(index, \.enabled, layer.enabled, "enabled")) { EmptyView() }.toggleStyle(.checkbox).disabled(layer.locked)
                        Text(editor.ui(layerTitle(layer.type))).font(.system(size: 12, weight: .semibold)).foregroundStyle(p.text)
                        Spacer()
                        Menu {
                            Button(layer.locked ? editor.ui("Разблокировать") : editor.ui("Заблокировать")) {
                                editor.edit("lock-" + layer.id) { if $0.layers.indices.contains(index) { $0.layers[index].locked.toggle() } }
                            }
                            Button(editor.ui("Выше")) { move(index, -1) }.disabled(index == 0 || layer.locked)
                            Button(editor.ui("Ниже")) { move(index, 1) }.disabled(index == editor.recipe.layers.count - 1 || layer.locked)
                            Button(editor.ui("Удалить"), role: .destructive) {
                                editor.edit("delete-layer-" + layer.id) { if $0.layers.indices.contains(index) { $0.layers.remove(at: index) } }
                            }.disabled(layer.locked)
                        } label: { Image(systemName: "ellipsis").foregroundStyle(p.muted) }.menuStyle(.borderlessButton).fixedSize()
                    }
                    if layer.locked { Label(editor.ui("Слой заблокирован"), systemImage: "lock").font(.system(size: 10)).foregroundStyle(p.muted) }
                    ParameterSlider(title: editor.ui("Интенсивность"), value: layerBinding(index, \.opacity, layer.opacity, "opacity"))
                        .disabled(layer.locked)
                    ColorField(title: editor.ui("Цвет"), hex: layerBinding(index, \.color, layer.color, "color")).disabled(layer.locked)
                    TextField(editor.ui("Группа"), text: layerBinding(index, \.group, layer.group, "group"))
                        .textFieldStyle(.roundedBorder).font(.system(size: 11)).disabled(layer.locked)
                    Picker(editor.ui("Смешивание"), selection: layerBinding(index, \.blend, layer.blend, "blend")) {
                        ForEach(blendTypes, id: \.self) { Text(editor.ui(operationTitle($0))).tag($0) }
                    }.font(.system(size: 11)).disabled(layer.locked)
                    Picker(editor.ui("Маска"), selection: layerBinding(index, \.mask, layer.mask, "mask")) {
                        Text(editor.ui("Без маски")).tag("")
                        ForEach(editor.recipe.graph) { Text($0.id).tag($0.id) }
                    }.font(.system(size: 11)).disabled(layer.locked)
                }.padding(10).background(p.raised.opacity(0.65), in: RoundedRectangle(cornerRadius: 9))
            }
        }
    }
    func layerBinding<T>(_ index: Int, _ path: WritableKeyPath<Layer, T>, _ fallback: T, _ key: String) -> Binding<T> {
        Binding(get: {
            guard editor.recipe.layers.indices.contains(index) else { return fallback }
            return editor.recipe.layers[index][keyPath: path]
        }, set: { value in
            editor.edit("layer-\(index)-\(key)") { if $0.layers.indices.contains(index) { $0.layers[index][keyPath: path] = value } }
        })
    }
    func move(_ index: Int, _ delta: Int) {
        editor.edit("move-layer-" + UUID().uuidString) {
            guard $0.layers.indices.contains(index + delta), $0.layers.indices.contains(index) else { return }
            $0.layers.swapAt(index, index + delta)
        }
    }
}

struct GraphEditor: View {
    @EnvironmentObject var editor: Editor
    @Environment(\.palette) private var p
    private let operations = ["perlin", "worley", "value", "wave", "add", "multiply", "max", "min", "invert", "constant"]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionTitle(title: editor.ui("Граф масок"), icon: "point.3.connected.trianglepath.dotted")
                Spacer()
                Menu {
                    ForEach(operations, id: \.self) { op in
                        Button(editor.ui(operationTitle(op))) {
                            editor.edit("add-node-" + UUID().uuidString) {
                                if ["add", "multiply", "max", "min", "invert"].contains(op), $0.graph.isEmpty {
                                    $0.graph.append(GraphNode(id: "constant", op: "constant"))
                                }
                                let input = $0.graph.last?.id ?? ""
                                var node = GraphNode(id: "node-" + String(UUID().uuidString.prefix(6)), op: op)
                                if ["add", "multiply", "max", "min", "invert"].contains(op) { node.a = input; node.b = input }
                                $0.graph.append(node)
                            }
                        }
                    }
                } label: { Image(systemName: "plus.circle.fill").foregroundStyle(p.accent) }.menuStyle(.borderlessButton).fixedSize().help(editor.ui("Добавить узел"))
                    .disabled(editor.recipe.graph.count >= 64)
            }
            ForEach(Array(editor.recipe.graph.enumerated()), id: \.element.id) { index, node in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Image(systemName: "circle.hexagongrid").foregroundStyle(p.accent)
                        Text(editor.ui(operationTitle(node.op))).font(.system(size: 12, weight: .semibold)).foregroundStyle(p.text)
                        Spacer()
                        Button {
                            editor.edit("remove-node-" + node.id) {
                                guard $0.graph.indices.contains(index) else { return }
                                $0.graph.remove(at: index)
                                for i in $0.layers.indices where $0.layers[i].mask == node.id { $0.layers[i].mask = "" }
                                for i in $0.graph.indices {
                                    if $0.graph[i].a == node.id { $0.graph[i].a = "" }
                                    if $0.graph[i].b == node.id { $0.graph[i].b = "" }
                                }
                            }
                        } label: { Image(systemName: "trash").foregroundStyle(p.muted) }.buttonStyle(.plain)
                            .disabled(editor.recipe.layers.contains { $0.mask == node.id } ||
                                      editor.recipe.graph.contains { $0.a == node.id || $0.b == node.id })
                            .help(editor.ui("Удалить узел после отключения всех ссылок"))
                    }
                    Text(node.id).font(.system(size: 10, design: .monospaced)).foregroundStyle(p.muted)
                    Picker(editor.ui("Операция"), selection: binding(index, \.op, node.op, "op")) {
                        ForEach(operations, id: \.self) { op in
                            Text(editor.ui(operationTitle(op))).tag(op).disabled(index == 0 && ["add", "multiply", "max", "min", "invert"].contains(op))
                        }
                    }.font(.system(size: 11))
                    if ["add", "multiply", "max", "min", "invert"].contains(node.op) {
                        inputPicker(editor.ui("Вход A"), index, binding(index, \.a, node.a, "a"))
                        if node.op != "invert" { inputPicker(editor.ui("Вход B"), index, binding(index, \.b, node.b, "b")) }
                    } else if node.op == "constant" {
                        ParameterSlider(title: editor.ui("Значение"), value: binding(index, \.value, node.value, "value"))
                    } else {
                        Stepper(editor.ui("Масштаб") + " \(node.scale)", value: binding(index, \.scale, node.scale, "scale"), in: 1...128).font(.system(size: 11))
                        TextField("Seed", value: Binding(get: { node.seed }, set: { value in
                            binding(index, \.seed, node.seed, "seed").wrappedValue = min(1_000_000_000, max(0, value))
                        }), format: .number.grouping(.never))
                            .textFieldStyle(.roundedBorder).font(.system(size: 11))
                    }
                }.padding(10).background(p.raised.opacity(0.65), in: RoundedRectangle(cornerRadius: 9))
            }
        }
    }
    func inputPicker(_ title: String, _ index: Int, _ selection: Binding<String>) -> some View {
        Picker(title, selection: selection) {
            ForEach(Array(editor.recipe.graph.prefix(index))) { Text($0.id).tag($0.id) }
        }.font(.system(size: 11))
    }
    func binding<T>(_ index: Int, _ path: WritableKeyPath<GraphNode, T>, _ fallback: T, _ key: String) -> Binding<T> {
        Binding(get: {
            guard editor.recipe.graph.indices.contains(index) else { return fallback }
            return editor.recipe.graph[index][keyPath: path]
        }, set: { value in
            editor.edit("node-\(index)-\(key)") {
                if $0.graph.indices.contains(index) {
                    $0.graph[index][keyPath: path] = value
                    if key == "op", ["add", "multiply", "max", "min", "invert"].contains($0.graph[index].op), index > 0 {
                        let input = $0.graph[index - 1].id
                        if $0.graph[index].a.isEmpty { $0.graph[index].a = input }
                        if $0.graph[index].b.isEmpty { $0.graph[index].b = input }
                    }
                }
            }
        })
    }
}

struct StudioControls: View {
    @EnvironmentObject var editor: Editor
    @Environment(\.palette) private var p
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: editor.ui("Студия"), icon: "sun.max")
            Picker(editor.ui("Свет"), selection: $editor.rig) {
                Text(editor.ui("Тёплый")).tag(0); Text(editor.ui("Холодный")).tag(1); Text(editor.ui("Нейтральный")).tag(2)
            }.font(.system(size: 12))
            ParameterSlider(title: editor.ui("Экспозиция"), value: $editor.exposure, range: 0.3...2)
            Picker(editor.ui("Разрешение"), selection: editor.binding(\.resolution, "resolution")) {
                ForEach([256, 512, 1024, 2048, 4096], id: \.self) { Text("\($0) × \($0)").tag($0) }
            }.font(.system(size: 12))
        }
    }
}

struct VariantsEditor: View {
    @EnvironmentObject var editor: Editor
    @Environment(\.palette) private var p
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionTitle(title: editor.ui("Варианты"), icon: "square.on.square")
                Spacer()
                Button { editor.addVariant() } label: { Image(systemName: "plus.circle.fill").foregroundStyle(p.accent) }
                    .buttonStyle(.plain).help(editor.ui("Сохранить вариант")).accessibilityLabel(editor.ui("Сохранить вариант"))
            }
            if editor.variants.isEmpty {
                Text(editor.ui("Сохраните состояние для сравнения.")).font(.system(size: 11)).foregroundStyle(p.muted)
            }
            ForEach(Array(editor.variants.enumerated()), id: \.offset) { index, variant in
                HStack {
                    if editor.showsHairStudio && variant.recipe.isHairCard {
                        let same = variant.recipe == editor.recipe && variant.sourceImage == editor.sourceImage && variant.inputMaps == editor.inputMaps
                        let name = editor.localized(variant.recipe).name
                        Button {
                            editor.closeComparison()
                            editor.applyVariant(variant)
                        } label: {
                            HStack(spacing: 4) {
                                Text("\(index + 1)").monospacedDigit()
                                Text(editor.ui(PatternCatalog.title(variant.recipe.pattern)))
                                    .multilineTextAlignment(.leading).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                                if variant.recipe.mirror == true {
                                    Image(systemName: "arrow.left.and.right")
                                }
                            }.foregroundStyle(same ? p.accent : p.text)
                        }
                        .buttonStyle(.plain)
                        .help(editor.ui("Применить") + " · " + name)
                        .accessibilityLabel(editor.ui("Применить") + " " + name)
                    } else {
                        Text(editor.ui("Вариант") + " \(index + 1)").font(.system(size: 12, weight: .medium)).foregroundStyle(p.text)
                    }
                    Spacer()
                    Button(editor.ui("Сравнить")) { editor.compareVariant(variant) }.buttonStyle(.plain).foregroundStyle(p.accent).font(.system(size: 11))
                    Menu {
                        Button(editor.ui("Применить")) { editor.applyVariant(variant) }
                        Button(editor.ui("Удалить"), role: .destructive) {
                            if editor.variants.indices.contains(index) { editor.variants.remove(at: index); editor.scheduleAutosave() }
                        }
                    } label: { Image(systemName: "ellipsis").foregroundStyle(p.muted) }.menuStyle(.borderlessButton).fixedSize()
                }
            }
        }
    }
}
