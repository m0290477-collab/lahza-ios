import QuartzCore
import SceneKit
import simd
import SwiftUI
import UIKit

/// First-launch intro, real-time 3D (SceneKit, all geometry built in code): the instant camera's parts
/// fly in and snap together one by one with a pop, a paint sweep colours it coral and sky blue with a
/// sparkle, the flash fires, the first print slides out and develops, then it hands over to the camera.
struct IntroView: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var director = IntroDirector()

    var body: some View {
        GeometryReader { g in
            ZStack {
                Clay.backdrop
                RadialGradient(colors: [Color.white.opacity(0.8), .clear], center: UnitPoint(x: 0.5, y: 0.42), startRadius: 0, endRadius: g.size.width * 0.9)
                IntroSceneView(director: director)
                Color.white.opacity(director.flash).allowsHitTesting(false)
                VStack(spacing: 2) {
                    Spacer()
                    Text(verbatim: "lahza")
                        .font(Clay.font(34, .heavy))
                        .foregroundStyle(Clay.coral)
                        .shadow(color: Clay.coralDeep.opacity(0.5), radius: 0, y: 2)
                    Text(verbatim: L("onb.tagline"))
                        .font(Clay.font(15, .semibold))
                        .foregroundStyle(Clay.inkSoft)
                }
                .opacity(director.title)
                .offset(y: director.title > 0 ? 0 : 16)
                .padding(.bottom, max(28, g.safeAreaInsets.bottom + 10))
                .allowsHitTesting(false)
                VStack {
                    HStack {
                        Spacer()
                        Button { director.skip() } label: {
                            Text(verbatim: L("intro.skip"))
                                .font(Clay.font(14, .heavy))
                                .foregroundStyle(Clay.ink)
                                .padding(.horizontal, 16).frame(height: 36)
                                .background(Capsule().fill(Clay.creamLight.opacity(0.92)))
                                .shadow(color: Clay.shadow.opacity(0.2), radius: 4, y: 2)
                        }
                        .buttonStyle(SquishStyle())
                        .accessibilityIdentifier("intro.skip")
                    }
                    Spacer()
                }
                .padding(.top, max(14, g.safeAreaInsets.top + 6))
                .padding(.horizontal, 18)
            }
            .ignoresSafeArea()
        }
        .opacity(director.fade)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("intro.view")
        .onAppear { director.appear { model.introFinished() } }
        .onDisappear { director.teardown() }
    }
}

struct IntroSceneView: UIViewRepresentable {
    let director: IntroDirector

    func makeUIView(context: Context) -> SCNView {
        let v = SCNView(frame: .zero, options: nil)
        v.backgroundColor = UIColor(red: 0.975, green: 0.94, blue: 0.89, alpha: 1)
        v.isOpaque = true
        v.antialiasingMode = IntroDirector.lite ? .none : .multisampling4X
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
    @Published var flash: Double = 0
    @Published var fade: Double = 1
    @Published var title: Double = 0

    private let scene = SCNScene()
    private weak var view: SCNView?
    private var onDone: (() -> Void)?
    private var begun = false
    private var finished = false
    private var appearT: CFTimeInterval = 0
    private var log: [[String: Any]] = []
    private var timers: [DispatchWorkItem] = []

    private let cam = SCNNode()
    private let rig = SCNNode()
    private let camNode = SCNNode()
    private let flashLight = SCNNode()
    private var paintMats: [SCNMaterial] = []
    private var flashWindow: SCNMaterial?
    private var developMat: SCNMaterial?
    private var printNode = SCNNode()
    private var timeline: [(Double, () -> Void)] = []
    private var sceneStart: CFTimeInterval = 0

    static let total = 8.75
    /// Software-rendered simulator: fewer effects so it keeps up.
    static var lite: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }

