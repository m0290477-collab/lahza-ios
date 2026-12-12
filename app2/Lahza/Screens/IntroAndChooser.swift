import AVFoundation
import SwiftUI
import UIKit

// MARK: - intro film (E1–E4): the camera's own 3D self-assembly film, then the chooser on the world's stage

final class IntroDirector: ObservableObject {
    enum Phase { case loading, film, endCard, gate, choose }
    @Published var phase: Phase = .film
    @Published var shown = false
    @Published var fade: Double = 1
    let player = AVPlayer()
    private(set) var variant = "funny"
    private var observers: [Any] = []
    private var endObserver: NSObjectProtocol?
    private var statusObs: NSKeyValueObservation?
    private var started = false
    private var done = false

    func appear(pickerOnly: Bool) {
        Feedback.shared.prepare()
        Feedback.shared.wake()
        if pickerOnly { phase = .choose; return }
        let films = FilmStore.shared
        if let forced = LaunchArgs.value("-intro-variant"), films.catalog.contains(forced) {
            variant = forced
        } else if let mine = WorldStore.shared.savedID, films.catalog.contains(mine) {
            variant = mine
        } else {
            variant = films.bundled.sorted().first ?? "funny"
        }
        if let url = films.url(variant) {
            play(url)
        } else {
            phase = .loading
            let want = variant
            films.fetch(want, urgent: true) { [weak self] ok in
                guard let self, self.phase == .loading else { return }
                if ok, let u = films.url(want) {
                    self.phase = .film
                    self.play(u)
                } else if let fb = films.bundled.sorted().first, let u = films.url(fb) {
                    self.variant = fb
                    self.phase = .film
                    self.play(u)
                } else {
                    withAnimation(.easeInOut(duration: 0.25)) { self.phase = .choose }
                }
            }
        }
    }

    func skipLoading() { if phase == .loading { withAnimation { phase = .choose } } }

    private func play(_ url: URL) {
        release()
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 24
        player.automaticallyWaitsToMinimizeStalling = false
        player.replaceCurrentItem(with: item)
        // haptics on the film's clock (intro_<id>.json)
        if let j = Bundle.main.url(forResource: "intro_\(variant)", withExtension: "json"), let d = try? Data(contentsOf: j),
           let arr = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] {
            var byTime: [(Double, Feel)] = []
            for e in arr { if let t = e["t"] as? Double, let f = (e["feel"] as? String).flatMap(Feel.init(rawValue:)) { byTime.append((t, f)) } }
            let times = byTime.map { NSValue(time: CMTime(seconds: $0.0, preferredTimescale: 600)) }
            if !times.isEmpty {
                observers.append(player.addBoundaryTimeObserver(forTimes: times, queue: .main) { [weak self] in
                    guard let self else { return }
                    let now = self.player.currentTime().seconds
                    if let ev = byTime.min(by: { abs($0.0 - now) < abs($1.0 - now) }) { Feedback.shared.hapticOnly(ev.1) }
                })
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in self?.ended() }
        statusObs = item.observe(\.status, options: [.new]) { [weak self] it, _ in
            guard it.status == .readyToPlay else { return }
            DispatchQueue.main.async { self?.player.preroll(atRate: 1) { _ in DispatchQueue.main.async { self?.start() } } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.start() }
    }

    private func start() {
        guard !started, phase == .film else { return }
        started = true
        player.play()
        withAnimation(.easeOut(duration: 0.25)) { shown = true }
    }

    private func ended() {
        guard phase == .film else { return }
        Feedback.shared.play(.chime, intensity: 0.6)
        // R2 (E2, E6): the film cross-fades (250 ms) into an end card with a different sample print each time,
        // then the ~1.5 s portal gate opens onto the chooser
        withAnimation(.easeInOut(duration: 0.25)) { phase = .endCard }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.release() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.1) { [weak self] in
            guard let self, self.phase == .endCard else { return }
            Feedback.shared.play(.whoosh, intensity: 0.7)
            self.phase = .gate
        }
    }

    func gateDone() {
        guard phase == .gate else { return }
        withAnimation(.easeOut(duration: 0.2)) { phase = .choose }
    }

