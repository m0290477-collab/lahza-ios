import AVFoundation
import SceneKit
import UIKit

// Build 15: the intro is a pre-rendered video (owner: the live intro stuttered on device). This file renders it
// OFFLINE, frame by frame, from the real 3D camera model (SceneKit, PBR lights, soft shadows, reflections),
// in the simulator on CI (`--render-intros`), to an MP4 per mood variant. The app then only plays the video.
// Every frame is a pure function of time t, so the result is identical on every run.
//
// Story (20 s, 60 fps): six assembly steps, each part flying in and snapping on with a label
// (Body → Lens → Flash → Buttons & dial → Strap → Nameplate), the camera turning slowly in 3/4 view
// (it turns round to show the lens being screwed on), then it faces you: test shot with flash, the white
// print slides fully out of the slot, then the end card "lahza · لحظة".

enum IntroVariant: String, CaseIterable {
    case funny, luxury, rage, love

    var mood: Mood { Mood(rawValue: rawValue) ?? .funny }

    /// How the parts arrive.
    enum Style { case bouncy, slowDrop, slam, float }
    var style: Style {
        switch self {
        case .funny: return .bouncy
        case .luxury: return .slowDrop
        case .rage: return .slam
        case .love: return .float
        }
    }
}

struct IntroTimeline {
    static let duration: Double = 20
    static let fps: Int32 = 60
    /// (label key EN, AR, start)
    static let steps: [(String, String, Double)] = [
        ("Body", "الهيكل", 0.5), ("Lens", "العدسة", 2.6), ("Flash", "الفلاش", 4.8),
        ("Buttons & dial", "الأزرار والقرص", 6.6), ("Strap", "الحزام", 8.8), ("Nameplate", "لوحة الاسم", 10.6),
    ]
    static let faceFront: Double = 12.4   // camera turns to face you (12.4 - 13.2)
    static let shot: Double = 13.4        // shutter + flash
    static let ejectStart: Double = 13.9  // print starts coming out
    static let ejectEnd: Double = 16.2
    static let printDrop: Double = 16.2   // fully out, drops a little and tilts to you
    static let endCard: Double = 17.3     // cross-fade to the end card (17.3 - 17.8)
}

// MARK: - easing

private func clamp01(_ x: Double) -> Double { min(1, max(0, x)) }
private func smooth(_ x: Double) -> Double { let t = clamp01(x); return t * t * (3 - 2 * t) }
private func easeInOut(_ x: Double) -> Double { let t = clamp01(x); return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2 }
private func easeOutCubic(_ x: Double) -> Double { 1 - pow(1 - clamp01(x), 3) }
private func easeInCubic(_ x: Double) -> Double { let t = clamp01(x); return t * t * t }
private func easeOutBack(_ x: Double) -> Double { let t = clamp01(x), c1 = 1.70158, c3 = c1 + 1; return 1 + c3 * pow(t - 1, 3) + c1 * pow(t - 1, 2) }
private func easeOutBounce(_ x: Double) -> Double {
    var t = clamp01(x)
    let n1 = 7.5625, d1 = 2.75
    if t < 1 / d1 { return n1 * t * t }
    if t < 2 / d1 { t -= 1.5 / d1; return n1 * t * t + 0.75 }
    if t < 2.5 / d1 { t -= 2.25 / d1; return n1 * t * t + 0.9375 }
    t -= 2.625 / d1
    return n1 * t * t + 0.984375
}
private func mix(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }

// MARK: - renderer

final class IntroRenderer {
    let variant: IntroVariant
    let size: CGSize
    private let scene = SCNScene()
    private let cam: Camera3D
    private let camNode = SCNNode()
    private var flashLight = SCNNode()
    private var extras: [SCNNode] = []
    private var fx: [SCNNode] = []   // sparks / hearts / glints (pure functions of t)
    private var plate = SCNNode()
    private var beam = SCNNode()
    private var confetti: [SCNNode] = []

    /// One flying part: its node, rest transform, when it arrives, how long it takes.
    private struct Part {
        let node: SCNNode
        let pos: SCNVector3
        let euler: SCNVector3
        let scale: SCNVector3
        let start: Double
        let dur: Double
        let lens: Bool
    }
    private var parts: [Part] = []
    /// Sound + haptic events (time, Feel raw value) for the audio mux and the in-app haptics.
    private(set) var events: [(Double, String)] = []

    init(variant: IntroVariant, size: CGSize) {
        self.variant = variant
        self.size = size
        cam = Camera3D(theme: variant.mood.theme, painted: true, withPrint: true, lite: false)
        build()
    }

    // MARK: scene

