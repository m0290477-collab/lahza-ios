import SceneKit
import UIKit

/// Film-look knob: knurled, lathe-finished top, engraved position dots, hard end stops.
final class FilmDialPart: DeckPart {
    static let step: Float = .pi / 6   // 30 degrees per look
    let knob = SCNNode()
    private var dots: [SCNNode] = []
    private var count: Int

    init(theme: MetalTheme, count: Int) {
        self.count = count
        super.init(theme: theme)
        look(from: SCNVector3(0, 3.6, 2.9), at: SCNVector3(0, 0.12, 0))
        tiltNode.addChildNode(knob)
        build()
    }

    private func build() {
        knob.childNodes.forEach { $0.removeFromParentNode() }
        tiltNode.childNodes.filter { $0 !== knob }.forEach { $0.removeFromParentNode() }
        let t = theme
        let collar = Machining.disc(radius: 1.14, height: 0.06, material: MetalMaterials.anodized())
        collar.position = SCNVector3(0, -0.03, 0)
        tiltNode.addChildNode(collar)
        let pointer = Machining.box(0.09, 0.05, 0.2, material: MetalMaterials.accent(t), chamfer: 0.02)
        pointer.position = SCNVector3(0, 0.03, 1.2)
        tiltNode.addChildNode(pointer)

        let body = Machining.knurled(radius: 1.0, height: 0.5, teeth: 72, depth: 0.045, material: MetalMaterials.knurl(t))
        body.position = SCNVector3(0, 0.25, 0)
        knob.addChildNode(body)
        let cap = Machining.disc(radius: 0.93, height: 0.02, material: MetalMaterials.lathe(t))
        cap.position = SCNVector3(0, 0.51, 0)
        knob.addChildNode(cap)
        let boss = Machining.puck(radius: 0.26, height: 0.08, chamfer: 0.03, top: MetalMaterials.lathe(t), side: MetalMaterials.accent(t))
        boss.position = SCNVector3(0, 0.55, 0)
        knob.addChildNode(boss)
        dots = []
        for i in 0..<count {
            let a = Float(i) * Self.step
            let r: Float = 0.72
            let d = Machining.disc(radius: i == 0 ? 0.07 : 0.05, height: 0.012, material: i == 0 ? MetalMaterials.accent(t) : MetalMaterials.engraved())
            d.position = SCNVector3(sin(a) * r, 0.522, cos(a) * r)
            knob.addChildNode(d)
            dots.append(d)
        }
        let notch = Machining.box(0.05, 0.012, 0.16, material: MetalMaterials.engraved())
        notch.position = SCNVector3(0, 0.523, 0.88)
        knob.addChildNode(notch)
    }

    override func restyle() { build() }

    func setPosition(_ p: Double) {
        knob.eulerAngles.y = -Float(p) * Self.step
    }
}

/// The shutter: knurled collar, chamfered lathe-turned button with a brass inlay; red core in video.
final class ShutterPart: DeckPart {
    private let button = SCNNode()
    private let core = SCNNode()
    private var pressed = false
    private var video = false
    private var recording = false

    override init(theme: MetalTheme) {
        super.init(theme: theme)
        look(from: SCNVector3(0, 3.5, 2.3), at: SCNVector3(0, 0.12, 0))
        tiltNode.addChildNode(button)
        tiltNode.addChildNode(core)
        build()
    }

    private func build() {
        tiltNode.childNodes.filter { $0 !== button && $0 !== core }.forEach { $0.removeFromParentNode() }
        button.childNodes.forEach { $0.removeFromParentNode() }
        let t = theme
        let collar = Machining.knurled(radius: 1.08, height: 0.24, teeth: 90, depth: 0.035, hole: 0.86, material: MetalMaterials.knurl(t))
        collar.position = SCNVector3(0, 0.12, 0)
        tiltNode.addChildNode(collar)
        let well = Machining.disc(radius: 0.87, height: 0.04, material: MetalMaterials.anodized())
        well.position = SCNVector3(0, 0.02, 0)
        tiltNode.addChildNode(well)
        let puck = Machining.puck(radius: 0.8, height: 0.34, chamfer: 0.08, top: MetalMaterials.lathe(t), side: MetalMaterials.body(t))
        puck.position = SCNVector3(0, 0.17, 0)
        button.addChildNode(puck)
        let inlay = SCNNode(geometry: SCNTorus(ringRadius: 0.56, pipeRadius: 0.02))
        inlay.geometry?.materials = [MetalMaterials.accent(t)]
        inlay.position = SCNVector3(0, 0.345, 0)
        button.addChildNode(inlay)
        button.position = SCNVector3(0, pressed ? -0.1 : 0, 0)
        updateCore()
    }

