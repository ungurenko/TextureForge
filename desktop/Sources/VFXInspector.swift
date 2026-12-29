import SwiftUI

struct VFXInspector: View {
    @EnvironmentObject private var studio: VFXStudio
    @Environment(\.palette) private var p
    private var effect: VFXRecipe { studio.recipe }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(studio.ui("Параметры")).font(.system(size: 17, weight: .semibold))
                Spacer()
                Button(action: studio.reset) {
                    Image(systemName: "arrow.counterclockwise").font(.system(size: 14, weight: .medium))
                        .foregroundStyle(effect == studio.source ? p.muted.opacity(0.55) : p.accent)
                }.buttonStyle(.plain).disabled(effect == studio.source).help(studio.ui("Вернуть исходные параметры"))
            }.padding(.horizontal,16).frame(height: 54)
            HStack(spacing: 2) {
                ForEach(0..<2, id: \.self) { i in
                    Button { studio.selectedTab = i } label: {
                        Text(studio.ui(i == 0 ? "Свойства" : "Движение"))
                            .font(.system(size: 12,weight: .semibold))
                            .frame(maxWidth: .infinity).padding(.vertical, 7)
                            .foregroundStyle(studio.selectedTab == i ? p.accent : p.muted)
                            .background(studio.selectedTab == i ? p.selected : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                    }.buttonStyle(.plain)
                }
            }
            .padding(3).background(p.raised, in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 15).padding(.bottom, 14)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    if studio.selectedTab == 0 { properties } else { movement }
                    Divider()
                    seed
                }
                .padding(.horizontal, 16).padding(.vertical, 16)
                .id(studio.selectedTab)
            }
            Divider()
            HStack {
                Text(studio.ui("Качество")).font(.system(size: 12, weight: .semibold))
                Spacer()
                Picker(studio.ui("Качество"), selection: studio.binding(\.quality, "")) {
                    ForEach(VFXQuality.allCases, id: \.self) { item in
                        Text(studio.ui(item.title)).tag(item)
                    }
                }.labelsHidden().frame(width: 142)
            }.padding(.horizontal, 16).frame(height: 43)
                .help(studio.ui("Меняет разрешение карты и число частиц в просмотре и экспорте."))
        }
    }

    private var properties: some View {
        Group {
            SectionTitle(title: studio.ui("Форма и привязка"), icon: "cube")
            HStack {
                Text(studio.ui("Привязка")).font(.system(size: 12, weight: .medium))
                Spacer()
                Picker(studio.ui("Привязка"), selection: studio.binding(\.binding, "")) {
                    ForEach(VFXAnchor.allCases, id: \.self) { anchor in Text(studio.ui(anchor.title)).tag(anchor) }
                }.labelsHidden().frame(width: 128)
            }.help(studio.ui("Точка привязки в игре"))
            control("Диаметр", \.diameter, 0.02...8, unit: "м", log: true)
            control("Высота", \.lift, -2...4, unit: "м")
            Divider()
            SectionTitle(title: studio.ui("Цвет и свет"), icon: "sun.max")
            ColorField(title: studio.ui("Основной цвет"), hex: studio.binding(\.color, "color"))
            ColorField(title: studio.ui("Ядро"), hex: studio.binding(\.core, "core"))
            ColorField(title: studio.ui("Акцент"), hex: studio.binding(\.accent, "accent"))
            control("Яркость", \.intensity, 0...6)
            control("Непрозрачность", \.opacity, 0...1)
            control("Дымка", \.mist, 0...1)
            control("Радиус света", \.lightRadius, 0...10, unit: "м")
        }
    }

    private var movement: some View {
        Group {
            SectionTitle(title: studio.ui("Анимация"), icon: "waveform.path.ecg")
            control("Вращение", \.spin, -720...720, precision: 0, unit: "°/с")
            control("Пульсация", \.pulse, 0...10, unit: "Гц")
            control("Скорость", \.speed, 0.01...8, log: true)
            control("Завихрения", \.turbulence, 0...2)
            Divider()
            SectionTitle(title: studio.ui("Частицы"), icon: "sparkles")
            count("Частицы", \.particles, 512)
            count("Осколки", \.shards, 64)
            control("Разброс", \.spread, 0.01...5)
            if let package = studio.package {
                Text(String(format: studio.ui("В выбранном качестве — %d частиц и %d осколков."),
                            package.seeds.particles.count, package.seeds.shards.count))
                    .font(.system(size: 11)).foregroundStyle(p.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var seed: some View {
        HStack(spacing: 8) {
            Text(studio.ui("Зерно")).font(.system(size: 12,weight: .medium))
            Spacer()
            VFXNumberField(value: intBinding(\.seed, "seed"), range: 0...2_147_483_647, precision: 0,
                           label: studio.ui("Зерно")).frame(width: 100)
            Button { studio.edit("") { $0.seed = Int.random(in: 0...2_147_483_647) } } label: {
                Image(systemName: "dice").foregroundStyle(p.accent).font(.system(size: 15))
            }.buttonStyle(.plain).help(studio.ui("Новое случайное зерно"))
        }.help(studio.ui("Зерно определяет узор карты и положение частиц."))
    }

    private func intBinding(_ key: WritableKeyPath<VFXRecipe,Int>, _ label: String) -> Binding<Double> {
        Binding(get: { Double(studio.recipe[keyPath: key]) },
                set: { v in studio.edit(label) { $0[keyPath: key] = Int(v.rounded()) } })
    }

    private func control(_ title: String, _ key: WritableKeyPath<VFXRecipe, Double>, _ range: ClosedRange<Double>,
                         precision: Int = 2, unit: String = "", log: Bool = false) -> some View {
        VFXParameter(title: studio.ui(title), value: studio.binding(key,title), range: range,
                     precision: precision, unit: studio.ui(unit), logarithmic: log)
    }

    private func count(_ title: String, _ key: WritableKeyPath<VFXRecipe,Int>, _ max: Double) -> some View {
        VFXParameter(title: studio.ui(title), value: intBinding(key,title), range: 0...max, precision: 0, unit: "")
    }
}

private struct VFXParameter: View {
    @Environment(\.palette) private var p
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let precision: Int
    let unit: String
    var logarithmic = false

    private var position: Binding<Double> {
        let lower = range.lowerBound, upper = range.upperBound
        return Binding(get: {
            logarithmic ? log(value/lower)/log(upper/lower) : (value-lower)/(upper-lower)
        }, set: { fraction in
            let raw = logarithmic ? lower*pow(upper/lower,fraction) : lower+(upper-lower)*fraction
            let scale = pow(10.0,Double(precision))
            value = max(lower,min(upper,(raw*scale).rounded()/scale))
        })
    }

    var body: some View {
        HStack(spacing: 7) {
            Text(title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                .minimumScaleFactor(0.90).frame(width: 104, alignment: .leading)
            Slider(value: position, in: 0...1).controlSize(.small).tint(p.accent).accessibilityLabel(title)
            VFXNumberField(value: $value, range: range, precision: precision, unit: unit, label: title)
                .frame(width: unit.isEmpty ? 49 : 62)
        }
    }
}