    private func build() {
        flashLight = Studio3D.lights(in: scene)
        scene.background.contents = Self.darkBackdrop(variant.mood.theme)
        let c = SCNCamera()
        c.fieldOfView = 28
        c.zNear = 0.1
        c.zFar = 100
        c.wantsHDR = false
        // cinematic depth of field (soft bokeh on the near effects for Love / Luxury)
        c.wantsDepthOfField = true
        c.fStop = (variant == .love || variant == .luxury) ? 1.6 : 4.0
        c.apertureBladeCount = 6
        c.focalBlurSampleCount = 12
        camNode.camera = c
        scene.rootNode.addChildNode(camNode)
        scene.rootNode.addChildNode(cam.root)
        if variant == .luxury {
            cam.setFinish(.trim, metal: 0.9, rough: 0.22)
            cam.setFinish(.bezel, metal: 0.9, rough: 0.2)
            cam.setFinish(.flash, metal: 0.85, rough: 0.25)
            cam.setFinish(.dial, metal: 0.9, rough: 0.25)
            cam.setFinish(.buttons, metal: 0.9, rough: 0.25)
        }
        if variant == .rage {
            cam.setFinish(.body, metal: 0.4, rough: 0.5)
        }
        // the viewfinder is dark glass with a reflection (no picture placeholder)
        cam.glassMat?.diffuse.contents = Self.darkGlass()
        cam.glassMat?.emission.contents = UIColor.black
        buildPlate()
        buildExtras()
        buildFX()
        buildBeamAndConfetti()
        // the parts, in the order of the six steps
        let d: Double = {
            switch variant.style {
            case .bouncy: return 0.75
            case .slowDrop: return 1.15
            case .slam: return 0.32
            case .float: return 1.2
            }
        }()
        let s = IntroTimeline.steps.map { $0.2 }
        func addParts(_ names: [String], at t0: Double, stagger: Double, lens: Bool = false) {
            for (k, n) in names.enumerated() {
                let node = cam.node(n)
                guard node.parent != nil else { continue }
                parts.append(Part(node: node, pos: node.position, euler: node.eulerAngles, scale: node.scale, start: t0 + Double(k) * stagger, dur: d, lens: lens))
            }
        }
        addParts(["shell", "face", "vents"], at: s[0] + 0.15, stagger: 0.12)
        addParts(["bezel", "glass"], at: s[0] + 0.55, stagger: 0.12)
        addParts(["lens"], at: s[1] + 0.7, stagger: 0, lens: true)
        addParts(["vfFront"], at: s[1] + 1.15, stagger: 0)
        addParts(["flash"], at: s[2] + 0.2, stagger: 0)
        addParts(["shutterRecess", "shutterCollar", "shutter", "dial", "album", "pill", "tab", "slot"], at: s[3] + 0.1, stagger: 0.2)
        addParts(["lug", "rope"], at: s[4] + 0.15, stagger: 0.25)
        parts.append(Part(node: plate, pos: plate.position, euler: plate.eulerAngles, scale: plate.scale, start: s[5] + 0.15, dur: d, lens: false))
        for (k, e) in extras.enumerated() {
            parts.append(Part(node: e, pos: e.position, euler: e.eulerAngles, scale: e.scale, start: s[5] + 0.55 + Double(k) * 0.12, dur: d, lens: false))
        }
        // events: each landing, the turn, the shot, the print
        let land: String = {
            switch variant.style {
            case .bouncy: return Feel.pop.rawValue
            case .slowDrop: return Feel.knob.rawValue
            case .slam: return Feel.clack.rawValue
            case .float: return Feel.pop.rawValue
            }
        }()
        for p in parts {
            let hit = p.start + (variant.style == .bouncy ? d * 0.36 : d)
            let f = p.lens ? Feel.lensPop.rawValue : (p.node === cam.node("shell") || p.node === cam.node("flash") ? Feel.snap.rawValue : land)
            events.append((hit, f))
            if variant.style == .slam { events.append((hit + 0.01, Feel.sparkle.rawValue)) }
        }
        for st in s { events.append((st, Feel.whoosh.rawValue)) }
        events.append((s[1] + 0.05, Feel.whoosh.rawValue))
        events.append((s[1] + 0.75, Feel.knob.rawValue))
        events.append((s[1] + 1.05, Feel.knob.rawValue))
        events.append((IntroTimeline.faceFront, Feel.whoosh.rawValue))
        events.append((IntroTimeline.faceFront + 0.85, Feel.chime.rawValue))
        events.append((IntroTimeline.shot - 0.15, Feel.shutterDown.rawValue))
        events.append((IntroTimeline.shot, Feel.flashPop.rawValue))
        events.append((IntroTimeline.shot + 0.05, Feel.clack.rawValue))
        events.append((IntroTimeline.ejectStart, Feel.whirr.rawValue))
        events.append((IntroTimeline.ejectEnd - 0.05, Feel.printSlide.rawValue))
        events.append((IntroTimeline.endCard + 0.25, Feel.sparkle.rawValue))
        events.append((IntroTimeline.endCard + 0.6, Feel.chime.rawValue))
        events.sort { $0.0 < $1.0 }
    }

    /// Embossed nameplate on the top band of the face.
    private func buildPlate() {
        let img = Self.plateImage(variant.mood.theme)
        let g = SCNBox(width: 0.86, height: 0.17, length: 0.035, chamferRadius: 0.017)
        let side = Camera3D.plain(variant.mood.theme.rgb(.trim).ui, rough: 0.3, metal: variant == .luxury ? 0.9 : 0)
        let front = SCNMaterial()
        front.lightingModel = .physicallyBased
        front.diffuse.contents = img
        front.roughness.contents = 0.3
        front.metalness.contents = variant == .luxury ? 0.6 : 0
        g.materials = [front, side, side, side, side, side]
        plate = SCNNode(geometry: g)
        plate.position = SCNVector3(-0.28, 1.99, cam.faceZ + 0.02)
        plate.castsShadow = true
        cam.root.addChildNode(plate)
    }

