import SwiftUI
import AppKit

struct Palette {
    let dark: Bool
    func c(_ light: String, _ darkColor: String) -> Color { Color(nsColor: NSColor(hex: dark ? darkColor : light)) }
    var bg: Color { c("#F3F6F7", "#101719") }
    var panel: Color { c("#FFFFFF", "#182124") }
    var raised: Color { c("#E9EFF0", "#222E32") }
    var border: Color { c("#D5DFE1", "#304045") }
    var text: Color { c("#1C3035", "#E9F1F1") }
    var muted: Color { c("#586D73", "#9AADB1") }
    var accent: Color { c("#087D78", "#50D4C1") }
    var selected: Color { c("#DAF1EC", "#203D3A") }
    var viewport: Color { c("#DCE8EB", "#152226") }
}
private struct PaletteKey: EnvironmentKey { static let defaultValue = Palette(dark: true) }
extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

struct ForgeMark: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            func path(_ points: [(Double, Double)]) -> Path {
                Path { p in
                    p.move(to: CGPoint(x: points[0].0 * w, y: points[0].1 * h))
                    for v in points.dropFirst() { p.addLine(to: CGPoint(x: v.0 * w, y: v.1 * h)) }
                    p.closeSubpath()
                }
            }
            context.fill(path([(0.5,0.02),(0.96,0.25),(0.96,0.74),(0.5,0.98),(0.04,0.74),(0.04,0.25)]),
                         with: .linearGradient(Gradient(colors: [Color(red: 0.41, green: 0.95, blue: 0.80), Color(red: 0.12, green: 0.57, blue: 0.58)]), startPoint: .zero, endPoint: CGPoint(x: w, y: h)))
            let ink = Color(red: 0.07, green: 0.18, blue: 0.19)
            context.fill(path([(0.5,0.17),(0.80,0.33),(0.5,0.49),(0.20,0.33)]), with: .color(ink))
            context.fill(path([(0.20,0.42),(0.46,0.56),(0.46,0.82),(0.20,0.68)]), with: .color(ink))
            context.fill(path([(0.54,0.56),(0.80,0.42),(0.80,0.68),(0.54,0.82)]), with: .color(ink))
        }
        .accessibilityHidden(true)
    }
}

struct IconButton: View {
    @Environment(\.palette) private var p
    var icon: String
    var title: String
    var selected = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 34, height: 32)
                .foregroundStyle(selected ? p.accent : p.muted)
                .background(selected ? p.selected : Color.clear, in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
}

