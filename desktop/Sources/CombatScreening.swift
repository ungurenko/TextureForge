import AVFoundation
import AppKit
import CryptoKit
import SwiftUI

// A set of original local recordings on the same frame clock. No votes, files
// or edits are sent, saved or applied to the game when the window closes.
struct CombatScreening: Identifiable {
    struct Clip {
        let folder:URL
        let title, version, digest:String
        var movie:URL { folder.appendingPathComponent("movie.mp4") }

        // Manual takes from the 1.0 recorder hid the battle controls one
        // frame late. Only mask that tick in a confirmed pre-action lead-in.
        func hasLateHUD(before hit:Int) -> Bool {
            guard version=="1.0",
                  let cues=try? String(contentsOf:folder.appendingPathComponent("cues.tsv"),encoding:.utf8),
                  let first=cues.split(separator:"\n").dropFirst().first else { return false }
            let row=first.split(separator:"\t")
            guard row.count>=3, let firstAction=Int(row[0]) else { return false }
            return firstAction>1 && firstAction<=hit && row[1]=="fx" && row[2]=="confirm"
        }
    }
    let id=UUID()
    let clips:[Clip]
    let fps:Int32
    let frames, hit:Int
    let size:CGSize
    var count:Int { frames*clips.count }
    func time(_ i:Int) -> CMTime { CMTime(value:Int64(i),timescale:fps) }
    func index(_ time:CMTime) -> Int {
        guard time.isNumeric else { return 0 }
        let tick=time.convertScale(fps,method:.roundTowardNegativeInfinity)
        return min(max(0,Int(tick.value)),max(0,count-1))
    }

    enum Issue:Error { case mismatch }
    func movie() async throws -> AVComposition {
        guard clips.count>=2, frames>hit, fps>0 else { throw Issue.mismatch }
        let result=AVMutableComposition()
        guard let video=result.addMutableTrack(withMediaType:.video,preferredTrackID:kCMPersistentTrackID_Invalid),
              let audio=result.addMutableTrack(withMediaType:.audio,preferredTrackID:kCMPersistentTrackID_Invalid)
        else { throw Issue.mismatch }
        video.naturalTimeScale=60000
        audio.naturalTimeScale=48000
        let span=CMTimeRange(start:.zero,duration:time(frames))
        for (i,clip) in clips.enumerated() {
            try Task.checkCancellation()
            let data=try Data(contentsOf:clip.movie,options:.mappedIfSafe)
            let actual=SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
            guard actual==clip.digest else { throw Issue.mismatch }
            let asset=AVURLAsset(url:clip.movie)
            guard let source=try await asset.loadTracks(withMediaType:.video).first,
                  let sound=try await asset.loadTracks(withMediaType:.audio).first,
                  try await source.load(.naturalSize)==size,
                  abs((try await source.load(.nominalFrameRate))-Float(fps))<0.0001,
                  CMTimeRangeContainsTimeRange(try await source.load(.timeRange),otherRange:span)
            else { throw Issue.mismatch }
            let start=time(i*frames)
            if clip.hasLateHUD(before:hit) {
                let tick=time(1)
                try video.insertTimeRange(CMTimeRange(start:tick,duration:tick),of:source,at:start)
                try video.insertTimeRange(CMTimeRange(start:tick,duration:time(frames-1)),of:source,at:start+tick)
            } else {
                try video.insertTimeRange(span,of:source,at:start)
            }
            // The game can stop at an audio buffer boundary slightly before
            // the last rendered frame. Never accumulate that skew across takes.
            let audible=CMTimeRangeGetIntersection(span,otherRange:try await sound.load(.timeRange))
            guard !audible.isEmpty && audible.isValid else { throw Issue.mismatch }
            try audio.insertTimeRange(audible,of:sound,at:start+audible.start)
        }
        try Task.checkCancellation()
        guard let frozen=result.copy() as? AVComposition else { throw Issue.mismatch }
        return frozen
    }
}

