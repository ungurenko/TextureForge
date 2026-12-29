import SwiftUI

struct ComposerInspector: View {
    @EnvironmentObject private var m: Composer
    @EnvironmentObject private var editor: Editor
    @Environment(\.palette) private var p
    private var layer: EffectTrack { m.current }
    private var last: Int { layer.keys.count-1 }
    private var internalKey: Bool { m.index > 0 && m.index < last }

    var body: some View {
        VStack(spacing:0) {
            Picker("",selection:$m.showScene) {
                Text(m.ui("Слой и ключи")).tag(false)
                Text(m.ui("Сцена и события")).tag(true)
            }.labelsHidden().pickerStyle(.segmented).padding(13)
            Divider()
            ScrollView {
                VStack(alignment:.leading,spacing:11) {
                    if m.showScene { scene }
                    else {
                        layerEditor
                        Divider()
                        keyEditor
                        Divider()
                        timing
                    }
                }.padding(15)
            }
        }.font(.system(size:12,weight:.medium))
    }

    private var layerEditor: some View {
        Group {
            HStack(spacing:7) {
                EditableLabel(value:layer.name, title:m.ui("Название")) { text in m.track { $0.name = text } }
                Button { m.add() } label: { Image(systemName:"plus.square.on.square") }
                    .disabled(m.doc.layers.count==32).help(m.ui("Дублировать слой"))
                Button {
                    let i = m.row
                    m.edit { $0.layers.remove(at:i) }
                } label: { Image(systemName:"trash") }
                    .disabled(m.doc.layers.count==1).help(m.ui("Удалить слой"))
            }.buttonStyle(.plain)
            HStack {
                Picker(m.ui("Форма"),selection:m.bound(\.shape)) {
                    ForEach(TrackShape.allCases,id:\.self) { Text(m.ui($0.title)).tag($0) }
                }.labelsHidden()
                Picker(m.ui("Привязка"),selection:m.bound(\.anchor)) {
                    Text(m.sourceLabel).tag("source")
                    Text(m.ui("Цель")).tag("target")
                    Text(m.ui("Мир")).tag("world")
                }.labelsHidden()
            }
            if layer.shape == .effect, let studio = editor.effects {
                Picker(m.ui("Пресет"),selection:m.bound(\.preset)) {
                    ForEach(studio.library) { effect in Text(studio.displayName(effect)).tag(effect.id) }
                }
            }
            HStack(spacing:8) {
                ColorField(title:m.ui("Цвет"),hex:m.bound(\.color,"color"))
                if layer.shape != .effect {
                    Divider().frame(height:16)
                    Stepper(m.ui("Число") + "  " + String(layer.count), value:m.bound(\.count),in:1...32)
                        .frame(width:110)
                }
            }
        }
    }

    private var keyEditor: some View {
        Group {
            HStack {
                Button { m.select(m.row,m.index-1) } label: { Image(systemName:"chevron.left") }.disabled(m.index==0)
                Text(m.ui("Ключ")+"  \(m.index+1) / \(last+1)").monospacedDigit().foregroundStyle(p.accent)
                Button { m.select(m.row,m.index+1) } label: { Image(systemName:"chevron.right") }.disabled(m.index==last)
                Spacer()
                VFXNumberField(value:Binding(get:{m.key.t*layer.duration},set:{ seconds in
                    let t = m.keyTime(m.index,seconds/layer.duration)
                    m.changeKey("time") { $0.t = t }
                }),range:0...layer.duration,precision:3,unit:m.ui("с"),label:m.ui("Время от начала слоя"))
                .frame(width:77).disabled(!internalKey)
                Button(action:m.eraseKey) { Image(systemName:"minus.diamond") }.disabled(!internalKey).help(m.ui("Удалить ключ"))
            }.buttonStyle(.plain)
            HStack(spacing:5) {
                Picker(m.ui("Кривая"),selection:$m.channel) {
                    ForEach(CurveChannel.allCases,id:\.self) { Text(m.ui($0.title)).tag($0) }
                }.labelsHidden()
                Picker(m.ui("Переход"),selection:Binding(get:{m.key.ease},set:{ ease in m.changeKey("ease") { $0.ease = ease } })) {
                    Text(m.ui("Плавно")).tag("smooth")
                    Text(m.ui("Линейно")).tag("linear")
                    Text(m.ui("Ступень")).tag("hold")
                }.labelsHidden().frame(width:117).disabled(m.index==last).help(m.ui("Переход к следующему ключу"))
            }
            MotionGraph(clock:m.clock).frame(height:98).background(p.bg,in:RoundedRectangle(cornerRadius:7))
            ForEach([CurveChannel.scale,.alpha,.travel,.spin],id:\.self) { channel in
                HStack(spacing:7) {
                    Button(m.ui(channel.title)) { m.channel = channel }.buttonStyle(.plain)
                        .foregroundStyle(m.channel == channel ? p.accent : p.text).frame(width:104,alignment:.leading)
                    Slider(value:value(channel),in:sliderRange(channel)).controlSize(.small).accessibilityLabel(m.ui(channel.title))
                    number(channel).frame(width:66)
                }
            }
            HStack(spacing:6) {
                ForEach([CurveChannel.x,.y,.z],id:\.self) { channel in
                    Button(channel.title) { m.channel = channel }.buttonStyle(.plain)
                        .foregroundStyle(m.channel == channel ? p.accent : p.muted)
                    number(channel)
                }
            }
        }
    }
    private func sliderRange(_ c: CurveChannel) -> ClosedRange<Double> {
        if c == .spin { return min(-360,m.key.spin)...max(360,m.key.spin) }
        if c == .scale { return 0...max(3,m.key.scale) }
        return c.range
    }
    private func value(_ c: CurveChannel) -> Binding<Double> {
        let i = m.row, k = m.index
        return Binding(get:{m.key[keyPath:c.path]}, set:{ next in
            guard m.row == i, m.index == k else { return }
            m.channel = c
            m.changeKey(c.title) { $0[keyPath:c.path] = next }
        })
    }
    private func number(_ c: CurveChannel) -> some View {
        VFXNumberField(value:value(c),range:c.range,precision:c == .spin ? 1 : 3,label:m.ui(c.title))
    }