struct Header: View {
    @EnvironmentObject var editor: Editor
    @Environment(\.palette) private var p
    var body: some View {
        HStack(spacing: 12) {
            ForgeMark().frame(width: 30, height: 34)
            Text("TextureForge").font(.system(size: 20, weight: .semibold, design: .rounded)).foregroundStyle(p.text)
            Rectangle().fill(p.border).frame(width: 1, height: 25).padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(editor.showsHairStudio ? "HAIR STUDIO" : editor.ui("МАТЕРИАЛЫ")).font(.system(size: 9, weight: .semibold)).tracking(1.7).foregroundStyle(p.muted)
                Text(editor.projectURL?.deletingPathExtension().lastPathComponent ?? editor.displayName)
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(p.text).lineLimit(1)
            }
            Spacer(minLength: 8)
            Picker(editor.ui("Вычисления"), selection: $editor.backend) {
                Text(editor.ui("Авто")).tag("auto")
                Text("Metal").tag("metal")
                Text("CPU").tag("cpu")
            }
            .labelsHidden().pickerStyle(.menu).frame(width: 92)
            .help(editor.ui("Вычисления для превью, фильтров и экспорта. Авто выбирает режим по размеру и числу вариантов."))
            .disabled(editor.exporting || editor.filtering)
            IconButton(icon: "arrow.uturn.backward", title: editor.ui("Отменить ⌘Z"), action: editor.undo).disabled(editor.undoStack.isEmpty).opacity(editor.undoStack.isEmpty ? 0.4 : 1)
            IconButton(icon: "arrow.uturn.forward", title: editor.ui("Повторить ⇧⌘Z"), action: editor.redo).disabled(editor.redoStack.isEmpty).opacity(editor.redoStack.isEmpty ? 0.4 : 1)
            Rectangle().fill(p.border).frame(width: 1, height: 24)
            Menu {
                Button(editor.ui("Новый проект"), action: editor.newProject).keyboardShortcut("n")
                Button(editor.ui("Открыть…"), action: editor.open).keyboardShortcut("o")
                Button(editor.ui("Сохранить как…"), action: editor.saveAs)
                Button(editor.ui("Сохранить рецепт JSON…"), action: editor.saveRecipe)
                Button(editor.ui("Импортировать изображение…"), action: editor.importImage)
                Button(editor.ui("Импортировать модель…"), action: editor.importModel)
            } label: {
                Label(editor.ui("Файл"), systemImage: "folder").font(.system(size: 13, weight: .medium))
            }.menuStyle(.borderlessButton).fixedSize().foregroundStyle(p.text)
            Button(action: editor.save) { Label(editor.ui("Сохранить"), systemImage: "square.and.arrow.down") }
                .buttonStyle(ForgeButton(primary: false)).keyboardShortcut("s")
            Button(action: editor.export) { Label(editor.ui("Экспорт"), systemImage: "square.and.arrow.up") }
                .buttonStyle(ForgeButton(primary: true)).disabled(editor.exporting)
            Menu {
                Button(editor.ui("Экспорт для Unity…"), action: editor.exportUnity)
                Button(editor.ui("Показать файлы для Unity в Finder"), action: editor.revealUnityKit)
                Divider()
                Button(editor.ui("Экспорт карт…"), action: editor.export)
                Button(editor.ui("Пакет вариантов…")) { editor.batchDialog = true }
            } label: {
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(p.muted).frame(width: 24, height: 28).contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().disabled(editor.exporting)
            .accessibilityLabel(editor.ui("Варианты экспорта")).help(editor.ui("Варианты экспорта"))
        }
        .padding(.leading, 84).padding(.trailing, 20).frame(height: 60)
        .background(p.panel)
        .overlay(alignment: .topLeading) {
            if CaptureMode.enabled {
                HStack(spacing: 7) {
                    ForEach(["#FF6058", "#FFBD44", "#28C840"], id: \.self) { color in
                        Circle().fill(Color(nsColor: NSColor(hex: color))).frame(width: 11, height: 11)
                    }
                }.padding(.leading, 17).padding(.top, 14)
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(p.border).frame(height: 1) }
    }
}

struct ForgeButton: ButtonStyle {
    @Environment(\.palette) private var p
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 13).padding(.vertical, 8)
            .foregroundStyle(primary ? Color(nsColor: NSColor(hex: "#092D2A")) : p.text)
            .background(primary ? p.accent : p.raised, in: RoundedRectangle(cornerRadius: 8))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}


