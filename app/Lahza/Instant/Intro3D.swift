import AVFoundation
import Photos
import QuartzCore
import SceneKit
import simd
import SwiftUI
import UIKit

/// First-launch intro (20 s, no skip), real-time 3D:
/// 1. "Building your camera" (9.7 s): the WHOLE camera stays in view, centred at about 70 % of the screen width;
///    parts fly in one at a time and snap onto the body where you can see them (gentle push-ins of at most
///    1.3x that keep the whole part and its surroundings in frame), each with its own sound, haptic, sparkle
///    and impact lines. A full turn and the paint sweep colour it.
/// 2. "Choose your camera" (up to 4.8 s): a carousel of numbered colourways; the 3D camera repaints and
///    spins per card. "This one" confirms (it confirms itself when its ring runs out).
/// 3. "Ready!" (5.5 s incl. the fade, unchanged): the flash fires, the first print slides out and develops,
///    the name appears.
/// No system permission prompt is shown during the intro: Camera is asked when the camera opens after it,
/// Photos at the first save and Location only if geotagging is turned on.
struct IntroView3D: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var director = IntroDirector()

    var body: some View {
        GeometryReader { g in
            ZStack {
                Clay.backdrop
                IntroSceneView(director: director)
                ForEach(director.impacts) { hit in
                    ImpactBurst(seed: hit.seed)
                        .frame(width: 120, height: 120)
                        .position(hit.point)
                }
                .allowsHitTesting(false)
                Color.white.opacity(director.flash).allowsHitTesting(false)
                VStack(spacing: 0) {
                    IntroTitle(director: director)
                        .padding(.top, max(18, g.safeAreaInsets.top + 8))
                    Spacer()
                    if director.phase == .build {
                        BuildProgress(director: director)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else if director.phase == .choose {
                        ColourCarousel(director: director)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else {
                        FinaleTitle(director: director)
                    }
                }
                .padding(.bottom, max(20, g.safeAreaInsets.bottom + 6))
                .animation(.spring(response: 0.5, dampingFraction: 0.82), value: director.phase)
            }
            .ignoresSafeArea()
        }
        .opacity(director.fade)
        // once it fades out it takes no taps (the camera / its controls are underneath)
        .allowsHitTesting(director.fade > 0.99)
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("intro.view")
        .onAppear { director.appear(replay: model.settings.onboarded) { theme in model.introFinished(theme: theme) } }
        .onDisappear { director.teardown() }
    }
}

struct IntroTitle: View {
    @ObservedObject var director: IntroDirector
    var body: some View {
        let key: String = {
            switch director.phase {
            case .build: return "intro.build"
            case .choose: return "intro.choose"
            case .finale: return "intro.ready"
            }
        }()
        // one title at a time on its own cream plate (build 8: the old and new titles crossed over the picture)
        Text(verbatim: L(key))
            .font(Clay.font(28, .heavy))
            .foregroundStyle(Clay.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
            .frame(height: 50)
            .background(Capsule().fill(Clay.creamLight.opacity(0.94)))
            .padding(.horizontal, 24)
            .id(key)
            .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.92)).animation(.easeOut(duration: 0.3).delay(0.22)),
                                    removal: .opacity.animation(.easeIn(duration: 0.18))))
            .opacity(director.titleShown ? 1 : 0)
            .animation(.spring(response: 0.45, dampingFraction: 0.75), value: key)
            .animation(.easeOut(duration: 0.5), value: director.titleShown)
            .accessibilityIdentifier("intro.title")
    }
}

/// A chunky progress bar under the camera while it is being built (no prompts, no text to read).
struct BuildProgress: View {
    @ObservedObject var director: IntroDirector
    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Color.white.opacity(0.6))
                .overlay(Capsule().strokeBorder(Clay.creamDeep, lineWidth: 1.5))
            Capsule().fill(LinearGradient(colors: [Clay.accent.opacity(0.85), Clay.accent], startPoint: .top, endPoint: .bottom))
                .frame(width: max(14, 196 * director.buildProgress))
                .padding(3)
        }
        .frame(width: 202, height: 20)
        .padding(.bottom, 26)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("intro.progress")
        .accessibilityValue("\(Int(director.buildProgress * 100))%")
    }
}

/// Numbered colourway cards; the centred one paints the 3D camera. "This one" confirms.
struct ColourCarousel: View {
    @ObservedObject var director: IntroDirector
    @State private var centred: String?
    /// While a tap scrolls its card to the centre, the cards passing by must not be picked.
    @State private var tapScrollUntil: Date = .distantPast

