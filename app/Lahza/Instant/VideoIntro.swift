import AVFoundation
import CoreImage
import SwiftUI
import UIKit

/// Build 15: the first-launch intro is a pre-rendered 3D video (IntroRender.swift renders it offline), played
/// full screen with AVPlayerLayer. One mood variant is picked at random; its own haptics follow the video clock.
/// Nothing else runs meanwhile (the camera screen is not mounted). Then "Choose your camera" (dark, no
/// countdown, the assembled camera preselected), "This one" confirms.
struct IntroView: View {
    var body: some View {
        // a build without the rendered videos keeps the build-14 animated intro instead of skipping it
        if VideoIntroDirector.available.isEmpty { IntroViewLive() } else { IntroVideoView() }
    }
}

struct IntroVideoView: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var director = VideoIntroDirector()

    var body: some View {
        ZStack {
            Color.black
            if director.phase == .loading {
                FilmLoadingView(director: director)
                    .transition(.opacity)
            } else if director.phase == .video {
                IntroPlayerView(player: director.player)
                    .opacity(director.videoShown ? 1 : 0)
                    .accessibilityElement()
                    .accessibilityIdentifier("intro.video")
                    .accessibilityValue(director.variant)
                // build 27 (owner): the end card's print is a different sample every launch (own photos, each in
                // another camera's frame with its look and decorations), laid over the print baked in the video
                GeometryReader { g in
                    IntroSamplePrint(sample: director.sample, width: g.size.width * 0.70, develop: director.develop)
                        .rotationEffect(.radians(-0.05))
                        .position(x: g.size.width / 2, y: g.size.height * 0.47)
                        .opacity(director.endCard ? 1 : 0)
                        .scaleEffect(director.endCard ? 1 : 0.96)
                        .animation(.easeOut(duration: 0.45), value: director.endCard)
                }
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityIdentifier("intro.sample")
                .accessibilityValue(director.sample.photo)
            } else {
                CameraPicker(director: director)
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .opacity(director.fade)
        .allowsHitTesting(director.fade > 0.99)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("intro.view")
        .onAppear {
            director.appear(replay: model.settings.onboarded, returning: model.introReturning, pickerOnly: model.introPickerOnly) { theme in model.introFinished(theme: theme) }
        }
        .onDisappear { director.teardown() }
    }
}

final class VideoIntroDirector: ObservableObject {
    enum Phase { case loading, video, choose }
    @Published var phase: Phase = .video
    @Published var videoShown = false
    @Published var fade: Double = 1
    @Published var themeID: String
    /// Build 37: the camera the big preview shows. It follows themeID as soon as that body is decoded (off the main
    /// thread), so the previous body stays on screen until the next one can be drawn at once (never blank).
    @Published var shownID: String
    @Published var bump: CGFloat = 1
    /// Build 27: the end card is on screen (the live sample print covers the baked one).
    @Published var endCard = false
    /// Build 29: the live sample print develops from blank to the photo, in step with the print in the 3D intro.
    @Published var develop: Double = 0
    @Published var sample = IntroSample.next()
    let player = AVPlayer()
    let store: ThemeStore
    private(set) var variant = "funny"
    private var chosen: CameraTheme
    private var onDone: ((CameraTheme) -> Void)?
    private var observers: [Any] = []
    private var endObserver: NSObjectProtocol?
    private var statusObs: NSKeyValueObservation?
    private var appearT: CFTimeInterval = 0
    private var startT: CFTimeInterval = 0
    private var log: [[String: Any]] = []
    private var pacer: FramePacer?
    private var finished = false
    private var confirmed = false

    private var auto: Bool { LaunchArgs.has("--intro-demo") || (LaunchArgs.uiTesting && LaunchArgs.has("--intro-auto")) }

    init() {
        let t = Mood.funny.theme
        chosen = t
        store = ThemeStore(local: t)
        themeID = t.id
        shownID = t.id
    }

    /// Bundled variants (intro_<mood>.mp4).
    static var available: [String] {
        // build 30: every camera can have its own film (intro_<camera id>.mp4); the four launch moods first
        let ids = IntroVariant.allCases.map(\.rawValue) + CameraTheme.presets.map(\.id)
        var seen = Set<String>()
        // launch build: films are On-Demand Resources, so "has a film" comes from the catalog, not the bundle
        let films = Set(FilmStore.shared.catalog)
        return ids.filter { seen.insert($0).inserted && films.contains($0) }
    }

    /// Build 17: the four intros take turns (Funny, Luxury, Rage, Love), never the same one twice in a row.
    static let rotation = ["funny", "luxury", "rage", "love"]
    /// Build 29+: variants that ship as the 3D assembly film (23 s, print develops at the end).
    /// Build 30: Luxury, Rage and Love were re-rendered as assembly films too, so every bundled film is one.
    static var assembly: Set<String> { Set(available) }
    static func nextVariant(_ vids: [String]) -> String? {
        let order = rotation.filter { vids.contains($0) } + vids.filter { !rotation.contains($0) }
        guard !order.isEmpty else { return nil }
        let d = UserDefaults.standard
        // the first launch after the new film arrives shows it
        if !d.bool(forKey: "intro.seenAssembly29"), let a = order.first(where: { assembly.contains($0) }) {
            d.set(true, forKey: "intro.seenAssembly29"); d.set(a, forKey: "intro.lastVariant"); return a
        }
        // build 30 (owner): the intro matches the selected camera when that camera has its own film
        if let mine = ThemeStore.shared.savedThemeID, vids.contains(mine), d.bool(forKey: "intro.seenAssembly29") {
            d.set(mine, forKey: "intro.lastVariant"); return mine
        }
        let last = d.string(forKey: "intro.lastVariant")
        let i = last.flatMap { order.firstIndex(of: $0) }.map { ($0 + 1) % order.count } ?? 0
        let v = order[i]
        d.set(v, forKey: "intro.lastVariant")
        return v
    }

    private var returning = false

    func appear(replay: Bool, returning: Bool = false, pickerOnly: Bool = false, done: @escaping (CameraTheme) -> Void) {
        onDone = done
        self.returning = returning
        appearT = CACurrentMediaTime()
        Feedback.shared.prepare()
        Feedback.shared.wake()
        let vids = Self.available
        if let forced = LaunchArgs.value("-intro-variant"), vids.contains(forced) {
            variant = forced
        } else if LaunchArgs.uiTesting, let first = vids.first {
            variant = first
        } else {
            variant = Self.nextVariant(vids) ?? "funny"
        }
        // build 27 (owner): every launch ends on the camera chooser, a returning launch with its saved camera preselected
        if returning {
            // build 54: screenshots can open the chooser on a given (possibly locked) camera
            let pick = LaunchArgs.uiTesting ? LaunchArgs.value("-chooser-pick") : nil
            setChoice(CameraTheme.presets.first(where: { $0.id == pick }) ?? ThemeStore.shared.theme, sound: false)
        } else if let t = CameraTheme.presets.first(where: { $0.id == variant }) { setChoice(t, sound: false)
        } else if let m = Mood(rawValue: variant) { setChoice(m.theme, sound: false) }
        if pickerOnly {
            phase = .choose
            return
        }
        // build 30: an assembly film ends on its own camera's print, so the live print is that camera's sample
        if Self.assembly.contains(variant) { sample = IntroSample.film(variant) }
        log.append(["t": 0, "variant": variant, "feel": Feedback.shared.status])
        let films = FilmStore.shared
        if let url = films.url(variant) {
            play(url)
        } else {
            // launch build: this camera's film is not on the phone yet. Show the camera with a progress ring while
            // it downloads; offline, play a film that is in the app instead (or go on to the chooser).
            phase = .loading
            let want = variant
            films.fetch(want, urgent: true) { [weak self] ok in
                guard let self, !self.finished, self.phase == .loading else { return }
                if ok, let url = films.url(want) {
                    withAnimation(.easeInOut(duration: 0.2)) { self.phase = .video }
                    self.play(url)
                } else if let fallback = films.bundled.sorted().first, let url = films.url(fallback) {
                    self.variant = fallback
                    if Self.assembly.contains(fallback) { self.sample = IntroSample.film(fallback) }
                    withAnimation(.easeInOut(duration: 0.2)) { self.phase = .video }
                    self.play(url)
                } else {
                    withAnimation(.easeInOut(duration: 0.25)) { self.phase = .choose }
                }
            }
        }
    }

    /// Leave the download wait and go on to the chooser (the film keeps downloading for next time).
    func skipLoading() {
        guard phase == .loading else { return }
        withAnimation(.easeInOut(duration: 0.25)) { phase = .choose }
    }

    private func play(_ url: URL) {
        // health audit: a second play (a film that arrived after the loading screen) left the first item's
        // end / status / time observers attached
        releasePlayer()
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 24
        player.automaticallyWaitsToMinimizeStalling = false
        player.replaceCurrentItem(with: item)
        // haptics on the video clock
        if let j = Bundle.main.url(forResource: "intro_\(variant)", withExtension: "json"),
           let d = try? Data(contentsOf: j), let arr = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] {
            var byTime: [(Double, Feel)] = []
            for e in arr { if let t = e["t"] as? Double, let f = (e["feel"] as? String).flatMap(Feel.init(rawValue:)) { byTime.append((t, f)) } }
            let times = byTime.map { NSValue(time: CMTime(seconds: $0.0, preferredTimescale: 600)) }
            if !times.isEmpty {
                let o = player.addBoundaryTimeObserver(forTimes: times, queue: .main) { [weak self] in
                    guard let self else { return }
                    let now = self.player.currentTime().seconds
                    if let ev = byTime.min(by: { abs($0.0 - now) < abs($1.0 - now) }) { Feedback.shared.hapticOnly(ev.1) }
                }
                observers.append(o)
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            self?.videoEnded()
        }
        // preload: play only once the item is ready and prerolled
        statusObs = item.observe(\.status, options: [.new]) { [weak self] it, _ in
            guard it.status == .readyToPlay else { return }
            DispatchQueue.main.async { self?.startWhenPrerolled() }
        }
        // never wait forever
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.startT == 0, self.phase == .video else { return }
            self.start()
        }
    }

    private func startWhenPrerolled() {
        guard startT == 0 else { return }
        player.preroll(atRate: 1) { [weak self] _ in DispatchQueue.main.async { self?.start() } }
    }

    private func start() {
        guard startT == 0, !finished else { return }
        startT = CACurrentMediaTime()
        log.append(["t": startT - appearT, "event": "scene_start"])
        if LaunchArgs.has("--intro-demo") || LaunchArgs.has("--intro-log") || LaunchArgs.uiTesting {
            pacer = FramePacer()
            pacer?.start()
        }
        player.play()
        withAnimation(.easeOut(duration: 0.25)) { videoShown = true }
        let o = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            guard let self else { return }
            let film = Self.assembly.contains(self.variant)
            let at = film ? VideoIntroTiming.endCard : IntroTimeline.endCard + 0.1
            let on = t.seconds >= at
            if on != self.endCard { self.endCard = on }
            let d = film ? min(1, max(0, (t.seconds - at) / VideoIntroTiming.develop)) : 1
            let k = d * d * (3 - 2 * d)
            if abs(k - self.develop) > 0.001 { self.develop = k }
        }
        observers.append(o)
    }

    private func videoEnded() {
        guard phase == .video else { return }
        if let p = pacer {
            p.stop()
            log.append(["event": "pacing", "frames": p.frames, "hitches": p.hitches, "worstMs": p.worstMs, "meanMs": p.meanMs])
        }
        log.append(["t": CACurrentMediaTime() - appearT, "event": "finished"])
        writeLog()
        Feedback.shared.wake()
        withAnimation(.easeInOut(duration: 0.25)) { phase = .choose } // cross-fade <= 250 ms
        Feedback.shared.play(.chime, intensity: 0.6)
        // heat/memory: the picker does not show the video, so free the decoder once the cross-fade is done
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.releasePlayer() }
        if auto {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.choose("love") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in self?.confirm() }
        }
    }

    func choose(_ id: String) {
        guard phase == .choose, !confirmed else { return }
        if id == themeID { Feedback.shared.play(.toggle, intensity: 0.5); return }
        guard let t = CameraTheme.presets.first(where: { $0.id == id }) else { return }
        setChoice(t, sound: true)
    }

    private func setChoice(_ t: CameraTheme, sound: Bool) {
        chosen = t
        themeID = t.id
        if !sound || RealSkin.isReady(t) {
            show(t)
        } else {
            // keep the current body until this one is decoded, then cross-fade (only if it is still the pick)
            RealSkin.prepare(t, urgent: true) { [weak self] in
                guard let self, self.themeID == t.id else { return }
                self.show(t)
            }
        }
        RealSkin.prefetch(around: t.id)
        if sound {
            Feedback.shared.play(.theme)
            withAnimation(.spring(response: 0.18, dampingFraction: 0.5)) { bump = 1.03 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { self?.bump = 1 }
            }
        }
    }

    private func show(_ t: CameraTheme) {
        guard shownID != t.id || store.theme != t else { return }
        store.preview(t)
        withAnimation(.easeInOut(duration: 0.22)) { shownID = t.id }
    }

    func confirm() {
        guard phase == .choose, !confirmed else { return }
        // launch build: a camera locked behind Lahza Pro opens the unlock sheet; after a purchase it is confirmed
        if Pro.shared.isLocked(chosen.id) {
            UnlockPresenter.shared.show(camera: chosen.id) { [weak self] ok in if ok { self?.confirm() } }
            return
        }
        confirmed = true
        finished = true
        Feedback.shared.play(.snap)
        ThemeStore.shared.commit(chosen)
        withAnimation(.easeInOut(duration: 0.25)) { fade = 0 }
        let t = chosen
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.onDone?(t) }
    }

    /// Returning launch: the video ended, fade straight to the camera with the saved colourway.
    private func finishReturning() {
        guard !confirmed else { return }
        confirmed = true
        finished = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.releasePlayer() }
        withAnimation(.easeInOut(duration: 0.25)) { fade = 0 }
        let t = chosen
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.onDone?(t) }
    }

    func teardown() {
        pacer?.stop()
        releasePlayer()
        NotificationCenter.default.removeObserver(self)
    }

    /// Stops playback and drops the item (and its decoder/buffers). Safe to call more than once.
    private func releasePlayer() {
        player.pause()
        for o in observers { player.removeTimeObserver(o) }
        observers.removeAll()
        statusObs = nil
        if let e = endObserver { NotificationCenter.default.removeObserver(e); endObserver = nil }
        player.replaceCurrentItem(with: nil)
    }

    private func writeLog() {
        guard LaunchArgs.has("--intro-demo") || LaunchArgs.has("--intro-log") || LaunchArgs.uiTesting else { return }
        let doc = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let out: [String: Any] = ["appear_to_scene": startT > 0 ? startT - appearT : -1, "events": log]
        if let d = try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted]) {
            try? d.write(to: doc.appendingPathComponent("intro_events.json"))
        }
    }
}