struct LibraryPane: View {
    @EnvironmentObject var editor: Editor
    @Environment(\.palette) private var p
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(editor.ui("Библиотека")).font(.system(size: 17, weight: .semibold)).foregroundStyle(p.text)
                Spacer()
                Text("\(editor.filtered.count)").font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(p.muted).padding(.horizontal, 7).padding(.vertical, 3).background(p.raised, in: Capsule())
            }.padding(.horizontal, 16).padding(.top, 20)
            LibraryLaunchButton().padding(.horizontal, 14).padding(.top, 12)
            Button(action: editor.enterMaterialStudio) {
                HStack {
                    Image(systemName: "cube.transparent")
                    Text("Material Studio").fontWeight(.semibold)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption)
                }
                .foregroundStyle(p.accent).padding(10)
                .background(p.selected, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain).padding(.horizontal, 14).padding(.top, 12)
            .help(editor.ui("Материалы, маски и декали на 3D-модели"))
            Button(action: editor.enterVFX) {
                HStack {
                    Image(systemName: "sparkles")
                    Text("VFX Studio").fontWeight(.semibold)
                    Spacer()
                    Text("⇧⌘V").font(.caption.monospaced())
                }
                .foregroundStyle(p.accent).padding(10)
                .background(p.selected, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain).padding(.horizontal, 14).padding(.top, 12)
            .help(editor.ui("Открыть редактор визуальных эффектов"))
            Button(action: editor.enterComposer) {
                HStack {
                    Image(systemName: "rectangle.stack.badge.play")
                    Text("VFX Composer").fontWeight(.semibold)
                    Spacer()
                    Text("⇧⌘K").font(.caption.monospaced())
                }
                .foregroundStyle(p.accent).padding(10)
                .background(p.selected, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain).padding(.horizontal, 14).padding(.top, 12)
            .help(editor.ui("Слой и ключи"))
            if editor.recipe.isHairCard || !editor.hairPresets.isEmpty {
                Button(action: editor.enterHairStudio) {
                    HStack {
                        Image(systemName: "comb")
                        Text("Hair Studio").fontWeight(.semibold)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption)
                    }
                    .foregroundStyle(p.accent).padding(10)
                    .background(p.selected, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain).padding(.horizontal, 14).padding(.top, 12)
                .help(editor.ui("Редактор волос, меха, бровей и ресниц"))
            }
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(p.muted)
                TextField(editor.ui("Поиск материалов"), text: $editor.query).textFieldStyle(.plain).font(.system(size: 12))
                if !editor.query.isEmpty {
                    Button { editor.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(p.muted) }.buttonStyle(.plain)
                }
            }.padding(9).background(p.raised, in: RoundedRectangle(cornerRadius: 8)).padding(.horizontal, 14).padding(.top, 15)
            HStack(spacing: 5) {
                filter(editor.ui("Все"), only: false)
                filter(editor.ui("Избранное"), only: true)
            }.padding(.horizontal, 14).padding(.vertical, 12)
            Menu {
                Button(editor.ui("Все категории")) { editor.category = "" }
                ForEach(Array(Set(editor.library.map(\.category))).sorted(by: { editor.generatorLabel($0) < editor.generatorLabel($1) }), id: \.self) { category in
                    Button(editor.generatorLabel(category)) { editor.category = category }
                }
            } label: {
                HStack {
                    Image(systemName: "line.3.horizontal.decrease")
                    Text(editor.category.isEmpty ? editor.ui("Все категории") : editor.generatorLabel(editor.category))
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 9))
                }.font(.system(size: 11, weight: .medium)).foregroundStyle(p.muted)
            }.menuStyle(.borderlessButton).padding(.horizontal, 17).padding(.bottom, 12)
            Rectangle().fill(p.border).frame(height: 1)
            ScrollView {
                LazyVStack(spacing: 5) {
                    ForEach(editor.filtered, id: \.name) { item in
                        let selected = item.name == editor.selectedPreset
                        HStack(spacing: 9) {
                            Button { editor.selectPreset(item) } label: {
                                HStack(spacing: 9) {
                                    MaterialSwatch(recipe: item, executable: editor.cli, size: 39)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(editor.localized(item).name).font(.system(size: 12, weight: .semibold)).foregroundStyle(p.text).lineLimit(2)
                                        Text(editor.generatorLabel(item.category)).font(.system(size: 10)).foregroundStyle(p.muted).lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).help(editor.localized(item).description)
                            Button { editor.toggleFavorite(item.name) } label: {
                                Image(systemName: editor.favorites.contains(item.name) ? "star.fill" : "star")
                                    .font(.system(size: 11)).foregroundStyle(editor.favorites.contains(item.name) ? p.accent : p.muted)
                            }.buttonStyle(.plain).help(editor.ui("Избранное"))
                        }
                        .padding(8)
                        .background(selected ? p.selected : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                        .overlay { RoundedRectangle(cornerRadius: 9).stroke(selected ? p.accent.opacity(0.75) : .clear, lineWidth: 1) }
                    }
                    if editor.filtered.isEmpty {
                        Text(editor.ui("Материалы не найдены")).font(.system(size: 12)).foregroundStyle(p.muted).padding(14)
                    }
                }.padding(9)
            }
            Spacer(minLength: 0)
            Rectangle().fill(p.border).frame(height: 1)
            VStack(alignment: .leading, spacing: 7) {
                Menu {
                    ForEach(MapInput.allCases) { kind in
                        Button {
                            editor.selectedInput = kind
                        } label: {
                            if editor.selectedInput == kind { Label(editor.ui(kind.title), systemImage: "checkmark") }
                            else { Text(editor.ui(kind.title)) }
                        }
                    }
                } label: {
                    HStack {
                        Text(editor.ui("Вход") + " · " + editor.ui(editor.selectedInput.title)).lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.down").font(.system(size: 9))
                    }.font(.system(size: 11, weight: .medium)).foregroundStyle(p.muted)
                }.menuStyle(.borderlessButton)
                HStack {
                    Button { editor.importImage() } label: { Label(editor.ui("Импорт карты"), systemImage: "photo.badge.plus") }
                        .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(p.accent)
                    Spacer(minLength: 2)
                    if editor.sourceImage != nil || !editor.inputMaps.isEmpty {
                        Menu {
                            if editor.sourceImage != nil {
                                Button(editor.ui("Удалить базовый цвет")) { editor.removeImage(.basecolor) }
                            }
                            ForEach(MapInput.allCases.filter { $0 != .basecolor && editor.inputMaps[$0.rawValue] != nil }) { kind in
                                Button(editor.ui("Удалить") + " · " + editor.ui(kind.title)) { editor.removeImage(kind) }
                            }
                        } label: { Image(systemName: "link.circle.fill").foregroundStyle(p.accent) }
                            .menuStyle(.borderlessButton).fixedSize().help(editor.ui("Подключённые карты"))
                    }
                    if editor.sourceImage != nil {
                        Menu {
                            ForEach([(editor.ui("Бесшовность"), "seamless"), (editor.ui("Размытие"), "blur"), (editor.ui("Горизонтальное размытие"), "horizontal"), (editor.ui("Контуры"), "edges"), (editor.ui("Расширение"), "dilate"), (editor.ui("Сужение"), "erode"), (editor.ui("Стилизация"), "stylize")], id: \.1) { title, value in
                                Button(title) { editor.filterImage(value) }
                            }
                        } label: { Image(systemName: "camera.filters").foregroundStyle(p.accent) }
                            .menuStyle(.borderlessButton).fixedSize().help(editor.ui("Фильтры базового цвета"))
                    }
                }
            }.padding(.horizontal, 15).padding(.vertical, 10)
        }
        .frame(width: 220).background(p.panel)
        .overlay(alignment: .trailing) { Rectangle().fill(p.border).frame(width: 1) }
    }
    func filter(_ title: String, only: Bool) -> some View {
        Button { editor.favoritesOnly = only } label: {
            Text(title).font(.system(size: 11, weight: .medium)).padding(.horizontal, 10).padding(.vertical, 5)
                .foregroundStyle(editor.favoritesOnly == only ? p.accent : p.muted)
                .background(editor.favoritesOnly == only ? p.selected : Color.clear, in: Capsule())
        }.buttonStyle(.plain)
    }
}