    var body: some View {
        VStack(spacing: 16) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(CameraTheme.presets) { t in
                        // the whole card is the button: picked on the first tap (sound + haptic in choose),
                        // then scrolled to the centre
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
                // a swipe that settles on a card picks it; a tap already picked its card
                if let id, Date() > tapScrollUntil { director.choose(id) }
            }
            .onChange(of: director.themeID) { _, id in if centred != id { withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { centred = id } } }
            .onAppear { centred = director.themeID }
            .disabled(director.phase != .choose)
            Button { director.confirm() } label: {
                HStack(spacing: 10) {
                    Text(verbatim: L("intro.confirm"))
                        .font(Clay.font(18, .heavy))
                    // no countdown (owner, 23:22): the picker waits until the user confirms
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
    }

    private func pick(_ id: String) {
        tapScrollUntil = Date().addingTimeInterval(0.7)
        director.choose(id)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { centred = id }
    }
}

struct ThemeCard: View {
    let theme: CameraTheme
    let selected: Bool
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [theme.light(.body), theme.color(.body), theme.deep(.body)], startPoint: .topLeading, endPoint: .bottomTrailing))
            if let img = RealSkin.thumb(theme) {
                // build 24+: the rendered camera itself instead of a drawn colour stripe
                Image(uiImage: img).resizable().interpolation(.high).scaledToFit()
                    .frame(width: 44, height: 72)
                    .shadow(color: Color.black.opacity(0.35), radius: 3, y: 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .padding(.trailing, 5)
            } else {
                // a stripe of the trim + bezel colours
                HStack(spacing: 0) {
                    theme.color(.bezel).frame(width: 18)
                    theme.color(.trim).frame(width: 10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            if let m = theme.mood {
                MoodGlyph(mood: m, d: 22)
                    .padding(8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: theme.number).font(Clay.font(22, .heavy)).monospacedDigit()
                Text(verbatim: theme.name).font(Clay.font(11, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: RealSkin.thumb(theme) == nil ? nil : 56, alignment: .leading)
            .foregroundStyle(theme.ink(on: .body))
            .padding(10)
        }
        .frame(width: 104, height: 78)
        // launch build: locked cameras (Lahza Pro) carry a small lock
        .overlay(alignment: .bottomTrailing) { ProLockBadge(id: theme.id, size: 22).padding(5) }
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(selected ? Clay.ink : Color.white.opacity(0.5), lineWidth: selected ? 3.5 : 1.5))
        .overlay(alignment: .topTrailing) {
            if selected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Color.white, Clay.ink)
                    .offset(x: 7, y: -7)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .shadow(color: Clay.shadow.opacity(selected ? 0.4 : 0.18), radius: selected ? 9 : 4, y: selected ? 6 : 3)
        .rotationEffect(.degrees(selected ? -3 : 0))
        .scaleEffect(selected ? 1.1 : 0.94)
        .offset(y: selected ? -6 : 0)
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: selected)
    }
}

struct FinaleTitle: View {
    @ObservedObject var director: IntroDirector
    var body: some View {
        VStack(spacing: 2) {
            Text(verbatim: "lahza")
                .font(Clay.font(34, .heavy))
                .foregroundStyle(Clay.ink)
            Text(verbatim: L("onb.tagline"))
                .font(Clay.font(15, .semibold))
                .foregroundStyle(Clay.inkSoft)
        }
        .opacity(director.brand)
        .offset(y: director.brand > 0 ? 0 : 16)
        .animation(.spring(response: 0.6, dampingFraction: 0.8), value: director.brand)
        .allowsHitTesting(false)
    }
}

/// Comic impact lines + a star where a part snaps on.
struct ImpactBurst: View {
    let seed: Int
    @State private var t: CGFloat = 0
    var body: some View {
        ZStack {
            PopLines(color: Clay.ink.opacity(0.75), count: 5, spread: 300, length: 16)
                .scaleEffect(0.6 + 0.6 * t)
                .rotationEffect(.degrees(Double(seed % 7) * 11))
            Image(systemName: "sparkle")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Color.white)
                .shadow(color: Color(red: 1, green: 0.85, blue: 0.5), radius: 6)
                .scaleEffect(0.4 + t)
                .offset(x: 30, y: -26)
        }
        .opacity(Double(1 - t))
        .onAppear { withAnimation(.easeOut(duration: 0.5)) { t = 1 } }
    }
}

struct IntroSceneView: UIViewRepresentable {
    let director: IntroDirector

