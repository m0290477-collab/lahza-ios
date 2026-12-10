import AVFoundation
import SwiftUI
import UIKit

/// Build 15: the first-launch intro is a pre-rendered 3D video (IntroRender.swift renders it offline), played
/// full screen with AVPlayerLayer. One mood variant is picked at random; its own haptics follow the video clock.
/// Nothing else runs meanwhile (the camera screen is not mounted). Then "Choose your camera" (dark, no
/// countdown, the assembled camera preselected), "This one" confirms.
struct IntroView: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var director = VideoIntroDirector()

    var body: some View {
        ZStack {
            Color.black
            if director.phase == .video {
                IntroPlayerView(player: director.player)
                    .opacity(director.videoShown ? 1 : 0)
                    .accessibilityElement()
                    .accessibilityIdentifier("intro.video")
                    .accessibilityValue(director.variant)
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
        .onAppear { director.appear(replay: model.settings.onboarded) { theme in model.introFinished(theme: theme) } }
        .onDisappear { director.teardown() }
    }
}

final class VideoIntroDirector: ObservableObject {
    enum Phase { case video, choose }
    @Published var phase: Phase = .video
    @Published var videoShown = false
    @Published var fade: Double = 1
    @Published var themeID: String
    @Published var bump: CGFloat = 1
    let player = AVPlayer()
    let store: ThemeStore
    private(set) var variant = "funny"
    private var chosen: CameraTheme
    private var onDone: ((CameraTheme) -> Void)?
    private var observers: [Any] = []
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
    }

    /// Bundled variants (intro_<mood>.mp4).
    static var available: [String] {
        IntroVariant.allCases.map(\.rawValue).filter { Bundle.main.url(forResource: "intro_\($0)", withExtension: "mp4") != nil }
    }

    func appear(replay: Bool, done: @escaping (CameraTheme) -> Void) {
        onDone = done
        appearT = CACurrentMediaTime()
        Feedback.shared.prepare()
        Feedback.shared.wake()
        let vids = Self.available
        if let forced = LaunchArgs.value("-intro-variant"), vids.contains(forced) {
            variant = forced
        } else if LaunchArgs.uiTesting, let first = vids.first {
            variant = first
        } else {
            variant = vids.randomElement() ?? "funny"
        }
        if let m = Mood(rawValue: variant) { setChoice(m.theme, sound: false) }
        log.append(["t": 0, "variant": variant, "feel": Feedback.shared.status])
        guard let url = Bundle.main.url(forResource: "intro_\(variant)", withExtension: "mp4") else {
            // no video in this build: straight to the picker
            phase = .choose
            return
        }
        // the video plays with sound even when the ring switch is on silent (it is the app's own intro)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 20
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
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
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
    }

    private func videoEnded() {
        guard phase == .video else { return }
        if let p = pacer {
            p.stop()
            log.append(["event": "pacing", "frames": p.frames, "hitches": p.hitches, "worstMs": p.worstMs, "meanMs": p.meanMs])
        }
        log.append(["t": CACurrentMediaTime() - appearT, "event": "finished"])
        writeLog()
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        Feedback.shared.wake()
        withAnimation(.easeInOut(duration: 0.4)) { phase = .choose }
        Feedback.shared.play(.chime, intensity: 0.6)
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
        store.preview(t)
        if sound {
            Feedback.shared.play(.theme)
            withAnimation(.spring(response: 0.18, dampingFraction: 0.5)) { bump = 1.03 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { self?.bump = 1 }
            }
        }
    }

    func confirm() {
        guard phase == .choose, !confirmed else { return }
        confirmed = true
        finished = true
        Feedback.shared.play(.snap)
        ThemeStore.shared.commit(chosen)
        withAnimation(.easeInOut(duration: 0.4)) { fade = 0 }
        let t = chosen
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.onDone?(t) }
    }

    func teardown() {
        player.pause()
        for o in observers { player.removeTimeObserver(o) }
        observers.removeAll()
        statusObs = nil
        pacer?.stop()
        NotificationCenter.default.removeObserver(self)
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
    @EnvironmentObject var model: AppModel
    @State private var centred: String?
    @State private var tapScrollUntil: Date = .distantPast

    var body: some View {
        GeometryReader { g in
            let top: CGFloat = g.safeAreaInsets.top + 10
            let bottom: CGFloat = g.safeAreaInsets.bottom + 8
            let full = g.size
            // a fixed box for the preview, so it never jumps when the card changes
            let previewH: CGFloat = full.height - top - 60 - 210 - bottom
            let s: CGFloat = max(0.3, min(1, previewH / full.height))
            let theme = director.store.theme
            let lay = BodyLayout(size: full, insets: .zero, shape: theme.shape, topper: theme.topper)
            ZStack(alignment: .top) {
                Color.black
                RadialGradient(colors: [theme.color(.body).opacity(0.45), .clear], center: .center, startRadius: 0, endRadius: full.width * 0.7)
                    .frame(width: full.width, height: previewH)
                    .offset(y: top + 60)
                    .animation(.easeInOut(duration: 0.25), value: director.themeID)
                VStack(spacing: 0) {
                    Text(verbatim: L("intro.choose"))
                        .font(Clay.font(28, .heavy)).foregroundStyle(.white)
                        .frame(height: 50)
                        .accessibilityIdentifier("intro.title")
                    ZStack {
                        InstantCamera(lay: lay)
                            .frame(width: full.width, height: full.height)
                            .environment(\.lahzaShowcase, true)
                            .environmentObject(director.store)
                            .environmentObject(model.engine)
                            .environmentObject(model.roll)
                            .environmentObject(model.settings)
                            .scaleEffect(s * director.bump)
                            .frame(width: full.width * s, height: full.height * s)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    .frame(width: full.width, height: previewH)
                    .clipped()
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
    }

    private func cards(width: CGFloat) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(CameraTheme.presets) { t in
                    Button { pick(t.id) } label: {
                        ThemeCard(theme: t, selected: director.themeID == t.id)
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
            // the first and last cards can reach the middle; nothing is cut at the ends
            .padding(.horizontal, max(20, width / 2 - 52))
            .padding(.vertical, 14)
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $centred, anchor: .center)
        .frame(height: 120)
        .onChange(of: centred) { _, id in
            if let id, Date() > tapScrollUntil { director.choose(id) }
        }
        .onChange(of: director.themeID) { _, id in if centred != id { withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { centred = id } } }
        .onAppear { centred = director.themeID }
    }

    private var confirmButton: some View {
        Button { director.confirm() } label: {
            HStack(spacing: 10) {
                Text(verbatim: L("intro.confirm")).font(Clay.font(18, .heavy))
                Image(systemName: "checkmark").font(.system(size: 15, weight: .heavy))
            }
            .foregroundStyle(Color.black)
            .frame(width: 220, height: 56)
            .background(Capsule().fill(Color.white))
            .shadow(color: director.store.theme.color(.body).opacity(0.5), radius: 12, y: 4)
        }
        .buttonStyle(PressStyle(depth: 3))
        .accessibilityIdentifier("intro.confirm")
    }

    private func pick(_ id: String) {
        tapScrollUntil = Date().addingTimeInterval(0.7)
        director.choose(id)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { centred = id }
    }
}