struct StudioBackdrop: View {
    @Environment(\.palette) private var p
    var body: some View {
        GeometryReader { geo in
            ZStack {
                p.viewport
                RadialGradient(colors: [p.accent.opacity(p.dark ? 0.12 : 0.11), .clear], center: .init(x: 0.5, y: 0.42), startRadius: 10, endRadius: geo.size.width * 0.65)
                Canvas { ctx, size in
                    let w = size.width, h = size.height
                    let line = Color(nsColor: NSColor(hex: p.dark ? "#527079" : "#79969C")).opacity(p.dark ? 0.24 : 0.3)
                    var grid = Path()
                    let horizon = h * 0.59
                    for i in -12...12 {
                        let x = w / 2 + CGFloat(i) * w / 12
                        grid.move(to: CGPoint(x: w / 2 + (x - w / 2) * 0.12, y: horizon))
                        grid.addLine(to: CGPoint(x: x, y: h))
                    }
                    for i in 0...12 {
                        let t = CGFloat(i) / 12
                        let y = horizon + pow(t, 2.1) * (h - horizon)
                        grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: w, y: y))
                    }
                    ctx.stroke(grid, with: .color(line), lineWidth: 0.7)
                    var dots = Path()
                    for y in stride(from: 16.0, to: Double(horizon), by: 22) {
                        for x in stride(from: 16.0, to: Double(w), by: 22) {
                            dots.addEllipse(in: CGRect(x: x, y: y, width: 1.2, height: 1.2))
                        }
                    }
                    ctx.fill(dots, with: .color(line))
                }
                Ellipse().fill(Color.black.opacity(p.dark ? 0.36 : 0.15))
                    .frame(width: geo.size.width * 0.46, height: 25)
                    .blur(radius: 12).position(x: geo.size.width / 2, y: geo.size.height * 0.88)
            }
        }
        .accessibilityHidden(true)
    }
}