/// AVPlayerLayer, aspect-fill, full screen.
struct IntroPlayerView: UIViewRepresentable {
    let player: AVPlayer
    final class PlayerUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    func makeUIView(context: Context) -> PlayerUIView {
        let v = PlayerUIView()
        v.backgroundColor = .black
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspectFill
        return v
    }
    func updateUIView(_ uiView: PlayerUIView, context: Context) {}
}

/// "Choose your camera" after the video: dark, full screen, the camera preview in the middle (static showcase,
/// dark glass in the viewfinder), the cards below with room at both ends, "This one" to confirm. No countdown.
struct CameraPicker: View {
    @ObservedObject var director: VideoIntroDirector
    @ObservedObject private var pro = Pro.shared
    @EnvironmentObject var model: AppModel
    @State private var centred: String?
    /// Build 37 (owner: "it jumps two at a time"): the strip's scroll position only changes the pick while the
    /// person drags it, and one drag moves exactly one camera; scrolls we start ourselves never pick anything.
    @State private var userScrolling = false
    @State private var dragFrom: String?

    var body: some View {
        GeometryReader { g in
            // Build 54 (owner screenshot): the reader ignores the safe area, so its own insets read 0 and the title
            // sat under the Dynamic Island (looked cut in the middle). Use the window's real insets.
            let win = Insets.current
            let top: CGFloat = max(g.safeAreaInsets.top, win.top) + 12
            let bottom: CGFloat = max(g.safeAreaInsets.bottom, win.bottom) + 8
            let full = g.size
            // a fixed box for the preview, so it never jumps when the card changes
            let previewH: CGFloat = full.height - top - 60 - 210 - bottom
            let s: CGFloat = max(0.3, min(1, previewH / full.height))
            let theme = director.store.theme
            let lay = BodyLayout(size: full, insets: .zero, shape: theme.shape, topper: theme.topper)
            ZStack(alignment: .top) {
                Color.black
                // build 54: an elliptical glow that fades out before its own edges (the old radial one was cut by
                // its frame and read as a dark box behind the camera)
                EllipticalGradient(colors: [theme.color(.body).opacity(0.40), theme.color(.body).opacity(0.12), .clear],
                                   center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                    .frame(width: full.width * 1.2, height: previewH * 1.1)
                    .frame(width: full.width)
                    .offset(y: top + 50 - previewH * 0.05)
                    .allowsHitTesting(false)
                    .animation(.easeInOut(duration: 0.25), value: director.shownID)
                VStack(spacing: 0) {
                    Text(verbatim: L("intro.choose"))
                        .font(Clay.font(28, .heavy)).foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: full.width - 32, height: 50)
                        .zIndex(2)
                        .accessibilityIdentifier("intro.title")
                    ZStack {
                        InstantCamera(lay: lay)
                            .frame(width: full.width, height: full.height)
                            .environment(\.lahzaShowcase, true)
                            .environment(\.lahzaNoBackdrop, true)
                            .environmentObject(director.store)
                            .environmentObject(model.engine)
                            .environmentObject(model.roll)
                            .environmentObject(model.settings)
                            .scaleEffect(s * director.bump)
                            .id(director.shownID)
                            .transition(.opacity.animation(.easeInOut(duration: 0.22)))
                            .frame(width: full.width * s, height: full.height * s)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    .frame(width: full.width, height: previewH)
                    .clipped()
                    .zIndex(0)
                    Spacer(minLength: 0)
                    cards(width: full.width)
                    confirmButton
                        .padding(.top, 12)
                        .padding(.bottom, bottom + 6)
                }
                .padding(.top, top)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            // build 54: the preview shows the camera clean, PRO drawer closed (it shares the camera's model)
            if model.drawerOpen { var tr = Transaction(); tr.disablesAnimations = true; withTransaction(tr) { model.drawerOpen = false } }
        }
    }

    /// One card per swipe, centred, never cut at the ends; chevrons and dots for control; a light tick per snap.
    private func cards(width: CGFloat) -> some View {
        let list = CameraTheme.presets
        let cardW: CGFloat = 110
        let idx = list.firstIndex(where: { $0.id == director.themeID }) ?? 0
        return VStack(spacing: 8) {
            // build 19: say when the carousel has reached the occasion cameras
            Text(verbatim: list.indices.contains(idx) && list[idx].isOccasion ? L("picker.occasions") : " ")
                .font(Clay.font(13, .heavy)).foregroundStyle(Color.white.opacity(0.85))
                .frame(height: 16)
                .accessibilityIdentifier("intro.group")
            HStack(spacing: 0) {
                chevron("chevron.left", id: "intro.prev", enabled: idx > 0) { step(-1) }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(list) { t in
                            Button { pick(t.id) } label: {
                                ThemeCard(theme: t, selected: director.themeID == t.id)
                                    .frame(width: cardW)
                                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .id(t.id)
                            .accessibilityElement(children: .ignore)
                            .accessibilityIdentifier("intro.card.\(t.id)")
                            .accessibilityLabel(t.number + " " + t.name)
                            .accessibilityValue(director.themeID == t.id ? "selected" : "")
                            .accessibilityAddTraits(director.themeID == t.id ? [.isButton, .isSelected] : .isButton)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.vertical, 14)
                }
                // centre-snap, exactly one card per swipe (no momentum past the next card)
                .contentMargins(.horizontal, max(10, (width - 88 - cardW) / 2), for: .scrollContent)
                .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
                .scrollPosition(id: $centred, anchor: .center)
                .accessibilityIdentifier("intro.carousel")
                chevron("chevron.right", id: "intro.next", enabled: idx < list.count - 1) { step(1) }
            }
            .frame(height: 120)
            // page dots
            HStack(spacing: 5) {
                ForEach(0..<list.count, id: \.self) { k in
                    Capsule().fill(k == idx ? director.store.theme.color(.body) : Color.white.opacity(0.25))
                        .frame(width: k == idx ? 16 : 6, height: 6)
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: idx)
            .accessibilityElement()
            .accessibilityIdentifier("intro.index")
            .accessibilityValue("\(idx)")
        }
        .onScrollPhaseChange { _, phase in
            switch phase {
            case .tracking, .interacting, .decelerating:
                if !userScrolling { userScrolling = true; dragFrom = director.themeID }
            case .idle:
                guard userScrolling else { return }
                userScrolling = false
                dragFrom = nil
                // the strip settles on the pick (a fast fling can land past it)
                if centred != director.themeID { recentre() }
            default:
                break
            }
        }
        .onChange(of: centred) { _, id in
            guard let id, userScrolling, let from = dragFrom else { return }
            let list = CameraTheme.presets
            guard let a = list.firstIndex(where: { $0.id == from }), let b = list.firstIndex(where: { $0.id == id }) else { return }
            // one camera per swipe, towards where the strip went (or back to where the drag started)
            let n = b == a ? a : a + (b > a ? 1 : -1)
            if list[n].id != director.themeID { director.choose(list[n].id) }
        }
        .onChange(of: director.themeID) { _, id in if centred != id, !userScrolling { recentre() } }
        .onAppear {
            centred = director.themeID
            RealSkin.prefetch(around: director.themeID)
            RealSkin.prefetchThumbs()
        }
    }

    private func recentre() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { centred = director.themeID }
    }

    private func chevron(_ name: String, id: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 17, weight: .heavy))
                .foregroundStyle(Color.white.opacity(enabled ? 0.9 : 0.25))
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.white.opacity(0.1)))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityIdentifier(id)
    }

    private func step(_ d: Int) {
        let list = CameraTheme.presets
        guard let i = list.firstIndex(where: { $0.id == director.themeID }) else { return }
        let n = max(0, min(list.count - 1, i + d))
        pick(list[n].id)
    }

    private var confirmButton: some View {
        Button { director.confirm() } label: {
            HStack(spacing: 10) {
                if pro.isLocked(director.themeID) {
                    Image(systemName: "lock.fill").font(.system(size: 15, weight: .heavy))
                    Text(verbatim: "Unlock with Pro").font(Clay.font(18, .heavy))
                } else {
                    Text(verbatim: L("intro.confirm")).font(Clay.font(18, .heavy))
                    Image(systemName: "checkmark").font(.system(size: 15, weight: .heavy))
                }
            }
            .foregroundStyle(Color.black)
            .frame(width: 220, height: 56)
            .background(Capsule().fill(Color.white))
            .shadow(color: director.store.theme.color(.body).opacity(0.5), radius: 12, y: 4)
        }
        .buttonStyle(PressStyle(depth: 3))
        .accessibilityIdentifier("intro.confirm")
    }

    /// A tap on a card or an arrow: exactly that camera (one step for an arrow), the strip follows.
    private func pick(_ id: String) {
        director.choose(id)
        if centred != director.themeID, !userScrolling { recentre() }
    }
}



