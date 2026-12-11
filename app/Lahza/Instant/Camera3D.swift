import SceneKit
import simd
import SwiftUI
import UIKit

/// The instant camera as a real-time 3D model (SceneKit, all geometry built in code), used by the intro,
/// the colour carousel and Customize. Every themed part has a paint material that can be swept from one
/// colour to another (the "paint moment").
final class Camera3D {
    let root = SCNNode()
    private(set) var nodes: [String: SCNNode] = [:]
    private var mats: [CamPart: [SCNMaterial]] = [:]
    private var shades: [ObjectIdentifier: Double] = [:]
    private(set) var theme: CameraTheme
    private var shellBox = SCNBox()
    private var faceBox = SCNBox()
    let faceZ: Float = 0.31
    private(set) var printNode = SCNNode()
    /// Build 27: hides the print inside the slot while it slides out.
    private(set) var printOccluder: SCNNode?
    private(set) var developMat: SCNMaterial?
    private(set) var flashWindow: SCNMaterial?
    private(set) var glassMat: SCNMaterial?
    private(set) var beads: [SCNNode] = []
    private(set) var flashSliderKnob = SCNNode()
    private(set) var shutterDome = SCNNode()

    static let width: CGFloat = 2.2
    static let height: CGFloat = 4.2

    init(theme: CameraTheme, painted: Bool, withPrint: Bool = false, lite: Bool = false) {
        self.theme = theme
        build(lite: lite)
        if withPrint { buildPrint() }
        setPaintY(painted ? -50 : 20)
    }

    func node(_ name: String) -> SCNNode { nodes[name] ?? SCNNode() }
    /// Build 15 (intro render): give a part a metal / roughness finish (gold for Luxury, worn metal for Rage).
    func setFinish(_ p: CamPart, metal: CGFloat, rough: CGFloat) {
        for m in mats[p] ?? [] {
            m.metalness.contents = metal
            m.roughness.contents = rough
        }
    }
    var allPaint: [SCNMaterial] { mats.values.flatMap { $0 } }

    // MARK: materials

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

    static let clay = UIColor(red: 0.93, green: 0.91, blue: 0.88, alpha: 1)

    static func linear(_ c: RGB) -> SCNVector3 {
        func lin(_ x: Double) -> Float { Float(pow(max(0, x), 2.2)) }
        return SCNVector3(lin(c.r), lin(c.g), lin(c.b))
    }

