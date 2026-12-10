import QuartzCore
import SwiftUI
import UIKit

/// Build 14: the new first-launch intro (20 s, no skip), rebuilt from scratch for the mood cameras.
/// Owner (2026-12-09 23:50): the old intro stuttered and had no clear assembly. This one is plain SwiftUI on the
/// real 2D camera (every part is a pre-rasterised Metal layer; the timeline only animates opacity / scale /
/// offset, which the GPU composites, so there is no per-frame drawing work). The whole camera is always in view
/// and centred. Everything is laid out (invisibly) before the clock starts.
///
/// 1. "Building your camera" (10 s): six readable steps, each held ~1.5 s with its name under the camera:
///    Body → Lens → Flash → Buttons & dial → Strap → Nameplate, each part popping in with its own sound + haptic.
/// 2. "Choose your camera" (waits, no countdown): mood + classic camera cards; a tap picks on the first tap and
///    the camera repaints. "This one" confirms.
/// 3. "Ready!" (5 s + 0.5 s fade): a test shot (shutter, flash), the print slides out of the slot, lifts to the
///    middle of the screen, develops, and "lahza · لحظة" is written on it.
/// No system permission prompt is shown during the intro.
struct IntroViewLive: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var director = MoodIntroDirector()

    var body: some View {
        GeometryReader { g in
            let full = g.size
            let topBand: CGFloat = max(18, g.safeAreaInsets.top + 8) + 50 + 10
            let bottomBand: CGFloat = max(20, g.safeAreaInsets.bottom + 6) + 196
            let regionH: CGFloat = max(200, full.height - topBand - bottomBand)
            let s: CGFloat = min(1, regionH / full.height)
            let ox: CGFloat = (full.width - full.width * s) / 2
            let theme = director.store.theme
            let lay = BodyLayout(size: full, insets: .zero, shape: theme.shape, topper: theme.topper)
            let map = { (p: CGPoint) in CGPoint(x: ox + p.x * s, y: topBand + p.y * s) }
            ZStack(alignment: .topLeading) {
                CameraBackdrop()
                    .environmentObject(director.store)
                // the camera (scaled into the middle band, never cut)
                ZStack(alignment: .topLeading) {
                    InstantCamera(lay: lay)
                    IntroViewfinderScene(lay: lay)
                        .opacity(director.stage >= 2 ? 1 : 0)
                        .animation(.easeOut(duration: 0.3), value: director.stage >= 2)
                }
                .frame(width: full.width, height: full.height)
                .environment(\.introStage, director.stage)
                .environment(\.lahzaShowcase, true)
                .environmentObject(director.store)
                .environmentObject(model.engine)
                .environmentObject(model.roll)
                .environmentObject(model.settings)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .scaleEffect(s * director.bounce, anchor: .topLeading)
                .offset(x: ox + full.width * s * (1 - director.bounce) / 2, y: topBand + full.height * s * (1 - director.bounce) / 2)
                .opacity(director.cameraDim)
                ForEach(director.impacts) { hit in
                    ImpactBurst(seed: hit.seed)
                        .frame(width: 120, height: 120)
                        .position(map(hit.point(lay)))
                }
                .allowsHitTesting(false)
                // the test print: out of the slot, then up to the middle of the screen
                if director.printPhase != .none {
                    IntroPrint(director: director, slot: CGRect(origin: map(lay.slot.origin), size: CGSize(width: lay.slot.width * s, height: lay.slot.height * s)),
                               screen: full, topBand: topBand, bottomBand: bottomBand)
                }
                Color.white.opacity(director.flash).allowsHitTesting(false)
                VStack(spacing: 0) {
                    MoodIntroTitle(director: director)
                        .padding(.top, max(18, g.safeAreaInsets.top + 8))
                    Spacer()
                    Group {
                        if director.phase == .build {
                            StepCaption(director: director)
                        } else if director.phase == .choose {
                            MoodCarousel(director: director)
                        } else {
                            Text(verbatim: L("onb.tagline"))
                                .font(Clay.font(15, .semibold))
                                .foregroundStyle(director.darkBackdrop ? Color.white.opacity(0.8) : Clay.inkSoft)
                                .opacity(director.brand)
                                .padding(.bottom, 30)
                        }
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                .frame(width: full.width, height: full.height)
                .padding(.bottom, max(20, g.safeAreaInsets.bottom + 6))
                .animation(.spring(response: 0.5, dampingFraction: 0.82), value: director.phase)
            }
            .frame(width: full.width, height: full.height)
            .ignoresSafeArea()
        }
        .opacity(director.fade)
        .allowsHitTesting(director.fade > 0.99)
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("intro.view")
        .onAppear { director.appear(replay: model.settings.onboarded) { theme in model.introFinished(theme: theme) } }
        .onDisappear { director.teardown() }
    }
}

// MARK: - director

final class MoodIntroDirector: ObservableObject {
    enum Phase { case build, choose, finale }
    enum PrintPhase { case none, ejecting, out, presented }
    struct Impact: Identifiable {
        let id = UUID()
        let seed: Int
        let at: (BodyLayout) -> CGPoint
        func point(_ l: BodyLayout) -> CGPoint { at(l) }
    }

    @Published var phase: Phase = .build
    @Published var stage = 0
    @Published var step = -1
    @Published var flash: Double = 0
    @Published var fade: Double = 1
    @Published var brand: Double = 0
    @Published var bounce: CGFloat = 1
    @Published var cameraDim: Double = 1
    @Published var titleShown = false
    @Published var impacts: [Impact] = []
    @Published var themeID: String
    @Published var printPhase: PrintPhase = .none
    @Published var develop: Double = 0
    @Published var signed = false
    @Published var finaleCaption = false

    /// The intro's own camera store: previews never touch the saved camera until "This one".
    let store: ThemeStore

    static let steps = ["intro.step.body", "intro.step.lens", "intro.step.flash", "intro.step.buttons", "intro.step.strap", "intro.step.plate"]
    /// Build 10 + choose (demo 4.5) + finale 5 + fade 0.5 = 20 s.
    static let assemblyEnd = 10.0

    private var onDone: ((CameraTheme) -> Void)?
    private var begun = false
    private var finished = false
    private var confirmed = false
    private var appearT: CFTimeInterval = 0
    private var sceneStart: CFTimeInterval = 0
    private var log: [[String: Any]] = []
    private var timers: [DispatchWorkItem] = []
    private var chosen: CameraTheme
    private var pacer: FramePacer?

    private var auto: Bool { LaunchArgs.has("--intro-demo") }
    private var testing: Bool { LaunchArgs.uiTesting }

    var darkBackdrop: Bool { store.theme.mood?.darkBackdrop ?? false }

    init() {
        // first launch opens on the first mood camera; a replay keeps the camera you have (set in appear)
        let start: CameraTheme = Mood.funny.theme
        chosen = start
        store = ThemeStore(local: start)
        themeID = start.id
    }

    func appear(replay: Bool, done: @escaping (CameraTheme) -> Void) {
        onDone = done
        if replay, ThemeStore.shared.theme.isPreset, ThemeStore.shared.theme.id != chosen.id {
            chosen = ThemeStore.shared.theme
            store.preview(chosen)
            themeID = chosen.id
        }
        appearT = CACurrentMediaTime()
        Feedback.shared.prepare()
        Feedback.shared.wake()
        log.append(["t": 0, "feel": Feedback.shared.status])
        Feedback.shared.onPlay = { [weak self] f in
            guard let self else { return }
            self.log.append(["t": CACurrentMediaTime() - self.appearT, "sound": f.soundFile])
        }
        // every part is already laid out (stage 0 = invisible); give the first frames time to rasterise the
        // flattened layers before the clock starts, so the first pop does not hitch
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in self?.begin() }
    }

    func teardown() {
        timers.forEach { $0.cancel() }
        timers.removeAll()
        pacer?.stop()
        Feedback.shared.onPlay = nil
    }

    private func after(_ t: Double, _ f: @escaping () -> Void) {
        let w = DispatchWorkItem { [weak self] in
            guard let self, !self.finished else { return }
            f()
        }
        timers.append(w)
        DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: w)
    }

    private func play(_ f: Feel, _ k: Float = 1) { Feedback.shared.play(f, intensity: k) }

    private func begin() {
        guard !begun, !finished else { return }
        begun = true
        sceneStart = CACurrentMediaTime()
        log.append(["t": sceneStart - appearT, "event": "scene_start"])
        if LaunchArgs.has("--intro-demo") || LaunchArgs.has("--intro-log") || testing {
            pacer = FramePacer()
            pacer?.start()
        }
        after(0.2) { [weak self] in withAnimation(.easeOut(duration: 0.4)) { self?.titleShown = true } }
        // 1 Body
        after(0.5) { [weak self] in self?.showStep(0, stage: 1, feel: .snap, at: { l in CGPoint(x: l.body.midX, y: l.body.midY) }) }
        // 2 Lens (the viewfinder)
        after(2.0) { [weak self] in self?.showStep(1, stage: 2, feel: .lensPop, at: { l in CGPoint(x: l.window.midX, y: l.window.minY) }) }
        // 3 Flash
        after(3.5) { [weak self] in
            self?.showStep(2, stage: 3, feel: .snap, at: { l in CGPoint(x: l.flash.midX, y: l.flash.minY) })
        }
        after(4.0) { [weak self] in self?.play(.flashPop, 0.5) }
        // 4 Buttons & dial (album + switch, shutter, dial, slot + PRO tab), one after another in the step
        after(5.0) { [weak self] in self?.showStep(3, stage: 4, feel: .pop, at: { l in l.albumCenter }) }
        after(5.35) { [weak self] in self?.setStage(5, .shutterDown, at: { l in l.shutterCenter }) }
        after(5.7) { [weak self] in self?.setStage(6, .knob, at: { l in l.dialCenter }) }
        after(5.85) { [weak self] in self?.play(.knob, 0.7) }
        after(6.05) { [weak self] in self?.setStage(7, .slide, at: { l in CGPoint(x: l.slot.midX, y: l.slot.minY) }) }
        // 5 Strap
        after(7.0) { [weak self] in self?.showStep(4, stage: 8, feel: .whoosh, at: { l in l.lug }) }
        // 6 Nameplate (+ the mood's decorations)
        after(8.5) { [weak self] in self?.showStep(5, stage: 9, feel: .knob, at: { l in CGPoint(x: l.body.midX, y: l.body.minY + 0.055 * l.body.width) }) }
        after(8.85) { [weak self] in
            self?.stage = 10
            self?.play(.sparkle, 0.6)
        }
        // assembled: one happy bounce
        after(9.5) { [weak self] in
            guard let self else { return }
            self.play(.chime, 0.6)
            withAnimation(.spring(response: 0.25, dampingFraction: 0.4)) { self.bounce = 1.035 }
            self.after(0.18) { withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { self.bounce = 1 } }
        }
        after(Self.assemblyEnd) { [weak self] in self?.toChoose() }
    }

    private func showStep(_ k: Int, stage n: Int, feel: Feel, at: @escaping (BodyLayout) -> CGPoint) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { step = k }
        setStage(n, feel, at: at)
        log.append(["t": CACurrentMediaTime() - appearT, "step": Self.steps[k]])
    }

    private func setStage(_ n: Int, _ feel: Feel, at: @escaping (BodyLayout) -> CGPoint) {
        stage = n
        // the part lands ~0.25 s into its spring: sound, haptic and impact lines then
        after(0.22) { [weak self] in
            guard let self else { return }
            self.play(feel)
            let hit = Impact(seed: n * 7, at: at)
            self.impacts.append(hit)
            self.after(0.6) { self.impacts.removeAll { $0.id == hit.id } }
        }
    }

    private func toChoose() {
        guard phase == .build else { return }
        stage = 10
        phase = .choose
        play(.chime, 0.7)
        log.append(["t": CACurrentMediaTime() - appearT, "event": "choose"])
        // no countdown: the screen waits for a pick and "This one" (only the scripted demo confirms by itself)
        if auto || testing && LaunchArgs.has("--intro-auto") {
            let ids = ["love", "party", "royal"]
            for (k, id) in ids.enumerated() { after(0.7 + Double(k) * 1.1) { [weak self] in self?.choose(id) } }
            after(4.5) { [weak self] in self?.confirm() }
        }
    }

    func choose(_ id: String) {
        guard phase == .choose else { return }
        if id == themeID { play(.toggle, 0.5); return }
        guard let t = CameraTheme.presets.first(where: { $0.id == id }) else { return }
        themeID = id
        chosen = t
        play(.theme)
        after(0.12) { [weak self] in self?.play(.paint, 0.6) }
        store.preview(t)
        withAnimation(.spring(response: 0.2, dampingFraction: 0.45)) { bounce = 1.04 }
        after(0.14) { [weak self] in withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { self?.bounce = 1 } }
        log.append(["t": CACurrentMediaTime() - appearT, "theme": id])
    }

    func confirm() {
        guard phase == .choose, !confirmed else { return }
        confirmed = true
        play(.snap)
        ThemeStore.shared.commit(chosen)
        withAnimation { phase = .finale }
        finale()
    }

    /// Test shot → print out of the slot → up to the middle → develops → signed "lahza · لحظة".
    private func finale() {
        log.append(["t": CACurrentMediaTime() - appearT, "event": "finale"])
        after(0.45) { [weak self] in self?.play(.shutterDown) }
        after(0.7) { [weak self] in
            guard let self else { return }
            self.play(.clack)
            self.play(.flashPop)
            withAnimation(.easeOut(duration: 0.08)) { self.flash = 0.85 }
            self.after(0.1) { withAnimation(.easeIn(duration: 0.45)) { self.flash = 0 } }
        }
        after(1.05) { [weak self] in
            guard let self else { return }
            self.play(.whirr)
            withAnimation(.timingCurve(0.3, 0.1, 0.4, 1.0, duration: 1.1)) { self.printPhase = .ejecting }
        }
        after(2.2) { [weak self] in
            guard let self else { return }
            self.play(.printSlide)
            withAnimation(.easeOut(duration: 0.2)) { self.printPhase = .out }
        }
        after(2.45) { [weak self] in
            guard let self else { return }
            self.play(.pop, 0.6)
            withAnimation(.spring(response: 0.6, dampingFraction: 0.78)) {
                self.printPhase = .presented
                self.cameraDim = 0.45
            }
            withAnimation(.easeOut(duration: 1.4).delay(0.2)) { self.develop = 1 }
        }
        after(3.1) { [weak self] in
            withAnimation(.easeOut(duration: 0.5)) { self?.signed = true; self?.brand = 1 }
        }
        after(3.8) { [weak self] in
            guard let self else { return }
            self.play(.chime)
            self.play(.sparkle, 0.7)
        }
        after(5.0) { [weak self] in self?.finish() }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        timers.forEach { $0.cancel() }
        timers.removeAll()
        if let p = pacer {
            p.stop()
            log.append(["event": "pacing", "frames": p.frames, "hitches": p.hitches, "worstMs": p.worstMs, "meanMs": p.meanMs])
        }
        log.append(["t": CACurrentMediaTime() - appearT, "event": "finished", "feelEnd": Feedback.shared.status])
        writeLog()
        withAnimation(.easeInOut(duration: 0.5)) { fade = 0 }
        let t = chosen
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.onDone?(t) }
    }

    private func writeLog() {
        guard LaunchArgs.has("--intro-demo") || LaunchArgs.has("--intro-log") || testing else { return }
        let doc = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let out: [String: Any] = ["appear_to_scene": sceneStart > 0 ? sceneStart - appearT : -1, "events": log]
        if let d = try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted]) {
            try? d.write(to: doc.appendingPathComponent("intro_events.json"))
        }
    }
}