// MARK: - build 27: rotating sample print on the intro's end card

/// One showcase print: an original sample photo in a camera's frame, with that camera's look and decorations.
struct IntroSample {
    let photo: String
    let theme: String
    let look: String
    let stickers: [(StickerKind, CGPoint, CGFloat, Double)]

    static let pool: [IntroSample] = [
        IntroSample(photo: "sample_birthday", theme: "birthday", look: "frosting",
                    stickers: [(.art("partyhat"), CGPoint(x: 0.82, y: 0.16), 0.9, 14), (.emoji("🎈"), CGPoint(x: 0.2, y: 0.905), 0.6, -8), (.emoji("🎉"), CGPoint(x: 0.8, y: 0.905), 0.6, 8)]),
        IntroSample(photo: "sample_lantern", theme: "ramadan", look: "lantern_glow",
                    stickers: [(.emoji("🌙"), CGPoint(x: 0.2, y: 0.905), 0.6, -10), (.art("sparkles"), CGPoint(x: 0.5, y: 0.905), 0.55, 0), (.emoji("⭐️"), CGPoint(x: 0.8, y: 0.905), 0.55, 8)]),
        IntroSample(photo: "sample_puppy", theme: "funny", look: "desert_gold",
                    stickers: [(.art("crown"), CGPoint(x: 0.5, y: 0.2), 0.9, -6), (.art("sparkles"), CGPoint(x: 0.2, y: 0.905), 0.55, 0), (.emoji("🐶"), CGPoint(x: 0.8, y: 0.905), 0.6, 8)]),
        IntroSample(photo: "sample_fireworks", theme: "newyear", look: "midnight_spark",
                    stickers: [(.emoji("🥂"), CGPoint(x: 0.2, y: 0.905), 0.6, -8), (.emoji("🎆"), CGPoint(x: 0.5, y: 0.905), 0.55, 0), (.art("sparkles"), CGPoint(x: 0.8, y: 0.905), 0.55, 8)]),
        IntroSample(photo: "sample_cafe", theme: "love", look: "basra_haze",
                    stickers: [(.art("heart"), CGPoint(x: 0.2, y: 0.905), 0.6, -10), (.art("hearts3"), CGPoint(x: 0.5, y: 0.905), 0.6, 0), (.art("heartpink"), CGPoint(x: 0.8, y: 0.905), 0.55, 10)]),
        IntroSample(photo: "sample_beach", theme: "chill", look: "palm_grove",
                    stickers: [(.emoji("☀️"), CGPoint(x: 0.82, y: 0.14), 0.7, 0), (.emoji("🌴"), CGPoint(x: 0.2, y: 0.905), 0.6, -8), (.emoji("🌊"), CGPoint(x: 0.8, y: 0.905), 0.6, 8)]),
    ]