extension CombatSession {
    func sameOutcome(_ info:CombatObject) -> Bool {
        guard let played=metrics["outcomes"] as? NSArray,
              let candidate=info["outcomes"] as? NSArray else {
            return metrics["outcomes"] == nil && info["outcomes"] == nil
        }
        return played.isEqual(candidate) && metrics["fuel"] as? Int == info["fuel"] as? Int &&
            metrics["revivals"] as? Int == info["revivals"] as? Int
    }

    // Look up siblings at the selected quality and speed, even when the edited
    // take came from a fresh preview instead of the standard gallery folder.
    func screening() -> CombatScreening {
        var clips=[CombatScreening.Clip]()
        var clock=[Int]()
        var seen=Set<String>()
        func add(_ folder:URL?,source:URL?=nil) {
            guard let folder, let info=readReport(folder), matching(info), comparable(info), sameOutcome(info),
                  let data=try? Data(contentsOf:folder.appendingPathComponent("recipe.json")),
                  let doc=try? JSONSerialization.jsonObject(with:data) as? NSDictionary,
                  let name=doc["name"] as? String, let raw=info["engine"] as? String,
                  let sha=(info["media_sha256"] as? [String:String])?["movie.mp4"],
                  let line=try? String(contentsOf:folder.appendingPathComponent("capture.tsv"),encoding:.utf8)
            else { return }
            if let source {
                guard let text=try? Data(contentsOf:source),
                      let recipe=try? JSONSerialization.jsonObject(with:text) as? NSDictionary,
                      recipe.isEqual(doc) else { return }
            }
            let numbers=line.split(whereSeparator:{ $0.isWhitespace }).compactMap{Int($0)}
            guard numbers.count==6, numbers[0]>0,numbers[1]>0,(1...240).contains(numbers[2]),
                  (1...72000).contains(numbers[3]),(0..<numbers[3]).contains(hitFrame),
                  clock.isEmpty || numbers.prefix(4).elementsEqual(clock.prefix(4)),
                  seen.insert(sha).inserted else { return }
            clock=numbers
            let title=name.components(separatedBy:" · ").last ?? name
            let version=raw.split(separator:".").prefix(2).joined(separator:".")
            clips.append(.init(folder:folder,title:title,version:version,digest:sha))
        }
        if let take {
            add(take)
            if let primaryURL { add(galleryFolder(""),source:primaryURL) }
            for file in extraTakes {
                add(galleryFolder(file.deletingPathExtension().lastPathComponent),source:file)
            }
            if !solo { add(reference) }
        }
        if clock.isEmpty { clock=[0,0,60,1] }
        return CombatScreening(clips:clips.shuffled(),fps:Int32(clock[2]),frames:clock[3],hit:hitFrame,
                               size:CGSize(width:clock[0],height:clock[1]))
    }
}