/// Frame pacing probe (only in demo / log / test runs): counts frames that took longer than 1.5 refresh periods.
final class FramePacer: NSObject {
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private(set) var frames = 0
    private(set) var hitches = 0
    private var worst: Double = 0
    private var total: Double = 0
    var worstMs: Double { (worst * 10000).rounded() / 10 }
    var meanMs: Double { frames > 0 ? ((total / Double(frames)) * 10000).rounded() / 10 : 0 }

    func start() {
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.add(to: .main, forMode: .common)
        link = l
    }

    func stop() { link?.invalidate(); link = nil }

    @objc private func tick(_ l: CADisplayLink) {
        defer { last = l.timestamp }
        guard last > 0 else { return }
        let dt = l.timestamp - last
        let period = max(1.0 / 120, l.targetTimestamp - l.timestamp)
        frames += 1
        total += dt
        worst = max(worst, dt)
        if dt > period * 1.5 + 0.002 { hitches += 1 }
    }
}

// MARK: - pieces

struct MoodIntroTitle: View {
    @ObservedObject var director: MoodIntroDirector
    var body: some View {
        let key: String = {
            switch director.phase {
            case .build: return "intro.build"
            case .choose: return "intro.choose"
            case .finale: return "intro.ready"
            }
        }()
        Text(verbatim: L(key))
            .font(Clay.font(28, .heavy))
            .foregroundStyle(Clay.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 20)
            .frame(height: 50)
            .background(Capsule().fill(Clay.creamLight.opacity(0.94)))
            .padding(.horizontal, 24)
            .id(key)
            .transition(.opacity)
            .opacity(director.titleShown ? 1 : 0)
            .animation(.easeOut(duration: 0.3), value: key)
            .accessibilityIdentifier("intro.title")
    }
}

