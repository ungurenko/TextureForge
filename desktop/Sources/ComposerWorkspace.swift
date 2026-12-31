import SwiftUI

struct ComposerWorkspace: View {
    @Environment(\.openWindow) private var openWindow
    @EnvironmentObject private var model: Composer
    @EnvironmentObject private var editor: Editor
    @Environment(\.palette) private var p
    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(spacing: 0) {
                GeometryReader { area in
                    VStack(spacing: 0) {
                        ComposerStage(clock:model.clock)
                        ComposerTimeline(clock:model.clock).frame(height:min(305,max(230,area.size.height*0.41)))
                    }
                }
                Divider()
                ComposerInspector().frame(width:330).background(p.panel)
            }
            Divider()
            footer
        }
        .foregroundStyle(p.text).tint(p.accent)
        .onDisappear { model.clock.pause(); model.persist() }
        .alert("VFX Composer",isPresented:Binding(get:{model.error != nil},set:{ if !$0 { model.error = nil } })) {
            Button(model.ui("Закрыть")) { model.error = nil }
        } message: { Text(model.error ?? "") }
    }
    private var header: some View {
        HStack(spacing: 12) {
            Button(action: editor.enterVFX) { Label("VFX Studio",systemImage:"chevron.left") }
                .buttonStyle(.plain).foregroundStyle(p.accent)
            Divider().frame(height:24)
            ForgeMark().frame(width:26,height:31)
            VStack(alignment:.leading,spacing:2) {
                Text("VFX COMPOSER").font(.system(size:10,weight:.bold)).tracking(1.7).foregroundStyle(p.accent)
                Text(model.doc.name + (model.dirty ? "  •" : "")).lineLimit(1).font(.system(size:14,weight:.semibold))
            }
            Spacer(minLength:0)
            HStack(spacing:0) {
                IconButton(icon:"arrow.uturn.backward",title:model.ui("Отменить ⌘Z")) { model.undo() }
                    .disabled(model.past.isEmpty).opacity(model.past.isEmpty ? 0.4 : 1)
                IconButton(icon:"arrow.uturn.forward",title:model.ui("Повторить ⇧⌘Z")) { model.undo(true) }
                    .disabled(model.future.isEmpty).opacity(model.future.isEmpty ? 0.4 : 1)
            }
            Menu {
                ForEach(model.examples) { item in Button(item.name) { model.replace(item) } }
            } label: { Label(model.ui("Примеры"),systemImage:"square.stack.3d.up") }
                .menuStyle(.borderlessButton).fixedSize()
            Menu {
                Button("Combat Studio") { openWindow(id:"combat") }
                Button(model.ui("Новая композиция")) { model.replace(Composition()) }
                Button(model.ui("Открыть…"),action:editor.open)
                Button(model.ui("Сохранить как…")) { model.save(as:true) }
                Button(model.ui("Сохранить комплект Unity…")) {
                    editor.effects?.chooseKit()
                    if let issue = editor.effects?.error { model.error = issue; editor.effects?.error = nil }
                    else if let url = editor.effects?.latestExport { model.latest = url }
                }
                Divider()
                Button(model.ui("К материалам")) { editor.leaveEffects() }
            } label: { Label(model.ui("Файл"),systemImage:"folder") }
                .menuStyle(.borderlessButton).fixedSize()
            Button { model.save() } label: { Label(model.ui("Сохранить"),systemImage:"square.and.arrow.down") }
                .buttonStyle(ForgeButton(primary:false))
            Button(action:model.export) { Label(model.ui("Экспорт для Unity"),systemImage:"square.and.arrow.up")
                .foregroundStyle(p.dark ? Color(nsColor:NSColor(hex:"#092D2A")) : .white) }
                .buttonStyle(ForgeButton(primary:true)).disabled(model.ticket != nil)
        }.padding(.leading,84).padding(.trailing,15).frame(height:58).background(p.panel)
    }
    private var footer: some View {
        HStack(spacing:10) {
            Circle().fill(model.ticket == nil ? p.accent : .orange).frame(width:7,height:7)
            if let job = model.ticket {
                Text(model.ui("Экспорт для Unity…"))
                Button(model.ui("Отмена")) { job.cancel() }.buttonStyle(.plain).foregroundStyle(p.accent)
            } else {
                Text(model.dirty ? model.ui("Есть изменения") : model.file?.lastPathComponent ?? model.ui("Готово"))
                    .lineLimit(1).truncationMode(.middle)
            }
            if let folder = model.latest {
                Button { NSWorkspace.shared.activateFileViewerSelecting([folder]) } label: {
                    Label(folder.lastPathComponent,systemImage:"folder").lineLimit(1)
                }.buttonStyle(.plain).foregroundStyle(p.accent)
            }
            Spacer()
            Text(model.ui("Эскиз движения · Итоговый вид в Unity")).lineLimit(1)
            Divider().frame(height:14)
            Picker(model.ui("Качество"),selection:$model.quality) {
                ForEach(VFXQuality.allCases,id:\.self) { Text(model.ui($0.title)).tag($0) }
            }.controlSize(.small).fixedSize()
            Divider().frame(height:14)
            Menu { LanguagePicker() } label: {
                Label(editor.language.resolved == .ru ? "Русский" : "English",systemImage:"globe")
            }.menuStyle(.borderlessButton).fixedSize()
            Button { editor.dark.toggle() } label: { Image(systemName:editor.dark ? "sun.max" : "moon") }
                .buttonStyle(.plain).help(model.ui("Сменить тему"))
        }.font(.system(size:11,weight:.medium)).foregroundStyle(p.muted)
            .padding(.horizontal,15).frame(height:29).background(p.panel)
    }
}