    /// The mood's own 3D details (eyes, hearts, spikes, gold studs).
    private func buildExtras() {
        let fz = cam.faceZ
        switch variant {
        case .funny:
            for x: Float in [-0.62, -0.28] {
                let eye = SCNNode(geometry: SCNSphere(radius: 0.15))
                eye.geometry?.materials = [Camera3D.plain(.white, rough: 0.25)]
                eye.position = SCNVector3(x, 2.2, 0.12)
                let pupil = SCNNode(geometry: SCNSphere(radius: 0.075))
                pupil.geometry?.materials = [Camera3D.plain(UIColor(white: 0.05, alpha: 1), rough: 0.15)]
                pupil.position = SCNVector3(x < -0.5 ? 0.04 : -0.03, -0.03, 0.11)
                eye.addChildNode(pupil)
                eye.castsShadow = true
                cam.root.addChildNode(eye)
                extras.append(eye)
            }
        case .love:
            for (x, y) in [(-1.02, 1.95), (1.0, 1.55)] as [(Float, Float)] {
                let h = SCNNode(geometry: Self.heartGeometry(size: 0.44, depth: 0.14))
                h.geometry?.materials = [Camera3D.plain(UIColor(red: 0.91, green: 0.27, blue: 0.44, alpha: 1), rough: 0.25)]
                h.position = SCNVector3(x, y, fz + 0.1)
                h.eulerAngles.z = x < 0 ? 0.25 : -0.25
                h.castsShadow = true
                cam.root.addChildNode(h)
                extras.append(h)
            }
        case .rage:
            for k in 0..<6 {
                let cone = SCNNode(geometry: SCNCone(topRadius: 0, bottomRadius: 0.085, height: 0.34))
                cone.geometry?.materials = [Camera3D.plain(UIColor(white: 0.78, alpha: 1), rough: 0.25, metal: 0.95)]
                cone.position = SCNVector3(-0.95 + Float(k) * 0.2, 2.27, 0.0)
                cone.castsShadow = true
                cam.root.addChildNode(cone)
                extras.append(cone)
            }
        case .luxury:
            for (x, y) in [(-0.95, 1.98), (0.98, 1.98), (-0.95, -1.98), (0.95, -1.98)] as [(Float, Float)] {
                let s = SCNNode(geometry: SCNPyramid(width: 0.11, height: 0.07, length: 0.11))
                s.geometry?.materials = [Camera3D.plain(UIColor(red: 0.85, green: 0.69, blue: 0.33, alpha: 1), rough: 0.18, metal: 1)]
                s.position = SCNVector3(x, y, fz + 0.01)
                s.eulerAngles.x = Float.pi / 2
                cam.root.addChildNode(s)
                extras.append(s)
            }
        }
    }

    /// Effects nodes: sparks for Rage, hearts for Love, glints for Luxury, stars for Funny.
    private func buildFX() {
        let n = variant == .rage ? 16 : 10
        for k in 0..<n {
            let node: SCNNode
            switch variant {
            case .rage:
                node = SCNNode(geometry: SCNSphere(radius: 0.028))
                let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = UIColor(red: 1, green: 0.62 + 0.03 * CGFloat(k % 4), blue: 0.2, alpha: 1)
                node.geometry?.materials = [m]
            case .love:
                node = SCNNode(geometry: Self.heartGeometry(size: 0.16, depth: 0.04))
                node.geometry?.materials = [Camera3D.plain(UIColor(red: 1, green: 0.5, blue: 0.65, alpha: 1), rough: 0.3)]
            case .luxury, .funny:
                node = SCNNode(geometry: SCNSphere(radius: 0.035))
                let m = SCNMaterial(); m.lightingModel = .constant
                m.diffuse.contents = variant == .luxury ? UIColor(red: 1, green: 0.88, blue: 0.55, alpha: 1) : UIColor(red: 1, green: 0.85, blue: 0.25, alpha: 1)
                node.geometry?.materials = [m]
            }
            node.isHidden = true
            node.castsShadow = false
            scene.rootNode.addChildNode(node)
            fx.append(node)
        }
    }

    // MARK: pose at time t

