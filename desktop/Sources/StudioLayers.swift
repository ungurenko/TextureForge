import SwiftUI

enum StudioOptions {
    static let masks = ["edge","border","cavity","low","dust","snow","moss","rust","scratches","wet","all"]
    static let effects = ["color","material","roughness","height","wear","dirt","emission","direction",
                          "gild","engrave","emboss","stitch","erase"]
    static let stamps = ["star","laurel","sun","diamond","rune","rivet","wings","flower","cross"]
    static func title(_ key: String) -> String {
        [
            "paint":"Кисть", "smart":"Умная маска", "decal":"Декаль", "image":"Изображение",
            "edge":"Выступы", "border":"Кант", "cavity":"Углубления", "low":"Нижняя часть", "dust":"Пыль",
            "snow":"Снег", "moss":"Мох", "rust":"Ржавчина", "scratches":"Царапины", "wet":"Влага", "all":"Вся поверхность",
            "color":"Цвет", "material":"Материал", "roughness":"Шероховатость", "height":"Высота", "wear":"Износ",
            "dirt":"Грязь", "emission":"Свечение", "direction":"Направление", "erase":"Ластик", "gild":"Позолота",
            "engrave":"Гравировка", "emboss":"Тиснение", "stitch":"Стежки", "star":"Звезда", "laurel":"Венок",
            "sun":"Солнце", "diamond":"Ромб", "rune":"Руна", "rivet":"Заклёпка", "wings":"Крылья",
            "flower":"Цветок", "cross":"Крест"
        ][key] ?? key
    }
}

struct StudioSmartMenu: View {
    @EnvironmentObject private var studio: MaterialStudio
    @EnvironmentObject private var editor: Editor
    @Environment(\.palette) private var p

    var body: some View {
        Menu {
            ForEach(StudioOptions.masks, id: \.self) { mask in
                Button(editor.ui(StudioOptions.title(mask))) { studio.addSmart(mask) }
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "plus.circle")
                Text(editor.ui("Умная маска")).fontWeight(.semibold)
                Spacer()
                Image(systemName: "chevron.down").font(.caption)
            }
            .foregroundStyle(p.accent).padding(10).background(p.selected, in: RoundedRectangle(cornerRadius: 7))
        }.menuStyle(.borderlessButton).menuIndicator(.hidden)
        .help(editor.ui("Добавить слой по форме модели"))
    }
}

struct StudioLayers: View {
    @EnvironmentObject private var studio: MaterialStudio
    @EnvironmentObject private var editor: Editor
    @Environment(\.palette) private var p
    var kit: StudioKit