struct WorkspacePane: View {
    @EnvironmentObject var editor: Editor
    @Environment(\.palette) private var p
    private var shapeButtons: some View {
        HStack(spacing: 5) {
            ForEach(Surface.allCases) { shape in
                Button {
                    if shape == .model && editor.importedURL == nil { editor.importModel() }
                    else { editor.shape = shape }
                } label: {
                    Label(editor.ui(shape.rawValue), systemImage: shape.icon)
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 8).padding(.vertical, 6)
                        .foregroundStyle(editor.shape == shape ? p.accent : p.muted)
                        .background(editor.shape == shape ? p.selected : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain).help(editor.ui(shape.rawValue))
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(editor.ui("ПРЕДПРОСМОТР")).font(.system(size: 10, weight: .semibold)).tracking(1.5).foregroundStyle(p.muted)
                    Text(editor.displayName).font(.system(size: 23, weight: .semibold, design: .rounded)).foregroundStyle(p.text).lineLimit(1)
                }
                Spacer()
                HStack(spacing: 5) {
                    Circle().fill(editor.busy ? Color.orange : p.accent).frame(width: 7, height: 7)
                    Text(editor.busy ? editor.ui("Обновление") : "PBR").font(.system(size: 11, weight: .semibold)).foregroundStyle(p.muted)
                }.padding(.horizontal, 9).padding(.vertical, 5).background(p.raised, in: Capsule())
            }.padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 13)
            HStack(spacing: 5) {
                ViewThatFits(in: .horizontal) {
                    shapeButtons.fixedSize()
                    shapeButtons.labelStyle(.titleOnly).fixedSize()
                    shapeButtons.labelStyle(.iconOnly).fixedSize()
                }
                Spacer(minLength: 3)
                Menu {
                    Button(editor.ui("Тёплый студийный")) { editor.rig = 0 }
                    Button(editor.ui("Холодный")) { editor.rig = 1 }
                    Button(editor.ui("Нейтральный")) { editor.rig = 2 }
                } label: { Image(systemName: "sun.max").font(.system(size: 15)).foregroundStyle(p.muted) }
                    .menuStyle(.borderlessButton).fixedSize().help(editor.ui("Освещение"))
                Menu {
                    Button(editor.ui("Сохранить вариант")) { editor.addVariant() }
                    ForEach(Array(editor.variants.enumerated()), id: \.offset) { index, variant in
                        Button(editor.ui("Сравнить с вариантом") + " \(index + 1)") { editor.compareVariant(variant) }
                    }
                    if editor.compare != nil { Button(editor.ui("Закрыть сравнение")) { editor.closeComparison() } }
                } label: { Image(systemName: "square.on.square").font(.system(size: 15)).foregroundStyle(p.muted) }
                    .menuStyle(.borderlessButton).fixedSize().help(editor.ui("Варианты и сравнение"))
                IconButton(icon: "arrow.counterclockwise", title: editor.ui("Сбросить камеру")) { editor.resetCamera() }
            }.padding(.horizontal, 13).padding(.vertical, 6)
             .background(p.panel, in: RoundedRectangle(cornerRadius: 9))
             .overlay { RoundedRectangle(cornerRadius: 9).stroke(p.border, lineWidth: 1) }
             .padding(.horizontal, 16).padding(.bottom, 10)
            GeometryReader { geo in
                ZStack {
                    StudioBackdrop()
                    if editor.compare != nil {
                        HStack(spacing: 1) {
                            SceneCanvas(maps: editor.maps, shape: editor.shape, channel: editor.channel, exposure: editor.exposure, rig: editor.rig, orbit: $editor.orbit, importedURL: editor.importedURL)
                            Rectangle().fill(p.border).frame(width: 1)
                            SceneCanvas(maps: editor.compareMaps, shape: editor.shape, channel: editor.channel, exposure: editor.exposure, rig: editor.rig, orbit: $editor.orbit, importedURL: editor.importedURL)
                        }
                    } else {
                        SceneCanvas(maps: editor.maps, shape: editor.shape, channel: editor.channel, exposure: editor.exposure, rig: editor.rig, orbit: $editor.orbit, importedURL: editor.importedURL)
                    }
                    VStack {
                        HStack {
                            Text(editor.compare == nil ? editor.ui("ОБЪЁМНЫЙ ВИД") : editor.ui("ТЕКУЩИЙ"))
                                .font(.system(size: 9, weight: .semibold)).tracking(1.2).foregroundStyle(p.muted)
                            Spacer()
                            if editor.compare != nil {
                                Text(editor.ui("ВАРИАНТ")).font(.system(size: 9, weight: .semibold)).tracking(1.2).foregroundStyle(p.muted)
                            }
                        }
                        Spacer()
                        HStack {
                            Image(systemName: "cursorarrow.motionlines")
                            Text(editor.ui("Перетаскивание · вращение   /   прокрутка · масштаб"))
                        }.font(.system(size: 10, weight: .medium)).foregroundStyle(p.muted)
                    }.padding(14).allowsHitTesting(false)
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .topTrailing) {
                    if editor.compare != nil {
                        Button(editor.ui("Закрыть сравнение")) { editor.closeComparison() }
                            .buttonStyle(ForgeButton(primary: false)).padding(8)
                    }
                }
                .overlay { RoundedRectangle(cornerRadius: 12).stroke(p.border, lineWidth: 1).allowsHitTesting(false) }
                .frame(width: geo.size.width, height: geo.size.height)
            }.padding(.horizontal, 16)
            ChannelStrip().padding(.top, 12).padding(.bottom, 12)
        }.frame(minWidth: 430).background(p.bg)
    }
}