    /// Build 30: the sample photo each camera's film ends on (same mapping as tools/intro4k.py).
    static func filmPhoto(_ id: String) -> String {
        let fixed = ["funny": "sample_puppy", "luxury": "sample_fireworks", "rage": "sample_lantern", "love": "sample_cafe",
                     "chill": "sample_beach", "ramadan": "sample_lantern", "birthday": "sample_birthday", "newyear": "sample_fireworks"]
        return fixed[id] ?? "sample_\(id)"
    }

    /// The print a camera's film ends on: its own photo in its own frame and look (no stickers: the print in the
    /// film is plain, so the live one matches it).
    static func film(_ id: String) -> IntroSample {
        let theme = CameraTheme.presets.first(where: { $0.id == id })
        let look = theme?.mood?.occasionLook ?? "natural"
        return IntroSample(photo: filmPhoto(id), theme: id, look: look, stickers: [])
    }

    /// The next sample: a different one every launch, never the same twice in a row.
    static func next() -> IntroSample {
        let d = UserDefaults.standard
        let last = d.integer(forKey: "intro.lastSample")
        var i = (last + 1 + Int.random(in: 0..<(pool.count - 1))) % pool.count
        if i == last { i = (i + 1) % pool.count }
        d.set(i, forKey: "intro.lastSample")
        return pool[i]
    }