    private func paint(_ p: CamPart, rough: CGFloat = 0.34, coat: CGFloat = 0.55, shade: Double = 0) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = Self.clay
        m.roughness.contents = rough
        m.metalness.contents = 0
        m.clearCoat.contents = coat
        m.clearCoatRoughness.contents = 0.12
        m.shaderModifiers = [.surface: Self.paintShader]
        let c = shade == 0 ? theme.rgb(p) : theme.rgb(p).tone(shade)
        m.setValue(NSValue(scnVector3: Self.linear(c)), forKey: "paintColor")
        m.setValue(NSNumber(value: 20.0), forKey: "paintY")
        shades[ObjectIdentifier(m)] = shade
        mats[p, default: []].append(m)
        return m
    }

    static func plain(_ c: UIColor, rough: CGFloat = 0.35, metal: CGFloat = 0) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = c
        m.roughness.contents = rough
        m.metalness.contents = metal
        return m
    }

    func setPaintY(_ y: Double) {
        for m in allPaint { m.setValue(NSNumber(value: y), forKey: "paintY") }
    }

    /// New colours. With `sweep`, the old colours stay underneath and the new ones are painted on from the top
    /// (call `sweep(duration:)` on a node afterwards); without it the change is immediate.
    func recolor(_ t: CameraTheme, sweep: Bool) {
        let old = theme
        theme = t
        for (part, list) in mats {
            for m in list {
                let shade = shades[ObjectIdentifier(m)] ?? 0
                let oc = shade == 0 ? old.rgb(part) : old.rgb(part).tone(shade)
                let nc = shade == 0 ? t.rgb(part) : t.rgb(part).tone(shade)
                if sweep {
                    m.diffuse.contents = oc.ui
                    m.setValue(NSNumber(value: 20.0), forKey: "paintY")
                } else {
                    m.diffuse.contents = nc.ui
                    m.setValue(NSNumber(value: -50.0), forKey: "paintY")
                }
                m.setValue(NSValue(scnVector3: Self.linear(nc)), forKey: "paintColor")
            }
        }
        if t.shape != old.shape { setShape(t.shape, animated: true) }
    }

    /// An action that sweeps the paint from top to bottom.
    func sweepAction(duration: Double) -> SCNAction {
        .customAction(duration: duration) { [weak self] _, e in
            let k = Double(e) / duration
            let eased = k < 0.5 ? 2 * k * k : 1 - pow(-2 * k + 2, 2) / 2
            self?.setPaintY(3.4 - 7.0 * eased)
        }
    }

    func setShape(_ s: CamShape, animated: Bool) {
        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated ? 0.45 : 0
        shellBox.chamferRadius = s.chamfer * 1.05
        faceBox.chamferRadius = s.chamfer
        node("flash").position.y = Float(2.1 + 0.05 * s.flashLift)
        node("flash").scale = SCNVector3(1, Float(s.flashLift), 1)
        SCNTransaction.commit()
    }

    // MARK: geometry

    private func add(_ name: String, _ g: SCNGeometry, _ m: SCNMaterial, _ p: SCNVector3, parent: SCNNode? = nil) -> SCNNode {
        g.materials = [m]
        let n = SCNNode(geometry: g)
        n.name = name
        n.position = p
        n.castsShadow = true
        (parent ?? root).addChildNode(n)
        if parent == nil { nodes[name] = n }
        return n
    }

    static func roundedRing(outer: CGSize, outerR: CGFloat, inner: CGSize, innerR: CGFloat, depth: CGFloat, chamfer: CGFloat) -> SCNShape {
        let p = UIBezierPath(roundedRect: CGRect(x: -outer.width / 2, y: -outer.height / 2, width: outer.width, height: outer.height), cornerRadius: outerR)
        p.append(UIBezierPath(roundedRect: CGRect(x: -inner.width / 2, y: -inner.height / 2, width: inner.width, height: inner.height), cornerRadius: innerR).reversing())
        p.usesEvenOddFillRule = true
        p.flatness = 0.004
        let s = SCNShape(path: p, extrusionDepth: depth)
        s.chamferRadius = chamfer
        s.chamferMode = .both
        return s
    }

    private func build(lite: Bool) {
        let fz = faceZ
        let shape = theme.shape
        // shell (the cream rim / thickness) and the faceplate
        shellBox = SCNBox(width: 2.32, height: 4.32, length: 0.52, chamferRadius: shape.chamfer * 1.05)
        _ = add("shell", shellBox, paint(.trim, rough: 0.45, coat: 0.3), SCNVector3(-0.03, -0.03, -0.1))
        faceBox = SCNBox(width: 2.2, height: 4.2, length: 0.62, chamferRadius: shape.chamfer)
        let face = add("face", faceBox, paint(.body), SCNVector3(0, 0, 0))

        // viewfinder: dark recess, thick bezel, glass with the picture
        let winY: Float = 0.66
        let recess = SCNPlane(width: 1.98, height: 2.5)
        recess.cornerRadius = 0.42
        _ = add("recess", recess, Self.plain(theme.rgb(.body).tone(-0.4).ui, rough: 0.7), SCNVector3(0, winY - 0.04, fz + 0.002), parent: face)
        _ = add("bezel", Self.roundedRing(outer: CGSize(width: 1.9, height: 2.45), outerR: 0.44, inner: CGSize(width: 1.6, height: 2.14), innerR: 0.32, depth: 0.2, chamfer: 0.08),
                paint(.bezel, rough: 0.3, coat: 0.7), SCNVector3(0, winY, fz + 0.09))
        let gp = SCNPlane(width: 1.62, height: 2.16)
        gp.cornerRadius = 0.3
        let gm = SCNMaterial()
        gm.lightingModel = .physicallyBased
        gm.diffuse.contents = Studio3D.demoImage
        gm.emission.contents = Studio3D.demoImage
        gm.emission.intensity = 0.2
        gm.roughness.contents = 0.06
        gm.clearCoat.contents = 1.0
        gm.clearCoatRoughness.contents = 0.04
        glassMat = gm
        let glass = add("glass", gp, gm, SCNVector3(0, winY, fz + 0.03))
        glass.castsShadow = false

        // flash block standing up from the top, with a slider on its side
        let fb = SCNBox(width: 0.48, height: 0.7, length: 0.46, chamferRadius: 0.13)
        let flash = add("flash", fb, paint(.flash, coat: 0.6), SCNVector3(0.5, 2.15, 0.02))
        let fw = SCNMaterial()
        fw.lightingModel = .physicallyBased
        fw.diffuse.contents = UIColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1)
        fw.roughness.contents = 0.12
        fw.emission.contents = UIColor(red: 1, green: 0.97, blue: 0.85, alpha: 1)
        fw.emission.intensity = 0
        flashWindow = fw
        _ = add("flashWin", SCNBox(width: 0.34, height: 0.12, length: 0.05, chamferRadius: 0.04), fw, SCNVector3(0, 0.2, 0.225), parent: flash)
        _ = add("flashWinBack", SCNBox(width: 0.34, height: 0.12, length: 0.05, chamferRadius: 0.04), fw, SCNVector3(0, 0.2, -0.225), parent: flash)
        _ = add("sliderTrack", SCNBox(width: 0.03, height: 0.34, length: 0.12, chamferRadius: 0.015), Self.plain(UIColor(white: 0.18, alpha: 1), rough: 0.6),
                SCNVector3(0.245, -0.05, 0), parent: flash)
        flashSliderKnob = add("sliderKnob", SCNBox(width: 0.07, height: 0.1, length: 0.1, chamferRadius: 0.03), paint(.buttons), SCNVector3(0.265, -0.15, 0), parent: flash)

        // the front of the camera (away from the viewfinder): the lens with its engraved ring
        let lens = SCNNode()
        lens.name = "lens"
        lens.position = SCNVector3(0, 0.75, -0.31)
        root.addChildNode(lens)
        nodes["lens"] = lens
        let barrel = SCNCylinder(radius: 0.66, height: 0.32)
        barrel.radialSegmentCount = 64
        let bn = add("barrel", barrel, paint(.body, shade: -0.12), SCNVector3(0, 0, -0.14), parent: lens)
        bn.eulerAngles.x = Float.pi / 2
        let tube = SCNTube(innerRadius: 0.5, outerRadius: 0.74, height: 0.16)
        tube.radialSegmentCount = 72
        let ring = add("lensRing", tube, paint(.lens, rough: 0.3, coat: 0.7), SCNVector3(0, 0, -0.33), parent: lens)
        ring.eulerAngles.x = Float.pi / 2
        let tp = SCNPlane(width: 1.48, height: 1.48)
        let tm = SCNMaterial()
        tm.lightingModel = .physicallyBased
        tm.diffuse.contents = Studio3D.ringText
        tm.transparent.contents = Studio3D.ringText
        tm.roughness.contents = 0.4
        tm.isDoubleSided = false
        tp.materials = [tm]
        let textNode = SCNNode(geometry: tp)
        textNode.name = "ringText"
        textNode.position = SCNVector3(0, 0, -0.415)
        textNode.eulerAngles.y = Float.pi
        textNode.castsShadow = false
        lens.addChildNode(textNode)
        let lg = SCNSphere(radius: 0.5)
        lg.segmentCount = 48
        let lgm = SCNMaterial()
        lgm.lightingModel = .physicallyBased
        lgm.diffuse.contents = UIColor(red: 0.06, green: 0.08, blue: 0.12, alpha: 1)
        lgm.roughness.contents = 0.03
        lgm.metalness.contents = 0.35
        lgm.clearCoat.contents = 1
        let lgn = add("lensGlass", lg, lgm, SCNVector3(0, 0, -0.3), parent: lens)
        lgn.scale = SCNVector3(1, 1, 0.32)
        for (k, r) in [0.42, 0.3, 0.17].enumerated() {
            let t = SCNTorus(ringRadius: CGFloat(r), pipeRadius: 0.012)
            let tn = add("lensInner\(k)", t, Self.plain(UIColor(white: 0.35 + 0.15 * Double(k), alpha: 1), rough: 0.3, metal: 0.6), SCNVector3(0, 0, -0.43 + Float(k) * 0.015), parent: lens)
            tn.eulerAngles.x = Float.pi / 2
        }
        let vf = SCNBox(width: 0.34, height: 0.26, length: 0.08, chamferRadius: 0.06)
        _ = add("vfFront", vf, Self.plain(UIColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1), rough: 0.1), SCNVector3(-0.62, 1.7, -0.31))

        // vents on the right side
        let vents = SCNNode()
        vents.name = "vents"
        root.addChildNode(vents)
        nodes["vents"] = vents
        for k in 0..<5 {
            let v = SCNBox(width: 0.05, height: 0.045, length: 0.3, chamferRadius: 0.02)
            _ = add("vent\(k)", v, Self.plain(theme.rgb(.body).tone(-0.5).ui, rough: 0.8), SCNVector3(1.1, 0.2 + Float(k) * 0.12, 0), parent: vents)
        }

        // shutter: recess, collar, raised dome
        let shY: Float = -1.24
        let rec = SCNCylinder(radius: 0.37, height: 0.04)
        rec.radialSegmentCount = 48
        let rn = add("shutterRecess", rec, Self.plain(theme.rgb(.body).tone(-0.35).ui, rough: 0.6), SCNVector3(-0.04, shY, fz + 0.005))
        rn.eulerAngles.x = Float.pi / 2
        let collar = SCNTorus(ringRadius: 0.27, pipeRadius: 0.07)
        collar.ringSegmentCount = 64
        let cn = add("shutterCollar", collar, paint(.shutter, shade: -0.08), SCNVector3(-0.04, shY, fz + 0.05))
        cn.eulerAngles.x = Float.pi / 2
        let dome = SCNSphere(radius: 0.24)
        dome.segmentCount = 40
        shutterDome = add("shutter", dome, paint(.shutter, rough: 0.28, coat: 0.8), SCNVector3(-0.04, shY, fz + 0.06))
        shutterDome.scale = SCNVector3(1, 1, 0.55)

        // look dial with its marks
        let dc = SCNCylinder(radius: 0.26, height: 0.18)
        dc.radialSegmentCount = 56
        let dm = paint(.dial, rough: 0.45)
        let dialTop = SCNMaterial()
        dialTop.lightingModel = .physicallyBased
        dialTop.diffuse.contents = Studio3D.dialFace(theme.rgb(.dial).ui)
        dialTop.roughness.contents = 0.45
        dc.materials = [dm, dialTop, dm]
        let dial = SCNNode(geometry: dc)
        dial.name = "dial"
        dial.position = SCNVector3(0.72, shY + 0.02, fz + 0.1)
        dial.eulerAngles.x = Float.pi / 2
        dial.castsShadow = true
        root.addChildNode(dial)
        nodes["dial"] = dial
        let knurl = SCNTorus(ringRadius: 0.262, pipeRadius: 0.03)
        knurl.ringSegmentCount = 56
        _ = add("knurl", knurl, paint(.dial, rough: 0.6, shade: -0.12), SCNVector3(0, 0.0, 0), parent: dial)

        // small buttons: album (round) and selfie (pill)
        let album = add("album", SCNSphere(radius: 0.13), paint(.buttons), SCNVector3(-0.76, -0.66, fz + 0.02))
        album.scale = SCNVector3(1, 1, 0.5)
        let pillG = SCNCapsule(capRadius: 0.1, height: 0.4)
        let pill = add("pill", pillG, paint(.buttons), SCNVector3(0.74, -0.66, fz + 0.03))
        pill.eulerAngles.z = Float.pi / 2
        _ = add("pillKnob", SCNSphere(radius: 0.08), paint(.trim), SCNVector3(0, 0.1, 0.06), parent: pill)

        // drawer tab, print slot
        _ = add("tab", SCNBox(width: 0.38, height: 0.1, length: 0.08, chamferRadius: 0.04), paint(.body, shade: -0.06), SCNVector3(0, -1.66, fz + 0.03))
        _ = add("slot", Self.roundedRing(outer: CGSize(width: 1.9, height: 0.3), outerR: 0.15, inner: CGSize(width: 1.5, height: 0.07), innerR: 0.035, depth: 0.14, chamfer: 0.045),
                paint(.bezel, coat: 0.7), SCNVector3(0, -1.84, fz + 0.05))
        let slit = SCNPlane(width: 1.5, height: 0.07)
        slit.cornerRadius = 0.035
        _ = add("slit", slit, Self.plain(UIColor(red: 0.1, green: 0.08, blue: 0.08, alpha: 1), rough: 0.9), SCNVector3(0, -1.84, fz + 0.004), parent: face)

        // strap: metal ring + braided rope down the left side
        let lugT = SCNTorus(ringRadius: 0.085, pipeRadius: 0.024)
        let lug = add("lug", lugT, Self.plain(UIColor(white: 0.86, alpha: 1), rough: 0.2, metal: 0.9), SCNVector3(-1.17, 0.55, 0.02))
        lug.eulerAngles = SCNVector3(0, Float.pi / 2, Float.pi / 2)
        let rope = SCNNode()
        rope.name = "rope"
        root.addChildNode(rope)
        nodes["rope"] = rope
        beads = ropeBeads(lite: lite)
        for b in beads { rope.addChildNode(b) }
    }

    /// Two strands of beads twisted around a spline from the ring, down the left side (never over the slot).
    private func ropeBeads(lite: Bool) -> [SCNNode] {
        let pts: [SIMD3<Float>] = [[-1.18, 0.46, 0.04], [-1.4, -0.2, 0.2], [-1.5, -1.2, 0.3], [-1.42, -2.2, 0.36],
                                   [-1.22, -2.6, 0.4], [-1.08, -2.3, 0.38], [-1.2, -1.6, 0.34]]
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
        let per = lite ? 14 : 22
        for i in 0..<(pts.count - 1) {
            let p0 = pts[max(0, i - 1)], p1 = pts[i], p2 = pts[i + 1], p3 = pts[min(pts.count - 1, i + 2)]
            for k in 0..<per { curve.append(cr(p0, p1, p2, p3, Float(k) / Float(per))) }
        }
        curve.append(pts[pts.count - 1])
        let g = SCNSphere(radius: 0.043)
        g.segmentCount = lite ? 8 : 12
        g.materials = [Self.plain(UIColor(red: 0.95, green: 0.89, blue: 0.76, alpha: 1), rough: 0.8)]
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
                n.castsShadow = !lite
                out.append(n)
            }
        }
        return out
    }

    /// The first print, folded up inside the slot (pivot at its top edge so it grows out downwards).
    private func buildPrint() {
        let card = SCNBox(width: 1.2, height: 1.42, length: 0.02, chamferRadius: 0.01)
        card.materials = [Self.plain(UIColor(white: 0.99, alpha: 1), rough: 0.55)]
        let p = SCNNode(geometry: card)
        p.castsShadow = true
        let photo = SCNPlane(width: 1.06, height: 1.06)
        let pm = SCNMaterial()
        pm.lightingModel = .physicallyBased
        pm.diffuse.contents = Studio3D.demoImage
        pm.roughness.contents = 0.3
        photo.materials = [pm]
        let ph = SCNNode(geometry: photo)
        ph.position = SCNVector3(0, 0.12, 0.0115)
        p.addChildNode(ph)
        let veil = SCNPlane(width: 1.07, height: 1.07)
        let vm = SCNMaterial()
        vm.lightingModel = .physicallyBased
        vm.diffuse.contents = UIColor(red: 0.92, green: 0.92, blue: 0.87, alpha: 1)
        vm.roughness.contents = 0.4
        veil.materials = [vm]
        developMat = vm
        let vn = SCNNode(geometry: veil)
        vn.position = SCNVector3(0, 0.12, 0.0125)
        p.addChildNode(vn)
        p.pivot = SCNMatrix4MakeTranslation(0, 0.71, 0)
        p.position = SCNVector3(0, -1.84, faceZ + 0.1)
        p.scale = SCNVector3(1, 0.001, 1)
        p.isHidden = true
        // build 27 (owner: the print came out squashed and cut): the print slides out whole at full size; an
        // invisible depth-only plane over the body above the slot hides the part still inside the camera
        p.renderingOrder = 20
        for c in p.childNodes { c.renderingOrder = 20 }
        let occ = SCNPlane(width: 3.2, height: 4)
        let om = SCNMaterial()
        om.colorBufferWriteMask = []
        om.writesToDepthBuffer = true
        om.isDoubleSided = true
        occ.materials = [om]
        let on = SCNNode(geometry: occ)
        on.position = SCNVector3(0, -1.84 + 2, faceZ + 0.125)
        on.renderingOrder = 10
        on.isHidden = true
        root.addChildNode(on)
        printOccluder = on
        root.addChildNode(p)
        printNode = p
    }
}

