import SwiftUI

// Store source dictionaries, never expanded scores. This keeps rig clips and
// simulated bodies out of the editor and undo history.
extension CombatSession {
    static let sceneKinds = ["sequence","choreograph","contact","secondary","force","environment",
                             "surface","atmosphere","stylize","audio","variant"]
    static let styles = [
        "force":["gravity","shock","vortex","pressure","rise","wind","repel"],
        "contact":["brace","lift","pull","kneel","plant","reach","strike","glance"],
        "environment":["dust","ash","stones","bubbles","plumes","sparks","flames","chains","cloth",
                       "leaves","rain","leviathan","feather","slabs","rosette","eruption","corona","spatter"],
        "surface":["scorch","lava","frost","storm","water","void","light","earth","steam"],
        "atmosphere":["air","furnace","deep","dawn","foundry","storm","frost"],
        "stylize":["speed","smear","echo","trail","rim","dissolve","stretch","fissure","impact","sunder","ward","heat","temper"],
        "audio":["cue","mix"]
    ]
    static let outcomes = ["normal","critical","absorbed","broken","resisted","lethal","last","revive","single_revive",
                           "group_revive","awakened","base","burning","ignited","feed","missed","blocked","healed","defense_down"]
    static let anchors = ["origin","cast","eyes","blade","contact","floor","center","feet","body"]
    var isScene: Bool { (doc["version"] as? Int ?? 1) >= 3 }
    var tempest: URL { example.deletingLastPathComponent().appendingPathComponent("tempest.json") }
    var beforeLabel: String { isDirected ? "1.0" : isScene ? "0.9" : "0.8" }
    var afterLabel: String { isDirected ? "1.1" : isScene ? "1.0" : (doc["version"] as? Int == 2 ? "0.9" : "0.8") }
    var playbackCut: String { speed > 1 ? "fast" : cut }
    var sockets: [String] { Self.anchors + joints.map { "bone:" + $0 } }
    var actorKey: String { String(id.dropLast(3)) }
    var actor: CombatObject? { (catalog["actors"] as? [String:CombatObject])?[actorKey] }
    var joints: [String] { actor?["bones"] as? [String] ?? ["root","hips","spine","head"] }
    var sounds: [String] { catalog["sounds"] as? [String] ?? ["hit1"] }
    var review: CombatObject {
        guard let take, let data = try? Data(contentsOf:take.appendingPathComponent("review.json")),
              let report = try? JSONSerialization.jsonObject(with:data) as? CombatObject else { return [:] }
        return report
    }
    func resetOptions() {
        rememberPosition()
        if !awakened && scenarios[scenario]?["awakened"] as? Bool == true { scenario="standard" }
        invalidate()
        previous = nil
        refreshReference()
        restoreMatchingTake()
    }
    func matching(_ info: CombatObject) -> Bool {
        info["ability"] as? String == id && info["mobile"] as? Bool == mobile &&
        info["speed"] as? Int == speed && info["awake"] as? Bool == awakened &&
        (info["scenario"] as? String ?? "standard") == scenario &&
        (info["cut"] as? String ?? "full") == playbackCut && (info["solo"] as? Bool ?? false) == solo &&
        (info["steady"] as? Bool ?? false) == steady
    }
    func eligible(for condition: String, key: String) -> [String] {
        let linked = Set(tracks.filter { $0["kind"] as? String == "variant" && $0["id"] as? String != key }
                         .flatMap { $0["include"] as? [String] ?? [] })
        let early = ["awakened","base","burning"].contains(condition)
        return tracks.compactMap { track in
            guard let name = track["id"] as? String, !linked.contains(name),
                  let kind = track["kind"] as? String, !Self.reserved.contains(kind)
            else { return nil }
            let start = (events[track["event"] as? String ?? "hit"] ?? 0) + Self.offset(track)
            return early || start + 0.000001 >= (events["hit"] ?? 0) ? name : nil
        }
    }
    func sceneTrack(_ kind:String, id:String, hit:Double, tail:Double) -> CombatObject {
        let bone = joints.contains("head") ? "head" : joints.first ?? "root"
        let lead = min(hit,0.65)
        let run = lead + min(tail,0.84)
        switch kind {
        case "sequence":
            let frames: [CombatObject] = [
                ["at":0,"from":"cast","push":0.65,"look":0.32,"orbit":15,"blur":0.25],
                ["at":lead/run,"from":"center","height":1,"orbit":-12,"look":0.36,"kick":0.12],
                ["at":1,"from":"center","height":1,"push":-0.42,"orbit":-24]]
            return ["shots":frames,"offset":-lead,"duration":run,"peak":lead/run,"sync":"hit","color":"#89B4FA"]
        case "choreograph":
            let span = min(hit,tail,0.52)
            let keys: [CombatObject] = [["at":0.28,"turn":[-3,6,0]],["at":0.5,"turn":[4,-6,2]]]
            return ["curves":[["bone":bone,"keys":keys] as CombatObject],"offset":-span,
                    "duration":2*span,"pivot":0.5,"sync":"hit","color":"#A597F4"]
        case "contact": return ["style":"brace","scope":"each","height":0,"reach":0.15,"duration":min(tail,0.44)]
        case "secondary": return ["bones":[bone],"axis":[0,0,1],"swing":4,"color":"#CF9BF3"]
        case "force": return ["style":"shock","axis":[0,1,0],"height":0,"radius":5,"color":"#63D6C7"]
        case "environment": return ["style":"dust","radius":2.8,"width":0.063,"count":18,"height":2.4]
        case "surface": return ["style":"scorch","radius":2,"depth":0.15,"persist":2.4,"color":"#E9955B"]
        case "atmosphere":
            return ["style":"dawn","from":"center","offset":-lead,"duration":run,"color":"#FFCD88","exposure":-0.25]
        case "stylize": return ["style":"speed","radius":1.5,"count":9,"duration":min(0.31,tail)]
        case "audio": return ["style":"cue","clip":sounds.contains("hit1") ? "hit1":sounds.first ?? "hit1",
                              "sync":"hit","duration":min(tail,0.12),"power":0.25,"color":"#F3A5CF"]
        default:
            let mode = eligible(for:"critical",key:id).isEmpty ? "awakened" : "critical"
            return ["id":id,"kind":"variant","condition":mode,"include":Array(eligible(for:mode,key:id).prefix(1))]
        }
    }
    func editTrack(_ body: (inout CombatObject) -> Void) {
        var list = tracks
        guard list.indices.contains(row) else { return }
        body(&list[row])
        replaceTracks(list)
    }
    func changeStyle(_ style:String) {
        editTrack { t in
            t["style"] = style
            switch t["kind"] as? String {
            case "stylize":
                if style=="temper" { t["from"]="bone:fore1"; t["to"]="cast" }
                if ["trail","echo","smear","impact"].contains(style) {
                    t["scope"]="single"
                    t.removeValue(forKey:"arrival")
                }
                if style == "impact" {
                    t["framing"]="field"
                    t["duration"]=0.033
                    t["event"]="hit"
                    t["offset"]=0
                    t.removeValue(forKey:"sync")
                } else if style == "echo" || style == "smear" || style == "trail" {
                    t["count"]=style == "echo" ? 2 : 8
                    t["width"]=0.17
                    t["from"]=style == "echo" ? "origin" : "cast"
                    t["to"]="blade"
                } else { t["count"]=style == "speed" ? 9 : 1 }
            case "audio":
                if style == "mix" {
                    t.removeValue(forKey:"clip")
                    t.removeValue(forKey:"sync")
                    t.removeValue(forKey:"arrival")
                    t["scope"]="single"
                    t["ambience"]=0.45
                    t["music"]=0.5
                    t["power"]=1
                } else { t["clip"]=sounds.first ?? "hit1" }
            case "contact":
                if style != "reach" { t.removeValue(forKey:"guardHeight") }
                if style == "reach" || style == "plant" {
                    t["scope"]="single"
                    t.removeValue(forKey:"arrival")
                    let arm = joints.contains("upper1") ? "upper1" : "arm1"
                    let chain = style == "reach" ? [arm,"fore1","hand1"] : ["thigh1","shin1","foot1"]
                    for (field,joint) in zip(["root","mid","tip"],chain) { t[field]=joint }
                    t["from"]=style == "reach" ? "cast" : "origin"
                    t["to"]=style == "reach" ? "contact" : "feet"
                } else if style == "glance" { t["tip"]="head" }
                else { t.removeValue(forKey:"tip") }
            default: break
            }
        }
    }
}