    var body: some View {
        VStack(spacing: 10) {
            StudioSmartMenu()
            if let selected = studio.editing {
                ScrollView {
                    StudioLayerControls(kit: kit, layer: selected)
                        .padding(.horizontal, 2).padding(.bottom, 6)
                }.id(studio.tool.rawValue + studio.layerID)
                Divider()
            }
            if studio.layers.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "square.stack.3d.up").font(.title2)
                    Text(editor.ui("Для первого слоя выберите кисть, декаль или умную маску."))
                        .font(.system(size: 12)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }.foregroundStyle(p.muted).padding(8)
                if studio.editing == nil { Spacer() }
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(studio.layers.reversed()) { layer in
                                row(layer).id(layer.id)
                            }
                        }.padding(.horizontal, 1)
                    }
                    .frame(minHeight: 42, maxHeight: studio.editing == nil ? .infinity : 90)
                    .onChange(of: studio.layerID) {
                        if !studio.layerID.isEmpty { reader.scrollTo(studio.layerID, anchor: .center) }
                    }
                    .onChange(of: studio.layers.count) {
                        if let top = studio.layers.last { reader.scrollTo(top.id, anchor: .top) }
                    }
                }
            }
        }.padding(.horizontal, 13).padding(.vertical, 11)
    }

    private func row(_ layer: StudioLayer) -> some View {
        let active = layer.id == studio.layerID
        let image = studio.currentMaps[studio.selected]?.textures.images["masks/" + layer.id]
        let label = layer.kind == "smart" ? layer.mask : layer.kind == "decal" ? layer.pattern : "paint"
        let title = editor.ui(StudioOptions.title(label))
        let effect = editor.ui(StudioOptions.title(layer.effect))
        return HStack(spacing: 6) {
            Button { studio.selectLayer(layer.id) } label: {
                HStack(spacing: 7) {
                    StudioChip(color: layer.color, image: image)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).lineLimit(1).foregroundStyle(active ? p.accent : p.text)
                        Text(effect + " · \(Int(layer.opacity * 100))%").font(.caption).lineLimit(1).foregroundStyle(p.muted)
                    }
                    Spacer(minLength: 0)
                    if layer.variant.isEmpty && kit.variants.count > 1 {
                        Image(systemName: "link").font(.caption).foregroundStyle(p.muted).help(editor.ui("Все варианты"))
                    }
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            .opacity(layer.enabled ? 1 : 0.6)
            Button {
                if studio.channel == "masks/" + layer.id { studio.channel = "material" }
                studio.updateLayer(layer.id) { $0.enabled.toggle() }
            } label: {
                Image(systemName: layer.enabled ? "eye" : "eye.slash").frame(width: 21, height: 24)
            }.buttonStyle(.plain).help(editor.ui(layer.enabled ? "Скрыть слой" : "Показать слой"))
            Menu {
                Button(editor.ui("Поднять слой")) { studio.moveLayer(layer.id, by: 1) }.disabled(studio.layers.last?.id == layer.id)
                Button(editor.ui("Опустить слой")) { studio.moveLayer(layer.id, by: -1) }.disabled(studio.layers.first?.id == layer.id)
                Divider()
                Button(editor.ui("Удалить слой"), role: .destructive) { studio.removeLayer(layer.id) }
            } label: {
                Image(systemName: "ellipsis").frame(width: 18, height: 24)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(editor.ui("Порядок слоёв"))
        }
        .padding(.horizontal, 7).frame(height: 42).background(active ? p.selected : p.raised, in: RoundedRectangle(cornerRadius: 7))
        .overlay { RoundedRectangle(cornerRadius: 7).stroke(active ? p.accent : .clear) }
    }
}

private struct StudioLayerControls: View {
    @EnvironmentObject private var studio: MaterialStudio
    @EnvironmentObject private var editor: Editor
    @Environment(\.palette) private var p
    let kit: StudioKit
    let layer: StudioLayer