    /// The next sample print for the end card (rotates on every showing, never the same twice in a row).
    static func nextSample() -> UIImage? {
        let urls = (Bundle.main.urls(forResourcesWithExtension: "jpg", subdirectory: nil) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("sample_") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !urls.isEmpty else { return nil }
        let key = "intro.endcard.index"
        let i = (UserDefaults.standard.integer(forKey: key) + 1) % urls.count
        UserDefaults.standard.set(i, forKey: key)
        return UIImage(contentsOfFile: urls[i].path)
    }

    func release() {
        player.pause()
        for o in observers { player.removeTimeObserver(o) }
        observers.removeAll()
        statusObs = nil
        if let e = endObserver { NotificationCenter.default.removeObserver(e); endObserver = nil }
        player.replaceCurrentItem(with: nil)
    }
}

struct IntroPlayerView: UIViewRepresentable {
    let player: AVPlayer
    final class V: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var pl: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    func makeUIView(context: Context) -> V {
        let v = V()
        v.pl.player = player
        v.pl.videoGravity = .resizeAspectFill
        v.backgroundColor = .black
        return v
    }
    func updateUIView(_ uiView: V, context: Context) {}
}

struct IntroFlow: View {
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var router: Router
    @StateObject private var director = IntroDirector()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch director.phase {
            case .film:
                IntroPlayerView(player: director.player)
                    .ignoresSafeArea()
                    .opacity(director.shown ? 1 : 0)
                    .accessibilityElement()
                    .accessibilityIdentifier("intro.video")
                    .accessibilityLabel("Intro film")
                    .accessibilityValue(director.variant)
            case .loading:
                VStack(spacing: 18) {
                    ProgressView().tint(.white)
                    Text(verbatim: "Preparing the film").font(.system(.subheadline).weight(.medium)).foregroundStyle(.white.opacity(0.75))
                    Button("Go to the cameras") { director.skipLoading() }.foregroundStyle(.white.opacity(0.8))
                        .accessibilityIdentifier("intro.loading.skip")
                }
                .accessibilityIdentifier("intro.loading")
            case .endCard:
                IntroEndCard()
                    .transition(.opacity)
            case .gate:
                PortalGate { director.gateDone() }
                    .transition(.opacity)
            case .choose:
                ChooserScreen(returning: router.introReturning) { id in
                    director.release()
                    model.introFinished(worldID: id)
                }
                .transition(.opacity)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("intro.view")
        .onAppear {
            director.appear(pickerOnly: router.introPickerOnly || router.introReturning)
            if LaunchArgs.uiTesting && LaunchArgs.has("--intro-auto") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { director.skipLoading() }
            }
        }
        .onDisappear { director.release() }
    }
}

// MARK: - chooser (E5): one camera per swipe, centred, on the world's stage

struct ChooserScreen: View {
    let returning: Bool
    let done: (String) -> Void
    @EnvironmentObject var store: WorldStore
    @EnvironmentObject var model: CameraControls
    @State private var index = 0
    @State private var lastStep: CFTimeInterval = 0
    @State private var drag: CGFloat = 0

    private let all = WorldCatalog.all