/// Shared studio for the 3D scenes: lights, environment, backdrop, and generated textures.
enum Studio3D {
    static var lite: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }

    static func lights(in scene: SCNScene) -> SCNNode {
        let key = SCNNode()
        key.light = SCNLight()
        key.light!.type = .directional
        key.light!.intensity = 850
        key.light!.color = UIColor(red: 1, green: 0.96, blue: 0.9, alpha: 1)
        key.light!.castsShadow = true
        key.light!.shadowMode = .deferred
        key.light!.shadowRadius = 14
        key.light!.shadowSampleCount = lite ? 4 : 16
        key.light!.shadowMapSize = lite ? CGSize(width: 1024, height: 1024) : CGSize(width: 2048, height: 2048)
        key.light!.orthographicScale = 7
        key.light!.shadowColor = UIColor(red: 0.42, green: 0.24, blue: 0.18, alpha: 0.32)
        key.eulerAngles = SCNVector3(-0.75, -0.55, 0)
        scene.rootNode.addChildNode(key)
        let rim = SCNNode()
        rim.light = SCNLight()
        rim.light!.type = .directional
        rim.light!.intensity = 420
        rim.light!.color = UIColor(red: 0.8, green: 0.88, blue: 1, alpha: 1)
        rim.eulerAngles = SCNVector3(-0.4, 2.6, 0)
        scene.rootNode.addChildNode(rim)
        let back = SCNNode()
        back.light = SCNLight()
        back.light!.type = .directional
        back.light!.intensity = 380
        back.light!.color = UIColor(red: 1, green: 0.94, blue: 0.88, alpha: 1)
        back.eulerAngles = SCNVector3(-0.3, Float.pi, 0)
        scene.rootNode.addChildNode(back)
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
        amb.light!.intensity = 170
        amb.light!.color = UIColor(red: 1, green: 0.95, blue: 0.9, alpha: 1)
        scene.rootNode.addChildNode(amb)
        let flash = SCNNode()
        flash.light = SCNLight()
        flash.light!.type = .omni
        flash.light!.intensity = 0
        flash.light!.color = UIColor.white
        flash.position = SCNVector3(0.5, 2.4, 1.6)
        scene.rootNode.addChildNode(flash)
        scene.lightingEnvironment.contents = studioEnvironment()
        scene.lightingEnvironment.intensity = 0.95
        scene.background.contents = backdropImage()
        // shadow catcher floor + wall
        let floor = SCNNode(geometry: SCNPlane(width: 30, height: 30))
        floor.eulerAngles.x = -Float.pi / 2
        floor.position = SCNVector3(0, -2.9, 0)
        let wall = SCNNode(geometry: SCNPlane(width: 30, height: 30))
        wall.position = SCNVector3(0, 0, -2.2)
        for n in [floor, wall] {
            let m = SCNMaterial()
            m.lightingModel = .shadowOnly
            n.geometry?.materials = [m]
            n.castsShadow = false
            scene.rootNode.addChildNode(n)
        }
        return flash
    }

    static let demoImage: UIImage = {
        if let url = Bundle.main.url(forResource: "demo_scene", withExtension: "jpg"), let i = UIImage(contentsOfFile: url.path) {
            // decoded once up front (every showcase camera draws it)
            return i.preparingForDisplay() ?? i
        }
        return UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { c in
            UIColor(red: 0.5, green: 0.7, blue: 0.9, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
    }()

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
            cg.setFillColor(UIColor.white.cgColor)
            cg.fillEllipse(in: CGRect(x: 150, y: 20, width: 120, height: 60))
            cg.setFillColor(UIColor(white: 1, alpha: 0.7).cgColor)
            cg.fillEllipse(in: CGRect(x: 360, y: 60, width: 70, height: 40))
        }
    }

    /// Engraved lettering around the lens ring (transparent outside the lettering).
    static let ringText: UIImage = {
        let size: CGFloat = 1024
        return UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { ctx in
            let cg = ctx.cgContext
            let c = CGPoint(x: size / 2, y: size / 2)
            // a thin engraved groove
            cg.setStrokeColor(UIColor(white: 0, alpha: 0.28).cgColor)
            cg.setLineWidth(4)
            cg.strokeEllipse(in: CGRect(x: c.x - 360, y: c.y - 360, width: 720, height: 720))
            func arc(_ text: String, radius: CGFloat, start: CGFloat, size fs: CGFloat, color: UIColor) {
                let font = UIFont.monospacedSystemFont(ofSize: fs, weight: .heavy)
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                var angle = start
                for ch in text {
                    let s = String(ch) as NSString
                    let w = s.size(withAttributes: attrs).width
                    let step = (w + fs * 0.12) / radius
                    cg.saveGState()
                    cg.translateBy(x: c.x, y: c.y)
                    cg.rotate(by: angle + step / 2)
                    s.draw(at: CGPoint(x: -w / 2, y: -radius - fs * 0.5), withAttributes: attrs)
                    cg.restoreGState()
                    angle += step
                }
            }
            let ink = UIColor(white: 1, alpha: 0.92)
            arc("LAHZA INSTANT", radius: 410, start: -2.35, size: 62, color: ink)
            arc("1:2.8/32", radius: 410, start: 0.55, size: 58, color: ink)
            arc("⌀46  0.3m–∞", radius: 410, start: 1.9, size: 44, color: UIColor(white: 1, alpha: 0.7))
        }
    }()

    /// The look dial's face: cream with weather-style marks.
    static func dialFace(_ base: UIColor) -> UIImage {
        let size: CGFloat = 256
        return UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { ctx in
            let cg = ctx.cgContext
            base.setFill()
            cg.fill(CGRect(x: 0, y: 0, width: size, height: size))
            let marks = ["sun.max", "cloud", "cloud.sun", "sun.min", "house.fill", "moon.stars", "leaf", "flame"]
            let cfg = UIImage.SymbolConfiguration(pointSize: 26, weight: .bold)
            for (k, m) in marks.enumerated() {
                guard let img = UIImage(systemName: m, withConfiguration: cfg)?.withTintColor(UIColor(red: 0.31, green: 0.24, blue: 0.22, alpha: 0.85), renderingMode: .alwaysOriginal) else { continue }
                let a = CGFloat(k) / CGFloat(marks.count) * 2 * .pi - .pi / 2
                let p = CGPoint(x: size / 2 + cos(a) * 82, y: size / 2 + sin(a) * 82)
                img.draw(in: CGRect(x: p.x - 15, y: p.y - 15, width: 30, height: 30))
            }
            UIColor(white: 1, alpha: 0.5).setStroke()
            cg.setLineWidth(3)
            cg.strokeEllipse(in: CGRect(x: 100, y: 100, width: 56, height: 56))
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

    static func confetti(at p: SCNVector3, in scene: SCNScene) {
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
        ps.particleImage = dotImage
        ps.blendMode = .alpha
        ps.isLightingEnabled = false
        ps.propertyControllers = [.opacity: fadeController()]
        scene.addParticleSystem(ps, transform: SCNMatrix4MakeTranslation(p.x, p.y, p.z + 0.25))
    }

    static func sparkles(on node: SCNNode, count: CGFloat = 520) {
        let ps = SCNParticleSystem()
        ps.birthRate = count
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
        ps.emitterShape = SCNBox(width: 2.5, height: 4.5, length: 0.9, chamferRadius: 0.4)
        ps.birthLocation = .surface
        ps.particleColor = UIColor(red: 1, green: 0.97, blue: 0.85, alpha: 1)
        ps.particleColorVariation = SCNVector4(0.08, 0.2, 0.1, 0)
        ps.particleImage = starImage
        ps.blendMode = .additive
        ps.particleAngularVelocity = 180
        ps.particleAngularVelocityVariation = 120
        ps.isLightingEnabled = false
        ps.propertyControllers = [.opacity: fadeController(), .size: twinkleController()]
        node.addParticleSystem(ps)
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

/// A small SceneKit view showing the camera (Customize, Settings): drag to turn it, it springs back slowly.
struct CameraTurntable: UIViewRepresentable {
    let model: Camera3D
    var distance: Float = 12.5

    func makeUIView(context: Context) -> SCNView {
        let v = SCNView(frame: .zero, options: nil)
        let scene = SCNScene()
        _ = Studio3D.lights(in: scene)
        let holder = SCNNode()
        holder.addChildNode(model.root)
        scene.rootNode.addChildNode(holder)
        let cam = SCNNode()
        cam.camera = SCNCamera()
        cam.camera?.fieldOfView = 28
        cam.camera?.wantsHDR = false
        cam.position = SCNVector3(0, 0.1, distance)
        scene.rootNode.addChildNode(cam)
        v.scene = scene
        v.pointOfView = cam
        v.backgroundColor = UIColor(red: 0.975, green: 0.94, blue: 0.89, alpha: 1)
        v.antialiasingMode = Studio3D.lite ? .none : .multisampling4X
        v.rendersContinuously = true
        v.preferredFramesPerSecond = 30 // Customize turntable: 30 is smooth enough and half the GPU heat
        holder.eulerAngles.y = -0.45
        holder.runAction(.repeatForever(.sequence([
            .rotateTo(x: 0, y: 0.45, z: 0, duration: 4, usesShortestUnitArc: true).eased(.easeInEaseOut),
            .rotateTo(x: 0, y: -0.45, z: 0, duration: 4, usesShortestUnitArc: true).eased(.easeInEaseOut),
        ])), forKey: "idle")
        context.coordinator.holder = holder
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        v.addGestureRecognizer(pan)
        return v
    }

    func updateUIView(_ uiView: SCNView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject {
        weak var holder: SCNNode?
        private var start: SCNVector3 = SCNVector3Zero
        @objc func pan(_ g: UIPanGestureRecognizer) {
            guard let h = holder else { return }
            switch g.state {
            case .began:
                h.removeAction(forKey: "idle")
                h.removeAction(forKey: "back")
                start = h.eulerAngles
            case .changed:
                let t = g.translation(in: g.view)
                h.eulerAngles = SCNVector3(max(-0.7, min(0.7, start.x + Float(t.y) * 0.008)), start.y + Float(t.x) * 0.012, 0)
            default:
                Feedback.shared.play(.whoosh, intensity: 0.4)
                h.runAction(.rotateTo(x: 0, y: CGFloat(h.eulerAngles.y), z: 0, duration: 0.5, usesShortestUnitArc: true).eased(.easeOut), forKey: "back")
            }
        }
    }
}