    var frame: PrintFrame {
        CameraTheme.presets.first(where: { $0.id == theme }).map { PrintFrame.forTheme($0) } ?? .classic
    }

    /// The sample photo with its look (rendered once).
    func image() -> UIImage? {
        guard let url = Bundle.main.url(forResource: photo, withExtension: "jpg"), let ui = UIImage(contentsOfFile: url.path),
              let cg = ui.cgImage else { return nil }
        let out = LookLibrary.shared.apply(CIImage(cgImage: cg), lookID: look)
        guard let r = SharedCI.context.createCGImage(out, from: out.extent) else { return ui }
        return UIImage(cgImage: r)
    }
}

/// Build 29: the 3D assembly intro (23 s): the print settles in front of you at 19.9 s and develops over 2.35 s.
enum VideoIntroTiming {
    static let endCard: Double = 19.9
    static let develop: Double = 2.35
}

/// The sample as a print: a straight, full instant-film card in the camera's frame (no wordmark), its decorations.
struct IntroSamplePrint: View {
    let sample: IntroSample
    let width: CGFloat
    var develop: Double = 1
    @State private var img: UIImage?

    var body: some View {
        let h = width * PrintGeo.heightK
        ZStack {
            PrintCard(image: img, develop: develop, width: width, frame: sample.frame)
            ForEach(Array(sample.stickers.enumerated()), id: \.offset) { _, st in
                StickerArt(kind: st.0, s: width * 0.2)
                    .scaleEffect(st.2)
                    .rotationEffect(.degrees(st.3))
                    .position(x: st.1.x * width, y: st.1.y * h)
                    .opacity(develop)
            }
        }
        .frame(width: width, height: h)
        .shadow(color: Color.black.opacity(0.55), radius: 18, y: 12)
        .onAppear {
            // health audit: the look is rendered off the main thread (it ran a CoreImage render on the main thread
            // right as the end card appears)
            guard img == nil else { return }
            let s = sample
            DispatchQueue.global(qos: .userInitiated).async {
                let out = s.image()
                DispatchQueue.main.async { if img == nil { img = out } }
            }
        }
    }
}