    private func pose(_ t: Double) {
        // parts
        for p in parts {
            let k = (t - p.start) / p.dur
            if k <= 0 { p.node.isHidden = true; continue }
            p.node.isHidden = false
            if k >= 1 && !(variant.style == .bouncy && k < 1.4) {
                p.node.position = p.pos; p.node.eulerAngles = p.euler; p.node.scale = p.scale; p.node.opacity = 1
                continue
            }
            if p.lens {
                // screwed on from behind: spins two turns as it comes in
                let e = easeOutCubic(k)
                p.node.position = SCNVector3(p.pos.x, p.pos.y, p.pos.z - Float((1 - e) * 2.6))
                p.node.eulerAngles = SCNVector3(p.euler.x, p.euler.y, p.euler.z + Float((1 - e) * 4 * .pi))
                p.node.opacity = CGFloat(smooth(k * 3))
                p.node.scale = p.scale
                continue
            }
            var off = SCNVector3(0, 0, 0)
            var rot = SCNVector3(0, 0, 0)
            var sc: Float = 1
            var sy: Float = 1
            switch variant.style {
            case .bouncy:
                let e = easeOutBounce(min(1, k))
                off = SCNVector3(0, Float((1 - e) * 5.5), 0)
                rot = SCNVector3(0, 0, Float((1 - e) * 0.6))
                // squash on each bounce, then settle
                let land = max(0, 1 - abs(k - 0.36) / 0.12) * 0.18 + max(0, 1 - abs(k - 0.73) / 0.08) * 0.08
                sy = 1 - Float(land)
                sc = 1 + Float(land) * 0.5
            case .slowDrop:
                let e = easeInOut(k)
                off = SCNVector3(0, Float((1 - e) * 3.2), Float((1 - e) * 0.6))
                rot = SCNVector3(Float((1 - e) * 0.5), Float((1 - e) * 0.9), 0)
            case .slam:
                let e = easeInCubic(k)
                off = SCNVector3(Float((1 - e) * 1.5), Float((1 - e) * 1.0), Float((1 - e) * 9))
                rot = SCNVector3(Float((1 - e) * -0.8), 0, Float((1 - e) * 0.5))
                sc = Float(1 + (1 - e) * 0.25)
            case .float:
                let e = easeOutCubic(k)
                off = SCNVector3(Float(sin(k * .pi * 2) * 0.25 * (1 - e)), Float(-(1 - e) * 4.0), Float((1 - e) * 1.0))
                rot = SCNVector3(0, Float((1 - e) * 0.6), Float(sin(k * 6) * 0.2 * (1 - e)))
            }
            p.node.position = SCNVector3(p.pos.x + off.x, p.pos.y + off.y, p.pos.z + off.z)
            p.node.eulerAngles = SCNVector3(p.euler.x + rot.x, p.euler.y + rot.y, p.euler.z + rot.z)
            p.node.scale = SCNVector3(p.scale.x * sc, p.scale.y * sc * sy, p.scale.z * sc)
            p.node.opacity = CGFloat(smooth(k * 4))
        }
        // effects at landings
        poseFX(t)
        poseBeamAndConfetti(t)
        // test shot: the shutter dome sinks, the flash fires
        let sh = IntroTimeline.shot
        let press = max(0, 1 - abs(t - (sh - 0.1)) / 0.18)
        let dome = cam.shutterDome
        dome.position.z = cam.faceZ + 0.06 - Float(press * 0.06)
        let fl = max(0, 1 - max(0, t - sh) / 0.35) * (t >= sh ? 1 : 0)
        flashLight.light?.intensity = CGFloat(fl * 2600)
        cam.flashWindow?.emission.intensity = CGFloat(fl * 1.6)
        // the print slides out (pivot at its top edge), develops, then drops a little and tilts to you
        let pr = cam.printNode
        if t < IntroTimeline.ejectStart {
            pr.isHidden = true
        } else {
            pr.isHidden = false
            let ek = (t - IntroTimeline.ejectStart) / (IntroTimeline.ejectEnd - IntroTimeline.ejectStart)
            // motor: in little steps with a smooth envelope
            let step = smooth(ek) * 0.92 + 0.08 * ek
            pr.scale = SCNVector3(1, Float(max(0.001, step)), 1)
            let dk = smooth((t - IntroTimeline.printDrop) / 0.7)
            pr.position = SCNVector3(0, -1.84 - Float(dk * 0.32), cam.faceZ + 0.1 + Float(dk * 0.35))
            pr.eulerAngles = SCNVector3(Float(-dk * 0.18), 0, Float(dk * -0.05))
            if let veil = cam.developMat {
                veil.transparency = CGFloat(1 - smooth((t - IntroTimeline.ejectStart - 0.8) / 2.4))
            }
        }
        // camera rig
        poseRig(t)
    }

    private func poseFX(_ t: Double) {
        // the landing to decorate: rage = every landing; others = the step's first landing
        var hits: [(Double, SCNVector3)] = []
        for p in parts {
            let h = p.start + (variant.style == .bouncy ? p.dur * 0.36 : p.dur)
            let wp = p.node.parent?.convertPosition(p.pos, to: nil) ?? p.pos
            hits.append((h, wp))
        }
        let life: Double = variant == .rage ? 0.45 : (variant == .love ? 1.3 : 0.7)
        let active = hits.last(where: { t >= $0.0 && t < $0.0 + life })
        for (k, n) in fx.enumerated() {
            guard let a = active else { n.isHidden = true; continue }
            let age = (t - a.0) / life
            n.isHidden = false
            let ang = Double(k) / Double(fx.count) * 2 * .pi + a.0
            switch variant {
            case .rage:
                let r = easeOutCubic(age) * (0.6 + 0.4 * Double(k % 3) / 2)
                n.position = SCNVector3(a.1.x + Float(cos(ang) * r), a.1.y + Float(sin(ang) * r) - Float(age * age * 0.4), a.1.z + 0.35)
                n.opacity = CGFloat(1 - age)
                n.scale = SCNVector3(1, 1, 1)
            case .love:
                n.position = SCNVector3(a.1.x + Float(cos(ang) * 0.5), a.1.y + Float(age * 1.2) + Float(sin(ang) * 0.2), a.1.z + 0.5)
                n.eulerAngles.z = Float(sin(age * 6 + Double(k)) * 0.3)
                n.opacity = CGFloat(sin(age * .pi))
            case .luxury, .funny:
                let r = 0.25 + easeOutCubic(age) * 0.55
                n.position = SCNVector3(a.1.x + Float(cos(ang) * r), a.1.y + Float(sin(ang) * r), a.1.z + 0.4)
                let tw = variant == .luxury ? sin(age * .pi) : (1 - age)
                n.opacity = CGFloat(tw)
                n.scale = SCNVector3(Float(0.6 + tw), Float(0.6 + tw), Float(0.6 + tw))
            }
        }
    }

