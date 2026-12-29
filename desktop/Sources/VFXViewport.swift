import AppKit
import MetalKit
import SwiftUI

// Only this view bridges AppKit. SwiftUI owns the document, time and camera.
// MTKView renders on demand while paused, then on transport ticks at playback.
final class VFXMetalView: MTKView {
    weak var studio: VFXStudio?
    private var keys: Any?
    private var session: NSObjectProtocol?
    private var hasError = false
    #if CAPTURE
    private(set) var renderedFrames = 0
    #endif

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let keys { NSEvent.removeMonitor(keys); self.keys = nil }
        if let session { NotificationCenter.default.removeObserver(session); self.session = nil }
        guard let window else { return }
        // Handle transport keys only in this window. Text editing, menu key
        // equivalents and sheets keep the responder chain's normal behavior.
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let studio = self.studio, let win = self.window, win.isKeyWindow,
                  win.attachedSheet == nil, event.window === win, !(win.firstResponder is NSTextView),
                  event.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty
            else { return event }
            switch event.keyCode {
            case 49:
                if !event.isARepeat { studio.transport.toggle() }
            case 123, 124:
                guard !studio.generating, let timeline = studio.package?.timeline else { return event }
                studio.transport.step(timeline, forward: event.keyCode == 124)
            default: return event
            }
            return nil
        }
        session = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                                          object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if self?.window?.occlusionState.contains(.visible) == false { self?.studio?.transport.pause() }
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !hasError, let studio, let renderer = studio.renderer, let pack = studio.displayPackage,
              let drawable = currentDrawable else { return }
        do {
            try renderer.draw(pack, effect: studio.displayRecipe, clock: studio.displayTime(studio.transport.seconds),
                              camera: studio.camera, target: drawable.texture, drawable: drawable)
            #if CAPTURE
            renderedFrames += 1
            #endif
        } catch {
            hasError = true
            DispatchQueue.main.async {
                studio.transport.pause()
                studio.renderError = studio.message(error)
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if event.clickCount == 2, let studio { studio.camera.fit(studio.recipe) }
    }
    override func mouseDragged(with event: NSEvent) { studio?.camera.rotate(dx: event.deltaX, dy: event.deltaY) }
    override func scrollWheel(with event: NSEvent) {
        let factor = event.hasPreciseScrollingDeltas ? 0.006 : 0.09
        studio?.camera.magnify(event.scrollingDeltaY * factor)
    }
    override func magnify(with event: NSEvent) { studio?.camera.magnify(event.magnification) }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
}

private struct VFXSurface: NSViewRepresentable {
    @ObservedObject var studio: VFXStudio
    let renderer: VFXRenderer
    @ObservedObject var clock: VFXTransport

    func makeNSView(context: Context) -> VFXMetalView {
        let view = VFXMetalView(frame: .zero, device: renderer.device)
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.colorPixelFormat = .bgra8Unorm_srgb
        view.autoResizeDrawable = true
        view.studio = studio
        view.setAccessibilityLabel(studio.ui("Трёхмерный просмотр"))
        return view
    }

    func updateNSView(_ view: VFXMetalView, context: Context) {
        view.studio = studio
        view.needsDisplay = true
    }
}

#if CAPTURE
// NSView.cacheDisplay cannot capture a CAMetalLayer. Draw the identical
// Metal passes into an offscreen texture for the repository's screenshot tool.
private struct VFXCaptureSurface: View {
    @EnvironmentObject private var studio: VFXStudio
    @ObservedObject var clock: VFXTransport
    let renderer: VFXRenderer
    let package: VFXPackage

    var body: some View {
        GeometryReader { geo in
            if geo.size.width > 1, geo.size.height > 1,
               let frame = try? renderer.snapshot(package, effect: studio.displayRecipe,
                    clock: studio.displayTime(clock.seconds), camera: studio.camera,
                    width: Int(geo.size.width*2), height: Int(geo.size.height*2)) {
                Image(decorative: frame, scale: 2, orientation: .up).resizable()
            }
        }
    }
}
#endif