    private func updateCore() {
        core.childNodes.forEach { $0.removeFromParentNode() }
        core.removeAllActions()
        guard video else { return }
        let red = UIColor(red: 0.86, green: 0.12, blue: 0.10, alpha: 1)
        let geo: SCNGeometry
        if recording {
            geo = SCNBox(width: 0.42, height: 0.03, length: 0.42, chamferRadius: 0.06)
        } else {
            geo = SCNCylinder(radius: 0.3, height: 0.03)
        }
        geo.materials = [MetalMaterials.glow(red)]
        let n = SCNNode(geometry: geo)
        n.position = SCNVector3(0, 0.355, 0)
        core.addChildNode(n)
        core.position = button.position
        if recording {
            let fade = SCNAction.sequence([SCNAction.fadeOpacity(to: 0.45, duration: 0.6), SCNAction.fadeOpacity(to: 1, duration: 0.6)])
            core.runAction(SCNAction.repeatForever(fade))
        }
    }

    override func restyle() { build() }

    func setPressed(_ down: Bool) {
        guard down != pressed else { return }
        pressed = down
        Machining.animate(down ? 0.05 : 0.12) {
            button.position = SCNVector3(0, down ? -0.1 : 0, 0)
            core.position = button.position
        }
    }

    func setVideo(_ on: Bool, recording rec: Bool) {
        guard on != video || rec != recording else { return }
        video = on
        recording = rec
        updateCore()
    }
}

/// Lens turret: coarse knurl, detent dots per lens, turns freely (wraps).
final class TurretPart: DeckPart {
    let knob = SCNNode()
    private(set) var count: Int

    init(theme: MetalTheme, count: Int) {
        self.count = max(1, count)
        super.init(theme: theme)
        look(from: SCNVector3(0, 3.6, 2.9), at: SCNVector3(0, 0.1, 0))
        tiltNode.addChildNode(knob)
        build()
    }

    var step: Float { 2 * .pi / Float(count) }

    private func build() {
        knob.childNodes.forEach { $0.removeFromParentNode() }
        tiltNode.childNodes.filter { $0 !== knob }.forEach { $0.removeFromParentNode() }
        let t = theme
        let collar = Machining.disc(radius: 1.12, height: 0.06, material: MetalMaterials.anodized())
        collar.position = SCNVector3(0, -0.03, 0)
        tiltNode.addChildNode(collar)
        let pointer = Machining.box(0.09, 0.05, 0.2, material: MetalMaterials.accent(t), chamfer: 0.02)
        pointer.position = SCNVector3(0, 0.03, 1.18)
        tiltNode.addChildNode(pointer)
        let body = Machining.knurled(radius: 1.0, height: 0.42, teeth: 36, depth: 0.08, material: MetalMaterials.knurl(t))
        body.position = SCNVector3(0, 0.21, 0)
        knob.addChildNode(body)
        let cap = Machining.disc(radius: 0.86, height: 0.02, material: MetalMaterials.lathe(t))
        cap.position = SCNVector3(0, 0.43, 0)
        knob.addChildNode(cap)
        for i in 0..<count {
            let a = Float(i) * step
            let d = Machining.disc(radius: 0.055, height: 0.012, material: MetalMaterials.engraved())
            d.position = SCNVector3(sin(a) * 0.74, 0.442, cos(a) * 0.74)
            knob.addChildNode(d)
        }
    }

    override func restyle() { build() }

    func setCount(_ c: Int) {
        guard c != count, c > 0 else { return }
        count = c
        build()
    }

    func setPosition(_ p: Double) {
        knob.eulerAngles.y = -Float(p) * step
    }
}

/// The exposure ring: a wide lens-barrel ring seen edge-on, knurled bands, engraved ticks.
final class RingPart: DeckPart {
    static let radius: Float = 3
    static let step: Float = .pi / 20   // 9 degrees per detent
    static let visibleHalfAngle: Float = 66 * .pi / 180
    let ring = SCNNode()
    private var majors: [Bool] = []