/// Launch build: shown while a camera's intro film downloads (On-Demand Resources): the camera itself, a thin
/// progress ring and a quiet line; "Skip" goes on to the chooser.
struct FilmLoadingView: View {
    @ObservedObject var director: VideoIntroDirector
    @ObservedObject private var films = FilmStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathe = false

    var body: some View {
        let p = films.progress[director.variant] ?? 0
        let theme = CameraTheme.presets.first(where: { $0.id == director.variant })
        VStack(spacing: 26) {
            Spacer()
            if let t = theme, let img = RealSkin.thumb(t) {
                Image(uiImage: img).resizable().scaledToFit()
                    .frame(maxWidth: 220, maxHeight: 300)
                    .scaleEffect(breathe ? 1.02 : 1)
                    .opacity(0.92)
                    .accessibilityHidden(true)
            }
            ZStack {
                Circle().stroke(Color.white.opacity(0.14), lineWidth: 3)
                Circle().trim(from: 0, to: max(0.02, p))
                    .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.25), value: p)
            }
            .frame(width: 34, height: 34)
            Text(verbatim: "Preparing the film")
                .font(.system(.subheadline, design: .default).weight(.medium))
                .foregroundStyle(.white.opacity(0.75))
            Spacer()
            Button { director.skipLoading() } label: {
                Text(verbatim: "Skip").font(.system(.body).weight(.semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.horizontal, 22).padding(.vertical, 10)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
            }
            .accessibilityIdentifier("intro.loading.skip")
            .padding(.bottom, 44)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("intro.loading")
        .accessibilityLabel(Text(verbatim: "Preparing the film, \(Int(p * 100)) percent"))
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { breathe = true }
        }
    }
}