    var body: some View {
        let w = all[index]
        GeometryReader { g in
            ZStack {
                WorldBackdrop()
                VStack(spacing: 10) {
                    Text(verbatim: "Choose your camera").font(W.display(26)).foregroundStyle(W.onBackdrop)
                        .padding(.top, Insets.current.top + 6)
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: groupName(w.group)).font(W.font(12, .semibold)).tracking(1.4).foregroundStyle(W.onBackdrop.opacity(0.75))
                    ZStack {
                        StageView(kind: w.parts.chooserStage)
                            .frame(width: g.size.width * 0.8, height: 60)
                            .offset(y: g.size.height * 0.27)
                        CameraShowcase()
                            .frame(width: g.size.width * 0.66, height: g.size.height * 0.56)
                            .offset(x: drag * 0.4)
                            .id(w.id)
                            .transition(.asymmetric(insertion: .scale(scale: 0.92).combined(with: .opacity), removal: .opacity))
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 14)
                        .onChanged { v in drag = v.translation.width }
                        .onEnded { v in
                            let dx = v.translation.width
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { drag = 0 }
                            if dx < -40 { step(1) } else if dx > 40 { step(-1) }
                        })
                    .onTapGesture { confirm() }
                    HStack(spacing: 18) {
                        arrow("chevron.left", id: "intro.prev") { step(-1) }
                        VStack(spacing: 2) {
                            Text(verbatim: "N°\(w.number)").font(W.font(12, .semibold)).foregroundStyle(W.onBackdrop.opacity(0.75))
                            Text(verbatim: w.name).font(W.display(28)).foregroundStyle(W.onBackdrop).lineLimit(1).minimumScaleFactor(0.6)
                        }
                        .frame(minWidth: 150)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("intro.name")
                        .accessibilityValue(w.id)
                        arrow("chevron.right", id: "intro.next") { step(1) }
                    }
                    Dots(count: all.count, index: index)
                    WorldPill(title: "Use \(w.name)", icon: "checkmark") { confirm() }
                        .accessibilityIdentifier("intro.confirm")
                        .padding(.bottom, max(Insets.current.bottom, 14) + 6)
                }
                .padding(.horizontal, 18)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            let pick = LaunchArgs.uiTesting ? LaunchArgs.value("-chooser-pick") : nil
            index = WorldCatalog.index(of: pick ?? store.world.id)
            store.preview(all[index].id)
            if LaunchArgs.uiTesting && LaunchArgs.has("--intro-auto") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { confirm() }
            }
        }
    }

    private func groupName(_ g: ThemeWorld.WorldGroup) -> String {
        switch g { case .classic: return "CLASSICS"; case .mood: return "MOODS"; case .occasion: return "OCCASIONS" }
    }

    /// Exactly one camera per swipe / tap, never two (E5).
    private func step(_ d: Int) {
        let now = CACurrentMediaTime()
        guard now - lastStep > 0.22 else { return }
        lastStep = now
        MainLag.shared.mark("theme")
        withAnimation(W.spring) { index = (index + d + all.count) % all.count }
        store.preview(all[index].id)
        Feedback.shared.play(.theme)
    }

    private func confirm() {
        Feedback.shared.play(.snap)
        done(all[index].id)
    }

    private func arrow(_ icon: String, id: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Image(systemName: icon) }
            .buttonStyle(WorldButtonStyle(size: 46, tone: .panel, feel: nil))
            .accessibilityIdentifier(id)
            .accessibilityLabel(icon == "chevron.left" ? "Previous camera" : "Next camera")
    }
}