    override init(theme: MetalTheme) {
        super.init(theme: theme)
        let cam = cameraNode.camera
        cam?.usesOrthographicProjection = true
        cam?.orthographicScale = 0.55
        cameraNode.position = SCNVector3(0, 0, 12)
        cameraNode.eulerAngles = SCNVector3(0, 0, 0)
        tiltNode.addChildNode(ring)
        baseTilt = SCNVector3(0.0, 0, 0)
        build()
    }

    func setAspect(width: CGFloat, height: CGFloat) {
        guard width > 0, height > 0 else { return }
        let visibleWidth = 2 * CGFloat(Self.radius * sin(Self.visibleHalfAngle))
        cameraNode.camera?.orthographicScale = Double(visibleWidth / 2 * height / width)
    }

    func setTicks(_ majors: [Bool]) {
        guard majors != self.majors else { return }
        self.majors = majors
        build()
    }

    private func build() {
        ring.childNodes.forEach { $0.removeFromParentNode() }
        tiltNode.childNodes.filter { $0 !== ring }.forEach { $0.removeFromParentNode() }
        let t = theme
        let r = CGFloat(Self.radius)
        let drum = SCNCylinder(radius: r, height: 0.42)
        drum.radialSegmentCount = 240
        drum.materials = [MetalMaterials.body(t), MetalMaterials.lathe(t), MetalMaterials.lathe(t)]
        ring.addChildNode(SCNNode(geometry: drum))
        for y in [Float(0.255), Float(-0.255)] {
            let band = Machining.knurled(radius: r + 0.03, height: 0.09, teeth: 300, depth: 0.025, material: MetalMaterials.knurl(t))
            band.position = SCNVector3(0, y, 0)
            ring.addChildNode(band)
        }
        for (i, major) in majors.enumerated() {
            let a = Float(i) * Self.step
            let tick = Machining.box(major ? 0.035 : 0.022, major ? 0.17 : 0.1, 0.02, material: MetalMaterials.engraved())
            let h: Float = major ? 0.17 : 0.1
            tick.position = SCNVector3(sin(a) * (Self.radius + 0.004), -0.2 + h / 2, cos(a) * (Self.radius + 0.004))
            tick.eulerAngles.y = a
            ring.addChildNode(tick)
        }
        let index = Machining.box(0.06, 0.07, 0.06, material: MetalMaterials.accent(t), chamfer: 0.015)
        index.position = SCNVector3(0, 0.335, Self.radius + 0.05)
        tiltNode.addChildNode(index)
    }

    override func restyle() { build() }

    func setPosition(_ p: Double) {
        ring.eulerAngles.y = -Float(p) * Self.step
    }

    /// Screen x (fraction -1...1 of half width) for detent i at ring position p.
    static func screenX(index i: Int, position p: Double) -> (x: Double, facing: Double) {
        let a = (Double(i) - p) * Double(step)
        let x = sin(a) / sin(Double(visibleHalfAngle))
        return (x, cos(a))
    }

    override func tilt(_ x: Float, _ y: Float) {
        key.eulerAngles = SCNVector3(-0.7 + y * 0.6, 0.4 + x * 1.0, 0)
        tiltNode.eulerAngles = SCNVector3(y * 0.03, 0, 0)
    }
}

/// Auto / Manual toggle lever on a machined base.
final class LeverPart: DeckPart {
    private let arm = SCNNode()
    private var manual = false

    override init(theme: MetalTheme) {
        super.init(theme: theme)
        look(from: SCNVector3(0, 2.1, 3.3), at: SCNVector3(0, 0.25, 0))
        tiltNode.addChildNode(arm)
        build()
    }