/// The step being built, in words, with six dots (readable: each step holds ~1.5 s).
struct StepCaption: View {
    @ObservedObject var director: MoodIntroDirector
    var body: some View {
        let k = max(0, director.step)
        VStack(spacing: 10) {
            Text(verbatim: director.step >= 0 ? L(MoodIntroDirector.steps[k]) : " ")
                .font(Clay.font(22, .heavy))
                .foregroundStyle(Clay.ink)
                .padding(.horizontal, 18)
                .frame(height: 42)
                .background(Capsule().fill(Clay.creamLight.opacity(0.94)))
                .id(k)
                .transition(.asymmetric(insertion: .scale(scale: 0.85).combined(with: .opacity), removal: .opacity))
                .accessibilityIdentifier("intro.step")
            HStack(spacing: 8) {
                ForEach(0..<MoodIntroDirector.steps.count, id: \.self) { i in
                    Capsule().fill(i <= director.step ? Clay.accent : Color.white.opacity(0.7))
                        .overlay(Capsule().strokeBorder(Clay.creamDeep, lineWidth: 1))
                        .frame(width: i == director.step ? 22 : 10, height: 10)
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.75), value: director.step)
        }
        .padding(.bottom, 40)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("intro.progress")
        .accessibilityValue("\(max(0, director.step + 1))/\(MoodIntroDirector.steps.count)")
    }
}