    func appear(done: @escaping () -> Void) {
        onDone = done
        appearT = CACurrentMediaTime()
        Feedback.shared.prepare()
        Feedback.shared.onPlay = { [weak self] f in
            guard let self else { return }
            self.log.append(["t": CACurrentMediaTime() - self.appearT, "sound": f.soundFile])
        }
        // never leave the user waiting on a renderer that does not start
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

    func skip() {
        guard !finished else { return }
        Feedback.shared.play(.pop)
        finish(quick: true)
    }

    // MARK: timeline

    private func at(_ t: Double, _ f: @escaping () -> Void) { timeline.append((t, f)) }

    private func beginIfNeeded() {
        guard !begun, !finished else { return }
        begun = true
        sceneStart = CACurrentMediaTime()
        log.append(["t": sceneStart - appearT, "event": "scene_start"])
        for (t, f) in timeline {
            let w = DispatchWorkItem { [weak self] in
                guard let self, !self.finished else { return }
                f()
            }
            timers.append(w)
            DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: w)
        }
        for n in actors { n.runPending() }
        let end = DispatchWorkItem { [weak self] in self?.finish(quick: false) }
        timers.append(end)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8.3, execute: end)
    }

    private func finish(quick: Bool) {
        guard !finished else { return }
        finished = true
        timers.forEach { $0.cancel() }
        timers.removeAll()
        log.append(["t": CACurrentMediaTime() - appearT, "event": quick ? "skipped" : "finished"])
        writeLog()
        withAnimation(.easeInOut(duration: quick ? 0.25 : 0.45)) { fade = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + (quick ? 0.25 : 0.45)) { [weak self] in
            self?.onDone?()
        }
    }

    private func writeLog() {
        guard LaunchArgs.has("--intro-demo") || LaunchArgs.uiTesting else { return }
        let doc = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let out: [String: Any] = ["appear_to_scene": sceneStart > 0 ? sceneStart - appearT : -1, "events": log]
        if let d = try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted]) {
            try? d.write(to: doc.appendingPathComponent("intro_events.json"))
        }
    }

    private func play(_ f: Feel, _ k: Float = 1) { Feedback.shared.play(f, intensity: k) }

    // MARK: scene

    private var actors: [Cue] = []

    /// A node with an entrance queued until the scene starts.
    final class Cue {
        let node: SCNNode
        var pending: SCNAction?
        init(_ n: SCNNode) { node = n }
        func runPending() { if let a = pending { node.runAction(a) } }
    }

    private func build() {
        scene.rootNode.addChildNode(cam)
        lights()
        catcher()
        camera()
        parts()
        sparkleAndFinale()
    }

    private func lights() {
        let key = SCNNode()
        key.light = SCNLight()
        key.light!.type = .directional
        key.light!.intensity = 820
        key.light!.color = UIColor(red: 1, green: 0.96, blue: 0.9, alpha: 1)
        key.light!.castsShadow = true
        key.light!.shadowMode = .deferred
        key.light!.shadowRadius = 14
        key.light!.shadowSampleCount = Self.lite ? 4 : 16
        key.light!.shadowMapSize = Self.lite ? CGSize(width: 1024, height: 1024) : CGSize(width: 2048, height: 2048)
        key.light!.orthographicScale = 7
        key.light!.shadowColor = UIColor(red: 0.42, green: 0.24, blue: 0.18, alpha: 0.32)
        key.eulerAngles = SCNVector3(-0.75, -0.55, 0)
        scene.rootNode.addChildNode(key)

        let rim = SCNNode()
        rim.light = SCNLight()
        rim.light!.type = .directional
        rim.light!.intensity = 380
        rim.light!.color = UIColor(red: 0.8, green: 0.88, blue: 1, alpha: 1)
        rim.eulerAngles = SCNVector3(-0.4, 2.6, 0)
        scene.rootNode.addChildNode(rim)

        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light!.type = .omni
        fill.light!.intensity = 220
        fill.light!.color = UIColor(red: 1, green: 0.9, blue: 0.85, alpha: 1)
        fill.position = SCNVector3(4, -1, 6)
        scene.rootNode.addChildNode(fill)

        let amb = SCNNode()
        amb.light = SCNLight()
        amb.light!.type = .ambient
        amb.light!.intensity = 160
        amb.light!.color = UIColor(red: 1, green: 0.95, blue: 0.9, alpha: 1)
        scene.rootNode.addChildNode(amb)

        flashLight.light = SCNLight()
        flashLight.light!.type = .omni
        flashLight.light!.intensity = 0
        flashLight.light!.color = UIColor.white
        flashLight.position = SCNVector3(0.45, 2.3, 1.6)
        scene.rootNode.addChildNode(flashLight)

        scene.lightingEnvironment.contents = Self.studioEnvironment()
        scene.lightingEnvironment.intensity = 0.9
        // the studio backdrop is part of the scene (an opaque view: transparency + HDR came out black)
        scene.background.contents = Self.backdropImage()
    }

    /// Invisible floor + wall that only catch the camera's soft shadow.
    private func catcher() {
        let floor = SCNNode(geometry: SCNPlane(width: 30, height: 30))
        floor.eulerAngles.x = -Float.pi / 2
        floor.position = SCNVector3(0, -2.02, 0)
        let wall = SCNNode(geometry: SCNPlane(width: 30, height: 30))
        wall.position = SCNVector3(0, 0, -1.4)
        for n in [floor, wall] {
            let m = SCNMaterial()
            m.lightingModel = .shadowOnly
            n.geometry?.materials = [m]
            n.castsShadow = false
            scene.rootNode.addChildNode(n)
        }
    }

    private func camera() {
        let c = SCNCamera()
        c.fieldOfView = 28
        c.zNear = 0.1
        c.zFar = 80
        // No HDR: with HDR the cream backdrop and the clay washed out to white. Depth of field and
        // contact shading stay on a real phone; the simulator renders in software, so it gets a lite pass.
        c.wantsHDR = false
        if !Self.lite {
            c.wantsDepthOfField = true
            c.focusDistance = 11
            c.fStop = 2.2
            c.screenSpaceAmbientOcclusionIntensity = 0.5
            c.screenSpaceAmbientOcclusionRadius = 0.25
        }
        camNode.camera = c
        camNode.position = SCNVector3(0, 0.15, 11)
        rig.addChildNode(camNode)
        rig.eulerAngles = SCNVector3(-0.2, 0.62, 0)
        scene.rootNode.addChildNode(rig)

        let orbit = SCNAction.sequence([
            .rotateTo(x: -0.05, y: -0.16, z: 0, duration: 5.4, usesShortestUnitArc: true).eased(.easeInEaseOut),
            .rotateTo(x: 0, y: 0, z: 0, duration: 2.6, usesShortestUnitArc: true).eased(.easeInEaseOut),
        ])
        let a = Cue(rig)
        a.pending = orbit
        actors.append(a)
        let dolly = Cue(camNode)
        dolly.pending = .sequence([.wait(duration: 5.6), .move(to: SCNVector3(0, -0.15, finalDistance()), duration: 2.4).eased(.easeInEaseOut)])
        actors.append(dolly)
    }

    /// Distance at which the body fills the width roughly like the camera screen does.
    private func finalDistance() -> Float {
        var size = view?.bounds.size ?? .zero
        if size.width < 10 { size = UIScreen.main.bounds.size }
        let aspect = max(0.3, Double(size.width / max(1, size.height)))
        let halfW = 1.22 / 0.88
        let d = halfW / (tan(14.0 * .pi / 180) * aspect)
        return Float(min(14, max(9, d)))
    }

    // MARK: materials

    private static let clayColor = UIColor(red: 0.93, green: 0.91, blue: 0.88, alpha: 1)
    static let coral = UIColor(red: 0.94, green: 0.50, blue: 0.43, alpha: 1)
    static let sky = UIColor(red: 0.52, green: 0.71, blue: 0.92, alpha: 1)
    static let cream = UIColor(red: 0.97, green: 0.92, blue: 0.83, alpha: 1)
    static let rope = UIColor(red: 0.95, green: 0.89, blue: 0.76, alpha: 1)
    static let silver = UIColor(red: 0.86, green: 0.86, blue: 0.88, alpha: 1)

    private static let paintShader = """
    #pragma arguments
    float paintY;
    float3 paintColor;
    #pragma body
    float4 lzw = scn_frame.inverseViewTransform * float4(_surface.position, 1.0);
    float lzd = lzw.y + lzw.x * 0.35 - paintY;
    float lzk = smoothstep(-0.07, 0.07, lzd);
    _surface.diffuse.rgb = mix(_surface.diffuse.rgb, paintColor, lzk);
    float lzb = exp(-(lzd * lzd) / 0.0045);
    _surface.emission.rgb += float3(1.0, 0.92, 0.78) * lzb * 0.6;
    """

    private func paint(_ final: UIColor, rough: CGFloat = 0.42, metal: CGFloat = 0, coat: CGFloat = 0.35) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = Self.clayColor
        m.roughness.contents = rough
        m.metalness.contents = metal
        m.clearCoat.contents = coat
        m.clearCoatRoughness.contents = 0.22
        m.shaderModifiers = [.surface: Self.paintShader]
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        final.getRed(&r, green: &g, blue: &b, alpha: &a)
        // linear colour for the PBR pipeline
        func lin(_ c: CGFloat) -> Float { Float(pow(Double(c), 2.2)) }
        m.setValue(NSValue(scnVector3: SCNVector3(lin(r), lin(g), lin(b))), forKey: "paintColor")
        m.setValue(NSNumber(value: 20.0), forKey: "paintY")
        paintMats.append(m)
        return m
    }

    private func plain(_ c: UIColor, rough: CGFloat = 0.35, metal: CGFloat = 0) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = c
        m.roughness.contents = rough
        m.metalness.contents = metal
        return m
    }

    // MARK: parts

    private func node(_ g: SCNGeometry, _ m: SCNMaterial, _ p: SCNVector3) -> SCNNode {
        g.materials = [m]
        let n = SCNNode(geometry: g)
        n.position = p
        n.castsShadow = true
        return n
    }

    private func roundedRing(outer: CGSize, outerR: CGFloat, inner: CGSize, innerR: CGFloat, depth: CGFloat, chamfer: CGFloat) -> SCNShape {
        let p = UIBezierPath(roundedRect: CGRect(x: -outer.width / 2, y: -outer.height / 2, width: outer.width, height: outer.height), cornerRadius: outerR)
        p.append(UIBezierPath(roundedRect: CGRect(x: -inner.width / 2, y: -inner.height / 2, width: inner.width, height: inner.height), cornerRadius: innerR).reversing())
        p.usesEvenOddFillRule = true
        p.flatness = 0.004
        let s = SCNShape(path: p, extrusionDepth: depth)
        s.chamferRadius = chamfer
        s.chamferMode = .both
        return s
    }

    private func parts() {
        cam.position = SCNVector3(0, -0.1, 0)
        let faceZ: Float = 0.31

        // 1 back shell (cream thickness band)
        let shell = node(SCNBox(width: 2.32, height: 3.88, length: 0.5, chamferRadius: 0.46), paint(Self.cream, rough: 0.5, coat: 0.2), SCNVector3(0, 0, -0.1))
        // 2 coral faceplate with the dark window opening and the slot slit
        let face = node(SCNBox(width: 2.2, height: 3.8, length: 0.62, chamferRadius: 0.42), paint(Self.coral), SCNVector3(0, 0, 0))
        let opening = SCNPlane(width: 1.56, height: 2.06)
        opening.cornerRadius = 0.27
        let openingNode = node(opening, plain(UIColor(red: 0.12, green: 0.12, blue: 0.16, alpha: 1), rough: 0.6), SCNVector3(0, 0.55, faceZ + 0.003))
        face.addChildNode(openingNode)
        let slit = SCNPlane(width: 1.46, height: 0.08)
        slit.cornerRadius = 0.04
        face.addChildNode(node(slit, plain(UIColor(red: 0.15, green: 0.1, blue: 0.1, alpha: 1), rough: 0.8), SCNVector3(0, -1.57, faceZ + 0.004)))

        // 3 sky window ring
        let ring = node(roundedRing(outer: CGSize(width: 1.8, height: 2.3), outerR: 0.38, inner: CGSize(width: 1.5, height: 2.0), innerR: 0.26, depth: 0.16, chamfer: 0.06),
                        paint(Self.sky), SCNVector3(0, 0.55, faceZ + 0.07))
        // 4 viewfinder glass showing a picture
        let glassPlane = SCNPlane(width: 1.5, height: 2.0)
        glassPlane.cornerRadius = 0.25
        let gm = SCNMaterial()
        gm.lightingModel = .physicallyBased
        gm.diffuse.contents = Self.demoImage()
        gm.emission.contents = Self.demoImage()
        gm.emission.intensity = 0.15
        gm.roughness.contents = 0.08
        gm.clearCoat.contents = 1.0
        gm.clearCoatRoughness.contents = 0.05
        let glass = node(glassPlane, gm, SCNVector3(0, 0.55, faceZ + 0.02))
        glass.castsShadow = false

        // 5 flash bump on top
        let bump = node(SCNBox(width: 0.64, height: 0.52, length: 0.44, chamferRadius: 0.15), paint(Self.sky), SCNVector3(0.45, 1.96, 0))
        let fw = SCNMaterial()
        fw.lightingModel = .physicallyBased
        fw.diffuse.contents = UIColor(red: 0.95, green: 0.96, blue: 0.98, alpha: 1)
        fw.roughness.contents = 0.15
        fw.emission.contents = UIColor(red: 1, green: 0.97, blue: 0.85, alpha: 1)
        fw.emission.intensity = 0
        flashWindow = fw
        bump.addChildNode(node(SCNBox(width: 0.42, height: 0.17, length: 0.05, chamferRadius: 0.04), fw, SCNVector3(0, 0.08, 0.215)))

        // 6 shutter: cream dome in a chunky sky ring
        let shutterDome = node(SCNSphere(radius: 0.29), paint(Self.cream, rough: 0.38), SCNVector3(0, -0.98, faceZ + 0.03))
        shutterDome.scale = SCNVector3(1, 1, 0.5)
        let torus = SCNTorus(ringRadius: 0.35, pipeRadius: 0.075)
        torus.ringSegmentCount = 64
        let shutterRing = node(torus, paint(Self.sky), SCNVector3(0, -0.98, faceZ + 0.02))
        shutterRing.eulerAngles.x = Float.pi / 2

        // 7 look dial
        let dialCyl = SCNCylinder(radius: 0.25, height: 0.2)
        dialCyl.radialSegmentCount = 48
        let dial = node(dialCyl, paint(Self.cream, rough: 0.5), SCNVector3(0.74, -0.96, faceZ + 0.1))
        dial.eulerAngles.x = Float.pi / 2
        let dialRim = SCNTorus(ringRadius: 0.25, pipeRadius: 0.035)
        dial.addChildNode(node(dialRim, paint(Self.cream, rough: 0.5), SCNVector3(0, 0.1, 0)))
        let dot = node(SCNSphere(radius: 0.045), paint(Self.coral), SCNVector3(0, 0.11, -0.15))
        dial.addChildNode(dot)

        // 8 small buttons: album button, gear, selfie pill
        let album = node(SCNSphere(radius: 0.22), paint(Self.sky), SCNVector3(-0.74, -0.96, faceZ + 0.02))
        album.scale = SCNVector3(1, 1, 0.45)
        let gear = node(SCNSphere(radius: 0.13), paint(Self.sky), SCNVector3(-0.74, 1.62, faceZ + 0.01))
        gear.scale = SCNVector3(1, 1, 0.5)
        let pill = node(SCNCapsule(capRadius: 0.1, height: 0.46), paint(Self.sky), SCNVector3(0.68, 1.62, faceZ + 0.03))
        pill.eulerAngles.z = Float.pi / 2
        pill.addChildNode(node(SCNSphere(radius: 0.085), paint(Self.cream), SCNVector3(0, -0.11, 0.06)))

        // 9 print slot lip + drawer tab
        let slot = node(roundedRing(outer: CGSize(width: 1.9, height: 0.36), outerR: 0.18, inner: CGSize(width: 1.5, height: 0.09), innerR: 0.045, depth: 0.12, chamfer: 0.04),
                        paint(Self.sky), SCNVector3(0, -1.57, faceZ + 0.04))
        let tab = node(SCNBox(width: 0.5, height: 0.14, length: 0.1, chamferRadius: 0.05), paint(Self.coral), SCNVector3(0, -1.3, faceZ + 0.04))

        // 10 strap: metal lug + braided rope
        let lugTorus = SCNTorus(ringRadius: 0.09, pipeRadius: 0.026)
        let lug = node(lugTorus, paint(Self.silver, rough: 0.25, metal: 0.9, coat: 0), SCNVector3(-1.17, 0.95, 0.02))
        lug.eulerAngles = SCNVector3(0, Float.pi / 2, Float.pi / 2)
        let rope = SCNNode()
        cam.addChildNode(rope)
        let beads = ropeBeads()

        // the first print, inside the slot
        buildPrint(faceZ: faceZ)

        for n in [shell, face, ring, glass, bump, shutterDome, shutterRing, dial, album, gear, pill, slot, tab, lug] { cam.addChildNode(n) }
        for b in beads { rope.addChildNode(b) }

        // entrances: (node, start offset, start euler, start scale, at, duration, sound at landing)
        enter(shell, from: SCNVector3(0, 6.5, 0), rot: SCNVector3(0, 0, 0.35), at: 0.0, dur: 0.42, land: .snap)
        enter(face, from: SCNVector3(0, 0.4, 6.5), rot: SCNVector3(0.5, -0.3, 0), at: 0.5, dur: 0.36, land: .snap, scale: 1.25)
        enter(ring, from: SCNVector3(-5.5, 1.5, 1.5), rot: SCNVector3(0, 3.6, 0.6), at: 0.92, dur: 0.36, land: .snap)
        pop(glass, at: 1.36, dur: 0.24, land: .pop)
        enter(bump, from: SCNVector3(0.6, 5, 0.5), rot: SCNVector3(0, 0, -0.7), at: 1.6, dur: 0.3, land: .snap)
        enter(shutterRing, from: SCNVector3(5, -2.5, 2), rot: SCNVector3(Float.pi / 2, 0, 2.4), at: 1.94, dur: 0.3, land: nil)
        enter(shutterDome, from: SCNVector3(5.4, -2.2, 2.5), rot: SCNVector3(0, 0, 0), at: 1.98, dur: 0.3, land: .lensPop)
        enter(dial, from: SCNVector3(5, 0.8, 1), rot: SCNVector3(Float.pi / 2, 0, 4), at: 2.22, dur: 0.28, land: .knob)
        pop(album, at: 2.52, dur: 0.2, land: .pop)
        pop(pill, at: 2.66, dur: 0.2, land: .pop)
        pop(gear, at: 2.8, dur: 0.18, land: .pop)
        enter(slot, from: SCNVector3(0, -5.5, 1), rot: SCNVector3(0.8, 0, 0), at: 2.88, dur: 0.3, land: .snap)
        pop(tab, at: 3.2, dur: 0.18, land: .pop)
        pop(lug, at: 3.36, dur: 0.16, land: nil)
        at(3.36) { [weak self] in self?.play(.whoosh, 0.6) }
        for (i, b) in beads.enumerated() {
            b.scale = SCNVector3(0.001, 0.001, 0.001)
            let a = Cue(b)
            a.pending = .sequence([.wait(duration: 3.42 + Double(i / 2) * 0.0055), .scale(to: 1, duration: 0.12).eased(.easeOut)])
            actors.append(a)
        }
        at(3.98) { [weak self] in self?.play(.snap, 0.6); self?.jolt(0.01) }

        // paint sweep: top-left to bottom-right, then a sparkle
        at(4.1) { [weak self] in self?.play(.paint) }
        let sweep = SCNAction.customAction(duration: 1.1) { [weak self] _, e in
            guard let self else { return }
            let k = Double(e) / 1.1
            let eased = k < 0.5 ? 2 * k * k : 1 - pow(-2 * k + 2, 2) / 2
            let y = 3.2 - 6.6 * eased
            for m in self.paintMats { m.setValue(NSNumber(value: y), forKey: "paintY") }
        }
        let sw = Cue(scene.rootNode)
        sw.pending = .sequence([.wait(duration: 4.1), sweep])
        actors.append(sw)
    }

    /// Two strands of beads twisted around a spline from the lug, down the left side, looping over the slot.
    private func ropeBeads() -> [SCNNode] {
        let pts: [SIMD3<Float>] = [[-1.18, 0.86, 0.04], [-1.42, 0.25, 0.2], [-1.48, -0.7, 0.36], [-1.3, -1.6, 0.5],
                                   [-0.72, -1.86, 0.52], [-0.34, -1.58, 0.47], [-0.55, -1.22, 0.43]]
        func cr(_ p0: SIMD3<Float>, _ p1: SIMD3<Float>, _ p2: SIMD3<Float>, _ p3: SIMD3<Float>, _ t: Float) -> SIMD3<Float> {
            let t2: Float = t * t
            let t3: Float = t2 * t
            let a: SIMD3<Float> = p1 * 2
            let b: SIMD3<Float> = p2 - p0
            var c: SIMD3<Float> = p0 * 2
            c -= p1 * 5
            c += p2 * 4
            c -= p3
            var d: SIMD3<Float> = p1 * 3
            d -= p0
            d -= p2 * 3
            d += p3
            var r: SIMD3<Float> = a + b * t
            r += c * t2
            r += d * t3
            return r * 0.5
        }
        var curve: [SIMD3<Float>] = []
        for i in 0..<(pts.count - 1) {
            let p0 = pts[max(0, i - 1)], p1 = pts[i], p2 = pts[i + 1], p3 = pts[min(pts.count - 1, i + 2)]
            for k in 0..<22 { curve.append(cr(p0, p1, p2, p3, Float(k) / 22)) }
        }
        curve.append(pts.last!)
        let g = SCNSphere(radius: 0.043)
        g.segmentCount = 14
        g.materials = [paint(Self.rope, rough: 0.75, coat: 0)]
        var out: [SCNNode] = []
        for i in 0..<curve.count {
            let p = curve[i]
            let nxt = curve[min(curve.count - 1, i + 1)], prv = curve[max(0, i - 1)]
            var tan = simd_normalize(nxt - prv + SIMD3<Float>(0, 0, 0.0001))
            if !tan.x.isFinite { tan = [0, -1, 0] }
            var nrm = simd_normalize(simd_cross(tan, [0, 0, 1]))
            if !nrm.x.isFinite { nrm = [1, 0, 0] }
            let bin = simd_cross(tan, nrm)
            for s in 0..<2 {
                let th: Float = Float(i) * 0.85 + Float(s) * Float.pi
                let o: SIMD3<Float> = (nrm * cos(th) + bin * sin(th)) * 0.03
                let n = SCNNode(geometry: g)
                n.position = SCNVector3(p.x + o.x, p.y + o.y, p.z + o.z)
                n.castsShadow = true
                out.append(n)
            }
        }
        return out
    }

    private func buildPrint(faceZ: Float) {
        let card = SCNBox(width: 1.3, height: 1.62, length: 0.022, chamferRadius: 0.01)
        card.materials = [plain(UIColor(red: 0.985, green: 0.97, blue: 0.94, alpha: 1), rough: 0.55)]
        let p = SCNNode(geometry: card)
        p.castsShadow = true
        let photo = SCNPlane(width: 1.16, height: 1.16)
        let pm = SCNMaterial()
        pm.lightingModel = .physicallyBased
        pm.diffuse.contents = Self.demoImage()
        pm.roughness.contents = 0.3
        photo.materials = [pm]
        p.addChildNode(node(photo, pm, SCNVector3(0, 0.17, 0.0125)))
        let veil = SCNPlane(width: 1.17, height: 1.17)
        let vm = SCNMaterial()
        vm.lightingModel = .physicallyBased
        vm.diffuse.contents = UIColor(red: 0.92, green: 0.92, blue: 0.87, alpha: 1)
        vm.roughness.contents = 0.4
        veil.materials = [vm]
        developMat = vm
        p.addChildNode(node(veil, vm, SCNVector3(0, 0.17, 0.0135)))
        // pivot at the top edge so it grows out of the slot
        p.pivot = SCNMatrix4MakeTranslation(0, 0.81, 0)
        p.position = SCNVector3(0, -1.57, faceZ + 0.08)
        p.scale = SCNVector3(1, 0.001, 1)
        p.isHidden = true
        cam.addChildNode(p)
        printNode = p

        let feed = SCNAction.sequence([
            .wait(duration: 6.05),
            .unhide(),
            .customAction(duration: 1.0) { n, e in
                let k = Float(e) / 1.0
                let jitter = 0.004 * sin(k * 90)
                n.scale = SCNVector3(1, max(0.001, k), 1)
                n.position.x = jitter
            },
            .group([
                .move(by: SCNVector3(0.12, -0.32, 0.28), duration: 0.5).eased(.easeOut),
                .rotateBy(x: -0.32, y: 0.12, z: -0.16, duration: 0.5),
            ]),
        ])
        let a = Cue(p)
        a.pending = feed
        actors.append(a)
    }

    private func sparkleAndFinale() {
        at(5.2) { [weak self] in
            guard let self else { return }
            self.play(.sparkle)
            self.sparkles()
            self.jolt(0.02)
        }
        at(5.45) { [weak self] in self?.play(.flashPop) }
        at(5.77) { [weak self] in self?.fireFlash() }
        at(6.05) { [weak self] in self?.play(.whirr) }
        at(7.05) { [weak self] in
            guard let self else { return }
            self.play(.printSlide)
            self.develop()
        }
        at(6.2) { withAnimation(.easeOut(duration: 0.6)) { self.title = 1 } }
        at(7.9) { [weak self] in self?.play(.chime) }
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
        landing(n, at: t + dur, land)
    }

    private func pop(_ n: SCNNode, at t: Double, dur: Double, land: Feel?) {
        let s = n.scale
        n.scale = SCNVector3(0.001, 0.001, 0.001)
        n.isHidden = true
        let a = Cue(n)
        a.pending = .sequence([.wait(duration: t), .unhide(), .customScale(to: SCNVector3(s.x * 1.18, s.y * 1.18, s.z * 1.18), duration: dur * 0.7).eased(.easeOut),
                               .customScale(to: s, duration: dur * 0.5).eased(.easeInEaseOut)])
        actors.append(a)
        landing(n, at: t + dur * 0.7, land)
    }

    private func landing(_ n: SCNNode, at t: Double, _ land: Feel?) {
        at(t) { [weak self] in
            guard let self else { return }
            if let f = land { self.play(f) }
            self.confetti(at: n.presentation.worldPosition)
            self.jolt(land == .snap ? 0.018 : 0.008)
        }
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
        cam.removeAction(forKey: "jolt")
        cam.runAction(.sequence([
            .customScale(to: SCNVector3(1 + k, 1 - k, 1 + k), duration: 0.06),
            .customScale(to: SCNVector3(1, 1, 1), duration: 0.16).eased(.easeOut),
        ]), forKey: "jolt")
    }

    private func confetti(at p: SCNVector3) {
        let ps = SCNParticleSystem()
        ps.birthRate = 160
        ps.emissionDuration = 0.08
        ps.loops = false
        ps.particleLifeSpan = 0.55
        ps.particleLifeSpanVariation = 0.2
        ps.particleSize = 0.045
        ps.particleSizeVariation = 0.02
        ps.particleVelocity = 2.2
        ps.particleVelocityVariation = 0.8
        ps.spreadingAngle = 180
        ps.acceleration = SCNVector3(0, -4, 0)
        ps.particleColor = UIColor(red: 1, green: 0.93, blue: 0.8, alpha: 1)
        ps.particleColorVariation = SCNVector4(0.25, 0.4, 0.2, 0)
        ps.particleImage = Self.dotImage
        ps.blendMode = .alpha
        ps.isLightingEnabled = false
        ps.propertyControllers = [.opacity: Self.fadeController()]
        scene.addParticleSystem(ps, transform: SCNMatrix4MakeTranslation(p.x, p.y, p.z + 0.25))
    }

    private func sparkles() {
        let ps = SCNParticleSystem()
        ps.birthRate = 520
        ps.emissionDuration = 0.35
        ps.loops = false
        ps.particleLifeSpan = 0.95
        ps.particleLifeSpanVariation = 0.35
        ps.particleSize = 0.09
        ps.particleSizeVariation = 0.06
        ps.particleVelocity = 0.5
        ps.particleVelocityVariation = 0.4
        ps.spreadingAngle = 180
        ps.acceleration = SCNVector3(0, 0.5, 0)
        ps.emitterShape = SCNBox(width: 2.5, height: 4.1, length: 0.9, chamferRadius: 0.4)
        ps.birthLocation = .surface
        ps.particleColor = UIColor(red: 1, green: 0.97, blue: 0.85, alpha: 1)
        ps.particleColorVariation = SCNVector4(0.08, 0.2, 0.1, 0)
        ps.particleImage = Self.starImage
        ps.blendMode = .additive
        ps.particleAngularVelocity = 180
        ps.particleAngularVelocityVariation = 120
        ps.isLightingEnabled = false
        ps.propertyControllers = [.opacity: Self.fadeController(), .size: Self.twinkleController()]
        cam.addParticleSystem(ps)
    }

    private func fireFlash() {
        flashWindow?.emission.intensity = 2
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.45
        flashWindow?.emission.intensity = 0.25
        SCNTransaction.commit()
        flashLight.light?.intensity = 2500
        flashLight.runAction(.customAction(duration: 0.5) { n, e in
            n.light?.intensity = 2500 * pow(1 - e / 0.5, 2)
        })
        flash = 0.85
        withAnimation(.easeOut(duration: 0.4)) { flash = 0 }
        jolt(0.012)
    }

    private func develop() {
        guard let vm = developMat else { return }
        vm.transparency = 1
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 1.1
        vm.transparency = 0
        SCNTransaction.commit()
    }

    // MARK: procedural images

    static func demoImage() -> UIImage {
        if let url = Bundle.main.url(forResource: "demo_scene", withExtension: "jpg"), let i = UIImage(contentsOfFile: url.path) { return i }
        return UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { c in
            UIColor(red: 0.5, green: 0.7, blue: 0.9, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
    }

    /// The same cream-to-sky backdrop as the camera screen.
    static func backdropImage() -> UIImage {
        let size = CGSize(width: 64, height: 512)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let colors = [UIColor(red: 0.985, green: 0.952, blue: 0.900, alpha: 1).cgColor,
                          UIColor(red: 0.965, green: 0.930, blue: 0.880, alpha: 1).cgColor,
                          UIColor(red: 0.860, green: 0.910, blue: 0.965, alpha: 1).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.45, 1]) {
                ctx.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
        }
    }

    /// Bright warm studio: soft top light, cream walls, a little sky blue below (equirectangular).
    static func studioEnvironment() -> UIImage {
        let size = CGSize(width: 512, height: 256)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            let colors = [UIColor(red: 1, green: 0.99, blue: 0.96, alpha: 1).cgColor,
                          UIColor(red: 0.98, green: 0.93, blue: 0.86, alpha: 1).cgColor,
                          UIColor(red: 0.80, green: 0.86, blue: 0.94, alpha: 1).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.5, 1]) {
                cg.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            // softbox
            cg.setFillColor(UIColor.white.cgColor)
            cg.fillEllipse(in: CGRect(x: 150, y: 20, width: 120, height: 60))
            cg.setFillColor(UIColor(white: 1, alpha: 0.7).cgColor)
            cg.fillEllipse(in: CGRect(x: 360, y: 60, width: 70, height: 40))
        }
    }

    static let dotImage: UIImage = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32)).image { c in
        UIColor.white.setFill()
        c.cgContext.fillEllipse(in: CGRect(x: 4, y: 4, width: 24, height: 24))
    }

    static let starImage: UIImage = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64)).image { c in
        let cg = c.cgContext
        let center = CGPoint(x: 32, y: 32)
        let path = UIBezierPath()
        for k in 0..<8 {
            let r: CGFloat = k % 2 == 0 ? 30 : 6
            let a = CGFloat(k) * .pi / 4 - .pi / 2
            let p = CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r)
            if k == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.close()
        UIColor.white.setFill()
        path.fill()
        cg.setFillColor(UIColor(white: 1, alpha: 0.6).cgColor)
        cg.fillEllipse(in: CGRect(x: 24, y: 24, width: 16, height: 16))
    }

    static func fadeController() -> SCNParticlePropertyController {
        let a = CAKeyframeAnimation()
        a.values = [0.0, 1.0, 1.0, 0.0]
        a.keyTimes = [0, 0.15, 0.6, 1]
        return SCNParticlePropertyController(animation: a)
    }

    static func twinkleController() -> SCNParticlePropertyController {
        let a = CAKeyframeAnimation()
        a.values = [0.02, 0.12, 0.05, 0.1, 0.0]
        a.keyTimes = [0, 0.2, 0.45, 0.7, 1]
        return SCNParticlePropertyController(animation: a)
    }
}

// MARK: - easing helpers

extension SCNAction {
    enum Ease { case easeOut, easeInEaseOut, backOut }

    func eased(_ e: Ease) -> SCNAction {
        switch e {
        case .easeOut: timingMode = .easeOut
        case .easeInEaseOut: timingMode = .easeInEaseOut
        case .backOut:
            timingFunction = { t in
                let c1: Float = 1.9, c3 = c1 + 1
                let x = t - 1
                return 1 + c3 * x * x * x + c1 * x * x
            }
        }
        return self
    }

    /// Non-uniform scale to a target (SCNAction.scale only scales uniformly).
    static func customScale(to s: SCNVector3, duration: Double) -> SCNAction {
        var from: SCNVector3?
        return .customAction(duration: duration) { n, e in
            if from == nil { from = n.scale }
            guard let f = from else { return }
            let lin = Float(duration > 0 ? min(1, e / CGFloat(duration)) : 1)
            let k = 1 - (1 - lin) * (1 - lin) * (1 - lin)
            let x: Float = f.x + (s.x - f.x) * k
            let y: Float = f.y + (s.y - f.y) * k
            let z: Float = f.z + (s.z - f.z) * k
            n.scale = SCNVector3(x, y, z)
        }
    }
}