    /// Each variant has its own camera move: Luxury a slow high orbit, Funny a playful wobble and a full spin,
    /// Rage a low dramatic angle with shakes, Love a gentle dolly-in. All turn round for the lens and face you
    /// for the test shot, then dolly out so the whole print fits.
    private func poseRig(_ t: Double) {
        let s1 = IntroTimeline.steps[1].2
        let ff = IntroTimeline.faceFront
        // base yaw path (shared turn for the lens)
        var yaw: Double
        let a0: Double, a1: Double
        switch variant {
        case .luxury: a0 = -0.95; a1 = 0.85
        case .funny: a0 = -0.55; a1 = 0.45
        case .rage: a0 = -0.38; a1 = 0.3
        case .love: a0 = -0.5; a1 = 0.35
        }
        if t < s1 {
            yaw = mix(a0, a0 + 0.2, t / s1)
        } else if t < s1 + 1.8 {
            yaw = mix(a0 + 0.2, 2.55, easeInOut((t - s1) / 0.55)) + 0.12 * clamp01((t - s1 - 0.55) / 1.25)
        } else if t < s1 + 2.45 {
            yaw = mix(2.67, a0 + 0.25, easeInOut((t - s1 - 1.8) / 0.65))
        } else if t < ff {
            yaw = mix(a0 + 0.25, a1, (t - s1 - 2.45) / (ff - s1 - 2.45))
        } else {
            yaw = mix(a1, 0, easeInOut((t - ff) / 0.8))
        }
        if variant == .funny && t < ff { yaw += sin(t * 2.2) * 0.08 }
        let out = easeInOut((t - ff) / 1.0)
        var dist: Double, pitch: Double, ty: Double
        switch variant {
        case .luxury: dist = 15.6; pitch = 0.24; ty = 0.62
        case .funny: dist = 15.0; pitch = 0.1; ty = 0.7
        case .rage: dist = 14.4; pitch = -0.14; ty = 0.82
        case .love: dist = mix(17.6, 15.0, smooth(t / ff)); pitch = 0.06; ty = 0.7
        }
        dist = mix(dist, 18.5, out)
        pitch = mix(pitch, 0.04, out)
        ty = mix(ty, -0.5, out)
        // Rage: a short shake on each slam
        var shake = 0.0
        if variant == .rage {
            for p in parts where t >= p.start + p.dur && t < p.start + p.dur + 0.25 {
                let a = (t - p.start - p.dur) / 0.25
                shake += sin(a * 60) * (1 - a) * 0.045
            }
        }
        // Funny: the whole camera spins once when it is finished
        let spinK = variant == .funny ? easeInOut((t - 11.6) / 0.8) : 0
        cam.root.eulerAngles.y = Float(spinK * 2 * .pi)
        let target = SCNVector3(Float(shake), Float(ty + shake * 0.6), 0)
        camNode.position = SCNVector3(target.x + Float(sin(yaw) * cos(pitch) * dist),
                                      target.y + Float(sin(pitch) * dist),
                                      Float(cos(yaw) * cos(pitch) * dist))
        camNode.look(at: target)
        camNode.camera?.focusDistance = CGFloat(dist)
    }

    /// Luxury: a light beam lowers each part; Funny: confetti when the camera is done.
    private func buildBeamAndConfetti() {
        let cone = SCNCone(topRadius: 0.04, bottomRadius: 0.75, height: 6)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor(red: 1, green: 0.9, blue: 0.62, alpha: 1)
        m.blendMode = .add
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        cone.materials = [m]
        beam = SCNNode(geometry: cone)
        beam.castsShadow = false
        beam.isHidden = true
        scene.rootNode.addChildNode(beam)
        if variant == .funny {
            let cols: [UIColor] = [UIColor(red: 1, green: 0.3, blue: 0.55, alpha: 1), UIColor(red: 0.24, green: 0.76, blue: 0.95, alpha: 1),
                                   UIColor(red: 1, green: 0.85, blue: 0.2, alpha: 1), UIColor(red: 0.45, green: 0.9, blue: 0.45, alpha: 1)]
            for k in 0..<44 {
                let b = SCNNode(geometry: SCNBox(width: 0.09, height: 0.05, length: 0.005, chamferRadius: 0))
                let mm = SCNMaterial(); mm.lightingModel = .constant; mm.diffuse.contents = cols[k % cols.count]; mm.isDoubleSided = true
                b.geometry?.materials = [mm]
                b.isHidden = true
                b.castsShadow = false
                scene.rootNode.addChildNode(b)
                confetti.append(b)
            }
        }
    }