/// Mood + classic camera cards. A tap picks on the first tap (shown selected); "This one" confirms. No countdown.
struct MoodCarousel: View {
    @ObservedObject var director: MoodIntroDirector
    @State private var centred: String?
    @State private var tapScrollUntil: Date = .distantPast

    var body: some View {
        VStack(spacing: 16) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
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
                .padding(.horizontal, 140)
                .padding(.vertical, 10)
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $centred, anchor: .center)
            .frame(height: 112)
            .onChange(of: centred) { _, id in
                if let id, Date() > tapScrollUntil { director.choose(id) }
            }
            .onChange(of: director.themeID) { _, id in if centred != id { withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { centred = id } } }
            .onAppear { centred = director.themeID }
            .disabled(director.phase != .choose)
            Button { director.confirm() } label: {
                HStack(spacing: 10) {
                    Text(verbatim: L("intro.confirm")).font(Clay.font(18, .heavy))
                    Image(systemName: "checkmark").font(.system(size: 15, weight: .heavy))
                }
                .foregroundStyle(.white)
                .frame(width: 200, height: 54)
                .background(Capsule().fill(Clay.ink))
                .shadow(color: Clay.shadow.opacity(0.35), radius: 6, y: 4)
            }
            .buttonStyle(PressStyle(depth: 3))
            .accessibilityIdentifier("intro.confirm")
        }
        .padding(.bottom, 4)
    }

    private func pick(_ id: String) {
        tapScrollUntil = Date().addingTimeInterval(0.7)
        director.choose(id)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { centred = id }
    }
}

