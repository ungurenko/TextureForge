import SwiftUI
import simd

private typealias Vec = SIMD3<Double>

/// Orthographic preview in metres. Invert the same two basis vectors when
/// dragging a key so editing still follows the cursor in a rotated view.
private struct StageCamera {
    var size: CGSize
    var pitch: Double, yaw: Double, zoom: Double
    var unit: Double { min(size.width/6.1,size.height/4.0)*zoom }
    var right: Vec { Vec(cos(yaw),0,-sin(yaw)) }
    var up: Vec { Vec(sin(yaw)*sin(pitch),cos(pitch),cos(yaw)*sin(pitch)) }
    func project(_ pos: Vec) -> CGPoint {
        let v = pos-Vec(0,1.08,0)
        return CGPoint(x:size.width*0.5+unit*simd_dot(v,right),y:size.height*0.505-unit*simd_dot(v,up))
    }
    func offset(_ delta: CGSize) -> Vec {
        (right*delta.width-up*delta.height)/max(1,unit)
    }
}

private struct EffectSource: Hashable {
    let preset: String
    let seed: Int
    let color: String
    let quality: VFXQuality
}

// Each preset simulation is generated once per input change, never during
// playback. The VFX Studio renderer supplies the isolated Metal layer.
@MainActor private final class StageEffects: ObservableObject {
    @Published var packages: [EffectSource:VFXPackage] = [:]
    @Published var renderer: VFXRenderer?
    @Published var issue: String?
    func prepare(_ keys: [EffectSource], studio: VFXStudio) async {
        packages = packages.filter { keys.contains($0.key) }
        issue = nil
        guard !keys.isEmpty else { return }
        let root = studio.root
        let exe = studio.executable
        do {
            try await Task.sleep(nanoseconds:140_000_000)
            if renderer == nil {
                #if CAPTURE
                let shader = root.appendingPathComponent("desktop/Resources/VFX.metal")
                #else
                let shader = root.appendingPathComponent("bin/VFX.metal")
                #endif
                let gpu = try await Task.detached { try VFXRenderer(shader:shader) }.value
                try Task.checkCancellation()
                renderer = gpu
            }
            for key in keys where packages[key] == nil {
                guard var recipe = studio.library.first(where: { $0.id == key.preset }) else { throw VFXIssue.invalid }
                recipe.seed = key.seed
                recipe.color = key.color
                recipe.lift = 0
                recipe.quality = key.quality
                let input = recipe, job = JobTicket()
                let package = try await withTaskCancellationHandler(operation: {
                    try await Task.detached {
                        try VFXEngine.generate(input,executable:exe,temporary:FileManager.default.temporaryDirectory,ticket:job)
                    }.value
                }, onCancel: { job.cancel() })
                try Task.checkCancellation()
                packages[key] = package
            }
        } catch is CancellationError { }
        catch { if !Task.isCancelled { issue = studio.message(error) } }
    }
}

struct ComposerStage: View {
    @ObservedObject var clock: VFXTransport
    @EnvironmentObject private var m: Composer
    @EnvironmentObject private var editor: Editor
    @StateObject private var effects = StageEffects()
    @StudioState private var anchor: MotionKey?
    @StudioState private var viewAngles: CGPoint?
    private var sources: [EffectSource] {
        m.doc.layers.filter { $0.enabled && $0.shape == .effect }.map {
            EffectSource(preset:$0.preset,seed:$0.seed,color:$0.color,quality:m.quality)
        }
    }