private struct ComposerTimeline: View {
    @EnvironmentObject private var m: Composer
    @Environment(\.palette) private var p
    @ObservedObject var clock: VFXTransport
    private let gutter = 164.0
    @StudioState private var marker: Cue?
    @StudioState private var scrubbing = false
    private var duration: Double { m.doc.duration }

    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:7) {
                Menu {
                    ForEach(TrackShape.allCases,id:\.self) { shape in Button(m.ui(shape.title)) { m.add(shape) } }
                } label: { Label(m.ui("Слой"),systemImage:"plus") }
                .menuStyle(.borderlessButton).fixedSize().disabled(m.doc.layers.count >= 32)
                Button { m.showScene = true } label: { Label(m.ui("События"),systemImage:"flag") }
                    .buttonStyle(.plain).foregroundStyle(m.showScene ? p.accent : p.text)
                Spacer(minLength:0)
                Button { m.seek(0) } label: { Image(systemName:"backward.end.fill") }.help(m.ui("В начало"))
                Button { m.seek(clock.seconds-1/60) } label: { Image(systemName:"backward.frame.fill") }.help(m.ui("Предыдущий кадр"))
                Button(action:clock.toggle) {
                    Image(systemName:clock.playing ? "pause.fill" : "play.fill").frame(width:30,height:28)
                        .background(p.selected,in:RoundedRectangle(cornerRadius:7)).foregroundStyle(p.accent)
                }.keyboardShortcut(.space,modifiers:[]).help(m.ui("Воспроизведение"))
                Button { m.seek(clock.seconds+1/60) } label: { Image(systemName:"forward.frame.fill") }.help(m.ui("Следующий кадр"))
                Button { clock.looping.toggle() } label: { Image(systemName:"repeat").foregroundStyle(clock.looping ? p.accent : p.muted) }
                    .help(m.ui("Повтор"))
                Picker(m.ui("Скорость"),selection:$clock.rate) {
                    ForEach([0.25,0.5,1.0,2.0],id:\.self) { Text(String(format:"%g×",$0)).tag($0) }
                }.labelsHidden().frame(width:70)
                Spacer(minLength:0)
                Text(String(format:"%.3f / %.2f ",clock.seconds,duration)+m.ui("с"))
                    .font(.system(size:12,weight:.medium,design:.monospaced)).foregroundStyle(p.accent)
                Button { m.insert((clock.seconds-m.start)/m.current.duration) } label: {
                    Label(m.ui("Ключ"),systemImage:"diamond.inset.filled")
                }.disabled(m.current.keys.count == 64).help(m.ui("Добавить ключ в текущем кадре"))
            }.padding(.horizontal,14).buttonStyle(.plain).font(.system(size:12,weight:.medium)).frame(height:42).background(p.panel)
            Divider()
            GeometryReader { area in
                let width = max(1,area.size.width-gutter-16)
                VStack(spacing:0) {
                    HStack(spacing:0) {
                        Text(m.ui("Слои") + "   " + String(m.doc.layers.count))
                            .font(.system(size:12,weight:.semibold)).padding(.leading,14)
                            .frame(width:gutter,alignment:.leading)
                        ruler(width)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                    ScrollViewReader { reader in
                        ScrollView {
                            VStack(spacing:1) {
                                ForEach(m.doc.layers) { layer in
                                    TrackRow(layer:layer,width:width,gutter:gutter).id(layer.id)
                                }
                            }.padding(.bottom,5)
                        }.onChange(of:m.current.id) { reader.scrollTo(m.current.id) }
                    }
                }
                Rectangle().fill(p.accent).frame(width:1.5,height:area.size.height)
                    .offset(x:gutter+clock.seconds/duration*width).allowsHitTesting(false)
            }
        }
    }

    private func ruler(_ w: Double) -> some View {
        Canvas { context,size in
            let divisions = 10
            for i in 0...divisions {
                let t = Double(i)/Double(divisions)
                let x = w*t
                context.fill(Path(CGRect(x:x,y:18,width:1,height:6)),with:.color(p.muted))
                context.draw(Text(String(format:"%.2f",duration*t)).font(.system(size:10,design:.monospaced)).foregroundColor(p.muted),
                             at:CGPoint(x:x,y:10),anchor:i == 0 ? .leading : i == divisions ? .trailing : .center)
            }
            var last: Double = -100
            for cue in m.doc.events.sorted(by: { $0.time < $1.time }) {
                let x = w*cue.time/duration
                context.fill(Path(CGRect(x:x-1,y:25,width:2,height:16)),with:.color(.orange))
                let name = String(cue.id.prefix(12))
                let length = Double(name.count)*7 + 7
                if x > last && x+length < w {
                    context.draw(Text(name).font(.system(size:10,weight:.medium)).foregroundColor(.orange),
                                 at:CGPoint(x:x+5,y:32),anchor:.leading)
                    last = x+length
                }
            }
        }.frame(width:w,height:43).contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance:0).onChanged { drag in
            if !scrubbing && marker == nil {
                marker = drag.startLocation.y > 21 ? m.doc.events.first { abs($0.time/duration*w-drag.startLocation.x)<9 } : nil
                scrubbing = marker == nil
            }
            if let marker {
                m.showScene = true
                m.moveCue(marker.id,to:marker.time+drag.translation.width/w*duration)
            } else { m.seek(drag.location.x/w*duration) }
        }.onEnded { _ in marker = nil; scrubbing = false; m.finishGesture() })
        .help(m.ui("Перетащите оранжевую отметку, чтобы сдвинуть событие вместе со слоями."))
    }
}