    private func build() {
        arm.childNodes.forEach { $0.removeFromParentNode() }
        tiltNode.childNodes.filter { $0 !== arm }.forEach { $0.removeFromParentNode() }
        let t = theme
        let basePath = UIBezierPath(roundedRect: CGRect(x: -1.25, y: -0.5, width: 2.5, height: 1.0), cornerRadius: 0.5)
        basePath.flatness = 0.002
        let shape = SCNShape(path: basePath, extrusionDepth: 0.16)
        shape.chamferRadius = 0.04
        shape.materials = [MetalMaterials.lathe(t), MetalMaterials.body(t), MetalMaterials.body(t), MetalMaterials.body(t), MetalMaterials.body(t)]
        let base = SCNNode(geometry: shape)
        base.eulerAngles.x = -.pi / 2
        base.position = SCNVector3(0, 0.08, 0)
        tiltNode.addChildNode(base)
        let slot = Machining.box(1.5, 0.02, 0.16, material: MetalMaterials.engraved(), chamfer: 0.008)
        slot.position = SCNVector3(0, 0.165, 0)
        tiltNode.addChildNode(slot)
        let stem = SCNCylinder(radius: 0.065, height: 0.7)
        stem.materials = [MetalMaterials.body(t)]
        let stemNode = SCNNode(geometry: stem)
        stemNode.position = SCNVector3(0, 0.35, 0)
        arm.addChildNode(stemNode)
        let tip = SCNSphere(radius: 0.17)
        tip.segmentCount = 48
        tip.materials = [MetalMaterials.accent(t)]
        let tipNode = SCNNode(geometry: tip)
        tipNode.position = SCNVector3(0, 0.74, 0)
        arm.addChildNode(tipNode)
        arm.position = SCNVector3(0, 0.16, 0)
        arm.eulerAngles.z = manual ? -0.62 : 0.62
    }

    override func restyle() { build() }

    func setManual(_ on: Bool, animated: Bool = true) {
        manual = on
        if animated {
            Machining.animate(0.09) { arm.eulerAngles.z = on ? -0.62 : 0.62 }
        } else {
            arm.eulerAngles.z = on ? -0.62 : 0.62
        }
    }
}

/// Onboarding mark: the Lahza lens, machined rings and coated glass, turning slowly.
final class LensMarkPart: DeckPart {
    private let spin = SCNNode()

    override init(theme: MetalTheme) {
        super.init(theme: theme)
        look(from: SCNVector3(0, 0, 6.2), at: SCNVector3(0, 0, 0))
        baseTilt = SCNVector3(0.42, 0, 0)
        tiltNode.addChildNode(spin)
        spin.eulerAngles.x = .pi / 2
        build()
        spin.runAction(SCNAction.repeatForever(SCNAction.rotateBy(x: 0, y: CGFloat.pi * 2, z: 0, duration: 24)))
    }

    private func build() {
        spin.childNodes.forEach { $0.removeFromParentNode() }
        let t = theme
        let outer = Machining.knurled(radius: 1.6, height: 0.5, teeth: 110, depth: 0.04, hole: 1.25, material: MetalMaterials.knurl(t))
        spin.addChildNode(outer)
        let faceGeo = SCNTube(innerRadius: 1.25, outerRadius: 1.5, height: 0.04)
        faceGeo.radialSegmentCount = 120
        faceGeo.materials = [MetalMaterials.lathe(t)]
        let face = SCNNode(geometry: faceGeo)
        face.position = SCNVector3(0, 0.27, 0)
        spin.addChildNode(face)
        let brass = SCNNode(geometry: SCNTorus(ringRadius: 1.22, pipeRadius: 0.035))
        brass.geometry?.materials = [MetalMaterials.accent(t)]
        brass.position = SCNVector3(0, 0.24, 0)
        spin.addChildNode(brass)
        let barrel = SCNTube(innerRadius: 0.8, outerRadius: 1.2, height: 0.7)
        barrel.radialSegmentCount = 96
        barrel.materials = [MetalMaterials.anodized()]
        let barrelNode = SCNNode(geometry: barrel)
        barrelNode.position = SCNVector3(0, -0.05, 0)
        spin.addChildNode(barrelNode)
        let glass = SCNSphere(radius: 1.0)
        glass.segmentCount = 72
        glass.materials = [MetalMaterials.glass()]
        let glassNode = SCNNode(geometry: glass)
        glassNode.scale = SCNVector3(0.82, 0.22, 0.82)
        glassNode.position = SCNVector3(0, 0.1, 0)
        spin.addChildNode(glassNode)
        let coat = SCNNode(geometry: SCNTorus(ringRadius: 0.5, pipeRadius: 0.01))
        coat.geometry?.materials = [MetalMaterials.glow(UIColor(red: 0.45, green: 0.3, blue: 0.7, alpha: 0.6))]
        coat.position = SCNVector3(0, 0.29, 0)
        spin.addChildNode(coat)
    }

    override func restyle() { build() }
}