struct Dots: View {
    let count: Int
    let index: Int
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<count, id: \.self) { i in
                Circle().fill(W.onBackdrop.opacity(i == index ? 0.95 : 0.3)).frame(width: i == index ? 7 : 4, height: i == index ? 7 : 4)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The world's stage under the camera in the chooser: turntable, shelf, velvet tray, podium, ring box.
struct StageView: View {
    let kind: ChooserStage
    var body: some View {
        let c = PartColors(WorldStore.shared)
        Group {
            switch kind {
            case .shelf: RoundedRectangle(cornerRadius: 4).fill(LinearGradient(colors: [c.trim.tone(0.1).color, c.trim.tone(-0.35).color], startPoint: .top, endPoint: .bottom)).frame(height: 18)
            case .tray, .ringbox: Capsule().fill(RadialGradient(colors: [c.lens.tone(0.1).color, c.lens.tone(-0.4).color], center: .center, startRadius: 4, endRadius: 160)).frame(height: 40)
            case .podium: RoundedRectangle(cornerRadius: 6).fill(LinearGradient(colors: [Color(white: 0.92), Color(white: 0.7)], startPoint: .top, endPoint: .bottom)).frame(height: 50)
            case .turntable: Ellipse().fill(LinearGradient(colors: [c.buttons.tone(0.15).color, c.buttons.tone(-0.3).color], startPoint: .top, endPoint: .bottom)).frame(height: 44)
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 10, y: 8)
        .accessibilityHidden(true)
    }
}

/// The current world's camera drawn as a showcase (no live preview, no touch), for the chooser and Customize.
struct CameraShowcase: View {
    var zoom: Control? = nil
    @EnvironmentObject var store: WorldStore

    var body: some View {
        GeometryReader { g in
            let canvas = VariantGeometry.canvas
            let k = min(g.size.width / 342, g.size.height / 760)
            let places = VariantGeometry.places(store.world.variant)
            let ox = (g.size.width - canvas.width * k) / 2, oy = (g.size.height - canvas.height * k) / 2 + 30 * k
            let map: (CGRect) -> CGRect = { r in CGRect(x: ox + r.minX * k, y: oy + r.minY * k, width: r.width * k, height: r.height * k) }
            let focus = zoom.flatMap { places[$0] }.map(map)
            let z: CGFloat = focus == nil ? 1 : 1.9
            CameraBodyView(k: k, map: map, places: places)
                .frame(width: g.size.width, height: g.size.height)
                .scaleEffect(z, anchor: focus.map { UnitPoint(x: $0.midX / max(1, g.size.width), y: $0.midY / max(1, g.size.height)) } ?? .center)
                .environment(\.lahzaShowcase, true)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .animation(W.spring, value: zoom)
        }
    }
}

// MARK: - Customize (C7): colour per part, the part zooms in, the PRO drawer closes on entering

struct CustomizeScreen: View {
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var router: Router
    @EnvironmentObject var store: WorldStore
    @State private var slot: PaintSlot = .body
    @State private var custom: Color = .white

    private let palette: [RGB] = [
        RGB(0.937, 0.525, 0.463), RGB(0.85, 0.33, 0.48), RGB(0.93, 0.25, 0.24), RGB(0.98, 0.52, 0.20), RGB(0.99, 0.79, 0.29), RGB(0.99, 0.86, 0.47),
        RGB(0.55, 0.82, 0.71), RGB(0.42, 0.65, 0.40), RGB(0.18, 0.64, 0.64), RGB(0.553, 0.722, 0.902), RGB(0.26, 0.42, 0.78), RGB(0.73, 0.65, 0.90),
        RGB(0.995, 0.98, 0.95), RGB(0.973, 0.933, 0.863), RGB(0.86, 0.78, 0.66), RGB(0.60, 0.44, 0.33), RGB(0.36, 0.37, 0.41), RGB(0.16, 0.16, 0.18),
    ]

    var body: some View {
        ZStack {
            WorldBackdrop()
            VStack(spacing: 12) {
                HStack {
                    Button { router.showCustomize = false } label: { Image(systemName: "xmark") }
                        .buttonStyle(WorldButtonStyle(size: 44, tone: .panel, feel: .pop))
                        .accessibilityIdentifier("customize.cancel").accessibilityLabel("Close")
                    Spacer()
                    Text(verbatim: "Customize").font(W.display(24)).foregroundStyle(W.onBackdrop)
                    Spacer()
                    Button { store.resetPaint(); Feedback.shared.play(.whoosh) } label: { Image(systemName: "arrow.counterclockwise") }
                        .buttonStyle(WorldButtonStyle(size: 44, tone: .panel, feel: nil))
                        .accessibilityIdentifier("customize.reset").accessibilityLabel("Reset colours")
                }
                .padding(.top, Insets.current.top)
                CameraShowcase(zoom: zoomTarget)
                    .frame(maxHeight: .infinity)
                    .clipped()
                    .accessibilityIdentifier("customize.preview")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(PaintSlot.allCases) { s in
                            Button { slot = s; Feedback.shared.play(.knob, intensity: 0.7) } label: {
                                Text(verbatim: s.title).font(W.font(14, .semibold))
                                    .foregroundStyle(slot == s ? W.onAccent : W.ink)
                                    .padding(.horizontal, 14).frame(minHeight: 44)
                                    .background(Capsule().fill(slot == s ? W.accent : W.card))
                            }
                            .buttonStyle(SquishStyle())
                            .accessibilityIdentifier("customize.tab.\(s.rawValue)")
                            .accessibilityAddTraits(slot == s ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 4)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 9), spacing: 8) {
                    ForEach(palette.indices, id: \.self) { i in
                        let on = store.color(slot) == palette[i]
                        Button { store.paint(slot, palette[i]); Feedback.shared.play(.paint, intensity: 0.7) } label: {
                            Circle().fill(palette[i].color)
                                .overlay(Circle().strokeBorder(on ? W.accentText : Color.black.opacity(0.2), lineWidth: on ? 3 : 1))
                                .frame(height: 30)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(SquishStyle())
                        .accessibilityIdentifier("customize.swatch.\(i)")
                    }
                }
                HStack {
                    ColorPicker(selection: Binding(get: { store.color(slot).color }, set: { store.paint(slot, RGB($0)) }), supportsOpacity: false) {
                        Text(verbatim: "Any colour").font(W.font(14, .semibold)).foregroundStyle(W.ink)
                    }
                    .accessibilityIdentifier("customize.wheel")
                    Spacer()
                    WorldPill(title: "Done", icon: "checkmark") { Feedback.shared.play(.snap); router.showCustomize = false }
                        .accessibilityIdentifier("customize.done")
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(W.panel))
                .padding(.bottom, max(Insets.current.bottom, 10))
            }
            .padding(.horizontal, 16)
        }
        .ignoresSafeArea()
        .onAppear { if model.drawerOpen { model.setDrawer(false) } }
        .accessibilityIdentifier("customize.view")
    }

    private var zoomTarget: Control? {
        switch slot {
        case .body: return nil
        case .trim, .buttons: return .album
        case .bezel, .lens: return .shutter
        case .dial: return .look
        }
    }
}


/// E2: the film's hand-off card: the camera's own print frame holding a different sample each time, developing.
struct IntroEndCard: View {
    @EnvironmentObject var store: WorldStore
    @State private var image: UIImage? = IntroDirector.nextSample()
    @State private var develop = 0.0
    @State private var lift = false

    var body: some View {
        ZStack {
            WorldBackdrop()
            PrintCard(image: image, develop: develop, width: 250, frame: PrintFrame.forWorld(store.world))
                .rotationEffect(.degrees(lift ? -3 : 2))
                .scaleEffect(lift ? 1 : 0.92)
                .shadow(color: .black.opacity(0.35), radius: 16, y: 12)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("intro.endcard")
        .accessibilityLabel("Your first print")
        .onAppear {
            Feedback.shared.play(.printSlide, intensity: 0.7)
            withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) { lift = true }
            withAnimation(.easeOut(duration: 1.8)) { develop = 1 }
        }
    }
}

/// E6: the ~1.5 s portal: an iris of the camera's own colours opens from the centre onto the chooser.
struct PortalGate: View {
    let done: () -> Void
    @EnvironmentObject var store: WorldStore
    @State private var open = 0.0

    var body: some View {
        GeometryReader { g in
            let r = hypot(g.size.width, g.size.height) / 2
            ZStack {
                W.backdrop
                ForEach(0..<8, id: \.self) { i in
                    IrisBlade()
                        .fill(LinearGradient(colors: [W.accent.opacity(0.95), W.ink.opacity(0.9)], startPoint: .top, endPoint: .bottom))
                        .frame(width: r * 1.2, height: r * 1.2)
                        .offset(x: r * 0.35 + r * open * 0.9)
                        .rotationEffect(.degrees(Double(i) * 45 + open * 70))
                        .position(x: g.size.width / 2, y: g.size.height / 2)
                }
                Circle().strokeBorder(W.accent, lineWidth: 3)
                    .frame(width: r * 2 * open, height: r * 2 * open)
                    .position(x: g.size.width / 2, y: g.size.height / 2)
                    .opacity(1 - open)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityIdentifier("intro.gate")
        .onAppear {
            Feedback.shared.play(.lensClunk, intensity: 0.8)
            withAnimation(.easeInOut(duration: 1.3)) { open = 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.45) { done() }
        }
    }
}

struct IrisBlade: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.midX, y: r.minY - r.height * 0.1))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.midY), control: CGPoint(x: r.midX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}
