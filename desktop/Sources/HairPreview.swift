import SwiftUI

enum CardBackground: String, CaseIterable {
    case grid = "Шахматный фон", light = "Светлый фон", dark = "Тёмный фон", skin = "Тон кожи"

    var fill: Color {
        switch self {
        case .grid: Color(nsColor: NSColor(hex: "#C3CCCF"))
        case .light: Color(nsColor: NSColor(hex: "#F9FAFC"))
        case .dark: Color(nsColor: NSColor(hex: "#22282F"))
        case .skin: Color(nsColor: NSColor(hex: "#D39B7E"))
        }
    }

    var panel: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(fill))
            guard self == .grid else { return }
            let edge: CGFloat = size.width < 40 ? 5 : 14
            var checks = Path()
            for row in 0...Int(size.height / edge) {
                for col in stride(from: row % 2, through: Int(size.width / edge), by: 2) {
                    checks.addRect(CGRect(x: CGFloat(col) * edge, y: CGFloat(row) * edge, width: edge, height: edge))
                }
            }
            context.fill(checks, with: .color(.white.opacity(0.35)))
        }
        .accessibilityHidden(true)
    }
}

enum HairMap: String, CaseIterable {
    case basecolor, opacity, flow, strand, normal, height, roughness

    var title: String {
        switch self {
        case .basecolor: "Цвет"
        case .opacity: "Альфа"
        case .flow: "Поток"
        case .strand: "Волоски"
        case .normal: "Нормаль"
        case .height: "Высота"
        case .roughness: "Шероховатость"
        }
    }

    var detail: String {
        switch self {
        case .basecolor: "Цвет с прозрачностью"
        case .flow: "RG — направление, B — от корней к концам, A — покрытие"
        case .strand: "R — номер волоска, G — высота, B — от корней к концам, A — покрытие"
        case .opacity: "Белый — непрозрачный, чёрный — прозрачный"
        default: title
        }
    }
}

@MainActor
final class HairPreviewSettings: ObservableObject {
    @Published var backdrop = CardBackground.grid
    @Published var selectedMap = HairMap.basecolor
    @Published var zoom: CGFloat = 1
    @Published var offset = CGSize.zero
}

