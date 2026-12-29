import SwiftUI

struct VFXNumberField: View {
    @Environment(\.palette) private var p
    @Binding var value: Double
    let range: ClosedRange<Double>
    var precision = 2
    var unit = ""
    var label: String
    var action: (() -> Void)? = nil
    @StudioState private var draft = ""
    @FocusState private var focused: Bool
    @StudioState private var canceled = false

    private var formatted: String { String(format: "%.*f", precision, value) }
    private var input: Double? {
        let cleaned = draft.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let n = Double(cleaned), n.isFinite, range.contains(n) else { return nil }
        return precision == 0 ? n.rounded() : n
    }

    private func commit() {
        if !canceled, draft != formatted, let input { value = input }
        draft = formatted
        canceled = false
    }

    var body: some View {
        HStack(spacing: 2) {
            TextField("", text: $draft).textFieldStyle(.plain)
                .multilineTextAlignment(unit.isEmpty || action != nil ? .center : .trailing)
                .frame(width: action == nil ? nil : 34)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(focused && input == nil ? .orange : p.text)
                .focused($focused)
                .onSubmit { focused = false }
                .onExitCommand { canceled = true; focused = false }
                .onAppear { draft = formatted }
                .onChange(of: value) { if !focused { draft = formatted } }
                .onChange(of: focused) {
                    if focused { canceled = false; action?() } else { commit() }
                }
                .accessibilityLabel(label)
            if !unit.isEmpty { Text(unit).font(.system(size: 10, weight: .medium)).foregroundStyle(p.muted) }
        }
        .padding(.horizontal, action == nil ? 5 : 2).frame(maxWidth: .infinity, minHeight: 22, maxHeight: 22)
        .background(p.raised, in: RoundedRectangle(cornerRadius: 5))
        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(focused ? (input == nil ? Color.orange : p.accent) : .clear) }
        .help(label + " · " + String(format: "%g…%g",range.lowerBound,range.upperBound) + " " + unit)
    }
}

struct VFXTimeline: View {
    @EnvironmentObject private var studio: VFXStudio
    @Environment(\.palette) private var p
    @ObservedObject var clock: VFXTransport

    private func duration(_ stage: VFXStage) -> Binding<Double> {
        Binding(get: { studio.recipe.timeline[stage] }, set: { number in
            studio.edit("stage-\(stage.rawValue)") { $0.timeline[stage] = number }
        })
    }

    var body: some View {
        VStack(spacing: 8) {
            transport
            VFXCurve(clock: clock, frames: studio.package?.timeline)
                .frame(height: 46).clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(p.border) }
            HStack(spacing: 4) {
                ForEach(VFXStage.allCases, id: \.self) { stage in
                    let selected = stage == clock.phase
                    VStack(spacing: 3) {
                        Button { clock.select(stage) } label: {
                            Text(studio.ui(stage.title)).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                                .minimumScaleFactor(0.82)
                                .foregroundStyle(selected ? p.accent : clock.timing[stage] > 0 ? p.text : p.muted)
                                .frame(maxWidth: .infinity, minHeight: 17).contentShape(Rectangle())
                        }.buttonStyle(.plain).help(studio.ui("Перейти к фазе") + " · " + studio.ui(stage.title))
                        VFXNumberField(value: duration(stage), range: 0...30, unit: studio.ui("с"),
                                       label: studio.ui(stage.title)) { clock.select(stage) }
                    }
                    .padding(4).frame(maxWidth: .infinity)
                    .background(selected ? p.selected : p.panel, in: RoundedRectangle(cornerRadius: 7))
                    .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(selected ? p.accent : p.border.opacity(0.54)) }
                }
            }
        }
    }

    private var transport: some View {
        HStack(spacing: 4) {
            smallButton("backward.end.fill", "С начала") { clock.replay() }
            smallButton("backward.frame.fill", "Предыдущий кадр ←") {
                if let frames = studio.package?.timeline { clock.step(frames, forward: false) }
            }.disabled(studio.generating)
            Button(action: clock.toggle) {
                Image(systemName: clock.playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(p.dark ? Color(nsColor: NSColor(hex: "#092D2A")) : .white)
                    .frame(width: 34, height: 29).background(p.accent, in: RoundedRectangle(cornerRadius: 8))
            }.buttonStyle(.plain).help(studio.ui(clock.playing ? "Пауза · Пробел" : "Воспроизвести · Пробел"))
            smallButton("forward.frame.fill", "Следующий кадр →") {
                if let frames = studio.package?.timeline { clock.step(frames, forward: true) }
            }.disabled(studio.generating)
            Divider().frame(height: 18).padding(.horizontal, 5)
            smallButton("repeat", "Повторять весь эффект", active: clock.looping && clock.loopStage == nil) {
                if clock.loopStage != nil { clock.loopStage = nil; clock.looping = true }
                else { clock.looping.toggle() }
            }
            smallButton("repeat.1", "Повторять выбранную фазу", active: clock.loopStage != nil, action: clock.togglePhaseLoop)
                .disabled(clock.timing[clock.phase] <= 0)
            Menu {
                ForEach([0.1,0.25,0.5,1.0,1.5,2.0], id: \.self) { rate in
                    Button(String(format: "%g×",rate)) { clock.rate = rate }
                }
            } label: {
                Text(String(format: "%g×",clock.rate)).font(.system(size: 12,weight: .medium)).monospacedDigit()
            }.menuStyle(.borderlessButton).fixedSize().padding(.leading, 5).help(studio.ui("Скорость просмотра"))
            Spacer(minLength: 4)
            Text(studio.ui(clock.phase.title)).font(.system(size: 12, weight: .semibold)).foregroundStyle(p.accent)
                .lineLimit(1).minimumScaleFactor(0.84)
            HStack(spacing: 6) {
                Text(String(format: "%.3f",clock.seconds)).foregroundStyle(p.text)
                Text("/").foregroundStyle(p.muted)
                Text(String(format: "%.2f",clock.timing.duration) + " " + studio.ui("с")).foregroundStyle(p.muted)
            }.font(.system(size: 11, weight: .medium, design: .monospaced)).padding(.leading, 6)
        }.frame(height: 30)
    }

    private func smallButton(_ icon: String, _ key: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active ? p.accent : p.muted)
                .frame(width: 28, height: 28).background(active ? p.selected : .clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(studio.ui(key)).accessibilityLabel(studio.ui(key))
    }
}