struct ScenePanel: View {
    @ObservedObject var model:CombatSession
    let ru:Bool
    private var item:CombatObject { model.selected }
    private var kind:String { item["kind"] as? String ?? "" }
    private var style:String { item["style"] as? String ?? CombatSession.styles[kind]?.first ?? "" }
    private func tr(_ a:String,_ b:String)->String { ru ? a : b }
    static let captions = [
        "temper":"Накал","spatter":"Брызги металла",
        "field":"Поле боя","portrait":"Крупный план","both":"Оба плана","corona":"Венец","heat":"Накал",
        "air":"Воздух","furnace":"Печь","deep":"Глубина","dawn":"Рассвет","foundry":"Кузница","storm":"Гроза","frost":"Лёд",
        "gravity":"Притяжение","pressure":"Сжатие","shock":"Ударная волна","vortex":"Воронка","rise":"Подъём",
        "wind":"Ветер","repel":"Отталкивание","dust":"Пыль","ash":"Пепел","bubbles":"Пузыри","plumes":"Перья",
        "stones":"Камни","sparks":"Искры","flames":"Пламя","chains":"Цепи","cloth":"Ткань","leaves":"Листья","rain":"Дождь",
        "leviathan":"Скат","feather":"Перо","slabs":"Плиты","rosette":"Витраж","eruption":"Извержение",
        "scorch":"Подпалина","lava":"Лава","water":"Вода","void":"Бездна","light":"Свет","earth":"Земля","steam":"Пар",
        "speed":"Линии скорости","smear":"Мазок","echo":"Копии движения","trail":"След","rim":"Контур","dissolve":"Проявление",
        "stretch":"Сжатие тела","fissure":"Прожилки","impact":"Кадр удара","sunder":"Раскол брони","ward":"Защита",
        "brace":"Упор","lift":"Подброс","pull":"Подтягивание","kneel":"На колено","plant":"Опора стопы",
        "reach":"Дотянуться","strike":"Касание","glance":"Взгляд","cue":"Звук","mix":"Баланс",
        "normal":"Обычный удар","critical":"Критический удар","absorbed":"Поглощение","broken":"Щит разбит",
        "resisted":"Сопротивление","lethal":"Добивание","last":"Последний противник","revive":"Воскрешение",
        "single_revive":"Один союзник ожил","group_revive":"Группа ожила","awakened":"Пробуждение","base":"Базовый вид",
        "burning":"Горение","ignited":"Поджог ударом","feed":"Поглощение огня","missed":"Нет эффекта","blocked":"Блок","healed":"Лечение","defense_down":"Штраф защиты",
        "origin":"Герой","cast":"Заклинание","body":"Корпус","feet":"Стопы","blade":"Клинок","center":"Центр группы",
        "contact":"Цель удара","eyes":"Глаза","floor":"Пол","single":"Один раз","each":"Каждая цель",
        "blend":"Мягко","veil":"Затемнение","flash":"Вспышка","wing":"Взмах крыла","smoke":"Дым"
    ]
    private func caption(_ s:String)->String { ru ? Self.captions[s] ?? s : s.replacingOccurrences(of:"_",with:" ").capitalized }
    private func number(_ key:String,_ name:String,_ value:Double) -> some View {
        let v = Binding<Double>(get:{item[key] as? Double ?? value},set:{model.update(key,$0)})
        return HStack {
            Text(name); Spacer()
            TextField("",value:v,format:.number.precision(.fractionLength(0...5))).textFieldStyle(.roundedBorder)
                .monospacedDigit().multilineTextAlignment(.trailing).frame(width:76).accessibilityLabel(name)
        }
    }
    private func integer(_ key:String,_ name:String,_ count:Int,_ maximum:Int) -> some View {
        let v=Binding<Int>(get:{item[key] as? Int ?? count},set:{ model.update(key,$0) })
        return Stepper(value:v,in:1...maximum) { HStack { Text(name); Spacer(); Text(String(v.wrappedValue)).monospacedDigit() } }
    }
    private func toggle(_ key:String,_ name:String) -> some View {
        Toggle(name,isOn:Binding(get:{item[key] as? Bool ?? false},set:{model.update(key,$0)}))
    }
    private func pick(_ key:String,_ name:String,_ values:[String],_ fallback:String) -> some View {
        let v=Binding<String>(get:{item[key] as? String ?? fallback},set:{
            if key=="style" { model.changeStyle($0) } else { model.update(key,$0) }
        })
        let options=values.contains(v.wrappedValue) ? values : values+[v.wrappedValue]
        return Picker(name,selection:v) {
            ForEach(options,id:\.self) { opt in Text(key=="clip" || ["root","mid","tip"].contains(key) ? opt:caption(opt)).tag(opt) }
        }
    }
    @ViewBuilder private var axis:some View {
        let a = item["axis"] as? [Double] ?? (kind=="secondary" ? [0,0,1] : [0,1,0])
        Text(tr("Ось X, Y, Z","Axis X, Y, Z")).foregroundStyle(.secondary)
        HStack {
            ForEach(0..<3,id:\.self) { i in
                TextField("",value:Binding(get:{a[i]},set:{ x in
                    var next = a
                    next[i]=x
                    model.update("axis",next)
                }),format:.number.precision(.fractionLength(0...4))).textFieldStyle(.roundedBorder)
                    .monospacedDigit().accessibilityLabel(["X","Y","Z"][i])
            }
        }
    }
    private func links(_ key:String,_ title:String,_ options:[String]) -> some View {
        let values = item[key] as? [String] ?? []
        let all = options+values.filter { !options.contains($0) }
        return VStack(alignment:.leading,spacing:6) {
            Menu(title+" · "+String(values.count)) {
                ForEach(all,id:\.self) { id in
                    Toggle(id,isOn:Binding(get:{values.contains(id)},set:{active in
                        var updated=values.filter{$0 != id}
                        if active { updated.append(id) }
                        if !updated.isEmpty && updated.count<=48 { model.update(key,updated) }
                    })).disabled((values.count==1 && values.contains(id)) || (values.count>=48 && !values.contains(id)))
                }
            }
            Text(values.joined(separator:", ")).font(.caption.monospaced()).foregroundStyle(.secondary)
                .fixedSize(horizontal:false,vertical:true)
        }
    }
    @ViewBuilder private var common:some View {
        if let options=CombatSession.styles[kind] {
            pick("style",tr("Вид","Style"),options,style)
        }
        if ["environment","atmosphere","stylize"].contains(kind) && style != "impact" {
            pick("framing",tr("Где показывать","Show in"),["field","portrait","both"],kind=="atmosphere" ? "both" : "field")
        }
        if !["choreograph","secondary","sequence","variant"].contains(kind) && style != "mix" {
            let from = kind=="surface" || kind=="force" ? "floor" :
                kind=="environment" || kind=="atmosphere" ? "center" : "cast"
            pick("from",tr("Начало","From"),model.sockets,from)
        }
        if kind=="contact" || style=="smear" || style=="trail" || style=="temper" {
            pick("to",tr("Цель","To"),model.sockets,"body")
        }
        if ["contact","environment","surface","audio","stylize"].contains(kind)
            && !["echo","smear","trail","mix","reach","plant","impact"].contains(style) {
            pick("scope",tr("Охват","Scope"),["single","each"],"single")
            if item["scope"] as? String == "each" {
                number("stagger",tr("Шаг, с","Stagger, s"),0)
                toggle("arrival",tr("С приходом волны","On wave arrival"))
            }
        }
        if kind != "variant" { number("power",tr("Сила","Power"),1) }
        if ["force","atmosphere","contact","environment","stylize"].contains(kind) {
            number("height",tr("Высота, м","Height, m"),["force","contact"].contains(kind) ? 0 : kind=="environment" ? 1.7 : 0.65)
        }
        if ["environment","force","surface","stylize"].contains(kind) {
            number("radius",tr("Радиус, м","Radius, m"),kind=="force" ? 5 : kind=="environment" ? 3 : kind=="surface" ? 2.2 : 1.4)
        }
    }