    var body: some View {
        GeometryReader { area in
            let camera = StageCamera(size:area.size,pitch:m.pitch,yaw:m.yaw,zoom:m.zoom)
            let doc = m.doc, selected = m.current
            let show = m.showPath, index = m.index, time = clock.seconds
            let renderer = effects.renderer, packages = effects.packages
            let source = m.sourceLabel, target = m.ui("Цель"), quality = m.quality
            Canvas { context,size in
                let paint = StagePainter(camera:camera)
                let colors = Gradient(colors:[Color(nsColor:NSColor(hex:"#172B43")),Color(nsColor:NSColor(hex:"#070D17"))])
                context.fill(Path(CGRect(origin:.zero,size:size)),with:.radialGradient(colors,center:CGPoint(x:size.width/2,y:size.height/2),startRadius:5,endRadius:size.width*0.59))
                paint.floor(&context)
                for layer in doc.layers where layer.enabled && time < doc.duration {
                    let u = (time-doc.start(layer))/layer.duration
                    guard u>=0 && u<1 else { continue }
                    let f = layer.frame(u)
                    if f.alpha <= 0.0001 || f.scale <= 0.0001 { continue }
                    var local = context
                    local.opacity = f.alpha
                    if layer.shape == .effect {
                        let key = EffectSource(preset:layer.preset,seed:layer.seed,color:layer.color,quality:quality)
                        if let renderer, let pack = packages[key] {
                            paint.effect(&local,layer:layer,u:u,key:f,renderer:renderer,pack:pack)
                        }
                    } else { paint.draw(&local,layer:layer,u:u,key:f) }
                }
                paint.labels(&context,source:source,target:target)
                if show { paint.path(&context,track:selected,index:index) }
            }
            .contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged { d in
                if anchor == nil && viewAngles == nil {
                    let nearest = selected.keys.enumerated().map { pair -> (Int,Double) in
                        let p = camera.project(selected.position(pair.element))
                        return (pair.offset,hypot(p.x-d.startLocation.x,p.y-d.startLocation.y) - (pair.offset == index ? 1 : 0))
                    }.min { $0.1 < $1.1 }
                    if show, let (i,distance) = nearest, distance <= 10 {
                        m.select(m.row,i)
                        anchor = m.key
                    } else { viewAngles = CGPoint(x:m.yaw,y:m.pitch) }
                }
                if let a = anchor {
                    let v = camera.offset(d.translation)
                    m.changeKey("position") {
                        $0.x = min(100,max(-100,a.x+v.x))
                        $0.y = min(100,max(-100,a.y+v.y))
                        $0.z = min(100,max(-100,a.z+v.z))
                    }
                } else if let a = viewAngles {
                    m.yaw = a.x+d.translation.width*0.008
                    m.pitch = max(-1.45,min(1.55,a.y-d.translation.height*0.008))
                }
            }.onEnded { _ in anchor = nil; viewAngles = nil; m.finishGesture() })
            .overlay(alignment:.top) { controls }
            .overlay(alignment:.bottom) {
                if let issue = effects.issue { Text(issue).foregroundStyle(.orange).padding() }
                else if sources.contains(where:{ effects.packages[$0] == nil }) {
                    Text(m.ui("Расчёт эффекта")).foregroundStyle(.white).font(.caption).padding(8)
                }
            }
            .task(id:sources) { if let studio = editor.effects { await effects.prepare(sources,studio:studio) } }
        }.clipped()
    }
    private var controls: some View {
        HStack(spacing:16) {
            Button { m.showPath.toggle() } label: {
                Label(m.ui("Траектория"),systemImage:"point.topleft.down.to.point.bottomright.curvepath")
                    .foregroundStyle(m.showPath ? Color.mint : Color.white)
            }.help(m.ui("Тяните ключ на сцене. Для поворота камеры тяните фон."))
            Spacer()
            Button { m.zoom = max(0.015,m.zoom/1.3) } label: { Image(systemName:"minus.magnifyingglass") }
            Text(String(format:"%.0f%%",m.zoom*100)).monospacedDigit()
            Button { m.zoom = min(12,m.zoom*1.3) } label: { Image(systemName:"plus.magnifyingglass") }
            Button { m.zoom = 1; m.pitch = 0.32; m.yaw = 0 } label: { Image(systemName:"viewfinder") }
                .help(m.ui("Сбросить камеру"))
        }.buttonStyle(.plain).font(.system(size:12,weight:.medium)).foregroundStyle(.white)
            .padding(.horizontal,16).padding(.top,13)
    }
}