private struct VFXCurve: View {
    @EnvironmentObject private var studio: VFXStudio
    @Environment(\.palette) private var p
    @ObservedObject var clock: VFXTransport
    let frames: VFXFrames?

    var body: some View {
        GeometryReader { geo in
            let length = clock.timing.duration
            let width = geo.size.width
            let progress = clock.seconds / length
            let offset = max(1,min(width-1,progress * width))
            ZStack(alignment: .topLeading) {
                VFXEnvelope(p: p, timing: clock.timing, frames: frames?.frames ?? [])
                Rectangle().fill(p.accent.opacity(0.054)).frame(width: max(0,offset))
                Rectangle().fill(p.accent).frame(width: 2).offset(x: offset-1)
                Path { path in
                    path.move(to: CGPoint(x:offset-5,y:1))
                    path.addLine(to: CGPoint(x:offset+5,y:1))
                    path.addLine(to: CGPoint(x:offset+5,y:5))
                    path.addLine(to: CGPoint(x:offset,y:10))
                    path.addLine(to: CGPoint(x:offset-5,y:5))
                    path.closeSubpath()
                }.fill(p.accent)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { gesture in
                clock.pause()
                clock.loopStage = nil
                clock.seek(gesture.location.x / max(1,width) * length)
            })
            .help(studio.ui("Яркость эффекта. Перетащите указатель, чтобы выбрать момент."))
        }
    }
}

private struct VFXEnvelope: View {
    let p: Palette
    let timing: VFXTiming
    let frames: [VFXFrame]

    var body: some View {
        Canvas { context,size in
            let duration = timing.duration
            for stage in VFXStage.allCases where timing[stage] > 0 {
                let x = size.width * timing.start(stage) / duration
                let rect = CGRect(x: x, y: 0, width: size.width * timing[stage] / duration, height: size.height)
                context.fill(Path(rect), with: .color(stage.rawValue % 2 == 0 ? p.panel : p.raised))
                let line = CGRect(x:x,y:0,width:1,height:size.height)
                context.fill(Path(line), with: .color(p.border))
            }
            let divs = max(1,Int(size.width/14))
            for tick in 1..<divs {
                let point = Double(tick)*size.width/Double(divs)
                let rect = CGRect(x:point,y:1,width:1,height:tick%5 == 0 ? 6 : 3)
                context.fill(Path(rect), with: .color(p.muted.opacity(0.45)))
            }
            guard let last = frames.last, last.time > 0 else { return }
            var curve = Path()
            let step = max(1,Int(Double(frames.count)/max(1,size.width*1.6)))
            for index in stride(from: 0, to: frames.count, by: step) {
                let f = frames[index]
                let pos = CGPoint(x: size.width * f.time / last.time, y: size.height-4-Double(f.energy)*(size.height-10)/1.86)
                if index == 0 { curve.move(to: pos) } else { curve.addLine(to: pos) }
            }
            curve.addLine(to: CGPoint(x:size.width,y:size.height-4))
            context.stroke(curve, with: .color(p.accent.opacity(0.90)), lineWidth: 1.4)
            curve.addLine(to: CGPoint(x:size.width,y:size.height))
            curve.addLine(to: CGPoint(x:0,y:size.height))
            curve.closeSubpath()
            context.fill(curve, with: .linearGradient(Gradient(colors: [p.accent.opacity(0.35),p.accent.opacity(0.02)]),
                                                     startPoint: .zero,endPoint: CGPoint(x:0,y:size.height)))
        }
    }
}