    @ViewBuilder private var action:some View {
        switch kind {
        case "force":
            axis
            number("speed",tr("Скорость, м/с","Speed, m/s"),9)
            number("decay",tr("Затухание","Falloff"),1.5)
            if style=="shock" { number("width",tr("Ширина фронта","Front width"),0.08) }
        case "contact":
            if ["plant","reach"].contains(style) {
                pick("root",tr("Основание","Root"),model.joints,"")
                pick("mid",tr("Сустав","Joint"),model.joints,"")
            }
            if ["plant","reach","glance","strike"].contains(style) {
                pick("tip",tr("Конец","Tip"),model.joints,"")
            }
            if style=="reach" { number("guardHeight",tr("Высота удара, м","Guard height, m"),0) }
            if style != "strike" { number("reach",tr("Смещение, м","Travel, m"),0.25) }
        case "secondary":
            links("bones",tr("Кости","Joints"),model.joints)
            axis
            number("lag",tr("Задержка, с","Lag, s"),0.05)
            number("frequency",tr("Частота, Гц","Rate, Hz"),2.2)
            number("swing",tr("Размах, °","Swing, °"),8)
            number("damping",tr("Затухание","Damping"),4)
        case "surface":
            number("depth",tr("Глубина, м","Depth, m"),0.12)
            number("persist",tr("Затухание, с","Fade, s"),1.4)
        case "environment","stylize":
            if style=="echo" || style=="smear" || style=="trail" {
                number("width",tr("Длина следа, с","History, s"),0.08)
                integer("count",tr("Образцы","Samples"),style=="echo" ? 2:8,style=="echo" ? 4 : style=="smear" ? 9:23)
            } else if kind=="environment" || style=="speed" {
                if !["leviathan","feather","slabs"].contains(style) {
                    integer("count",tr("Количество","Count"),kind=="environment" ? 18:9,32)
                }
                number("width",tr("Ширина, м","Width, m"),kind=="environment" ? 0.06 : 0.08)
                number("turns",tr("Вращение","Spin"),1)
                number("seed",tr("Зерно генератора","Seed"),7)
            }
        case "atmosphere":
            number("exposure",tr("Экспозиция","Exposure"),0)
            number("saturation",tr("Насыщенность","Saturation"),1)
            number("fog",tr("Дымка","Mist"),0.2)
            number("shafts",tr("Лучи","Light rays"),0.2)
            number("glow",tr("Свечение","Glow"),0.2)
            number("shadow",tr("Тени","Shadows"),0.25)
            number("tint",tr("Тонировка","Tint"),0.15)
        case "audio": audioFields
        case "variant":
            let mode = item["condition"] as? String ?? "critical"
            pick("condition",tr("Условие","Condition"),CombatSession.outcomes,"critical")
            toggle("invert",tr("Обратное условие","Invert"))
            if !["base","awakened"].contains(mode) {
                integer("minimum",tr("Минимум","Minimum"),1,32)
            }
            links("include",tr("Дорожки","Tracks"),model.eligible(for:mode,key:item["id"] as? String ?? ""))
        case "sequence","choreograph":
            SceneKeys(model:model,ru:ru).id(item["id"] as? String ?? kind)
        default: EmptyView()
        }
    }
    @ViewBuilder private var audioFields:some View {
        if style == "mix" {
            number("ambience",tr("Окружение","Ambience"),1)
            number("effects",tr("Эффекты","Effects"),1)
            number("voice",tr("Голос","Voice"),1)
            number("music",tr("Музыка","Music"),1)
        } else {
            pick("clip",tr("Запись","Clip"),model.sounds,"")
            number("pitch",tr("Высота тона","Pitch"),1)
            number("spatial",tr("По положению","Position mix"),0.65)
            number("pan",tr("Панорама","Pan"),0)
            number("cutoff",tr("Срез, Гц","Cutoff, Hz"),22000)
            number("bass",tr("Низкие частоты","Bass"),0)
            number("reverb",tr("Реверберация","Reverb"),0)
        }
    }
    var body: some View {
        Divider()
        common
        action
        if ["environment","atmosphere","surface","stylize"].contains(kind) {
            ColorPicker(tr("Цвет","Color"),selection:Binding(
                get:{Color(nsColor:NSColor(hex:item["color"] as? String ?? "#FFE6A5"))},
                set:{model.update("color",NSColor($0).hexString)}),supportsOpacity:false)
        }
    }
}

