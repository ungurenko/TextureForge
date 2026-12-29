import SwiftUI

struct StudioViewport: View {
    @EnvironmentObject private var studio: MaterialStudio
    @EnvironmentObject private var editor: Editor
    @Environment(\.palette) private var p
    @StudioState private var rename = false
    @StudioState private var lighting = false
    let kit: StudioKit

    private var current: String { name(studio.variant) }
    private func name(_ id: String) -> String { kit.variants.first(where: { $0.id == id })?.name ?? id }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Button { rename = true } label: {
                    HStack(spacing: 8) {
                        Text(current).font(.system(size: 22, weight: .semibold, design: .rounded)).lineLimit(1).truncationMode(.middle)
                        Image(systemName: "pencil").foregroundStyle(p.muted)
                    }
                }
                .buttonStyle(.plain).help(editor.ui("Переименовать вариант"))
                .popover(isPresented: $rename) {
                    StudioNameField(title: editor.ui("Переименовать вариант"), value: current) { name in
                        studio.edit { kit in
                            if let i = kit.variants.firstIndex(where: { $0.id == studio.variant }) { kit.variants[i].name = name }
                        }
                    }
                }
                Spacer(minLength: 4)
                if studio.reference.isEmpty {
                    Menu {
                        ForEach(kit.variants.filter { $0.id != studio.variant }) { item in
                            Button(item.name) { studio.compare(item.id) }
                        }
                    } label: {
                        Label(editor.ui("Сравнить"), systemImage: "rectangle.split.2x1")
                    }.menuStyle(.borderlessButton).fixedSize().disabled(kit.variants.count < 2)
                    .help(editor.ui("Сравнить при одинаковом свете и положении камеры"))
                } else {
                    IconButton(icon: "arrow.left.arrow.right", title: editor.ui("Поменять варианты местами")) {
                        studio.useVariant(studio.reference)
                    }
                    Button(editor.ui("Закрыть сравнение")) { studio.compare("") }
                        .buttonStyle(ForgeButton(primary: false))
                }
            }.frame(height: 32).padding(.horizontal, 4)
            HStack(spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    tools.fixedSize()
                    tools.labelStyle(.iconOnly).fixedSize()
                }
                Spacer(minLength: 0)
                IconButton(icon: "sun.max", title: editor.ui("Освещение"), selected: lighting) { lighting.toggle() }
                    .popover(isPresented: $lighting) {
                        VStack(alignment: .leading, spacing: 12) {
                            Picker(editor.ui("Освещение"), selection: $studio.rig) {
                                Text(editor.ui("Тёплый студийный")).tag(0)
                                Text(editor.ui("Холодный")).tag(1)
                                Text(editor.ui("Нейтральный")).tag(2)
                            }
                            ParameterSlider(title: editor.ui("Яркость"), value: $studio.exposure, range: 0.1...3)
                        }.padding(16).frame(width: 260)
                    }
                IconButton(icon: "viewfinder", title: editor.ui("Приблизить поверхность"), action: studio.focus)
                IconButton(icon: "cube", title: editor.ui("Показать только эту поверхность"), selected: studio.isolated) {
                    if studio.isolated { studio.resetCamera() }
                    else { studio.isolated = true; studio.focus() }
                }
                IconButton(icon: "arrow.counterclockwise", title: editor.ui("Сбросить камеру"), action: studio.resetCamera)
            }
            .padding(.horizontal, 7).frame(height: 44).background(p.panel, in: RoundedRectangle(cornerRadius: 9))
            .overlay { RoundedRectangle(cornerRadius: 9).stroke(p.border) }
            GeometryReader { geo in
                HStack(spacing: 5) {
                    canvas(studio.variant)
                    if !studio.reference.isEmpty { canvas(studio.reference) }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .overlay(alignment: .bottom) {
                    HStack(spacing: 6) {
                        Image(systemName: studio.movingDecal ? "move.3d" : studio.tool.symbol)
                        Text(hint).lineLimit(2).multilineTextAlignment(.center)
                    }
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(p.text)
                    .padding(.horizontal, 10).padding(.vertical, 6).background(p.panel.opacity(0.9), in: Capsule())
                    .padding(9).allowsHitTesting(false)
                }
                .overlay(alignment: .top) {
                    if let issue = studio.renderIssue {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            Text(issue).font(.caption).lineLimit(3).help(issue)
                            Button(editor.ui("Обновить"), action: studio.schedulePreview).controlSize(.small)
                        }
                        .padding(9).background(p.panel, in: RoundedRectangle(cornerRadius: 8)).padding(8)
                    } else if studio.showsMaterialNotice {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle").foregroundStyle(p.accent)
                            Text(editor.ui("Из OBJ загружена геометрия без материалов MTL. Цвета вершин сохранены, если они есть в модели."))
                                .font(.caption).fixedSize(horizontal: false, vertical: true)
                            IconButton(icon: "xmark", title: editor.ui("Закрыть")) { studio.showsMaterialNotice = false }
                        }
                        .padding(9).background(p.panel, in: RoundedRectangle(cornerRadius: 8)).padding(8)
                    }
                }
            }
            channels
        }
        .padding(.horizontal, 14).padding(.vertical, 12).frame(minWidth: 430).background(p.bg)
    }

    private var hint: String {
        if studio.movingDecal { return editor.ui("Щёлкните на этой поверхности, чтобы перенести декаль") }
        switch studio.tool {
        case .pick: return editor.ui("Щелчок — выбор · перетаскивание — поворот · прокрутка — масштаб")
        case .paint: return editor.ui("Рисуйте по модели · ⌥ и перетаскивание — поворот")
        case .decal: return editor.ui("Щёлкните для оттиска · ⌥ и перетаскивание — поворот")
        }
    }

    private var tools: some View {
        HStack(spacing: 3) {
            ForEach(StudioTool.allCases, id: \.self) { tool in
                let selected = studio.tool == tool && !studio.movingDecal
                Button { studio.chooseTool(tool) } label: {
                    Label(editor.ui(tool.rawValue), systemImage: tool.symbol)
                        .padding(.horizontal, 10).frame(height: 30)
                        .foregroundStyle(selected ? p.accent : p.muted)
                        .background(selected ? p.selected : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain).font(.system(size: 12, weight: .semibold))
                .accessibilityAddTraits(selected ? .isSelected : []).help(editor.ui(tool.rawValue))
            }
        }
    }

    private func canvas(_ id: String) -> some View {
        ZStack {
            StudioBackdrop()
            StudioCanvas(variant: id)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(alignment: .topLeading) {
            HStack(spacing: 6) {
                if studio.previewing { ProgressView().controlSize(.mini) }
                if !studio.reference.isEmpty {
                    Image(systemName: id == studio.variant ? "pencil" : "lock")
                    Text(name(id)).lineLimit(1).truncationMode(.middle)
                } else if studio.isolated {
                    Text(studio.part?.name ?? "").lineLimit(1)
                } else {
                    Text("3D").tracking(1)
                }
            }
            .font(.system(size: 11, weight: .semibold)).foregroundStyle(p.muted)
            .padding(12).allowsHitTesting(false)
        }
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(p.border).allowsHitTesting(false) }
    }

    private var channels: some View {
        ViewThatFits(in: .horizontal) {
            channelButtons(compact: false).fixedSize()
            channelButtons(compact: true).fixedSize()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func channelButtons(compact: Bool) -> some View {
        let options = [("material","PBR"),("basecolor","Цвет"),("mask","Маска"),("normal","Нормаль"),
                       ("roughness","Шероховатость"),("metallic","Металл"),("emission","Свечение"),("flow","Направление")]
                      + (studio.project?.mesh.hasVertexColors == true ? [("vertex","Цвет вершин")] : [])
        return HStack(spacing: compact ? 4 : 6) {
                ForEach(options, id: \.0) { key, title in
                    let selected = studio.channel == key
                    let image = studio.currentMaps[studio.selected]?.textures.images[key]
                    Button { studio.channel = key } label: {
                        HStack(spacing: 6) {
                            if let image {
                                Image(decorative: image, scale: 1).resizable().frame(width: 21, height: 21)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                            } else if key == "material" { Image(systemName: "sphere") }
                            else if key == "vertex" { Image(systemName: "paintpalette") }
                            if !compact || selected || key == "material" { Text(editor.ui(title)) }
                        }
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(selected ? p.accent : p.text)
                        .padding(.horizontal, compact ? 6 : 8).frame(height: 32)
                        .background(selected ? p.selected : p.panel, in: RoundedRectangle(cornerRadius: 7))
                        .overlay { RoundedRectangle(cornerRadius: 7).stroke(selected ? p.accent : p.border) }
                    }.buttonStyle(.plain).padding(1).disabled(key != "material" && key != "vertex" && image == nil)
                        .accessibilityLabel(editor.ui(title)).help(editor.ui(title))
                }
        }
    }
}
