import AVFoundation
import Photos
import QuartzCore
import SceneKit
import simd
import SwiftUI
import UIKit

/// First-launch intro (about 25 s, no skip), real-time 3D:
/// 1. "Building your camera": parts arrive one at a time while the camera cuts to close-ups of each one
///    (the engraved lens ring, the vents, the flash and its slider, the bezel, the shutter, the dial...),
///    each with its own sound, haptic, sparkle and impact lines. The camera turns so you see every side.
///    Under it, a checklist asks for Camera, Photos and Location one after another (system prompts).
/// 2. A full turn and the paint sweep colours it.
/// 3. "Choose your camera": a carousel of numbered colourways; the 3D camera repaints and spins per card.
/// 4. The flash fires, the first print slides out and develops, the name appears, then the camera opens.
struct IntroView: View {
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
                        PermissionChecklist(director: director)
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
        Text(verbatim: L(key))
            .font(Clay.font(30, .heavy))
            .foregroundStyle(Clay.ink)
            .shadow(color: Color.white.opacity(0.8), radius: 0, y: 1)
            .multilineTextAlignment(.center)
            .id(key)
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
            .opacity(director.titleShown ? 1 : 0)
            .animation(.spring(response: 0.45, dampingFraction: 0.75), value: key)
            .animation(.easeOut(duration: 0.5), value: director.titleShown)
            .accessibilityIdentifier("intro.title")
    }
}

/// Camera · Photos · Location, ticked one by one as the system prompts are answered, and a privacy line.
struct PermissionChecklist: View {
    @ObservedObject var director: IntroDirector
    var body: some View {
        VStack(spacing: 9) {
            ForEach(Array(IntroDirector.perms.enumerated()), id: \.offset) { i, p in
                let state = director.permState[i]
                HStack(spacing: 10) {
                    ZStack {
                        Circle().fill(state == nil ? Color.white.opacity(0.7) : (state == true ? Clay.accent : Clay.inkSoft.opacity(0.4)))
                            .frame(width: 24, height: 24)
                            .overlay(Circle().strokeBorder(Clay.creamDeep, lineWidth: 1.5))
                        if let s = state {
                            Image(systemName: s ? "checkmark" : "minus").font(.system(size: 12, weight: .heavy)).foregroundStyle(.white)
                                .transition(.scale.combined(with: .opacity))
                        } else if director.permAsking == i {
                            ProgressView().scaleEffect(0.6)
                        }
                    }
                    Text(verbatim: L(p.title)).font(Clay.font(16, .heavy)).foregroundStyle(Clay.ink)
                    Spacer(minLength: 0)
                }
                .frame(width: 210)
                .scaleEffect(director.permAsking == i ? 1.05 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.55), value: state)
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("intro.perm.\(p.id)")
                .accessibilityValue(state == nil ? "waiting" : (state == true ? "granted" : "skipped"))
            }
            Text(verbatim: L("intro.privacy"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Clay.inkSoft)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 30)
                .padding(.top, 4)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 18)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color.white.opacity(0.55)).blur(radius: 0.5))
        .padding(.horizontal, 20)
    }
}

/// Numbered colourway cards; the centred one paints the 3D camera. "This one" confirms.
struct ColourCarousel: View {
    @ObservedObject var director: IntroDirector
    @State private var centred: String?

    var body: some View {
        VStack(spacing: 16) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(CameraTheme.presets) { t in
                        ThemeCard(theme: t, selected: director.themeID == t.id)
                            .id(t.id)
                            .onTapGesture { withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { centred = t.id } }
                            .accessibilityElement(children: .ignore)
                            .accessibilityIdentifier("intro.card.\(t.id)")
                            .accessibilityLabel(t.number + " " + t.name)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { centred = t.id }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 140)
                .padding(.vertical, 10)
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $centred, anchor: .center)
            .frame(height: 112)
            .onChange(of: centred) { _, id in if let id { director.choose(id) } }
            .onChange(of: director.themeID) { _, id in if centred != id { withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { centred = id } } }
            .onAppear { centred = director.themeID }
            Button { director.confirm() } label: {
                Text(verbatim: L("intro.confirm"))
                    .font(Clay.font(18, .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 200, height: 54)
                    .background(Capsule().fill(Clay.ink))
                    .shadow(color: Clay.shadow.opacity(0.35), radius: 6, y: 4)
            }
            .buttonStyle(PressStyle(depth: 3))
            .accessibilityIdentifier("intro.confirm")
        }
    }
}