@MainActor final class ScreeningPlayer:ObservableObject {
    let group: CombatScreening
    let player=AVPlayer()
    @Published private(set) var position=0
    @Published private(set) var running=false
    @Published private(set) var ready=false
    @Published private(set) var failed=false
    @Published private(set) var seeking=false
    @Published private(set) var speed:Float=1
    @Published var muted=false { didSet { player.isMuted=muted } }
    @Published private(set) var revealed=false
    @Published private(set) var picked:Int?
    @Published private(set) var still:NSImage?
    private var frames:AVAssetImageGenerator?
    private var frameTask:Task<Void,Never>?
    private var observer:Any?
    private var finished:NSObjectProtocol?
    private var status:NSKeyValueObservation?
    private var next:Int?
    private var generation=0
    var frame:Int { position % group.frames }
    var selected:Int { position / group.frames }
    init(_ group:CombatScreening) { self.group=group }
    func prepare() async {
        stop()
        let current=generation
        failed=false
        do {
            let item=AVPlayerItem(asset:try await group.movie())
            guard !Task.isCancelled, current==generation else { return }
            let reader=AVAssetImageGenerator(asset:item.asset)
            reader.requestedTimeToleranceBefore = .zero
            reader.requestedTimeToleranceAfter = .zero
            frames=reader
            item.audioTimePitchAlgorithm = .timeDomain
            player.actionAtItemEnd = .pause
            player.replaceCurrentItem(with:item)
            status=item.observe(\.status,options:[.initial,.new]) { [weak self] item,_ in
                let state=item.status
                Task { @MainActor in
                    guard let self, self.generation==current else { return }
                    self.ready=state == .readyToPlay
                    self.failed=state == .failed
                    if self.ready { self.showFrame() }
                }
            }
            observer=player.addPeriodicTimeObserver(forInterval:group.time(1),queue:.main) { [weak self] time in
                MainActor.assumeIsolated {
                    guard let self,self.generation==current,self.running,!self.seeking else {return}
                    self.position=self.group.index(time)
                }
            }
            finished=NotificationCenter.default.addObserver(forName:AVPlayerItem.didPlayToEndTimeNotification,object:item,queue:.main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self,self.generation==current,!self.seeking else {return}
                    self.running=false
                    self.position=self.group.count-1
                    self.showFrame()
                }
            }
        } catch { if current==generation && !Task.isCancelled { failed=true } }
    }
    // Freeze the exact sample on pause, including when a seek crossed an edit.
    // Playing video stays on AVPlayerLayer and uses the movie's audio clock.
    private func showFrame() {
        guard let frames,!running,!seeking else {return}
        let tick=position, current=generation, time=group.time(tick)
        frameTask?.cancel()
        frames.cancelAllCGImageGeneration()
        frameTask=Task { [weak self] in
            guard !Task.isCancelled,let image=try? await frames.image(at:time),
                  !Task.isCancelled,let self,self.generation==current,
                  !self.running && !self.seeking && self.position==tick else {return}
            self.still=NSImage(cgImage:image.image,size:.zero)
        }
    }
    func stop() {
        generation += 1
        frameTask?.cancel()
        frames?.cancelAllCGImageGeneration()
        frames=nil
        still=nil
        status?.invalidate()
        status=nil
        if let observer { player.removeTimeObserver(observer); self.observer=nil }
        if let finished { NotificationCenter.default.removeObserver(finished); self.finished=nil }
        player.pause()
        player.replaceCurrentItem(with:nil)
        position=0
        ready=false
        running=false
        seeking=false
        next=nil
    }
    func toggle() {
        guard ready else {return}
        if running {
            player.pause()
            running=false
            if !seeking { position=group.index(player.currentTime()); showFrame() }
        } else if position>=group.count-1 { seek(0,resume:true) }
        else {
            still=nil
            running=true
            if !seeking { player.rate=speed }
        }
    }
    func setSpeed(_ rate:Float) {
        speed=rate
        if running && !seeking { player.rate=rate }
    }
    func select(_ clip:Int) {
        if group.clips.indices.contains(clip) { seek(clip*group.frames+frame,resume:running) }
    }
    func move(_ frame:Int) { seek(selected*group.frames+min(max(0,frame),group.frames-1)) }
    func seek(_ tick:Int,resume:Bool=false) {
        guard ready else {return}
        player.pause()
        running=resume
        still=nil
        position=min(max(0,tick),group.count-1)
        next=position
        if !seeking { drain() }
    }
    private func drain() {
        guard let now=next else { return }
        next=nil
        seeking=true
        let current=generation
        player.seek(to:group.time(now),toleranceBefore:.zero,toleranceAfter:.zero) { [weak self] ok in
            Task { @MainActor in
                guard let self, self.generation==current else { return }
                if let requested=self.next, requested != now { self.drain(); return }
                self.next=nil
                self.seeking=false
                if !ok { self.running=false; self.failed=true; return }
                if self.running { self.player.rate=self.speed }
                else { self.showFrame() }
            }
        }
    }
    func reveal(_ clip:Int?) {
        guard !revealed,clip.map({group.clips.indices.contains($0)}) ?? true else {return}
        if running { toggle() }
        picked=clip
        revealed=true
        if let clip { select(clip) }
    }
}