    private var timing: some View {
        let base = m.doc.cue(layer.event)
        return Group {
            Picker(m.ui("Событие"),selection:Binding(get:{layer.event},set:{ id in
                let i = m.row
                m.edit { $0.attach(i,to:id) }
            })) {
                Text(m.ui("Начало сцены")).tag("")
                ForEach(m.doc.events) { Text($0.id).tag($0.id) }
            }
            HStack {
                Text(m.ui(layer.event.isEmpty ? "Начало" : "Сдвиг"))
                VFXNumberField(value:m.bound(\.start),range:(-base)...max(-base,m.doc.duration-layer.duration-base),
                               precision:4,unit:m.ui("с"),label:m.ui("Сдвиг"))
                Text(m.ui("Длина"))
                VFXNumberField(value:m.bound(\.duration),range:0.05...max(0.05,m.doc.duration-m.start),
                               precision:4,unit:m.ui("с"),label:m.ui("Длина"))
            }
            HStack {
                Text(m.ui("Зерно"))
                VFXNumberField(value:Binding(get:{Double(layer.seed)},set:{ value in m.track { $0.seed = Int(value) } }),
                               range:0...2147483647,precision:0,label:m.ui("Зерно"))
                Button { m.track { $0.seed = Int.random(in:0...2147483647) } } label: { Image(systemName:"dice") }
                    .buttonStyle(.plain).help(m.ui("Новое случайное зерно"))
            }
            HStack {
                Text("ID")
                EditableLabel(value:layer.id,title:"ID") { text in
                    guard Composition.validID(text), !m.doc.layers.contains(where:{ $0.id == text }) else {
                        m.error = m.ui("Нужен уникальный ID из 1–64 символов a–z, 0–9 или _."); return
                    }
                    m.track { $0.id = text }
                }
            }
        }
    }

    private var scene: some View {
        Group {
            Text(m.ui("Композиция")).font(.headline)
            EditableLabel(value:m.doc.name,title:m.ui("Название")) { name in m.edit { $0.name = name } }
            HStack {
                Text("ID")
                EditableLabel(value:m.doc.id,title:"ID") { id in
                    guard Composition.validID(id) else { m.error = m.ui("Нужен уникальный ID из 1–64 символов a–z, 0–9 или _."); return }
                    m.edit { $0.id = id }
                }
            }
            HStack {
                Text(m.ui("Длительность сцены"))
                Spacer()
                VFXNumberField(value:Binding(get:{m.doc.duration},set:{ value in m.edit { $0.duration = value } }),
                               range:min(30,m.doc.minimumDuration)...30,precision:3,unit:m.ui("с"),label:m.ui("Длительность сцены"))
                    .frame(width:90)
            }
            Divider()
            HStack {
                Text(m.ui("События")).font(.headline)
                Spacer()
                Button {
                    let id = (1...33).map { "cue_\($0)" }.first { name in !m.doc.events.contains(where:{ $0.id == name }) }!
                    m.edit { $0.events.append(Cue(id:id,time:m.clock.seconds)) }
                } label: { Label(m.ui("Добавить"),systemImage:"plus") }.disabled(m.doc.events.count>=32)
            }
            Text(m.ui("Перетащите оранжевую отметку, чтобы сдвинуть событие вместе со слоями."))
                .foregroundStyle(p.muted).fixedSize(horizontal:false,vertical:true)
            ForEach(m.doc.events) { cue in
                HStack(spacing:8) {
                    Button { m.seek(cue.time) } label: { Image(systemName:"flag.fill").foregroundStyle(.orange) }
                    EditableLabel(value:cue.id,title:"ID") { id in
                        guard Composition.validID(id), !m.doc.events.contains(where:{$0.id == id}) else {
                            m.error = m.ui("Нужен уникальный ID из 1–64 символов a–z, 0–9 или _."); return
                        }
                        m.edit { doc in
                            if let i = doc.events.firstIndex(where:{ $0.id == cue.id }) { doc.events[i].id = id }
                            for i in doc.layers.indices where doc.layers[i].event == cue.id { doc.layers[i].event = id }
                        }
                    }
                    VFXNumberField(value:Binding(get:{cue.time},set:{m.moveCue(cue.id,to:$0)}),
                                   range:m.doc.cueRange(cue.id),precision:4,unit:m.ui("с"),label:cue.id).frame(width:86)
                    Button {
                        m.edit { doc in
                            for i in doc.layers.indices where doc.layers[i].event == cue.id { doc.attach(i,to:"") }
                            doc.events.removeAll { $0.id == cue.id }
                        }
                    } label: { Image(systemName:"trash") }.help(m.ui("Удалить событие и сохранить время слоёв"))
                }.buttonStyle(.plain)
            }
            Divider()
            Text(m.ui("Тяните слой, его края или внутренний ключ.")).foregroundStyle(p.muted)
        }
    }
}