/// A sunny illustrated scene in the viewfinder while the camera is being built (no live camera in the intro).
struct IntroViewfinderScene: View {
    let lay: BodyLayout
    var body: some View {
        let iw = lay.interior.width, ih = lay.interior.height
        IntroScenePicture()
            .frame(width: iw, height: ih)
            .clipShape(TVShape(radius: 0.17, bulge: 0.012))
            .drawingGroup()
            .position(x: lay.window.midX, y: lay.window.midY)
    }
}

struct IntroScenePicture: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [Color(red: 0.47, green: 0.71, blue: 0.9), Color(red: 0.98, green: 0.8, blue: 0.6)], startPoint: .top, endPoint: .bottom)
                Circle().fill(Color(red: 1, green: 0.93, blue: 0.7)).frame(width: w * 0.28, height: w * 0.28).position(x: w * 0.7, y: h * 0.27)
                Path { p in
                    p.move(to: CGPoint(x: 0, y: h * 0.72)); p.addLine(to: CGPoint(x: w * 0.3, y: h * 0.55)); p.addLine(to: CGPoint(x: w * 0.6, y: h * 0.7))
                    p.addLine(to: CGPoint(x: w, y: h * 0.5)); p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: 0, y: h)); p.closeSubpath()
                }
                .fill(Color(red: 0.55, green: 0.45, blue: 0.4))
                Path { p in
                    p.move(to: CGPoint(x: 0, y: h * 0.85)); p.addQuadCurve(to: CGPoint(x: w, y: h * 0.8), control: CGPoint(x: w * 0.5, y: h * 0.7))
                    p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: 0, y: h)); p.closeSubpath()
                }
                .fill(Color(red: 0.42, green: 0.62, blue: 0.4))
                Ellipse().fill(Color.white.opacity(0.18)).frame(width: w * 0.9, height: h * 0.5).position(x: w * 0.2, y: h * 0.1)
            }
        }
    }
}