struct ThemeCard: View {
    let theme: CameraTheme
    let selected: Bool
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [theme.light(.body), theme.color(.body), theme.deep(.body)], startPoint: .topLeading, endPoint: .bottomTrailing))
            // a stripe of the trim + bezel colours
            HStack(spacing: 0) {
                theme.color(.bezel).frame(width: 18)
                theme.color(.trim).frame(width: 10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: theme.number).font(Clay.font(22, .heavy)).monospacedDigit()
                Text(verbatim: theme.name).font(Clay.font(11, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(theme.ink(on: .body))
            .padding(10)
        }
        .frame(width: 104, height: 78)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(selected ? 1 : 0.5), lineWidth: selected ? 3.5 : 1.5))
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
            Text(verbatim: "lahza · لحظة")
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
    struct Perm { let id: String; let title: String }
    static let perms = [Perm(id: "camera", title: "intro.perm.camera"), Perm(id: "photos", title: "intro.perm.photos"), Perm(id: "location", title: "intro.perm.location")]

    @Published var phase: Phase = .build
    @Published var flash: Double = 0
    @Published var fade: Double = 1
    @Published var brand: Double = 0
    @Published var titleShown = false
    @Published var impacts: [Impact] = []
    @Published var permState: [Bool?] = [nil, nil, nil]
    @Published var permAsking: Int?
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

    static let assemblyEnd = 16.4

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
        after(1.4) { [weak self] in self?.askNext(0) }
        after(Self.assemblyEnd) { [weak self] in
            self?.assemblyDone = true
            self?.toChooseIfReady()
        }
    }

    private func play(_ f: Feel, _ k: Float = 1) { Feedback.shared.play(f, intensity: k) }

    // MARK: permissions (woven into the build)

    private func askNext(_ i: Int) {
        guard i < Self.perms.count, !finished else { toChooseIfReady(); return }
        permAsking = i
        let answer: (Bool) -> Void = { [weak self] ok in
            DispatchQueue.main.async {
                guard let self else { return }
                withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) {
                    self.permState[i] = ok
                    self.permAsking = nil
                }
                self.play(ok ? .pop : .button)
                self.log.append(["t": CACurrentMediaTime() - self.appearT, "perm": Self.perms[i].id, "granted": ok])
                self.after(0.7) { self.askNext(i + 1) }
            }
        }
        if auto || testing {
            after(replay ? 0.5 : 2.6) { answer(true) }
            return
        }
        switch i {
        case 0:
            let s = AVCaptureDevice.authorizationStatus(for: .video)
            if s == .notDetermined { AVCaptureDevice.requestAccess(for: .video) { answer($0) } } else { after(0.4) { answer(s == .authorized) } }
        case 1:
            let s = PHPhotoLibrary.authorizationStatus(for: .addOnly)
            if s == .notDetermined {
                PHPhotoLibrary.requestAuthorization(for: .addOnly) { st in answer(st == .authorized || st == .limited) }
            } else { after(0.4) { answer(s == .authorized || s == .limited) } }
        default:
            LocationService.shared.request { ok in answer(ok) }
        }
    }

    private func toChooseIfReady() {
        guard assemblyDone, phase == .build, !permState.contains(where: { $0 == nil }), permAsking == nil else { return }
        phase = .choose
        play(.chime, 0.7)
        log.append(["t": CACurrentMediaTime() - appearT, "event": "choose"])
        // the camera sways slowly while you pick
        shot(yaw: 0.35, target: SCNVector3(0, objY - 0.15, 0), dist: fitDistance(), dur: 1.0)
        holder.runAction(.repeatForever(.sequence([
            .rotateTo(x: 0, y: -0.5, z: 0, duration: 2.4, usesShortestUnitArc: true).eased(.easeInEaseOut),
            .rotateTo(x: 0, y: 0.5, z: 0, duration: 2.4, usesShortestUnitArc: true).eased(.easeInEaseOut),
        ])), forKey: "sway")
        if auto || testing && LaunchArgs.has("--intro-auto") {
            let ids = ["mint", "sunny", "night", "coral"]
            for (k, id) in ids.enumerated() { after(1.3 + Double(k) * 1.35) { [weak self] in self?.choose(id) } }
            after(1.3 + Double(ids.count) * 1.35 + 0.4) { [weak self] in self?.confirm() }
        }
    }

    // MARK: choose + finale

    func choose(_ id: String) {
        guard phase == .choose, id != themeID, let t = CameraTheme.presets.first(where: { $0.id == id }) else { return }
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
        after(1.1) { [weak self] in self?.play(.flashPop) }
        after(1.43) { [weak self] in self?.fireFlash() }
        after(1.8) { [weak self] in self?.play(.whirr) }
        let p = cam3d.printNode
        p.runAction(.sequence([
            .wait(duration: 1.8),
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
        after(3.0) { [weak self] in
            self?.play(.printSlide)
            self?.develop()
        }
        after(3.3) { [weak self] in self?.brand = 1 }
        after(4.6) { [weak self] in
            guard let self else { return }
            self.play(.chime)
            Studio3D.sparkles(on: self.cam3d.root, count: Studio3D.lite ? 160 : 420)
        }
        after(6.0) { [weak self] in self?.finish() }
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
        guard LaunchArgs.has("--intro-demo") || LaunchArgs.uiTesting else { return }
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
        camNode.position = SCNVector3(0, objY - 0.15, 17)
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
        at(t) { [weak self] in
            self?.shot(yaw: yaw, target: target, dist: dist, dur: dur)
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
        let wide = fitDistance()
        // 0. wide, lens side
        shotAt(0.0, yaw: pi + 0.5, target: SCNVector3(0, y - 0.15, 0), dist: wide * 1.05, dur: 1.4)
        enter(m.node("shell"), from: SCNVector3(0, 7, 0), rot: SCNVector3(0, 0, 0.35), at: 0.3, dur: 0.45, land: .snap)
        enter(m.node("face"), from: SCNVector3(0, 0.4, -7), rot: SCNVector3(0.5, -0.3, 0), at: 1.0, dur: 0.4, land: .snap, scale: 1.25)
        // 1. lens close-up: barrel, the engraved ring spinning on, glass
        shotAt(1.6, yaw: pi + 0.12, target: SCNVector3(0, y + 0.75, -0.6), dist: 4.4, dur: 0.9)
        let lens = m.node("lens")
        lens.isHidden = true
        at(2.0) { lens.isHidden = false }
        pop(lens.childNode(withName: "barrel", recursively: false) ?? SCNNode(), at: 2.0, dur: 0.28, land: .lensPop)
        if let ring = lens.childNode(withName: "lensRing", recursively: false) {
            let target = ring.position
            ring.position = SCNVector3(target.x, target.y, target.z - 2.5)
            ring.isHidden = true
            let a = Cue(ring)
            a.pending = .sequence([.wait(duration: 2.55), .unhide(), .group([
                .move(to: target, duration: 0.5).eased(.backOut),
                .rotateBy(x: 0, y: CGFloat.pi * 4, z: 0, duration: 0.55).eased(.easeOut),
            ])])
            actors.append(a)
            landing(ring, at: 3.05, .knob, sparkle: true)
            at(3.2) { [weak self] in self?.play(.knob, 0.7) }
            at(3.35) { [weak self] in self?.play(.knob, 0.5) }
        }
        if let rt = lens.childNode(withName: "ringText", recursively: false) { pop(rt, at: 3.0, dur: 0.2, land: nil) }
        for name in ["lensGlass", "lensInner0", "lensInner1", "lensInner2"] {
            if let n = lens.childNode(withName: name, recursively: false) { pop(n, at: 3.4, dur: 0.22, land: name == "lensGlass" ? .lensPop : nil) }
        }
        pop(m.node("vfFront"), at: 3.75, dur: 0.2, land: .pop)
        // 2. the vents on the side, one click each
        shotAt(4.2, yaw: pi / 2, target: SCNVector3(1.1, y + 0.45, 0), dist: 3.8, dur: 0.8)
        let vents = m.node("vents")
        for k in 0..<5 {
            if let v = vents.childNode(withName: "vent\(k)", recursively: false) { pop(v, at: 4.8 + Double(k) * 0.13, dur: 0.14, land: .counterTick) }
        }
        // 3. the flash block rises, its slider clicks, it blinks
        shotAt(5.6, yaw: pi / 2 - 0.55, target: SCNVector3(0.6, y + 2.15, 0), dist: 4.4, dur: 0.8)
        enter(m.node("flash"), from: SCNVector3(0, 5, 0), rot: SCNVector3(0, 0, -0.6), at: 6.0, dur: 0.4, land: .snap)
        let knob = m.flashSliderKnob
        let k0 = knob.position
        let slide = Cue(knob)
        slide.pending = .sequence([.wait(duration: 6.8), .move(to: SCNVector3(k0.x, k0.y + 0.2, k0.z), duration: 0.18).eased(.easeOut),
                                   .wait(duration: 0.3), .move(to: k0, duration: 0.18).eased(.easeOut)])
        actors.append(slide)
        at(6.8) { [weak self] in self?.play(.slide) }
        at(7.3) { [weak self] in self?.play(.toggle, 0.7) }
        at(7.45) { [weak self] in self?.blinkFlash() }
        // 4. turn to the back: bezel + glass
        shotAt(7.7, yaw: 0.05, target: SCNVector3(0, y + 0.66, 0.3), dist: 6.2, dur: 0.9)
        enter(m.node("bezel"), from: SCNVector3(-6, 1.5, 2), rot: SCNVector3(0, 3.6, 0.6), at: 8.1, dur: 0.42, land: .snap)
        pop(m.node("glass"), at: 8.65, dur: 0.26, land: .pop)
        at(8.9) { [weak self] in self?.glowGlass() }
        // 5. shutter close-up: collar, dome, a press
        shotAt(9.2, yaw: -0.25, target: SCNVector3(-0.04, y - 1.24, 0.3), dist: 3.6, dur: 0.8)
        pop(m.node("shutterRecess"), at: 9.6, dur: 0.16, land: nil)
        enter(m.node("shutterCollar"), from: SCNVector3(4, -2, 2), rot: SCNVector3(Float.pi / 2, 0, 2.4), at: 9.7, dur: 0.34, land: .snap)
        enter(m.node("shutter"), from: SCNVector3(0, 0, 3), rot: SCNVector3(0, 0, 0), at: 10.1, dur: 0.3, land: .lensPop)
        let dome = m.shutterDome
        let d0 = dome.position
        let press = Cue(dome)
        press.pending = .sequence([.wait(duration: 10.75), .move(to: SCNVector3(d0.x, d0.y, d0.z - 0.06), duration: 0.07),
                                   .move(to: d0, duration: 0.16).eased(.backOut)])
        actors.append(press)
        at(10.75) { [weak self] in self?.play(.shutterDown); self?.play(.clack, 0.8) }
        // 6. the look dial spins in and clicks
        enter(m.node("dial"), from: SCNVector3(4, 0.6, 1.5), rot: SCNVector3(Float.pi / 2, 0, 4), at: 11.1, dur: 0.34, land: .knob)
        let dial = m.node("dial")
        let dialTurn = Cue(dial)
        dialTurn.pending = .sequence([.wait(duration: 11.6), .rotateBy(x: 0, y: CGFloat.pi / 4, z: 0, duration: 0.12), .wait(duration: 0.12),
                                      .rotateBy(x: 0, y: CGFloat.pi / 4, z: 0, duration: 0.12), .wait(duration: 0.12),
                                      .rotateBy(x: 0, y: -CGFloat.pi / 2, z: 0, duration: 0.2)])
        actors.append(dialTurn)
        at(11.62) { [weak self] in self?.play(.knob, 0.8) }
        at(11.86) { [weak self] in self?.play(.knob, 0.8) }
        at(12.1) { [weak self] in self?.play(.knob, 0.6) }
        // 7. lower face: buttons, drawer tab, slot, strap
        shotAt(12.2, yaw: 0.2, target: SCNVector3(0, y - 1.0, 0.3), dist: 6.4, dur: 0.8)
        pop(m.node("album"), at: 12.5, dur: 0.2, land: .pop)
        pop(m.node("pill"), at: 12.7, dur: 0.2, land: .pop)
        at(12.95) { [weak self] in self?.play(.toggle, 0.8) }
        pop(m.node("tab"), at: 13.1, dur: 0.18, land: .pop)
        enter(m.node("slot"), from: SCNVector3(0, -5, 1), rot: SCNVector3(0.8, 0, 0), at: 13.3, dur: 0.34, land: .snap)
        pop(m.node("lug"), at: 13.8, dur: 0.16, land: .pop)
        at(13.85) { [weak self] in self?.play(.whoosh, 0.6) }
        for (i, b) in m.beads.enumerated() {
            b.scale = SCNVector3(0.001, 0.001, 0.001)
            let a = Cue(b)
            a.pending = .sequence([.wait(duration: 13.9 + Double(i / 2) * 0.004), .scale(to: 1, duration: 0.12).eased(.easeOut)])
            actors.append(a)
        }
        // 8. a full turn while the paint sweeps over it, then sparkle
        at(14.4) { [weak self] in
            guard let self else { return }
            self.shot(yaw: 0, target: SCNVector3(0, y - 0.15, 0), dist: wide, dur: 0.9)
            self.cam3d.root.runAction(.rotateBy(x: 0, y: CGFloat.pi * 2, z: 0, duration: 2.0).eased(.easeInEaseOut), forKey: "turn")
            self.play(.whoosh, 0.7)
        }
        at(14.9) { [weak self] in self?.play(.paint) }
        let sw = Cue(m.root)
        sw.pending = .sequence([.wait(duration: 14.9), m.sweepAction(duration: 1.2)])
        actors.append(sw)
        at(16.1) { [weak self] in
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
        a.pending = .sequence([.wait(duration: t), .unhide(), fly, squash(targetScale)])
        actors.append(a)
        at(t) { [weak self] in self?.play(.whoosh, 0.35) }
        landing(n, at: t + dur, land, sparkle: land == .snap)
    }

    private func pop(_ n: SCNNode, at t: Double, dur: Double, land: Feel?) {
        let s = n.scale
        n.scale = SCNVector3(0.001, 0.001, 0.001)
        n.isHidden = true
        let a = Cue(n)
        a.pending = .sequence([.wait(duration: t), .unhide(), .customScale(to: SCNVector3(s.x * 1.2, s.y * 1.2, s.z * 1.2), duration: dur * 0.7).eased(.easeOut),
                               .customScale(to: s, duration: dur * 0.5).eased(.easeInEaseOut)])
        actors.append(a)
        landing(n, at: t + dur * 0.7, land, sparkle: false)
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