private struct EditableLabel: View {
    let value: String
    let title: String
    let apply: (String) -> Void
    @StudioState private var draft = ""
    @FocusState private var focus: Bool
    var body: some View {
        TextField(title,text:$draft).textFieldStyle(.roundedBorder).focused($focus)
            .onAppear { draft = value }.onChange(of:value) { draft = value }
            .onSubmit { focus = false }
            .onExitCommand { draft = value; focus = false }
            .onChange(of:focus) {
                if !focus {
                    let next = draft.trimmingCharacters(in:.whitespacesAndNewlines)
                    draft = value
                    if !next.isEmpty && next != value { apply(next) }
                }
            }
    }
}

private struct MotionGraph: View {
    @EnvironmentObject private var m: Composer
    @Environment(\.palette) private var p
    @ObservedObject var clock: VFXTransport
    @StudioState private var dragRange: ClosedRange<Double>?
    private var range: ClosedRange<Double> {
        if let dragRange { return dragRange }
        let values = m.current.keys.map { $0[keyPath:m.channel.path] }
        let minimum = min(0,values.min() ?? 0)
        let maximum = max(m.channel == .spin ? 90 : 1,values.max() ?? 1)
        let margin = (maximum-minimum)*0.18
        return max(m.channel.range.lowerBound,minimum-margin)...min(m.channel.range.upperBound,maximum+margin)
    }
    var body: some View {
        GeometryReader { geo in
            let w = max(1,geo.size.width-22), h = geo.size.height-22
            let r = range, channel = m.channel
            let scale = r.upperBound-r.lowerBound
            Canvas { context,size in
                func point(_ key: MotionKey) -> CGPoint {
                    CGPoint(x:11+key.t*w,y:11+h*(r.upperBound-key[keyPath:channel.path])/scale)
                }
                for i in 0...4 {
                    context.fill(Path(CGRect(x:11,y:11+h*Double(i)/4,width:w,height:0.7)),with:.color(p.border))
                }
                let t = (clock.seconds-m.start)/m.current.duration
                if (0...1).contains(t) { context.fill(Path(CGRect(x:11+t*w,y:5,width:1,height:h+12)),with:.color(.orange)) }
                var path = Path()
                path.move(to:point(m.current.keys[0]))
                for i in 1...150 { path.addLine(to:point(m.current.sample(Double(i)/150))) }
                context.stroke(path,with:.color(p.accent),lineWidth:1.8)
                for (i,key) in m.current.keys.enumerated() {
                    let center = point(key)
                    let radius: Double = i == m.index ? 5 : 3.5
                    context.fill(Path(ellipseIn:CGRect(x:center.x-radius,y:center.y-radius,width:radius*2,height:radius*2)),
                                 with:.color(i == m.index ? .orange : p.text))
                }
            }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged { d in
                let t = min(1,max(0,(d.location.x-11)/w))
                if dragRange == nil {
                    dragRange = r
                    if let k = m.current.keys.firstIndex(where:{ abs($0.t-t)*w<7 }) { m.select(m.row,k) }
                    else if m.current.keys.count < 64 { m.insert(t) }
                    else { dragRange = nil }
                    return
                }
                let time = m.keyTime(m.index,t)
                let value = min(r.upperBound,max(r.lowerBound,r.upperBound-(d.location.y-11)*scale/h))
                m.changeKey("curve") { $0.t = time; $0[keyPath:m.channel.path] = value }
            }.onEnded { _ in dragRange = nil; m.finishGesture() })
        }.help(m.ui("Нажмите, чтобы добавить ключ. Тяните точку для изменения времени и значения."))
    }
}