/// The test print: slides out of the slot (the part still inside is hidden), then lifts to the middle of the
/// screen above the tagline and develops; "lahza · لحظة" is written on its bottom margin.
struct IntroPrint: View {
    @ObservedObject var director: MoodIntroDirector
    let slot: CGRect
    let screen: CGSize
    let topBand: CGFloat
    let bottomBand: CGFloat

    var body: some View {
        let w: CGFloat = slot.width * 0.62
        let h: CGFloat = PrintCard.height(for: w)
        let slotY: CGFloat = slot.midY
        let phase = director.printPhase
        // presented: big, centred in the band between the title and the tagline (clear spacing both ways)
        let availH: CGFloat = screen.height - topBand - bottomBand + 120
        let k: CGFloat = min(screen.width * 0.66 / w, availH * 0.86 / h)
        let presY: CGFloat = topBand + (screen.height - topBand - 90) / 2 - 30
        let out: CGFloat = phase == .ejecting ? h * 0.7 : h + 4
        let center: CGPoint = {
            switch phase {
            case .presented: return CGPoint(x: screen.width / 2, y: presY)
            default: return CGPoint(x: slot.midX, y: slotY - h / 2 + out)
            }
        }()
        let top = center.y - h / 2
        let hidden: CGFloat = phase == .presented ? 0 : max(0, min(h, slotY - top))
        PrintCardIntro(width: w, develop: director.develop, signed: director.signed)
            .mask(alignment: .top) { Rectangle().padding(.top, hidden) }
            .rotationEffect(.degrees(phase == .presented ? -3 : 1))
            .scaleEffect(phase == .presented ? k : 1)
            .shadow(color: Clay.shadow.opacity(phase == .presented ? 0.4 : 0.2), radius: phase == .presented ? 16 : 6, y: phase == .presented ? 12 : 4)
            .frame(width: w, height: h)
            .position(center)
            .overlay {
                if director.brand > 0 {
                    ForEach(0..<6, id: \.self) { i in
                        Image(systemName: "sparkle")
                            .font(.system(size: 18 + CGFloat(i % 3) * 6, weight: .bold))
                            .foregroundStyle(Color(red: 1, green: 0.84, blue: 0.4))
                            .position(x: screen.width / 2 + CGFloat(cos(Double(i) * 1.05)) * w * k * 0.62,
                                      y: presY + CGFloat(sin(Double(i) * 1.05)) * h * k * 0.56)
                            .opacity(director.brand)
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("intro.print")
    }
}

struct PrintCardIntro: View {
    let width: CGFloat
    let develop: Double
    let signed: Bool
    var body: some View {
        let pw = width * 0.88
        VStack(spacing: 0) {
            ZStack {
                IntroScenePicture()
                LinearGradient(colors: [Color(red: 0.25, green: 0.22, blue: 0.24), Color(red: 0.36, green: 0.33, blue: 0.36)], startPoint: .top, endPoint: .bottom)
                    .opacity(1 - develop)
            }
            .frame(width: pw, height: pw)
            .clipped()
            .padding(.top, width * 0.06)
            Text(verbatim: "lahza · لحظة")
                .font(.system(size: width * 0.085, weight: .heavy, design: .rounded))
                .foregroundStyle(Clay.ink.opacity(0.85))
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(height: width * 0.21)
                .opacity(signed ? 1 : 0)
                .accessibilityIdentifier("intro.brand")
            Spacer(minLength: 0)
        }
        .frame(width: width, height: PrintCard.height(for: width))
        .background(RoundedRectangle(cornerRadius: width * 0.025, style: .continuous)
            .fill(LinearGradient(colors: [Color.white, Color(red: 0.97, green: 0.965, blue: 0.955)], startPoint: .top, endPoint: .bottom)))
        .overlay(RoundedRectangle(cornerRadius: width * 0.025, style: .continuous).strokeBorder(Color.black.opacity(0.06), lineWidth: 1))
        .environment(\.layoutDirection, .leftToRight)
    }
}