struct HairWorkspace: View {
    @EnvironmentObject private var editor: Editor
    @Environment(\.palette) private var p
    @ObservedObject var settings: HairPreviewSettings
    @GestureState private var drag = CGSize.zero

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Text(editor.ui("Фон")).font(.system(size: 12, weight: .medium)).foregroundStyle(p.muted)
                ForEach(CardBackground.allCases, id: \.self) { item in
                    Button { settings.backdrop = item } label: {
                        item.panel.frame(width: 23, height: 23).clipShape(Circle())
                            .overlay { Circle().strokeBorder(p.text.opacity(0.22)) }
                            .padding(3).overlay { Circle().stroke(item == settings.backdrop ? p.accent : .clear, lineWidth: 2) }
                    }
                    .buttonStyle(.plain).help(editor.ui(item.rawValue))
                    .accessibilityLabel(editor.ui(item.rawValue))
                    .accessibilityAddTraits(item == settings.backdrop ? .isSelected : [])
                }
                Spacer(minLength: 3)
                if editor.busy { ProgressView().controlSize(.small).accessibilityLabel(editor.ui("Обновление")) }
                if let image = editor.maps.images[settings.selectedMap.rawValue] {
                    Text("\(String(image.width)) px").font(.caption.monospacedDigit()).foregroundStyle(p.muted)
                }
                IconButton(icon: "minus.magnifyingglass", title: editor.ui("Уменьшить")) {
                    settings.zoom /= 2; settings.offset = .zero
                }.disabled(settings.zoom == 1)
                Button(settings.zoom == 1 ? editor.ui("Целиком") : "×\(Int(settings.zoom))") {
                    settings.zoom = 1; settings.offset = .zero
                }
                .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).lineLimit(1).frame(width: 64)
                .foregroundStyle(p.text).help(editor.ui("Показать целиком"))
                IconButton(icon: "plus.magnifyingglass", title: editor.ui("Увеличить")) {
                    settings.zoom *= 2; settings.offset = .zero
                }.disabled(settings.zoom >= 8)
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(p.panel, in: RoundedRectangle(cornerRadius: 9))
            if let other = editor.compare {
                HStack {
                    Text(editor.ui("ТЕКУЩИЙ")).fontWeight(.semibold)
                    Spacer()
                    Text(editor.localized(other).name).lineLimit(1)
                    Button(editor.ui("Закрыть сравнение"), action: editor.closeComparison)
                        .buttonStyle(.plain).foregroundStyle(p.accent)
                }.font(.caption).foregroundStyle(p.muted)
            }
            HStack(spacing: 10) {
                card(maps: editor.maps, loading: editor.busy, name: editor.displayName)
                if let other = editor.compare {
                    card(maps: editor.compareMaps, loading: editor.compareMaps.images.isEmpty, name: editor.localized(other).name)
                }
            }
            channels
        }
        .padding(16).frame(minWidth: 430).background(p.bg)
        .onChange(of: editor.recipe.pattern) { settings.zoom = 1; settings.offset = .zero }
        .onChange(of: editor.compare != nil) { settings.offset = .zero }
    }

    private func card(maps: TextureMaps, loading: Bool, name: String) -> some View {
        GeometryReader { area in
            let side = min(area.size.width, area.size.height)
            let limit = side * (settings.zoom - 1) / 2
            let displacement = constrained(drag, limit: limit)
            ZStack {
                if let image = maps.images[settings.selectedMap.rawValue] {
                    settings.backdrop.panel
                    Image(decorative: image, scale: 1)
                        .resizable().interpolation(.high).frame(width: side, height: side)
                        .scaleEffect(settings.zoom).offset(displacement)
                        .accessibilityLabel(name + " · " + editor.ui(settings.selectedMap.title))
                } else if loading {
                    ProgressView().controlSize(.small)
                } else {
                    Text(editor.ui("Карта недоступна")).foregroundStyle(p.muted)
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay { RoundedRectangle(cornerRadius: 9).stroke(p.border) }
            .contentShape(Rectangle())
            .gesture(DragGesture().updating($drag) { value, state, _ in state = value.translation }
                .onEnded { value in settings.offset = constrained(value.translation, limit: limit) })
            .onTapGesture(count: 2) { settings.zoom = settings.zoom == 1 ? 2 : 1; settings.offset = .zero }
            .position(x: area.size.width / 2, y: area.size.height / 2)
        }
    }

    private func constrained(_ translation: CGSize, limit: CGFloat) -> CGSize {
        CGSize(width: min(limit, max(-limit, settings.offset.width + translation.width)),
               height: min(limit, max(-limit, settings.offset.height + translation.height)))
    }

    private var channels: some View {
        HStack(spacing: 6) {
            ForEach(HairMap.allCases, id: \.self) { item in
                let selected = settings.selectedMap == item
                Button { settings.selectedMap = item } label: {
                    VStack(spacing: 5) {
                        ZStack {
                            Color(nsColor: NSColor(hex: "#BBC8CB"))
                            if let image = editor.maps.images[item.rawValue] {
                                Image(decorative: image, scale: 1).resizable().interpolation(.high)
                            }
                        }.frame(width: 32, height: 32).clipShape(RoundedRectangle(cornerRadius: 5))
                        Text(editor.ui(item.title)).font(.system(size: 11, weight: .medium))
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .foregroundStyle(selected ? p.accent : p.text)
                    }
                    .frame(minWidth: item == .roughness ? 95 : nil, maxWidth: .infinity).padding(.vertical, 7)
                    .background(selected ? p.selected : p.panel, in: RoundedRectangle(cornerRadius: 8))
                    .overlay { RoundedRectangle(cornerRadius: 8).stroke(selected ? p.accent : p.border) }
                }
                .buttonStyle(.plain).help(editor.ui(item.detail) + " · " + item.rawValue + ".png")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}