    private var draft: Bool { studio.tool != .pick }
    private var effect: String { layer.effect }
    private var maskID: String { "masks/" + layer.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionTitle(title: editor.ui(StudioOptions.title(layer.kind)),
                             icon: layer.kind == "smart" ? "wand.and.stars" : layer.kind == "paint" ? "paintbrush.pointed" : "seal")
                Spacer()
                if !draft {
                    IconButton(icon: "circle.lefthalf.filled", title: editor.ui("Показать маску слоя"), selected: studio.channel == maskID) {
                        studio.channel = studio.channel == maskID ? "material" : maskID
                    }.disabled(!layer.enabled)
                    IconButton(icon: "trash", title: editor.ui("Удалить слой")) { studio.removeLayer(layer.id) }
                }
                IconButton(icon: "xmark", title: editor.ui("Закрыть")) { studio.chooseTool(.pick) }
            }
            if layer.kind == "decal" { stamp }
            if layer.kind == "smart" {
                Picker(editor.ui("Маска"), selection: bind(\.mask)) {
                    choices(StudioOptions.masks)
                }
            }
            Picker(editor.ui("Эффект"), selection: Binding(get: { effect }, set: { value in
                studio.modify {
                    $0.effect = value
                    if value == "material" && !kit.materials.contains(where: { $0.id == layer.material }) {
                        $0.material = kit.materials.first(where: { $0.id != studio.material?.id })?.id ?? kit.materials[0].id
                    }
                }
                if value == "direction" { studio.channel = "flow" }
                else if studio.channel == "flow" { studio.channel = "material" }
            })) { choices(StudioOptions.effects) }
            if effect == "material" {
                Picker(editor.ui("Материал"), selection: bind(\.material)) {
                    ForEach(kit.materials) { item in
                        Text(editor.localized(item.recipe).name + " · " + item.id.prefix(8)).tag(item.id)
                    }
                }
            } else if !["erase", "roughness", "height", "direction"].contains(effect) {
                ColorField(title: editor.ui("Цвет"), hex: bind(\.color))
            }
            if layer.kind != "smart" || layer.mask != "all" { radius }
            CompactSlider(title: editor.ui("Непрозрачность"), value: bind(\.opacity))
            if layer.kind == "paint" || (layer.kind == "decal" && layer.pattern != "image") ||
                (layer.kind == "smart" && layer.mask == "border") {
                CompactSlider(title: editor.ui("Жёсткость"), value: bind(\.hardness))
            }
            if !["color", "direction", "erase", "material"].contains(effect) {
                CompactSlider(title: editor.ui(effect == "roughness" ? "Шероховатость" : effect == "height" ? "Высота" : "Сила"),
                              value: bind(\.value))
            }
            if layer.kind == "decal" {
                number(editor.ui("Пропорции"), binding: bind(\.aspect), range: 0.1...10)
            }
            if layer.kind == "decal" || effect == "direction" || (layer.kind == "smart" && layer.mask == "scratches") {
                number(editor.ui("Поворот") + " °", binding: bind(\.angle), range: -180...180)
            }
            if layer.kind == "smart" && !["border", "all"].contains(layer.mask) {
                StudioSeed(value: bind(\.seed))
            }
            if layer.kind != "smart" {
                Toggle(editor.ui("Симметрия по X"), isOn: bind(\.symmetry)).help(editor.ui("Отразить относительно X = 0 в координатах модели"))
            }
            if kit.variants.count > 1 {
                Toggle(editor.ui("Все варианты"), isOn: Binding(get: {
                    draft ? studio.shared : layer.variant.isEmpty
                }, set: { value in
                    if draft { studio.shared = value }
                    else { studio.modify { $0.variant = value ? "" : studio.variant } }
                }))
            }
        }.toggleStyle(.switch).controlSize(.small)
    }

    private var stamp: some View {
        VStack(alignment: .leading, spacing: 7) {
            Picker(editor.ui("Узор"), selection: Binding(get: { layer.pattern }, set: { value in
                studio.modify { $0.pattern = value; $0.file = "" }
            })) {
                choices(StudioOptions.stamps)
                if layer.pattern == "image" { Text(editor.ui("Изображение")).tag("image") }
            }
            HStack {
                Button { studio.chooseImage(asDecal: true, replace: true) } label: {
                    Label("PNG / SVG…", systemImage: "photo.badge.plus")
                }
                Spacer()
                if !draft {
                    Button { studio.movingDecal.toggle() } label: {
                        Label(editor.ui(studio.movingDecal ? "Отмена" : "Перенести"), systemImage: "move.3d")
                    }
                }
            }.foregroundStyle(p.accent).buttonStyle(.plain)
        }
    }

    private func choices(_ values: [String]) -> some View {
        ForEach(values, id: \.self) { value in Text(editor.ui(StudioOptions.title(value))).tag(value) }
    }

    private var radius: some View {
        let span = max(0.00001, studio.span)
        let high = min(99999, max(span * 0.6, layer.radius))
        let low = min(high * 0.01, span * 0.00025)
        let radius = bind(\.radius)
        let converted = Binding<Double>(get: { log(max(low, radius.wrappedValue)) }, set: { radius.wrappedValue = exp($0) })
        let title = editor.ui(layer.kind == "smart" ? "Масштаб" : "Радиус")
        return HStack(spacing: 6) {
            Text(title).frame(width: 82, alignment: .leading)
            Slider(value: converted, in: log(low)...log(high)).accessibilityLabel(title)
            TextField(title, value: Binding(get: { radius.wrappedValue }, set: { radius.wrappedValue = min(99999, max(low, $0)) }),
                      format: .number.grouping(.never).precision(.significantDigits(1...4)))
                .textFieldStyle(.roundedBorder).monospacedDigit().frame(width: 66)
                .help(editor.ui("В единицах модели"))
        }
    }

    private func number(_ title: String, binding: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack(spacing: 6) {
            Text(title).frame(width: 82, alignment: .leading)
            Slider(value: Binding(get: { binding.wrappedValue }, set: {
                binding.wrappedValue = range.upperBound > 10 ? $0.rounded() : ($0 * 100).rounded() / 100
            }), in: range).accessibilityLabel(title)
            TextField(title, value: Binding(get: { binding.wrappedValue }, set: {
                binding.wrappedValue = min(range.upperBound, max(range.lowerBound, $0))
            }), format: .number.precision(.fractionLength(0...2))).monospacedDigit().frame(width: 66)
        }
    }

    private func bind<T>(_ path: WritableKeyPath<StudioLayer,T>) -> Binding<T> {
        studio.layerBinding(path, fallback: layer[keyPath: path])
    }
}