struct ChannelStrip: View {
    @EnvironmentObject var editor: Editor
    @Environment(\.palette) private var p
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(editor.ui("КАНАЛЫ PBR")).font(.system(size: 9, weight: .semibold)).tracking(1.4).foregroundStyle(p.muted).padding(.leading, 18)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Channel.allCases) { channel in
                        Button { editor.channel = channel } label: {
                            HStack(spacing: 5) {
                                if channel == .material {
                                    Image(systemName: "sphere").font(.system(size: 13))
                                } else {
                                    let key = channel.key
                                    if let image = editor.maps.images[key] {
                                        Image(decorative: image, scale: 1).resizable().interpolation(.medium)
                                            .frame(width: 23, height: 23).clipShape(RoundedRectangle(cornerRadius: 4))
                                    }
                                }
                                Text(editor.ui(channel == .metallic ? "Металличность" : channel.rawValue)).font(.system(size: 10, weight: .medium))
                            }
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .foregroundStyle(editor.channel == channel ? p.accent : p.muted)
                            .background(editor.channel == channel ? p.selected : p.panel, in: RoundedRectangle(cornerRadius: 7))
                            .overlay { RoundedRectangle(cornerRadius: 7).stroke(editor.channel == channel ? p.accent : p.border, lineWidth: 1) }
                        }.buttonStyle(.plain)
                        .disabled(channel != .material && editor.maps.images[channel.key] == nil)
                        .opacity(channel == .material || editor.maps.images[channel.key] != nil ? 1 : 0.45)
                    }
                }.padding(.horizontal, 16)
            }
        }
    }
}