    func makeUIView(context: Context) -> SCNView {
        let v = SCNView(frame: .zero, options: nil)
        v.backgroundColor = UIColor(red: 0.975, green: 0.94, blue: 0.89, alpha: 1)
        v.isOpaque = true
        v.antialiasingMode = Studio3D.lite ? .none : .multisampling4X
        v.preferredFramesPerSecond = 60
        v.rendersContinuously = true
        v.isPlaying = true
        v.isUserInteractionEnabled = false
        director.attach(v)
        return v
    }

    func updateUIView(_ uiView: SCNView, context: Context) {}
}

// MARK: - director

final class IntroDirector: NSObject, ObservableObject, SCNSceneRendererDelegate {
    enum Phase { case build, choose, finale }
    struct Impact: Identifiable { let id = UUID(); let point: CGPoint; let seed: Int }

    @Published var phase: Phase = .build
    @Published var flash: Double = 0
    @Published var fade: Double = 1
    @Published var brand: Double = 0
    @Published var titleShown = false
    @Published var impacts: [Impact] = []
    /// 0...1 while the camera is built.
    @Published var buildProgress: Double = 0
    /// 1...0 while choosing (the ring on "This one").
    @Published var chooseLeft: Double = 1
    @Published var themeID: String = ThemeStore.shared.theme.isPreset ? ThemeStore.shared.theme.id : "coral"

    private let scene = SCNScene()
    private weak var view: SCNView?
    private var onDone: ((CameraTheme) -> Void)?
    private var begun = false
    private var finished = false
    private var assemblyDone = false
    private var confirmed = false
    private var replay = false
    private var appearT: CFTimeInterval = 0
    private var log: [[String: Any]] = []
    private var timers: [DispatchWorkItem] = []
    private var timeline: [(Double, () -> Void)] = []
    private var sceneStart: CFTimeInterval = 0
    private var chosen: CameraTheme

    private let rig = SCNNode()
    private let camNode = SCNNode()
    private let holder = SCNNode()
    private var flashLight = SCNNode()
    private var cam3d: Camera3D
    private let objY: Float = 0.75
    private var actors: [Cue] = []

    /// Build 9.7 + choose 4.8 + finale 5.0 + fade 0.5 = 20 s.
    static let assemblyEnd = 9.7
    /// "Choose your camera" confirms itself after this long (the user can tap sooner).
    static let chooseTime = 4.8

    /// Demo recording / UI tests: no system prompts, the carousel turns by itself.
    private var auto: Bool { LaunchArgs.has("--intro-demo") }
    private var testing: Bool { LaunchArgs.uiTesting }

    override init() {
        let start = ThemeStore.shared.theme.isPreset ? ThemeStore.shared.theme : CameraTheme.coral
        chosen = start
        cam3d = Camera3D(theme: start, painted: false, withPrint: true, lite: Studio3D.lite)
        super.init()
    }

    final class Cue {
        let node: SCNNode
        var pending: SCNAction?
        init(_ n: SCNNode) { node = n }
        func runPending() { if let a = pending { node.runAction(a) } }
    }

    func appear(replay: Bool, done: @escaping (CameraTheme) -> Void) {
        onDone = done
        self.replay = replay
        appearT = CACurrentMediaTime()
        Feedback.shared.prepare()
        Feedback.shared.wake()
        log.append(["t": 0, "feel": Feedback.shared.status])
        Feedback.shared.onPlay = { [weak self] f in
            guard let self else { return }
            self.log.append(["t": CACurrentMediaTime() - self.appearT, "sound": f.soundFile])
        }
        let guardItem = DispatchWorkItem { [weak self] in self?.beginIfNeeded() }
        timers.append(guardItem)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: guardItem)
    }

    func attach(_ v: SCNView) {
        view = v
        build()
        v.scene = scene
        v.pointOfView = camNode
        v.delegate = self
    }

    func renderer(_ renderer: SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) {
        guard !begun else { return }
        DispatchQueue.main.async { [weak self] in self?.beginIfNeeded() }
    }

    func teardown() {
        timers.forEach { $0.cancel() }
        timers.removeAll()
        Feedback.shared.onPlay = nil
        scene.rootNode.removeAllActions()
        view?.isPlaying = false
        view?.delegate = nil
    }

    // MARK: timeline

    private func at(_ t: Double, _ f: @escaping () -> Void) { timeline.append((t, f)) }

    /// The build is scripted on a 16.4 s sheet and played at this speed (9.6 s) so the whole intro,
    /// build + choose + finale, runs 20 s.
    static let k: Double = 9.6 / 16.4
    private func T(_ t: Double) -> Double { t * Self.k }