final class ScreeningSurface:NSView {
    override func makeBackingLayer() -> CALayer { AVPlayerLayer() }
    var screen:AVPlayerLayer? { layer as? AVPlayerLayer }
}

private struct ScreeningVideo:NSViewRepresentable {
    let player:AVPlayer
    func makeNSView(context:Context) -> ScreeningSurface {
        let surface=ScreeningSurface()
        surface.wantsLayer=true
        surface.screen?.videoGravity = .resizeAspect
        surface.screen?.player=player
        return surface
    }
    func updateNSView(_ surface:ScreeningSurface,context:Context) {
        if surface.screen?.player !== player { surface.screen?.player=player }
    }
    static func dismantleNSView(_ surface:ScreeningSurface,coordinator:()) { surface.screen?.player=nil }
}

struct CombatScreeningView:View {
    @StateObject private var film:ScreeningPlayer
    @Environment(\.dismiss) private var dismiss
    let russian:Bool
    let palette:Palette
    init(group:CombatScreening,russian:Bool,palette:Palette) {
        _film=StateObject(wrappedValue:ScreeningPlayer(group))
        self.russian=russian
        self.palette=palette
    }
    private func tr(_ ru:String,_ en:String) -> String { russian ? ru:en }
    private var width:CGFloat {
        let bounds=NSScreen.main?.visibleFrame.size ?? CGSize(width:1280,height:800)
        return min(1120,bounds.width-82,max(690,(bounds.height-225)*16/9))
    }
    private var clips:[CombatScreening.Clip] { film.group.clips }
    private func name(_ i:Int) -> String {
        if !film.revealed { return tr("Дубль ","Take ")+String(i+1) }
        return clips[i].title+"  ·  "+clips[i].version
    }
    private var top:some View {
        HStack(spacing:10) {
            Image(systemName:film.revealed ? "eye":"eye.slash").foregroundStyle(palette.accent)
            Text(film.revealed ? tr("Все дубли","All takes"):tr("Сравнение вслепую","Blind comparison"))
                .font(.headline)
            Spacer()
            if !film.revealed {
                Text(tr("Порядок случайный","Random order")).foregroundStyle(palette.muted)
            }
            Button(tr("Закрыть","Close")) { dismiss() }.keyboardShortcut(.cancelAction)
        }.padding(.horizontal,16).frame(height:48)
    }
    private var panel:some View {
        ZStack {
            Color.black
            ScreeningVideo(player:film.player).allowsHitTesting(false)
            if let image=film.still { Image(nsImage:image).resizable().scaledToFit().allowsHitTesting(false) }
            if film.failed {
                Text(tr("Не удалось проверить записи. Снимите дубли заново.","Couldn’t verify these recordings. Record new takes."))
                    .foregroundStyle(.white)
            } else if !film.ready {
                ProgressView().controlSize(.small)
            }
        }
        .aspectRatio(film.group.size.width/film.group.size.height,contentMode:.fit)
        .contentShape(Rectangle()).onTapGesture {film.toggle()}
        .accessibilityLabel(tr("Смотреть или поставить на паузу","Play or pause"))
    }
    private var transport:some View {
        HStack(spacing:12) {
            Button { film.seek(0,resume:true) } label: { Image(systemName:"backward.end.fill") }
                .help(tr("Смотреть все сначала","Play all from start"))
            Button(action:film.toggle) {
                Image(systemName:film.running ? "pause.fill":"play.fill").frame(width:16)
            }.keyboardShortcut(.space,modifiers:[])
                .help(tr("Воспроизведение или пауза","Play or pause"))
            Text(String(format:"%03d",film.frame)).monospacedDigit().foregroundStyle(palette.muted)
            Button {film.move(film.frame-1)} label: { Image(systemName:"backward.frame.fill") }
                .disabled(film.frame<=0).keyboardShortcut(.leftArrow,modifiers:[])
                .help(tr("Предыдущий кадр","Previous frame"))
            Slider(value:Binding(get:{Double(film.frame)},set:{film.move(Int($0.rounded()))}),
                   in:0...Double(max(1,film.group.frames-1)),step:1)
                .accessibilityLabel(tr("Кадр дубля","Take frame"))
            Button {film.move(film.frame+1)} label: { Image(systemName:"forward.frame.fill") }
                .disabled(film.frame>=film.group.frames-1).keyboardShortcut(.rightArrow,modifiers:[])
                .help(tr("Следующий кадр","Next frame"))
            Button {film.move(film.group.hit)} label: {
                Label(tr("К удару","Impact"),systemImage:"scope").foregroundStyle(.orange)
            }.fixedSize()
            Picker("",selection:Binding(get:{film.speed},set:{film.setSpeed($0)})) {
                Text("¼").tag(Float(0.25))
                Text("½").tag(Float(0.5))
                Text("1×").tag(Float(1))
            }.pickerStyle(.segmented).labelsHidden().frame(width:120)
                .help(tr("Скорость просмотра","Playback rate"))
            Button { film.muted.toggle() } label: {
                Image(systemName:film.muted ? "speaker.slash.fill":"speaker.wave.2.fill").frame(width:22)
            }.help(tr("Звук","Sound"))
        }.buttonStyle(.plain).padding(.horizontal,18).frame(height:46)
    }
    private var choices:some View {
        HStack(spacing:7) {
            ForEach(clips.indices,id:\.self) { i in
                Button { film.select(i) } label: {
                    HStack(spacing:6) {
                        if film.picked==i { Image(systemName:"star.fill").foregroundStyle(.orange) }
                        Text(name(i)).font(.system(size:13,weight:.medium))
                            .lineLimit(1).minimumScaleFactor(0.9)
                    }.frame(maxWidth:.infinity,minHeight:31)
                        .background(film.selected==i ? palette.selected:palette.raised,in:RoundedRectangle(cornerRadius:7))
                        .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(film.selected==i ? palette.accent:palette.border,lineWidth:1))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).help(name(i))
            }
        }.padding(.horizontal,14)
    }
    private var verdict:some View {
        HStack(spacing:12) {
            if film.revealed {
                if let picked=film.picked { Text(tr("Ваш выбор  ·  ","Your pick  ·  ")+name(picked)).foregroundStyle(palette.accent) }
                else { Text(tr("Без предпочтения","No preference")).foregroundStyle(palette.muted) }
                Spacer()
                Text(tr("Постановка в игре не изменилась","Game settings unchanged")).foregroundStyle(palette.muted)
            } else {
                Text(tr("Где лучше чувствуется вес удара?","Which impact feels more convincing?"))
                Spacer()
                Button(tr("Не вижу разницы","No difference")) { film.reveal(nil) }
                Button(tr("Выбираю дубль ","Choose take ")+String(film.selected+1)) {
                    film.reveal(film.selected)
                }.buttonStyle(.borderedProminent)
            }
        }.lineLimit(1).padding(.horizontal,16).frame(height:49)
    }
    var body:some View {
        VStack(spacing:0) {
            top
            panel
            Group {
                transport
                choices
                verdict
            }.disabled(!film.ready || film.failed)
        }
        .frame(width:width)
        .background(palette.panel).foregroundStyle(palette.text).tint(palette.accent)
        .preferredColorScheme(palette.dark ? .dark:.light)
        .task {
            await film.prepare()
            #if CAPTURE
            if let raw=ProcessInfo.processInfo.environment["TF_CAPTURE_SCREENING_FRAME"], let frame=Int(raw) {
                for _ in 0..<90 where !film.ready { try? await Task.sleep(nanoseconds:23_000_000) }
                film.muted=true
                film.move(frame)
                if ProcessInfo.processInfo.environment["TF_CAPTURE_REVEAL"]=="1" { film.reveal(0) }
            }
            #endif
        }
        .onDisappear { film.stop() }
    }
}