private struct StagePainter {
    let camera: StageCamera
    private func project(_ point: Vec) -> CGPoint { camera.project(point) }
    private func poly(_ points: [Vec]) -> Path {
        Path { path in path.addLines(points.map(project)) }
    }
    private func glow(_ c: inout GraphicsContext,_ v: Vec,_ radius: Double,_ color: Color,_ opacity: Double = 1) {
        let p = project(v), r = max(1,radius*camera.unit)
        let rect = CGRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r)
        c.fill(Path(ellipseIn:rect),with:.radialGradient(Gradient(colors:[color.opacity(opacity),color.opacity(opacity*0.3),.clear]),center:p,startRadius:0,endRadius:r))
    }

    func floor(_ c: inout GraphicsContext) {
        for j in -18...18 {
            let f = Double(j)*0.5
            let opacity = j == 0 ? 0.18 : 0.055
            c.stroke(poly([Vec(f,0,-12),Vec(f,0,12)]),with:.color(.white.opacity(opacity)),lineWidth:0.65)
            c.stroke(poly([Vec(-12,0,f),Vec(12,0,f)]),with:.color(.white.opacity(opacity)),lineWidth:0.65)
        }
        for sign: Double in [-1,1] {
            let center = Vec(sign,0,0)
            let color: Color = sign < 0 ? .mint : .orange
            let line = (0...60).map { center + rad(Double($0)*Double.pi/30)*0.22 }
            c.stroke(poly(line),with:.color(color.opacity(0.78)),lineWidth:1.3)
            glow(&c,center,0.12,color,0.55)
        }
    }
    func labels(_ c: inout GraphicsContext,source: String,target: String) {
        for sign: Double in [-1,1] {
            let color: Color = sign < 0 ? .mint : .orange
            let p = project(Vec(sign,0,0))
            guard p.y >= 0 && p.y < camera.size.height else { continue }
            let shift = abs(cos(camera.yaw)*camera.unit) < 38 ? sign*42 : 0
            let point = CGPoint(x:p.x+shift,y:camera.size.height-17)
            c.fill(Path(roundedRect:CGRect(x:point.x-36,y:point.y-9,width:72,height:18),cornerRadius:5),with:.color(.black.opacity(0.52)))
            c.draw(Text(sign<0 ? source : target).font(.system(size:11,weight:.medium)).foregroundColor(color),
                   at:point)
        }
    }
    func path(_ c: inout GraphicsContext,track: EffectTrack,index: Int) {
        let line = (0...100).map { track.position(track.sample(Double($0)/100)) }
        c.stroke(poly(line),with:.color(.white.opacity(0.75)),style:StrokeStyle(lineWidth:1.2,dash:[4,4]))
        for i in track.keys.indices.sorted(by:{ $0 != index && $1 == index }) {
            let p = project(track.position(track.keys[i]))
            let r: Double = i == index ? 5 : 3.5
            let dot = Path(ellipseIn:CGRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r))
            c.fill(dot,with:.color(i == index ? .orange : .white))
            c.stroke(dot,with:.color(.black.opacity(0.7)),lineWidth:1.2)
        }
    }
    func effect(_ c: inout GraphicsContext,layer: EffectTrack,u: Double,key: MotionKey,renderer: VFXRenderer,pack: VFXPackage) {
        let recipe = pack.recipe
        var view = VFXCamera()
        view.fit(recipe)
        view.composing = true
        view.pitch = Float(camera.pitch)
        view.yaw = Float(camera.yaw + key.spin*Double.pi/180)
        let size = recipe.diameter*camera.unit*key.scale*9/2.94
        let px = min(384,max(96,Int(size*1.5)))
        if let frame = try? renderer.snapshot(pack,effect:recipe,clock:u*recipe.timeline.duration,camera:view,width:px,height:px) {
            let p = project(layer.position(key))
            c.blendMode = .screen
            c.draw(Image(decorative:frame,scale:1),in:CGRect(x:p.x-size/2,y:p.y-size/2,width:size,height:size))
        }
    }

    private func rad(_ a: Double) -> Vec { Vec(cos(a),0,sin(a)) }
    private func noise(_ k: Double) -> Double {
        let val = sin(Float(k)*23.714)*153.681
        return Double(val-floorf(val))
    }
    private func smooth(_ t: Double) -> Double {
        let f = min(1,max(0,t))
        return f*f*(3-2*f)
    }

    // Mirror ForgeShapes' geometry and local time. Facets are projected into
    // the canvas, without the Unity depth buffer, lights or post processing.
    func draw(_ c: inout GraphicsContext,layer: EffectTrack,u: Double,key: MotionKey) {
        let center = layer.position(key), size = key.scale, n = layer.count
        let seed = Double(layer.seed%65521)*0.00431
        let angle = key.spin*Double.pi/180
        let ink = Color(nsColor:NSColor(hex:layer.color))
        let up = Vec(0,1,0), tau = 2*Double.pi
        let px = max(1,camera.unit*size)
        c.blendMode = .screen
        func stroke(_ line: [Vec],_ width: Double,_ alpha: Double,_ color: Color? = nil) {
            c.stroke(poly(line),with:.color((color ?? ink).opacity(alpha)),style:StrokeStyle(lineWidth:max(0.5,width*px),lineCap:.round))
        }
        for j in 0..<n {
            let i = Double(j), f = (i+0.5)/Double(n)
            switch layer.shape {
            case .ring:
                let radius = size*(1-0.38*i/Double(n))
                let a = (j%2 == 0 ? angle : -angle)+seed+2.4*i
                let span = j == 0 ? tau : tau*(0.3+0.55*noise(i+seed))
                let line = (0...72).map { center+rad(a+span*Double($0)/72)*radius }
                stroke(line,0.065,0.12)
                stroke(line,j == 0 ? 0.019 : 0.009,0.88)
                if j == 0 { for k in stride(from:0,to:72,by:9) { glow(&c,line[k],size*0.073,ink) } }
            case .burst:
                let a = angle+i*2.39996+seed
                let d = rad(a)*(0.46+0.62*noise(seed+i+2))+up*(noise(seed+i)*1.12-0.24-u*0.35)
                let q = center+d*size
                stroke([q-d*size*0.14,q],0.014,0.85)
                glow(&c,q,size*(0.029+0.064*noise(seed+i+7)),ink)
                glow(&c,q,size*0.022,.white)
            case .ribbon:
                var line: [Vec] = []
                for k in 0...26 {
                    let t = max(0,u-0.32*(1-Double(k)/26))
                    let frame = layer.frame(t)
                    let a = tau*(i/Double(n)+1.6*t)+seed+frame.spin*Double.pi/180
                    let shift = j == 0 ? Vec.zero : Vec(0,sin(a),cos(a))*frame.scale*0.13
                    line.append(layer.position(frame)+shift)
                }
                stroke(line,0.11,0.13); stroke(line,0.04,0.75); stroke(line,0.011,0.8,.white)
                glow(&c,line[26],size*0.13,ink)
            case .wing:
                for side: Double in [-1,1] {
                    let a = angle+1.05-1.42*f+0.065*sin(6*u+seed+i*0.29)
                    let root = center+Vec(side*(0.10+f*0.42),0.03+0.18*sin(f*Double.pi),0.17)*size
                    let len = size*(1.27-0.75*f+0.09*noise(i+seed))
                    let tip = root+Vec(side*cos(a),sin(a)+0.16+0.15*sin(u*5),f*0.16)*len
                    let width = Vec(-side*sin(a),cos(a),0)
                    let thick = len*min(0.16,max(0.046,1.11/Double(n)))
                    let bow = width*(0.036-0.18*f)+Vec(side*0.12,0,0)
                    var spine = root, rim = root, edge = root
                    for k in 1...10 {
                        let t = Double(k)/10, arch = sin(t*Double.pi)
                        let mid = root+(tip-root)*t+bow*len*arch
                        let r = thick*arch*(1.3-0.71*t)
                        let front = mid+width*r, back = mid-width*r*(k%2==0 ? 0.58 : 0.79)
                        let shaft = mid-Vec(0,0,r*0.55)
                        c.fill(poly([rim,spine,shaft,front]),with:.color(ink.opacity(0.16+t*0.71)))
                        c.fill(poly([spine,edge,back,shaft]),with:.color(ink.opacity(0.16+t*0.32)))
                        stroke([spine,shaft],0.014-0.009*t,0.73,.white)
                        stroke([rim,front],0.012,0.78)
                        stroke([spine,back],0.005,0.53*arch,.white)
                        rim = front; edge = back; spine = shaft
                    }
                    glow(&c,tip,size*(0.045+0.03*noise(i+seed)),ink)
                    glow(&c,root+(tip-root)*0.55,len*0.32,ink,0.19)
                }
            case .jaw:
                let bite = smooth((u-0.235)/0.177)*(1-smooth((u-0.54)/0.41))
                for side: Double in [0,1] {
                    let a = angle+side*Double.pi+(f-0.5)*1.94
                    let d = rad(a), across = rad(a+Double.pi/2)
                    let variance = noise(i+side*18+seed)
                    let h = size*(0.61+0.81*sin(f*Double.pi)+0.32*variance)*(j%2 == 0 ? 1 : 0.73)
                    let r = size*min(0.225,1.12/Double(n))
                    let point = center+d*(size*(1.17-0.22*bite))
                    let mid = point+up*size*(0.14+0.16*variance)
                    let w = across*r, ridge = d*r
                    var left = mid-w, right = mid+w, spine = mid+ridge
                    c.fill(poly([point-w*1.6,point+ridge*2,point+w*1.6,right,spine,left]),with:.color(ink.opacity(0.16)))
                    stroke([left,spine,right],0.038,0.94)
                    for k in 1...9 {
                        let t = Double(k)/9
                        let curve = 0.29*sin(Double.pi*t)-(0.10+0.51*bite)*t*t
                        let q = mid+(d*curve+up*(t-0.14*t*t*bite))*h+across*(variance-0.5)*t*r
                        let normal = simd_normalize(d+up*(t*1.62-0.65))
                        let radius = r*(1-t*t)*(0.92+0.24*sin(5*t))
                        let l = q-across*radius, v = q+across*radius, top = q+normal*radius*1.2
                        c.fill(poly([left,spine,top,l]),with:.color(ink.opacity(0.11+0.84*t*t)))
                        c.fill(poly([spine,right,v,top]),with:.color(ink.opacity(0.08+0.35*t*t)))
                        stroke([left,l],0.018,0.9)
                        stroke([spine,top],0.01,0.73*t*t,.white)
                        if k%3 == 1 { stroke([left,top],0.014,0.82) }
                        left = l; right = v; spine = top
                    }
                    glow(&c,spine,size*0.096,ink)
                }
            case .tendril:
                let a = angle+tau*i/Double(n)+seed
                let h = size*(1.05+0.51*noise(i+seed))
                var p = Vec.zero, w = Vec.zero, ridge = Vec.zero
                for k in 0...36 {
                    let t = Double(k)/36
                    let phi = a+0.61*t+0.21*sin(6*t+u*7+i)
                    let curl = max(0,(t-0.60)/0.40)*4.6
                    let spread = 1.04+0.28*sin(Double.pi*min(t,0.6))-0.155*(1-cos(curl))
                    let d = rad(phi), edge = rad(phi+Double.pi/2)
                    let q = center+d*size*spread+up*h*(min(t,0.6)+0.13*sin(curl))
                    let r = size*(0.156*(1-t)+0.005)
                    let width = (edge+d*0.32)*r
                    let spine = q+d*r*0.8
                    if k>0 {
                        c.fill(poly([p-w,ridge,spine,q-width]),with:.color(ink.opacity(0.41)))
                        c.fill(poly([ridge,p+w,q+width,spine]),with:.color(ink.opacity(0.21)))
                        stroke([p-w,q-width],0.023*(1-t)+0.004,0.9,.mint)
                        stroke([ridge,spine],0.018*(1-t)+0.004,0.94)
                        stroke([p+w,q+width],0.023*(1-t)+0.004,0.8)
                        if k%3 == 0 { glow(&c,spine+width*0.56,size*(0.061-0.036*t),.mint) }
                    }
                    p = q; w = width; ridge = spine
                }
            case .effect: break
            }
        }
    }
}
