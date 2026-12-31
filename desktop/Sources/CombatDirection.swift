import SwiftUI

extension CombatSession {
    static let directionKinds = ["director","action","time","layers","world","actor"]
    static let channels = ["caster","weapon","target","camera","debris","particles","world","actor"]
    static let bases = ["actor","strike","arena","camera"]
    static let stageLayers = ["composer","arena_fx","arena_lights","extras","scenery"]
    static let reserved = ["shot","sequence","director","layers","time","variant","force","tempo"]
    var isDirected:Bool { (doc["version"] as? Int ?? 1) >= 4 }
    var directionExample:URL { example.deletingLastPathComponent().appendingPathComponent("director.json") }
    var extraTakes:[URL] {
        guard let folder=project?.appendingPathComponent("ArtSource/VFX/CombatAlternatives/"+id),
              let items=try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)
        else { return [] }
        return items.filter { $0.pathExtension=="json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
    var directionName:String {
        guard isDirected,let url=sourceURL else { return "" }
        // An archived <id>/recipe.json is a complete score. Only use the
        // alternative layout when the selected file is an actual alternate.
        return extraTakes.first { $0.standardizedFileURL==url.standardizedFileURL }?
            .deletingPathExtension().lastPathComponent ?? ""
    }
    var primaryURL:URL? { gallery.first{ $0.deletingPathExtension().lastPathComponent==id } }
    var compositionLayers:[String] {
        guard let project, let map=try? Data(contentsOf:project.appendingPathComponent("Tools/ForgeProject/combat-compositions.json")),
              let keys=try? JSONSerialization.jsonObject(with:map) as? [String:String], let key=keys[id],
              let data=try? Data(contentsOf:project.appendingPathComponent("ArtSource/VFX/Composer/"+key+".json")),
              let source=try? JSONSerialization.jsonObject(with:data) as? CombatObject,
              let rows=source["layers"] as? [CombatObject] else { return [] }
        return rows.filter { $0["enabled"] as? Bool == true }.compactMap { $0["id"] as? String }.map { "layer:"+$0 }
    }
    var muteOptions:[String] {
        Self.stageLayers + compositionLayers + tracks.compactMap { row -> String? in
            guard let kind=row["kind"] as? String, !Self.reserved.contains(kind),let name=row["id"] as? String else { return nil }
            return "track:"+name
        }
    }
    func clockOptions(_ track:CombatObject) -> [String] {
        func start(_ item:CombatObject) -> Double {
            (events[item["event"] as? String ?? "hit"] ?? 0) + Self.offset(item)
        }
        let mode = track["playback"] as? String ?? "all"
        let begin = start(track), end = begin+Self.duration(track)
        var used=Set<String>()
        for item in tracks where item["kind"] as? String == "time" && item["id"] as? String != track["id"] as? String {
            let other = item["playback"] as? String ?? "all"
            if mode != "all" && other != "all" && mode != other { continue }
            let at=start(item)
            if at + Self.duration(item) > begin+1e-6 && at < end-1e-6 {
                used.insert(item["channel"] as? String ?? "caster")
            }
        }
        return Self.channels.filter { !used.contains($0) }
    }
    var availableClocks:[String] {
        let lead = min(events["hit"] ?? 0,0.75)
        return clockOptions(["offset":-lead,"duration":lead])
    }
    func timeModes(_ track:CombatObject) -> [String] {
        ["all","full","fast"].filter { mode in
            var candidate=track
            candidate["playback"]=mode
            return clockOptions(candidate).contains(track["channel"] as? String ?? "caster")
        }
    }
    func directionTrack(_ kind:String,hit:Double,tail:Double) -> CombatObject {
        let lead=min(hit,0.75), span=lead+min(tail,0.67)
        let path:[CombatObject]=[["at":0],["at":0.4,"turn":[-6,9,3]],["at":1]]
        switch kind {
        case "director":
            let frames:[CombatObject]=[
                ["at":0,"aim":"eyes","eye":[0.5,0.1,2.1],"fov":34,"weight":0],
                ["at":0.45*lead/span,"aim":"eyes","eye":[0.2,0.06,1.55],"fov":32,"focus":"caster"],
                ["at":lead/span,"aim":"contact","eye":[5.1,0.44,0.1],"basis":"strike","cut":true,"focus":"pair","fit":1],
                ["at":1,"aim":"contact","eye":[6.7,1.2,0.4],"basis":"strike","weight":0]]
            return ["plans":frames,"offset":-lead,"duration":span,"color":"#74CFFC","playback":"full"]
        case "time":
            let rows:[CombatObject]=[["at":0,"value":0],["at":0.56,"value":0.37],["at":1,"value":1]]
            return ["remap":rows,"channel":availableClocks.first ?? "caster","offset":-lead,"duration":lead,"color":"#70DAC5"]
        case "action":
            return ["performer":"caster","blocking":path,"offset":-lead,"duration":span,"color":"#C2A0FF"]
        case "layers":
            return ["hide":["composer"],"offset":-lead,"duration":span,"color":"#A7A4BD"]
        case "world":
            return ["style":"forge","from":"origin","span":14,"blendIn":0.15,"blendOut":0.2,"offset":-lead,
                    "duration":span,"playback":"full","color":"#FF650C"]
        default:
            let echo:[CombatObject]=[["at":0,"move":[0,-0.4,-2],"scale":1.8],["at":1,"move":[0,0,-1.7],"scale":1.55]]
            return ["style":"spirit","from":"origin","performer":"caster","blocking":echo,
                    "power":0.6,"offset":-lead,"duration":span,"color":"#FF965A"]
        }
    }
}

struct DirectionPanel: View {
    @ObservedObject var model:CombatSession
    let ru:Bool
    private final class Position:ObservableObject {
        @Published var index=0
        @Published var filter=""
    }
    @StateObject private var position=Position()
    private var keyIndex:Int { get { position.index } nonmutating set { position.index=newValue } }
    private var item:CombatObject { model.selected }
    private var kind:String { item["kind"] as? String ?? "" }
    private var field:String { kind=="director" ? "plans" : kind=="time" ? "remap" : "blocking" }
    private var rows:[CombatObject] { item[field] as? [CombatObject] ?? [] }
    private var index:Int { min(keyIndex,max(0,rows.count-1)) }
    private var key:CombatObject { rows.indices.contains(index) ? rows[index]:[:] }
    private func tr(_ a:String,_ b:String)->String { ru ? a:b }
    private var person:String { item["performer"] as? String ?? "caster" }
    private var currentAt:Double { key["at"] as? Double ?? 0 }
    private var hitAt:Double {
        let ev=model.events[item["event"] as? String ?? "hit"] ?? 0
        return ((model.events["hit"] ?? 0)-ev-CombatSession.offset(item))/CombatSession.duration(item)
    }
    private var pinned:Bool { kind=="time" && (index==0 || index==rows.count-1 || abs(currentAt-hitAt)<0.00001) }
    private func label(_ value:String)->String {
        if value.isEmpty { return tr("По умолчанию","Default") }
        guard ru else { return value.replacingOccurrences(of:"_",with:" ").capitalized }
        return Self.names[value] ?? ScenePanel.captions[value] ?? value
    }
    static let names=[
        "actor":"Модель","strike":"Удар","arena":"Арена","camera":"Камера","caster":"Герой","weapon":"Оружие","target":"Цель",
        "world":"Мир","particles":"Частицы","debris":"Обломки","auto":"Авто","pair":"Оба бойца",
        "composer":"Прежняя композиция","arena_fx":"Эффекты арены","arena_lights":"Свет арены","extras":"Другие бойцы",
        "scenery":"Декорации","full":"Полный дубль","fast":"Короткий дубль","all":"Всегда",
        "forge":"Горнило","abyss":"Пучина","dawn":"Рассвет","void":"Пустота","bridge":"Мост",
        "double":"Двойник","spirit":"Призрак","titan":"Исполин","add":"Поверх позы","replace":"Заменить повороты"
    ]
    private func set(_ name:String,_ value:Any,_ nested:Bool) {
        if nested {
            var list=rows
            guard list.indices.contains(index) else { return }
            list[index][name]=value
            model.update(field,list)
        } else if name=="performer" {
            model.editTrack { track in
                track[name]=value
                track["scope"]="single"
                if kind=="actor" { track.removeValue(forKey:"pin") }
                if value as? String=="weapon" && (track["scaleBone"] as? String ?? "").isEmpty {
                    track["scaleBone"]=model.joints.contains("hand1") ? "hand1":model.joints.first
                }
            }
        } else { model.update(name,value) }
    }
    private func menu(_ name:String,_ title:String,_ options:[String],_ fallback:String,_ nested:Bool=false)->some View {
        let binding=Binding<String>(get:{ (nested ? key:item)[name] as? String ?? fallback },set:{set(name,$0,nested)})
        let all=options.contains(binding.wrappedValue) ? options : options+[binding.wrappedValue]
        return Picker(title,selection:binding) {
            ForEach(all,id:\.self) { opt in
                Text(name=="scaleBone" && !opt.isEmpty ? opt:label(opt)).tag(opt)
            }
        }
    }
    private func number(_ name:String,_ title:String,_ fallback:Double,_ nested:Bool=false)->some View {
        let binding=Binding<Double>(get:{ (nested ? key:item)[name] as? Double ?? fallback },set:{set(name,$0,nested)})
        return HStack {
            Text(title); Spacer()
            TextField("",value:binding,format:.number.precision(.fractionLength(0...6)))
                .textFieldStyle(.roundedBorder).frame(width:82).monospacedDigit()
                .multilineTextAlignment(.trailing).accessibilityLabel(title)
        }
    }
    private func xyz(_ name:String,_ title:String,_ fallback:[Double]=[0,0,0])->some View {
        VStack(alignment:.leading,spacing:4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(spacing:5) {
                ForEach(0..<3,id:\.self) { axis in
                    let label=["X","Y","Z"][axis]
                    Text(label).font(.caption.monospaced())
                    TextField(label,value:Binding<Double>(get:{
                        (key[name] as? [Double] ?? fallback)[axis]
                    },set:{ value in
                        var v=key[name] as? [Double] ?? fallback
                        v[axis]=value
                        set(name,v,true)
                    }),format:.number.precision(.fractionLength(0...4))).textFieldStyle(.roundedBorder)
                    .monospacedDigit().accessibilityLabel(title+" "+label)
                }
            }
        }
    }
    private func insert() {
        var list=rows
        if list.isEmpty { model.update(field,[["at":0]]); keyIndex=0; return }
        let left=min(index,list.count-1)
        let before=currentAt>=0.99999 && left>0
        let a=before ? left-1 : left, b=a+1
        let start=list[a]["at"] as? Double ?? 0
        let end=b<list.count ? list[b]["at"] as? Double ?? 1:1
        guard end-start>0.000001 else { return }
        var copy=list[a]; copy["at"]=(start+end)/2
        if kind=="director" { copy["cut"]=false }
        if kind=="time" {
            let from=list[a]["value"] as? Double ?? 0
            let to=list[b]["value"] as? Double ?? 1
            copy["value"]=(from+to)/2
        }
        list.insert(copy,at:b)
        model.update(field,list); keyIndex=b
    }
    @ViewBuilder private var keys:some View {
        Divider()
        if rows.isEmpty {
            Button(tr("Добавить траекторию","Add blocking")) { insert() }
        } else {
            HStack {
                Picker(tr("Ключ","Key"),selection:Binding(get:{index},set:{ keyIndex=$0 })) {
                    ForEach(rows.indices,id:\.self) { i in
                        let slot=rows[i]["at"] as? Double ?? 0
                        let tag=rows[i]["cut"] as? Bool == true ? "  ✂" : ""
                        Text(String(format:"%d  ·  %.3f %@",i+1,slot*CombatSession.duration(item),tr("с","s"))+tag).tag(i)
                    }
                }
                Button(action:insert) { Image(systemName:"plus") }.disabled(rows.count>=32)
                    .help(tr("Вставить ключ","Insert key"))
                Button {
                    var list=rows; list.remove(at:index)
                    model.update(field,list); keyIndex=max(0,index-1)
                } label:{Image(systemName:"minus")}
                    .disabled(index==0 || pinned || rows.count<=1).help(tr("Удалить ключ","Remove key"))
            }
            number("at",tr("Время, доля","Time fraction"),0,true).disabled(index==0 || pinned)
            if kind=="director" { shot }
            else if kind=="time" {
                number("value",tr("Время позы, доля","Sample fraction"),0,true).disabled(pinned)
                Text(tr("Одинаковые значения удерживают позу. В момент удара время дорожки и боя совпадает.",
                        "Equal values hold a pose. The two clocks meet at contact."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            } else {
                xyz("move",tr("Сдвиг, м","Position, m"))
                xyz("turn",tr("Поворот, °","Rotation, °"))
                number("scale",tr("Масштаб","Scale"),1,true)
                if person=="target" && kind=="action" { xyz("bend",tr("Наклон корпуса, °","Torso, °")) }
            }
        }
    }
    @ViewBuilder private var shot:some View {
        Toggle(tr("Склейка","Cut"),isOn:Binding(get:{ key["cut"] as? Bool ?? false },set:{set("cut",$0,true)}))
            .disabled(index==0)
        menu("focus",tr("В кадре","Subjects"),["auto","caster","target","pair"],"auto",true)
        menu("basis",tr("Оси","Axes"),CombatSession.bases,"actor",true)
        menu("aim",tr("Смотреть на","Look at"),model.sockets,"cast",true)
        menu("other",tr("Вторая точка","Second point"),model.sockets,"contact",true)
        number("mix",tr("Доля второй точки","Mix"),0,true)
        xyz("offset",tr("Сдвиг цели, м","Aim offset, m"))
        menu("eyeFrom",tr("Отсчёт камеры","Eye origin"),[""]+model.sockets,"",true)
        xyz("eye",tr("Позиция камеры, м","Camera eye, m"),[0,0,3])
        number("fov",tr("Угол обзора, °","Field of view, °"),34,true)
        number("roll",tr("Крен, °","Roll, °"),0,true)
        number("fit",tr("Запас по краям","Keep in frame"),0,true)
        number("weight",tr("Влияние камеры","Camera weight"),1,true)
    }
    private var muteList:some View {
        let muted=item["hide"] as? [String] ?? []
        let options=model.muteOptions
        return VStack(alignment:.leading,spacing:9) {
            Text(tr("Скрыть на время дорожки","Hide during this track")).font(.headline)
            TextField(tr("Фильтр по названию","Filter layers"),text:$position.filter).textFieldStyle(.roundedBorder)
            ForEach(options.filter{position.filter.isEmpty || label($0).localizedCaseInsensitiveContains(position.filter)},id:\.self) { value in
                let text=label(value)
                Toggle(text,isOn:Binding(get:{muted.contains(value)},set:{ on in
                    var all=muted.filter{$0 != value}
                    if on { all.append(value) }
                    model.update("hide",all)
                })).disabled(muted.count==1 && muted.first==value).help(value)
            }
        }
    }
    @ViewBuilder private var performance:some View {
        let hasMotion = !(item["curves"] as? [CombatObject] ?? []).isEmpty
        let hasBend=(item["blocking"] as? [CombatObject] ?? []).contains { ($0["bend"] as? [Double] ?? []).contains{$0 != 0} }
        let incompatible=hasMotion || !(item["scaleBone"] as? String ?? "").isEmpty || item["plantFeet"] as? Bool == true
        let options=kind=="actor" ? ["caster","target"] : hasBend ? ["target"] : incompatible ? ["caster","weapon"]:["caster","weapon","target"]
        menu("performer",tr("Исполнитель","Performer"),options,"caster")
        menu("basis",tr("Оси","Axes"),CombatSession.bases,"actor")
        if kind=="actor" {
            menu("style",tr("Вид","Style"),["double","spirit","titan"],"spirit")
            menu("from",tr("Начало","Origin"),model.sockets,"origin")
            let pins = person=="target" ? ["","body","feet"] : ["","origin","eyes","cast","blade"] + model.joints.map { "bone:"+$0 }
            menu("pin",tr("Опора проекции","Pin to socket"),pins,"")
            number("falloff",tr("Радиус, м · 0 целиком","Radius, m · 0 full"),0)
        } else if person=="target" {
            menu("scope",tr("Охват","Scope"),["single","each"],"single")
        } else {
            menu("scaleBone",tr("Кость","Scale joint"),(person=="weapon" ? []:[""])+model.joints,"")
            Toggle(tr("Удерживать стопы","Plant feet"),isOn:Binding(get:{item["plantFeet"] as? Bool ?? false},set:{model.update("plantFeet",$0)}))
            if hasMotion {
                menu("poseMode",tr("Повороты","Joint rotations"),["add","replace"],"add")
                DisclosureGroup("MotionForge") { SceneKeys(model:model,ru:ru) }
            } else {
                Button(tr("Добавить движение костей","Add joint motion")) {
                    let name=model.joints.contains("spine") ? "spine" : model.joints.first ?? "root"
                    let rows:[CombatObject]=[["bone":name,"keys":[["at":0.5,"turn":[3,0,0]] as CombatObject]]]
                    model.update("curves",rows)
                }.disabled(!(0.4...5.0).contains(CombatSession.duration(item)))
            }
        }
        keys
    }
    @ViewBuilder var body: some View {
        if model.isDirected && !["tempo","force","variant"].contains(kind) {
            Divider()
            menu("playback",tr("Показывать","Playback"),kind=="time" ? model.timeModes(item) : ["all","full","fast"],"all")
                .disabled((item["guardHeight"] as? Double ?? 0)>0)
            if !["time","layers","audio","sound"].contains(kind) {
                menu("clock",tr("Время","Clock"),[""]+CombatSession.channels,"")
            }
        }
        if CombatSession.directionKinds.contains(kind) {
            if kind != "time" { menu("framing",tr("План","Framing"),["both","field","portrait"],kind=="actor" ? "field":"both") }
            if ["world","actor","action"].contains(kind) {
                number("power",tr("Сила","Power"),1)
                number("blendIn",tr("Вход, доля","Blend in"),kind=="world" ? 0.16 : kind=="actor" ? 0.12:0.09)
                number("blendOut",tr("Выход, доля","Blend out"),kind=="world" ? 0.22 : kind=="actor" ? 0.16:0.12)
            }
            switch kind {
            case "layers": muteList
            case "world":
                menu("style",tr("Мир","World"),["forge","abyss","dawn","void","bridge"],"forge")
                menu("from",tr("Центр","Center"),model.sockets,"origin")
                number("span",tr("Размер, м","Span, m"),13)
                number("horizon",tr("Горизонт","Horizon"),0.34)
                number("speed",tr("Скорость","Speed"),0.35)
                number("detail",tr("Детализация","Detail"),1)
            case "time":
                menu("channel",tr("Канал","Channel"),model.clockOptions(item),"caster")
                keys
            case "director": keys
            case "actor","action": performance
            default: EmptyView()
            }
            if kind=="world" || kind=="actor" {
                ColorPicker(tr("Цвет","Color"),selection:Binding(
                    get:{Color(nsColor:NSColor(hex:item["color"] as? String ?? "#FFE6A5"))},
                    set:{model.update("color",NSColor($0).hexString)}),supportsOpacity:false)
            }
        }
    }
}