    private func poseBeamAndConfetti(_ t: Double) {
        beam.isHidden = true
        if variant == .luxury, let p = parts.first(where: { t > $0.start && t < $0.start + $0.dur + 0.2 && !$0.lens }) {
            let k = clamp01((t - p.start) / (p.dur + 0.2))
            let wp = p.node.parent?.convertPosition(p.node.position, to: nil) ?? p.node.position
            beam.isHidden = false
            beam.position = SCNVector3(wp.x, wp.y + 2.9, wp.z)
            beam.opacity = CGFloat(sin(k * .pi) * 0.22)
        }
        for (k, b) in confetti.enumerated() {
            let t0 = 11.55 + Double(k % 11) * 0.03
            let age = t - t0
            if age < 0 || age > 2.2 { b.isHidden = true; continue }
            b.isHidden = false
            let x0 = (Double((k * 37) % 100) / 100 - 0.5) * 3.6
            let vy = 2.2 + Double((k * 13) % 10) / 10 * 1.5
            b.position = SCNVector3(Float(x0 + sin(age * 3 + Double(k)) * 0.15), Float(1.2 + vy * age - 2.4 * age * age), Float(0.9 + Double(k % 5) * 0.12))
            b.eulerAngles = SCNVector3(Float(age * 7 + Double(k)), Float(age * 5), Float(age * 3 + Double(k)))
            b.opacity = CGFloat(1 - smooth((age - 1.6) / 0.6))
        }
    }

    static func darkGlass() -> UIImage {
        let size = CGSize(width: 256, height: 340)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            let cols = [UIColor(red: 0.10, green: 0.12, blue: 0.16, alpha: 1).cgColor, UIColor(red: 0.02, green: 0.03, blue: 0.05, alpha: 1).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cols, locations: [0, 1]) {
                cg.drawLinearGradient(g, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            }
            // a soft diagonal reflection band
            cg.saveGState()
            cg.translateBy(x: size.width * 0.3, y: 0)
            cg.rotate(by: 0.5)
            UIColor(white: 1, alpha: 0.10).setFill()
            cg.fill(CGRect(x: 0, y: -40, width: 46, height: size.height * 1.6))
            UIColor(white: 1, alpha: 0.06).setFill()
            cg.fill(CGRect(x: 60, y: -40, width: 16, height: size.height * 1.6))
            cg.restoreGState()
        }
    }

    // MARK: output