struct VFXViewport: View {
    @EnvironmentObject private var studio: VFXStudio
    @Environment(\.palette) private var p
    @StudioState private var rename = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button { rename = true } label: {
                    HStack(spacing: 7) {
                        Text(studio.name).font(.system(size: 20, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.82)
                        Image(systemName: "pencil").font(.system(size: 12, weight: .medium)).foregroundStyle(p.muted)
                    }
                }
                .buttonStyle(.plain).help(studio.ui("Переименовать эффект"))
                .popover(isPresented: $rename) { VFXNameField() }
                Spacer(minLength: 0)
                if studio.recipe.timeline.flight > 0 {
                    HStack(spacing: 2) {
                        cameraOption(false, "Крупно")
                        cameraOption(true, "Полёт")
                    }.padding(3).background(p.raised, in: RoundedRectangle(cornerRadius: 8))
                    Divider().frame(height: 20).padding(.horizontal, 4)
                }
                HStack(spacing: 0) {
                    Menu {
                        Text(studio.ui("Только в просмотре"))
                        ForEach(VFXLayer.allCases, id: \.self) { layer in
                            Toggle(studio.ui(layer.title), isOn: Binding(
                                get: { studio.camera.layers.contains(layer) },
                                set: { on in
                                    if on { studio.camera.layers.insert(layer) }
                                    else { studio.camera.layers.remove(layer) }
                                }
                            ))
                        }
                        Divider()
                        Button(studio.ui("Показать всё")) { studio.camera.layers = Set(VFXLayer.allCases) }
                    } label: {
                        Image(systemName: "square.3.layers.3d")
                            .foregroundStyle(studio.camera.layers.count == VFXLayer.allCases.count ? p.muted : p.accent)
                            .frame(width: 31, height: 32)
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .help(studio.ui("Видимость слоёв в просмотре"))
                    IconButton(icon: "grid", title: studio.ui("Сетка"), selected: studio.camera.grid) { studio.camera.grid.toggle() }
                    IconButton(icon: studio.camera.light ? "moon" : "sun.max",
                               title: studio.ui(studio.camera.light ? "Тёмный фон" : "Светлый фон")) { studio.camera.light.toggle() }
                    IconButton(icon: "viewfinder", title: studio.ui("Вписать эффект и вернуть камеру")) { studio.camera.fit(studio.recipe) }
                }
            }.frame(height: 57)
            ZStack {
                Rectangle().fill(p.viewport)
                if let issue = studio.renderError {
                    VStack(spacing: 11) {
                        Image(systemName: "exclamationmark.triangle").font(.title2).foregroundStyle(.orange)
                        Text(issue).font(.system(size: 12)).lineLimit(5).textSelection(.enabled).multilineTextAlignment(.center)
                        Button(studio.ui("Повторить"), action: studio.retry).buttonStyle(ForgeButton(primary: false))
                    }.padding(24)
                } else if let renderer = studio.renderer, let package = studio.displayPackage {
                    #if CAPTURE
                    if ProcessInfo.processInfo.environment["TF_CAPTURE_LIVE_METAL"] == "1" {
                        VFXSurface(studio: studio, renderer: renderer, clock: studio.transport)
                    } else {
                        VFXCaptureSurface(clock: studio.transport, renderer: renderer, package: package)
                    }
                    #else
                    VFXSurface(studio: studio, renderer: renderer, clock: studio.transport)
                    #endif
                    overlays.onAppear { studio.playOnFirstAppearance() }
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(p.border) }
        }
    }

    private func cameraOption(_ path: Bool, _ title: String) -> some View {
        let current = studio.camera.path == path
        return Button { studio.camera.path = path } label: {
            Text(studio.ui(title)).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                .foregroundStyle(current ? p.accent : p.muted)
                .padding(.horizontal, 10).frame(height: 24)
                .background(current ? p.selected : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        }.buttonStyle(.plain).help(studio.ui(path ? "Камера показывает весь путь" : "Камера следует за эффектом"))
    }

    private var overlays: some View {
        VStack {
            HStack {
                if studio.generating {
                    Label(studio.ui("Расчёт эффекта"), systemImage: "hourglass")
                        .padding(7).background(.black.opacity(0.50), in: Capsule())
                }
                if studio.camera.layers.count != VFXLayer.allCases.count {
                    Button { studio.camera.layers = Set(VFXLayer.allCases) } label: {
                        Label(studio.ui("Показать все слои"), systemImage: "eye.slash")
                            .padding(7).background(.black.opacity(0.50), in: Capsule())
                    }.buttonStyle(.plain)
                }
                Spacer()
                if studio.recipe != studio.source && studio.originalPackage != nil {
                    Text(studio.ui(studio.comparing ? "Исходный" : "До"))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(studio.comparing ? Color.black.opacity(0.84) : .black.opacity(0.47), in: Capsule())
                        .contentShape(Capsule())
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { _ in studio.comparing = true }
                            .onEnded { _ in studio.comparing = false })
                        .help(studio.ui("Удерживайте, чтобы увидеть исходный эффект"))
                }
            }.foregroundStyle(Color.white)
            Spacer()
            HStack {
                Label(studio.ui("Перетаскивание — поворот   ·   Прокрутка — масштаб"), systemImage: "hand.draw")
                    .foregroundStyle(studio.camera.light ? Color.black.opacity(0.66) : .white.opacity(0.70))
                    .allowsHitTesting(false)
                Spacer()
                HStack(spacing: 9) {
                    Button { studio.camera.magnify(-0.15) } label: { Image(systemName: "minus").frame(width: 15, height: 20) }
                    Text("\(Int((studio.camera.zoom*100).rounded()))%").monospacedDigit().frame(minWidth: 32)
                    Button { studio.camera.magnify(0.15) } label: { Image(systemName: "plus").frame(width: 15, height: 20) }
                }.buttonStyle(.plain).foregroundStyle(Color.white).padding(.horizontal, 8).padding(.vertical, 3)
                .background(.black.opacity(0.45), in: Capsule())
            }
        }.font(.system(size: 11, weight: .medium)).padding(12)
    }
}