    private func after(_ t: Double, _ f: @escaping () -> Void) {
        let w = DispatchWorkItem { [weak self] in
            guard let self, !self.finished else { return }
            f()
        }
        timers.append(w)
        DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: w)
    }

    private func beginIfNeeded() {
        guard !begun, !finished else { return }
        begun = true
        sceneStart = CACurrentMediaTime()
        log.append(["t": sceneStart - appearT, "event": "scene_start"])
        for (t, f) in timeline { after(t, f) }
        for n in actors { n.runPending() }
        after(0.6) { [weak self] in self?.titleShown = true }
        after(0.05) { [weak self] in
            withAnimation(.linear(duration: Self.assemblyEnd - 0.1)) { self?.buildProgress = 1 }
        }
        after(Self.assemblyEnd) { [weak self] in
            self?.assemblyDone = true
            self?.toChooseIfReady()
        }
    }

    private func play(_ f: Feel, _ k: Float = 1) { Feedback.shared.play(f, intensity: k) }

    private func toChooseIfReady() {
        guard assemblyDone, phase == .build else { return }
        phase = .choose
        chooseLeft = 1
        // UI tests pick a card and tap "This one" themselves (the test runner can stall the app for seconds)
        // no automatic timeout (owner, 2026-12-09 23:22): the screen stays until a style is picked and confirmed;
        // only the scripted demo recording below confirms by itself
        play(.chime, 0.7)
        log.append(["t": CACurrentMediaTime() - appearT, "event": "choose"])
        // the camera sways slowly while you pick
        shot(yaw: 0.35, target: SCNVector3(0, objY - 0.15, 0), dist: fitDistance(), dur: 1.0)
        holder.runAction(.repeatForever(.sequence([
            .rotateTo(x: 0, y: -0.5, z: 0, duration: 2.4, usesShortestUnitArc: true).eased(.easeInEaseOut),
            .rotateTo(x: 0, y: 0.5, z: 0, duration: 2.4, usesShortestUnitArc: true).eased(.easeInEaseOut),
        ])), forKey: "sway")
        if auto || testing && LaunchArgs.has("--intro-auto") {
            // demo recording: three cards, ends on 04 Sunny (the camera screen must open yellow + teal)
            let ids = ["mint", "night", "sunny"]
            for (k, id) in ids.enumerated() { after(0.7 + Double(k) * 1.1) { [weak self] in self?.choose(id) } }
            after(4.4) { [weak self] in self?.confirm() }
        }
    }

    // MARK: choose + finale

    func choose(_ id: String) {
        guard phase == .choose else { return }
        if id == themeID { play(.toggle, 0.5); return } // tapping the picked card again still answers
        guard let t = CameraTheme.presets.first(where: { $0.id == id }) else { return }
        themeID = id
        chosen = t
        play(.theme)
        after(0.12) { [weak self] in self?.play(.paint, 0.6) }
        cam3d.recolor(t, sweep: true)
        cam3d.root.runAction(cam3d.sweepAction(duration: 0.75), forKey: "sweep")
        let spin = SCNAction.rotateBy(x: 0, y: CGFloat.pi * 2, z: 0, duration: 0.8).eased(.easeInEaseOut)
        cam3d.root.runAction(spin, forKey: "spin")
        jolt(0.015)
        log.append(["t": CACurrentMediaTime() - appearT, "theme": id])
    }

    func confirm() {
        guard phase == .choose, !confirmed else { return }
        confirmed = true
        play(.snap)
        ThemeStore.shared.commit(chosen)
        holder.removeAction(forKey: "sway")
        holder.runAction(.rotateTo(x: 0, y: 0, z: 0, duration: 0.6, usesShortestUnitArc: true).eased(.easeInEaseOut))
        withAnimation { phase = .finale }
        finale()
    }

    private func finale() {
        shot(yaw: 0, target: SCNVector3(0, objY - 0.3, 0), dist: fitDistance() * 1.04, dur: 1.0)
        after(0.75) { [weak self] in self?.play(.flashPop) }
        after(1.05) { [weak self] in self?.fireFlash() }
        after(1.35) { [weak self] in self?.play(.whirr) }
        let p = cam3d.printNode
        p.runAction(.sequence([
            .wait(duration: 1.35),
            .unhide(),
            .customAction(duration: 1.0) { n, e in
                let k = Float(e) / 1.0
                n.scale = SCNVector3(1, max(0.001, k), 1)
                n.position.x = 0.004 * sin(k * 90)
            },
            .group([
                .move(by: SCNVector3(0.1, -0.3, 0.3), duration: 0.5).eased(.easeOut),
                .rotateBy(x: -0.3, y: 0.12, z: -0.14, duration: 0.5),
            ]),
        ]))
        after(2.5) { [weak self] in
            self?.play(.printSlide)
            self?.develop()
        }
        after(2.7) { [weak self] in self?.brand = 1 }
        after(3.7) { [weak self] in
            guard let self else { return }
            self.play(.chime)
            Studio3D.sparkles(on: self.cam3d.root, count: Studio3D.lite ? 160 : 420)
        }
        after(5.0) { [weak self] in self?.finish() }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        timers.forEach { $0.cancel() }
        timers.removeAll()
        log.append(["t": CACurrentMediaTime() - appearT, "event": "finished", "feelEnd": Feedback.shared.status])
        writeLog()
        withAnimation(.easeInOut(duration: 0.5)) { fade = 0 }
        let t = chosen
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.onDone?(t) }
    }

    private func writeLog() {
        guard LaunchArgs.has("--intro-demo") || LaunchArgs.has("--intro-log") || LaunchArgs.uiTesting else { return }
        let doc = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let out: [String: Any] = ["appear_to_scene": sceneStart > 0 ? sceneStart - appearT : -1, "events": log]
        if let d = try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted]) {
            try? d.write(to: doc.appendingPathComponent("intro_events.json"))
        }
    }

    // MARK: scene

    private func build() {
        flashLight = Studio3D.lights(in: scene)
        let c = SCNCamera()
        c.fieldOfView = 28
        c.zNear = 0.1
        c.zFar = 80
        c.wantsHDR = false
        if !Studio3D.lite {
            c.wantsDepthOfField = true
            c.focusDistance = 12
            c.fStop = 2.4
            c.screenSpaceAmbientOcclusionIntensity = 0.5
            c.screenSpaceAmbientOcclusionRadius = 0.25
        }
        camNode.camera = c
        rig.addChildNode(camNode)
        scene.rootNode.addChildNode(rig)
        holder.position = SCNVector3(0, objY, 0)
        holder.addChildNode(cam3d.root)
        scene.rootNode.addChildNode(holder)
        // opening wide shot from the lens side, three-quarter view
        rig.eulerAngles = SCNVector3(-0.12, Float.pi + 0.6, 0)
        camNode.position = SCNVector3(0, objY + 0.1, 22)
        choreograph()
    }

    /// Distance at which the whole body fits the width (and the upper part of the height).
    private func fitDistance() -> Float {
        var size = view?.bounds.size ?? .zero
        if size.width < 10 { size = UIScreen.main.bounds.size }
        let aspect = max(0.3, Double(size.width / max(1, size.height)))
        let halfW = 1.6
        let byW = halfW / (tan(14.0 * .pi / 180) * aspect)
        let byH = 3.05 / tan(14.0 * .pi / 180)
        return Float(min(18, max(10, max(byW, byH))))
    }

    /// The assembly shot: the whole body (and flash block) centred at about 70 % of the screen width,
    /// never closer than that divided by 1.3 (`push` 1...1.3).
    private func assemblyDistance(push: Float = 1) -> Float {
        var size = view?.bounds.size ?? .zero
        if size.width < 10 { size = UIScreen.main.bounds.size }
        let aspect = max(0.3, Double(size.width / max(1, size.height)))
        let t = tan(14.0 * .pi / 180)
        let byW = (1.6 / 0.70) / (t * aspect)       // body half-width 1.6 → 70 % of the width
        let byH = 3.3 / (t * 0.78)                  // flash top to slot: leave room for the title and the bar
        let d = Float(min(26, max(12, max(byW, byH))))
        return d / min(1.3, max(1, push))
    }

    /// Point the camera: turn the rig to `yaw` and move the lens so `target` (world) is centred at `dist`.
    private func shot(yaw: Float, target: SCNVector3, dist: Float, dur: Double, pitch: Float = -0.06) {
        let c = cos(yaw), s = sin(yaw)
        let lx: Float = target.x * c - target.z * s
        let lz: Float = target.x * s + target.z * c
        let local = SCNVector3(lx, target.y, lz + dist)
        rig.removeAction(forKey: "shot")
        camNode.removeAction(forKey: "shot")
        rig.runAction(.rotateTo(x: CGFloat(pitch), y: CGFloat(yaw), z: 0, duration: dur, usesShortestUnitArc: true).eased(.easeInEaseOut), forKey: "shot")
        camNode.runAction(.move(to: local, duration: dur).eased(.easeInEaseOut), forKey: "shot")
    }

    private func shotAt(_ t: Double, yaw: Float, target: SCNVector3, dist: Float, dur: Double) {
        at(T(t)) { [weak self] in
            self?.shot(yaw: yaw, target: target, dist: dist, dur: dur * Self.k)
            self?.play(.whoosh, 0.3)
        }
    }

    private func world(_ n: SCNNode) -> SCNVector3 {
        let p = n.position
        return SCNVector3(p.x, p.y + objY, p.z)
    }

    private func choreograph() {
        let m = cam3d
        let y = objY
        let pi = Float.pi
        // every build shot keeps the whole camera in frame, centred (owner: the build-8 close-ups were too close)
        let full = assemblyDistance()
        let near = assemblyDistance(push: 1.25)
        let mid = SCNVector3(0, y + 0.1, 0)
        // 0. wide, lens side
        shotAt(0.0, yaw: pi + 0.5, target: mid, dist: full * 1.05, dur: 1.4)
        enter(m.node("shell"), from: SCNVector3(0, 7, 0), rot: SCNVector3(0, 0, 0.35), at: 0.3, dur: 0.45, land: .snap)
        enter(m.node("face"), from: SCNVector3(0, 0.4, -7), rot: SCNVector3(0.5, -0.3, 0), at: 1.0, dur: 0.4, land: .snap, scale: 1.25)
        // 1. lens close-up: barrel, the engraved ring spinning on, glass
        shotAt(1.6, yaw: pi + 0.25, target: SCNVector3(0, y + 0.25, 0), dist: near, dur: 0.9)
        let lens = m.node("lens")
        lens.isHidden = true
        at(T(2.0)) { lens.isHidden = false }
        pop(lens.childNode(withName: "barrel", recursively: false) ?? SCNNode(), at: 2.0, dur: 0.28, land: .lensPop)
        if let ring = lens.childNode(withName: "lensRing", recursively: false) {
            let target = ring.position
            ring.position = SCNVector3(target.x, target.y, target.z - 2.5)
            ring.isHidden = true
            let a = Cue(ring)
            a.pending = .sequence([.wait(duration: T(2.55)), .unhide(), .group([
                .move(to: target, duration: 0.5).eased(.backOut),
                .rotateBy(x: 0, y: CGFloat.pi * 4, z: 0, duration: 0.55).eased(.easeOut),
            ])])
            actors.append(a)
            landing(ring, at: T(3.05), .knob, sparkle: true)
            at(T(3.2)) { [weak self] in self?.play(.knob, 0.7) }
        }
        if let rt = lens.childNode(withName: "ringText", recursively: false) { pop(rt, at: 3.0, dur: 0.2, land: nil) }
        for name in ["lensGlass", "lensInner0", "lensInner1", "lensInner2"] {
            if let n = lens.childNode(withName: name, recursively: false) { pop(n, at: 3.4, dur: 0.22, land: name == "lensGlass" ? .lensPop : nil) }
        }
        pop(m.node("vfFront"), at: 3.75, dur: 0.2, land: .pop)
        // 2. the vents on the side, one click each
        shotAt(4.2, yaw: pi / 2 + 0.45, target: mid, dist: full, dur: 0.8)
        let vents = m.node("vents")
        for k in 0..<5 {
            if let v = vents.childNode(withName: "vent\(k)", recursively: false) { pop(v, at: 4.8 + Double(k) * 0.13, dur: 0.14, land: .counterTick) }
        }
        // 3. the flash block rises, its slider clicks, it blinks
        shotAt(5.6, yaw: pi / 2 - 0.7, target: SCNVector3(0, y + 0.3, 0), dist: near, dur: 0.8)
        enter(m.node("flash"), from: SCNVector3(0, 5, 0), rot: SCNVector3(0, 0, -0.6), at: 6.0, dur: 0.4, land: .snap)
        let knob = m.flashSliderKnob
        let k0 = knob.position
        let slide = Cue(knob)
        slide.pending = .sequence([.wait(duration: T(6.8)), .move(to: SCNVector3(k0.x, k0.y + 0.2, k0.z), duration: 0.18).eased(.easeOut),
                                   .wait(duration: 0.3), .move(to: k0, duration: 0.18).eased(.easeOut)])
        actors.append(slide)
        at(T(6.8)) { [weak self] in self?.play(.slide) }
        at(T(7.3)) { [weak self] in self?.play(.toggle, 0.7) }
        at(T(7.45)) { [weak self] in self?.blinkFlash() }
        // 4. turn to the back: bezel + glass
        shotAt(7.7, yaw: 0.05, target: mid, dist: full, dur: 0.9)
        enter(m.node("bezel"), from: SCNVector3(-6, 1.5, 2), rot: SCNVector3(0, 3.6, 0.6), at: 8.1, dur: 0.42, land: .snap)
        pop(m.node("glass"), at: 8.65, dur: 0.26, land: .pop)
        at(T(8.9)) { [weak self] in self?.glowGlass() }
        // 5. shutter close-up: collar, dome, a press
        shotAt(9.2, yaw: -0.22, target: SCNVector3(0, y - 0.1, 0), dist: near, dur: 0.8)
        pop(m.node("shutterRecess"), at: 9.6, dur: 0.16, land: nil)
        enter(m.node("shutterCollar"), from: SCNVector3(4, -2, 2), rot: SCNVector3(Float.pi / 2, 0, 2.4), at: 9.7, dur: 0.34, land: .snap)
        enter(m.node("shutter"), from: SCNVector3(0, 0, 3), rot: SCNVector3(0, 0, 0), at: 10.1, dur: 0.3, land: .lensPop)
        let dome = m.shutterDome
        let d0 = dome.position
        let press = Cue(dome)
        press.pending = .sequence([.wait(duration: T(10.75)), .move(to: SCNVector3(d0.x, d0.y, d0.z - 0.06), duration: 0.07),
                                   .move(to: d0, duration: 0.16).eased(.backOut)])
        actors.append(press)
        at(T(10.75)) { [weak self] in self?.play(.shutterDown); self?.play(.clack, 0.8) }
        // 6. the look dial spins in and clicks
        enter(m.node("dial"), from: SCNVector3(4, 0.6, 1.5), rot: SCNVector3(Float.pi / 2, 0, 4), at: 11.1, dur: 0.34, land: .knob)
        let dial = m.node("dial")
        let dialTurn = Cue(dial)
        dialTurn.pending = .sequence([.wait(duration: T(11.6)), .rotateBy(x: 0, y: CGFloat.pi / 4, z: 0, duration: 0.12), .wait(duration: 0.12),
                                      .rotateBy(x: 0, y: CGFloat.pi / 4, z: 0, duration: 0.12), .wait(duration: 0.12),
                                      .rotateBy(x: 0, y: -CGFloat.pi / 2, z: 0, duration: 0.2)])
        actors.append(dialTurn)
        at(T(11.62)) { [weak self] in self?.play(.knob, 0.8) }
        at(T(11.86)) { [weak self] in self?.play(.knob, 0.8) }
        at(T(12.1)) { [weak self] in self?.play(.knob, 0.6) }
        // 7. lower face: buttons, drawer tab, slot, strap
        shotAt(12.2, yaw: 0.2, target: mid, dist: full, dur: 0.8)
        pop(m.node("album"), at: 12.5, dur: 0.2, land: .pop)
        pop(m.node("pill"), at: 12.7, dur: 0.2, land: .pop)
        at(T(12.95)) { [weak self] in self?.play(.toggle, 0.8) }
        pop(m.node("tab"), at: 13.1, dur: 0.18, land: .pop)
        enter(m.node("slot"), from: SCNVector3(0, -5, 1), rot: SCNVector3(0.8, 0, 0), at: 13.3, dur: 0.34, land: .snap)
        pop(m.node("lug"), at: 13.8, dur: 0.16, land: .pop)
        at(T(13.85)) { [weak self] in self?.play(.whoosh, 0.6) }
        for (i, b) in m.beads.enumerated() {
            b.scale = SCNVector3(0.001, 0.001, 0.001)
            let a = Cue(b)
            a.pending = .sequence([.wait(duration: T(13.9) + Double(i / 2) * 0.004), .scale(to: 1, duration: 0.12).eased(.easeOut)])
            actors.append(a)
        }
        // 8. a full turn while the paint sweeps over it, then sparkle
        at(T(14.4)) { [weak self] in
            guard let self else { return }
            self.shot(yaw: 0, target: mid, dist: full, dur: 0.75)
            self.cam3d.root.runAction(.rotateBy(x: 0, y: CGFloat.pi * 2, z: 0, duration: 1.6).eased(.easeInEaseOut), forKey: "turn")
            self.play(.whoosh, 0.7)
        }
        at(T(14.9)) { [weak self] in self?.play(.paint) }
        let sw = Cue(m.root)
        sw.pending = .sequence([.wait(duration: T(14.9)), m.sweepAction(duration: 0.95)])
        actors.append(sw)
        at(T(16.1)) { [weak self] in
            guard let self else { return }
            self.play(.sparkle)
            Studio3D.sparkles(on: self.cam3d.root, count: Studio3D.lite ? 200 : 520)
            self.jolt(0.02)
        }
    }

    // MARK: effects

    private func enter(_ n: SCNNode, from: SCNVector3, rot: SCNVector3, at t: Double, dur: Double, land: Feel?, scale: Float = 0.7) {
        let target = n.position
        let targetEuler = n.eulerAngles
        let targetScale = n.scale
        n.position = SCNVector3(target.x + from.x, target.y + from.y, target.z + from.z)
        n.eulerAngles = SCNVector3(targetEuler.x + rot.x, targetEuler.y + rot.y, targetEuler.z + rot.z)
        n.scale = SCNVector3(targetScale.x * scale, targetScale.y * scale, targetScale.z * scale)
        n.isHidden = true
        let fly = SCNAction.group([
            .move(to: target, duration: dur).eased(.backOut),
            .rotateTo(x: CGFloat(targetEuler.x), y: CGFloat(targetEuler.y), z: CGFloat(targetEuler.z), duration: dur * 0.9, usesShortestUnitArc: false).eased(.easeOut),
            .customScale(to: targetScale, duration: dur),
        ])
        let a = Cue(n)
        a.pending = .sequence([.wait(duration: T(t)), .unhide(), fly, squash(targetScale)])
        actors.append(a)
        landing(n, at: T(t) + dur, land, sparkle: land == .snap)
    }

    private func pop(_ n: SCNNode, at t: Double, dur: Double, land: Feel?) {
        let s = n.scale
        n.scale = SCNVector3(0.001, 0.001, 0.001)
        n.isHidden = true
        let a = Cue(n)
        a.pending = .sequence([.wait(duration: T(t)), .unhide(), .customScale(to: SCNVector3(s.x * 1.2, s.y * 1.2, s.z * 1.2), duration: dur * 0.7).eased(.easeOut),
                               .customScale(to: s, duration: dur * 0.5).eased(.easeInEaseOut)])
        actors.append(a)
        landing(n, at: T(t) + dur * 0.7, land, sparkle: false)
    }

    private func landing(_ n: SCNNode, at t: Double, _ land: Feel?, sparkle: Bool) {
        at(t) { [weak self] in
            guard let self else { return }
            if let f = land { self.play(f) }
            let wp = n.presentation.worldPosition
            Studio3D.confetti(at: wp, in: self.scene)
            self.impact(at: wp)
            if sparkle { self.play(.sparkle, 0.35) }
            self.jolt(land == .snap ? 0.018 : 0.008)
        }
    }

    private func impact(at wp: SCNVector3) {
        guard let v = view else { return }
        let p = v.projectPoint(wp)
        guard p.z > 0, p.z < 1 else { return }
        let hit = Impact(point: CGPoint(x: CGFloat(p.x), y: CGFloat(p.y)), seed: impacts.count + Int(p.x))
        impacts.append(hit)
        let id = hit.id
        after(0.6) { [weak self] in self?.impacts.removeAll { $0.id == id } }
    }

    private func squash(_ s: SCNVector3) -> SCNAction {
        .sequence([
            .customScale(to: SCNVector3(s.x * 1.08, s.y * 0.9, s.z * 1.08), duration: 0.07).eased(.easeOut),
            .customScale(to: SCNVector3(s.x * 0.97, s.y * 1.04, s.z * 0.97), duration: 0.09).eased(.easeInEaseOut),
            .customScale(to: s, duration: 0.1).eased(.easeInEaseOut),
        ])
    }

    /// The whole camera gives a tiny bounce when a part snaps on.
    private func jolt(_ k: Float) {
        holder.removeAction(forKey: "jolt")
        holder.runAction(.sequence([
            .customScale(to: SCNVector3(1 + k, 1 - k, 1 + k), duration: 0.06),
            .customScale(to: SCNVector3(1, 1, 1), duration: 0.16).eased(.easeOut),
        ]), forKey: "jolt")
    }

    private func blinkFlash() {
        play(.flashPop, 0.6)
        guard let fw = cam3d.flashWindow else { return }
        fw.emission.intensity = 1.6
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.4
        fw.emission.intensity = 0
        SCNTransaction.commit()
    }

    private func glowGlass() {
        play(.sparkle, 0.4)
        guard let g = cam3d.glassMat else { return }
        g.emission.intensity = 0.9
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.8
        g.emission.intensity = 0.2
        SCNTransaction.commit()
    }

    private func fireFlash() {
        if let fw = cam3d.flashWindow {
            fw.emission.intensity = 2
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.45
            fw.emission.intensity = 0.25
            SCNTransaction.commit()
        }
        flashLight.light?.intensity = 2500
        flashLight.runAction(.customAction(duration: 0.5) { n, e in
            n.light?.intensity = 2500 * pow(1 - e / 0.5, 2)
        })
        flash = 0.85
        withAnimation(.easeOut(duration: 0.4)) { flash = 0 }
        jolt(0.012)
        play(.clack)
    }

    private func develop() {
        guard let vm = cam3d.developMat else { return }
        vm.transparency = 1
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 1.2
        vm.transparency = 0
        SCNTransaction.commit()
    }
}