private struct TrackRow: View {
    @EnvironmentObject private var m: Composer
    @Environment(\.palette) private var p
    let layer: EffectTrack
    let width: CGFloat, gutter: CGFloat
    @StudioState private var dragOrigin: EffectTrack?
    @StudioState private var mode = 0
    private var selected: Bool { m.current.id == layer.id }
    private var row: Int { m.doc.layers.firstIndex(where:{ $0.id == layer.id }) ?? 0 }
    private var tint: Color { Color(nsColor:NSColor(hex:layer.color)) }

    var body: some View {
        HStack(spacing:0) {
            HStack(spacing:8) {
                Button {
                    let i = row
                    m.edit { $0.layers[i].enabled.toggle() }
                } label: { Image(systemName:layer.enabled ? "eye" : "eye.slash").frame(width:18) }
                    .buttonStyle(.plain).foregroundStyle(p.muted).help(m.ui("Видимость слоя"))
                RoundedRectangle(cornerRadius:2).fill(tint).frame(width:4,height:17)
                Text(layer.name).lineLimit(1).truncationMode(.middle)
                    .font(.system(size:12,weight:selected ? .semibold : .regular))
                    .foregroundStyle(selected ? p.accent : p.text)
                    .frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                    .onTapGesture { m.select(row); m.seek(m.start + layer.duration*0.5) }
                    .help(layer.name)
                    .gesture(DragGesture(minimumDistance:6).onEnded { d in
                        let destination = min(m.doc.layers.count-1,max(0,row+Int((d.translation.height/30).rounded())))
                        m.moveLayer(row,by:destination-row)
                    })
                    .contextMenu {
                        Button(m.ui("Поднять слой")) { m.moveLayer(row,by:-1) }.disabled(row == 0)
                        Button(m.ui("Опустить слой")) { m.moveLayer(row,by:1) }.disabled(row == m.doc.layers.count-1)
                        Button(m.ui("Дублировать слой")) { m.select(row); m.add() }.disabled(m.doc.layers.count>=32)
                    }
            }.padding(.leading,13).padding(.trailing,9).frame(width:gutter)
            Canvas { context,size in
                for i in 0...10 {
                    context.fill(Path(CGRect(x:width*Double(i)/10,y:0,width:1,height:size.height)),with:.color(p.border))
                }
                for cue in m.doc.events {
                    context.fill(Path(CGRect(x:width*cue.time/m.doc.duration,y:0,width:1,height:size.height)),with:.color(.orange.opacity(0.35)))
                }
                let x = width*m.doc.start(layer)/m.doc.duration, length = width*layer.duration/m.doc.duration
                let bar = Path(roundedRect:CGRect(x:x,y:3,width:max(length,2),height:23),cornerRadius:5)
                context.fill(bar,with:.color(tint.opacity(selected ? 0.4 : 0.22)))
                context.stroke(bar,with:.color(selected ? p.accent : tint.opacity(0.6)),lineWidth:selected ? 1.6 : 1)
                for (i,key) in layer.keys.enumerated() {
                    let cx = x+key.t*length
                    let active = selected && i == m.index
                    let r: Double = active ? 5 : 3.5
                    let diamond = Path { path in
                        path.move(to:CGPoint(x:cx-r,y:14.5)); path.addLine(to:CGPoint(x:cx,y:14.5-r))
                        path.addLine(to:CGPoint(x:cx+r,y:14.5)); path.addLine(to:CGPoint(x:cx,y:14.5+r)); path.closeSubpath()
                    }
                    context.fill(diamond,with:.color(active ? .orange : p.text))
                    context.stroke(diamond,with:.color(p.bg),lineWidth:0.6)
                }
            }.frame(width:width,height:29).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance:0).onChanged(drag).onEnded { _ in dragOrigin = nil; m.finishGesture() })
                .help(m.ui("Тяните слой, его края или внутренний ключ."))
            Spacer(minLength:0)
        }.background(selected ? p.selected : p.panel).opacity(layer.enabled ? 1 : 0.5)
    }

    private func drag(_ drag: DragGesture.Value) {
        let factor = m.doc.duration/width
        if dragOrigin == nil {
            m.select(row)
            dragOrigin = layer
            let offset = drag.startLocation.x*factor-m.start
            if let k = layer.keys.indices.min(by:{abs(layer.keys[$0].t*layer.duration-offset)<abs(layer.keys[$1].t*layer.duration-offset)}),
               abs(layer.keys[k].t*layer.duration-offset) < factor*6 {
                mode = k == 0 ? -1 : k == layer.keys.count-1 ? -2 : k
                m.select(row,k)
            } else { mode = offset > 0 && offset < layer.duration ? 0 : -3 }
        }
        guard let origin = dragOrigin else { return }
        let delta = drag.translation.width*factor
        let start = m.doc.start(origin)
        let end = start+origin.duration
        if mode == -3 { m.seek(drag.location.x*factor) }
        else if mode > 0 {
            let time = m.keyTime(mode,origin.keys[mode].t+delta/origin.duration)
            m.changeKey("slide") { $0.t = time }
        } else {
            let a = mode == -2 ? start : max(0,min(mode == -1 ? end-0.05 : m.doc.duration-origin.duration,start+delta))
            let b = mode == -1 ? end : mode == -2 ? min(m.doc.duration,max(start+0.05,end+delta)) : a+origin.duration
            if abs(delta)>0 || m.current != origin {
                m.track("range") {
                    $0.start = a-m.doc.cue(origin.event)
                    $0.duration = mode == 0 ? origin.duration : max(0.05,b-a)
                }
            }
            m.seek(mode == -1 ? a : mode == -2 ? b : drag.location.x*factor)
        }
    }
}