struct SceneKeys: View {
    @ObservedObject var model:CombatSession
    let ru:Bool
    private final class Position:ObservableObject {
        @Published var key=0
        @Published var curve=0
    }
    @StateObject private var position=Position()
    private var keyIndex:Int { get { position.key } nonmutating set { position.key=newValue } }
    private var curveIndex:Int { get { position.curve } nonmutating set { position.curve=newValue } }
    private func tr(_ a:String,_ b:String)->String { ru ? a:b }
    private var moving:Bool { ["choreograph","action"].contains(model.selected["kind"] as? String ?? "") }
    private var curves:[CombatObject] { model.selected["curves"] as? [CombatObject] ?? [] }
    private var curve:Int { min(curveIndex,max(curves.count-1,0)) }
    private var keys:[CombatObject] {
        if moving { return curves.indices.contains(curve) ? curves[curve]["keys"] as? [CombatObject] ?? [] : [] }
        return model.selected["shots"] as? [CombatObject] ?? []
    }
    private var index:Int { min(keyIndex,max(keys.count-1,0)) }
    private var key:CombatObject { keys.indices.contains(index) ? keys[index] : [:] }
    private var extraJoints:[String] {
        let used = Set(curves.compactMap{$0["bone"] as? String})
        return model.joints.filter{ !used.contains($0) }
    }
    private func write(_ array:[CombatObject]) {
        if moving {
            var list=curves
            guard list.indices.contains(curve) else { return }
            list[curve]["keys"]=array
            model.update("curves",list)
        } else { model.update("shots",array) }
    }
    private func set(_ field:String,_ value:Any) {
        var list=keys
        guard list.indices.contains(index) else { return }
        list[index][field]=value
        if field=="at", let t=value as? Double {
            list.sort{ ($0["at"] as? Double ?? 0)<($1["at"] as? Double ?? 0) }
            keyIndex=list.firstIndex{($0["at"] as? Double)==t} ?? 0
        }
        write(list)
    }
    private func add() {
        var list=keys
        guard !list.isEmpty else { return }
        var pick=0, gap=0.0, time=0.0
        for n in (moving ? 0:1)...list.count {
            let from=n>0 ? (list[n-1]["at"] as? Double ?? 0) : 0
            let to=n<list.count ? (list[n]["at"] as? Double ?? 1) : 1
            if to-from>gap { gap=to-from; pick=n; time=(to+from)*0.5 }
        }
        var new=list[max(0,pick-1)]
        new["at"]=(time*1e6).rounded()/1e6
        new.removeValue(forKey:"cut")
        new.removeValue(forKey:"transition")
        list.insert(new,at:pick)
        write(list)
        keyIndex=pick
    }
    private func number(_ field:String,_ name:String) -> some View {
        let v=Binding<Double>(get:{key[field] as? Double ?? 0},set:{set(field,$0)})
        return HStack {
            Text(name); Spacer()
            TextField("",value:v,format:.number.precision(.fractionLength(0...5))).frame(width:82)
                .textFieldStyle(.roundedBorder).monospacedDigit().multilineTextAlignment(.trailing).accessibilityLabel(name)
        }
    }
    private func triple(_ field:String,_ name:String) -> some View {
        let a = key[field] as? [Double] ?? [0,0,0]
        return VStack(alignment:.leading,spacing:4) {
            Text(name).foregroundStyle(.secondary)
            HStack {
                ForEach(0..<3,id:\.self) { i in
                    TextField("",value:Binding(get:{a[i]},set:{ x in
                        var next=a; next[i]=x; set(field,next)
                    }),format:.number.precision(.fractionLength(0...5)))
                        .textFieldStyle(.roundedBorder).monospacedDigit().accessibilityLabel(["X","Y","Z"][i])
                }
            }
        }
    }
    private var curvePicker: some View {
        HStack {
            Picker(tr("Кость","Joint"),selection:Binding(get:{curve},set:{curveIndex=$0; keyIndex=0})) {
                ForEach(curves.indices,id:\.self) { i in Text(curves[i]["bone"] as? String ?? "").tag(i) }
            }
            Menu {
                ForEach(extraJoints,id:\.self) { joint in
                    Button(joint) {
                        let entry:CombatObject=["bone":joint,"keys":[["at":0.5,"turn":[0,0,0]] as CombatObject]]
                        curveIndex=curves.count
                        keyIndex=0
                        model.update("curves",curves+[entry])
                    }
                }
            } label:{Image(systemName:"plus")}.fixedSize().disabled(curves.count>=32 || extraJoints.isEmpty)
            Button {
                var list=curves; list.remove(at:curve)
                model.update("curves",list)
                keyIndex=0
                curveIndex=max(0,curveIndex-1)
            } label:{Image(systemName:"minus")}.disabled(curves.count<2).help(tr("Удалить кость","Remove joint"))
        }
    }
    @ViewBuilder private var lens:some View {
        let from = key["from"] as? String ?? model.selected["from"] as? String ?? "cast"
        let list = model.sockets.contains(from) ? model.sockets : model.sockets+[from]
        Picker(tr("Фокус","Anchor"),selection:Binding(get:{from},set:{set("from",$0)})) {
            ForEach(list,id:\.self) { name in Text(ru ? ScenePanel.captions[name] ?? name:name).tag(name) }
        }
        if index>0 {
            let hard=key["cut"] as? Bool ?? false
            Toggle(tr("Смена плана","Cut"),isOn:Binding(get:{hard},set:{set("cut",$0)}))
            if hard {
                Picker(tr("Переход","Transition"),selection:Binding(get:{key["transition"] as? String ?? "blend"},set:{set("transition",$0)})) {
                    ForEach(["blend","wing","veil","flash","smoke"],id:\.self) { opt in Text(ru ? ScenePanel.captions[opt] ?? opt:opt).tag(opt) }
                }
            }
        }
        number("height",tr("Высота, м","Height, m"))
        number("orbit",tr("Облёт, °","Orbit, °"))
        number("pitch",tr("Наклон, °","Pitch, °"))
        number("bank",tr("Крен, °","Bank, °"))
        number("push",tr("Наезд, м","Push, m"))
        number("zoom",tr("Сужение угла, °","FOV reduction, °"))
        number("look",tr("Наведение","Aim"))
        number("kick",tr("Отдача, м","Recoil, m"))
        number("focus",tr("Дистанция, м","Distance, m")).help(tr("Ноль для автофокуса","Zero for autofocus"))
        number("blur",tr("Размытие","Blur"))
    }
    var body: some View {
        Divider()
        if moving { curvePicker }
        HStack {
            Picker(tr("Ключ","Key"),selection:Binding(get:{index},set:{keyIndex=$0})) {
                ForEach(keys.indices,id:\.self) { i in
                    let stamp = String(format:"%.1f%%",100*(keys[i]["at"] as? Double ?? 0))
                    Text(String(i+1) + "  ·  " + stamp).tag(i)
                }
            }
            Button(action:add) { Image(systemName:"plus") }.disabled(keys.count >= (moving ? 24:12))
                .help(tr("Добавить ключ","Add key"))
            Button {
                var list=keys; list.remove(at:index)
                write(list); keyIndex=max(0,keyIndex-1)
            } label:{Image(systemName:"minus")}.disabled(keys.count<2 || !moving && index==0)
                .help(tr("Удалить ключ","Remove key"))
        }
        number("at",tr("Время, доля","Time fraction")).disabled(!moving && index==0)
        if moving {
            triple("turn",tr("Поворот X, Y, Z в градусах","Rotation X, Y, Z in degrees"))
            triple("move",tr("Сдвиг X, Y, Z в метрах","Offset X, Y, Z in metres"))
        } else { lens }
    }
}