    /// Renders the whole variant to `url` (H.264, 60 fps). Runs off the main thread.
    func render(to url: URL, progress: (Int) -> Void) throws {
        try? FileManager.default.removeItem(at: url)
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { throw NSError(domain: "render", code: 1) }
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 24_000_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height),
        ])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = scene
        renderer.pointOfView = camNode
        renderer.autoenablesDefaultLighting = false
        let endCard = Self.endCardImage(variant.mood.theme, size: size)
        let total = Int(IntroTimeline.duration * Double(IntroTimeline.fps))
        for i in 0..<total {
            let t = Double(i) / Double(IntroTimeline.fps)
            var frame: UIImage?
            if t < IntroTimeline.endCard + 0.5 {
                pose(t)
                frame = renderer.snapshot(atTime: t, with: size, antialiasingMode: .multisampling4X)
            }
            let composed = compose(frame, t: t, endCard: endCard)
            while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.002) }
            if let pb = Self.pixelBuffer(composed, pool: adaptor.pixelBufferPool, size: size) {
                adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: IntroTimeline.fps))
            }
            if i % 60 == 0 { progress(i) }
        }
        input.markAsFinished()
        let sem = DispatchSemaphore(value: 0)
        writer.finishWriting { sem.signal() }
        sem.wait()
        if writer.status != .completed { throw writer.error ?? NSError(domain: "render", code: 2) }
    }

    /// Labels, the flash, and the end card drawn over the 3D frame.
    private func compose(_ frame: UIImage?, t: Double, endCard: UIImage) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            let cg = ctx.cgContext
            if let f = frame { f.draw(in: CGRect(origin: .zero, size: size)) }
            let W = size.width, H = size.height
            // title + step label (inside the middle 78 % so a taller-aspect phone never crops them)
            let s = IntroTimeline.steps
            if t < IntroTimeline.faceFront + 0.4 {
                let a = min(smooth(t / 0.4), 1 - smooth((t - IntroTimeline.faceFront) / 0.4))
                Self.drawCentered("Building your camera  ·  نركّب كاميرتك", font: UIFont.systemFont(ofSize: W * 0.04, weight: .heavy),
                                  color: UIColor(white: 1, alpha: 0.7 * a), y: H * 0.125, width: W)
                if let idx = s.lastIndex(where: { t >= $0.2 }) {
                    let st = s[idx]
                    let k = smooth((t - st.2) / 0.3)
                    let out = idx + 1 < s.count ? 1 - smooth((t - (s[idx + 1].2 - 0.2)) / 0.2) : 1 - smooth((t - IntroTimeline.faceFront) / 0.4)
                    let al = min(k, out)
                    let label = "\(idx + 1)  \(st.0)  ·  \(st.1)"
                    let font = UIFont.systemFont(ofSize: W * 0.072, weight: .black)
                    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor(white: 1, alpha: al)]
                    let ns = label as NSString
                    let sz = ns.size(withAttributes: attrs)
                    let pillR = CGRect(x: (W - sz.width) / 2 - W * 0.05, y: H * 0.16, width: sz.width + W * 0.1, height: sz.height + W * 0.035)
                    cg.saveGState()
                    cg.translateBy(x: pillR.midX, y: pillR.midY)
                    let sc = 0.85 + 0.15 * easeOutBack(k)
                    cg.scaleBy(x: sc, y: sc)
                    cg.translateBy(x: -pillR.midX, y: -pillR.midY)
                    let acc = variant.mood.theme.rgb(.body).ui
                    UIColor(white: 0.11, alpha: 0.85 * al).setFill()
                    UIBezierPath(roundedRect: pillR, cornerRadius: pillR.height / 2).fill()
                    acc.withAlphaComponent(al).setStroke()
                    let bp = UIBezierPath(roundedRect: pillR.insetBy(dx: 1.5, dy: 1.5), cornerRadius: pillR.height / 2)
                    bp.lineWidth = 3
                    bp.stroke()
                    ns.draw(at: CGPoint(x: (W - sz.width) / 2, y: pillR.minY + W * 0.0175), withAttributes: attrs)
                    cg.restoreGState()
                    // six progress dots
                    let dotY = pillR.maxY + H * 0.018
                    for i in 0..<s.count {
                        let on = i <= idx
                        let dw: CGFloat = i == idx ? W * 0.05 : W * 0.022
                        let x0 = W / 2 - W * 0.16 + CGFloat(i) * W * 0.064 - dw / 2 + W * 0.011
                        (on ? acc : UIColor(white: 1, alpha: 0.25)).withAlphaComponent((on ? 1 : 0.25) * min(1, a * 1.2)).setFill()
                        UIBezierPath(roundedRect: CGRect(x: x0, y: dotY, width: dw, height: W * 0.022), cornerRadius: W * 0.011).fill()
                    }
                }
            }
            // "Test shot" caption
            if t > IntroTimeline.faceFront + 0.6 && t < IntroTimeline.endCard {
                let a = min(smooth((t - IntroTimeline.faceFront - 0.6) / 0.3), 1 - smooth((t - IntroTimeline.endCard + 0.3) / 0.3))
                Self.drawCentered("Test shot  ·  لقطة تجربة", font: UIFont.systemFont(ofSize: W * 0.06, weight: .black),
                                  color: UIColor(white: 1, alpha: a), y: H * 0.135, width: W)
            }
            // flash
            let fl = t >= IntroTimeline.shot ? max(0, 1 - (t - IntroTimeline.shot) / 0.4) : 0
            if fl > 0 {
                UIColor(white: 1, alpha: 0.85 * fl).setFill()
                cg.fill(CGRect(origin: .zero, size: size))
            }
            // end card
            if t >= IntroTimeline.endCard {
                let a = smooth((t - IntroTimeline.endCard) / 0.5)
                cg.saveGState()
                cg.setAlpha(a)
                endCard.draw(in: CGRect(origin: .zero, size: size))
                cg.restoreGState()
            }
        }
    }

    private static func drawCentered(_ s: String, font: UIFont, color: UIColor, y: CGFloat, width: CGFloat) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let ns = s as NSString
        let sz = ns.size(withAttributes: attrs)
        ns.draw(at: CGPoint(x: (width - sz.width) / 2, y: y), withAttributes: attrs)
    }

    // MARK: images

    static func darkBackdrop(_ t: CameraTheme) -> UIImage {
        let size = CGSize(width: 256, height: 512)
        let acc = t.rgb(.body)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            let cols = [UIColor(white: 0.07, alpha: 1).cgColor, UIColor(white: 0.02, alpha: 1).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cols, locations: [0, 1]) {
                cg.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            let glow = [UIColor(red: acc.r, green: acc.g, blue: acc.b, alpha: 0.38).cgColor, UIColor(red: acc.r, green: acc.g, blue: acc.b, alpha: 0).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: glow, locations: [0, 1]) {
                cg.drawRadialGradient(g, startCenter: CGPoint(x: size.width / 2, y: size.height * 0.52), startRadius: 0,
                                      endCenter: CGPoint(x: size.width / 2, y: size.height * 0.52), endRadius: size.width * 0.75, options: [])
            }
        }
    }

    static func plateImage(_ t: CameraTheme) -> UIImage {
        let size = CGSize(width: 860, height: 170)
        let plate = t.rgb(.trim)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor(red: plate.r, green: plate.g, blue: plate.b, alpha: 1).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            let ink: UIColor = plate.luma > 0.55 ? UIColor(red: 0.31, green: 0.24, blue: 0.22, alpha: 1) : .white
            UIColor(red: 0.43, green: 0.86, blue: 0.47, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: 40, y: 62, width: 46, height: 46)).fill()
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 92, weight: .heavy), .foregroundColor: ink]
            let s = "lahza · لحظة" as NSString
            let sz = s.size(withAttributes: attrs)
            s.draw(at: CGPoint(x: (size.width - sz.width) / 2 + 30, y: (size.height - sz.height) / 2), withAttributes: attrs)
        }
    }

    static func endCardImage(_ t: CameraTheme, size: CGSize) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        return UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            let cg = ctx.cgContext
            darkBackdrop(t).draw(in: CGRect(origin: .zero, size: size))
            let W = size.width, H = size.height
            // the print, big and centred, a little tilted
            let pw = W * 0.64, ph = pw * 1.18
            cg.saveGState()
            cg.translateBy(x: W / 2, y: H * 0.47)
            cg.rotate(by: -0.05)
            let r = CGRect(x: -pw / 2, y: -ph / 2, width: pw, height: ph)
            cg.setShadow(offset: CGSize(width: 0, height: 18), blur: 40, color: UIColor(white: 0, alpha: 0.6).cgColor)
            UIColor(white: 0.985, alpha: 1).setFill()
            UIBezierPath(roundedRect: r, cornerRadius: pw * 0.025).fill()
            cg.setShadow(offset: .zero, blur: 0, color: nil)
            let photo = CGRect(x: r.minX + pw * 0.06, y: r.minY + pw * 0.06, width: pw * 0.88, height: pw * 0.88)
            cg.saveGState()
            UIBezierPath(rect: photo).addClip()
            let img = Studio3D.demoImage
            let k = max(photo.width / img.size.width, photo.height / img.size.height)
            let iw = img.size.width * k, ih = img.size.height * k
            img.draw(in: CGRect(x: photo.midX - iw / 2, y: photo.midY - ih / 2, width: iw, height: ih))
            cg.restoreGState()
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: pw * 0.095, weight: .heavy),
                                                        .foregroundColor: UIColor(red: 0.31, green: 0.24, blue: 0.22, alpha: 0.9)]
            let s = "lahza · لحظة" as NSString
            let sz = s.size(withAttributes: attrs)
            s.draw(at: CGPoint(x: -sz.width / 2, y: photo.maxY + (r.maxY - photo.maxY - sz.height) / 2), withAttributes: attrs)
            cg.restoreGState()
            drawCentered("An instant camera for the moment.", font: UIFont.systemFont(ofSize: W * 0.04, weight: .semibold),
                         color: UIColor(white: 1, alpha: 0.75), y: H * 0.78, width: W)
            drawCentered("كاميرا فورية للّحظة.", font: UIFont.systemFont(ofSize: W * 0.042, weight: .semibold),
                         color: UIColor(white: 1, alpha: 0.75), y: H * 0.815, width: W)
        }
    }

    static func heartGeometry(size s: CGFloat, depth: CGFloat) -> SCNShape {
        let p = UIBezierPath()
        let n = 60
        for i in 0...n {
            let a = Double(i) / Double(n) * 2 * .pi
            let x = 16 * pow(sin(a), 3)
            let y = 13 * cos(a) - 5 * cos(2 * a) - 2 * cos(3 * a) - cos(4 * a)
            let pt = CGPoint(x: CGFloat(x / 34) * s, y: CGFloat((y + 2.5) / 31) * s)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.close()
        let g = SCNShape(path: p, extrusionDepth: depth)
        g.chamferRadius = depth * 0.35
        return g
    }

    static func pixelBuffer(_ img: UIImage, pool: CVPixelBufferPool?, size: CGSize) -> CVPixelBuffer? {
        var pb: CVPixelBuffer?
        if let pool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) }
        if pb == nil {
            CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA, nil, &pb)
        }
        guard let buf = pb, let cgImg = img.cgImage else { return nil }
        CVPixelBufferLockBaseAddress(buf, [])
        defer { CVPixelBufferUnlockBaseAddress(buf, []) }
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buf), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(buf), space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        ctx.draw(cgImg, in: CGRect(origin: .zero, size: size))
        return buf
    }

    /// CI entry point: renders every variant into Documents (intro_<variant>.mp4 + intro_<variant>.json).
    static func renderAll() {
        let doc = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let only = LaunchArgs.value("-variants")?.split(separator: ",").map(String.init)
        let size = CGSize(width: 828, height: 1792)
        var log: [String] = []
        for v in IntroVariant.allCases where only == nil || only!.contains(v.rawValue) {
            let r = IntroRenderer(variant: v, size: size)
            let url = doc.appendingPathComponent("intro_\(v.rawValue).mp4")
            let t0 = CACurrentMediaTime()
            do {
                try r.render(to: url) { i in
                    try? "\(v.rawValue) \(i)".write(to: doc.appendingPathComponent("render_progress.txt"), atomically: true, encoding: .utf8)
                }
                log.append("\(v.rawValue) ok \(String(format: "%.1f", CACurrentMediaTime() - t0)) s")
            } catch {
                log.append("\(v.rawValue) failed \(error)")
            }
            let ev = r.events.map { ["t": $0.0, "feel": $0.1, "sound": Feel(rawValue: $0.1)?.soundFile ?? ""] as [String: Any] }
            if let d = try? JSONSerialization.data(withJSONObject: ev, options: [.prettyPrinted]) {
                try? d.write(to: doc.appendingPathComponent("intro_\(v.rawValue).json"))
            }
        }
        try? log.joined(separator: "\n").write(to: doc.appendingPathComponent("render_done.txt"), atomically: true, encoding: .utf8)
    }
}
