import CoreMotion
import SceneKit
import SwiftUI
import UIKit

/// Base for every machined 3D control: stage, studio lighting, tilt-driven highlights.
class DeckPart {
    let scene = SCNScene()
    let tiltNode = SCNNode()
    let cameraNode = SCNNode()
    let key = SCNNode()
    private(set) var theme: MetalTheme
    var baseTilt = SCNVector3(0, 0, 0)

    init(theme: MetalTheme) {
        self.theme = theme
        scene.background.contents = UIColor.clear
        scene.lightingEnvironment.contents = TextureStore.image("studio_env.jpg")
        scene.lightingEnvironment.intensity = 1.7
        let cam = SCNCamera()
        cam.fieldOfView = 30
        cam.zNear = 0.05
        cam.zFar = 60
        cam.wantsHDR = false
        cameraNode.camera = cam
        scene.rootNode.addChildNode(cameraNode)

        let light = SCNLight()
        light.type = .directional
        light.intensity = 900
        light.color = UIColor(white: 1, alpha: 1)
        key.light = light
        key.eulerAngles = SCNVector3(-0.9, 0.6, 0)
        scene.rootNode.addChildNode(key)

        let fill = SCNNode()
        let amb = SCNLight()
        amb.type = .ambient
        amb.intensity = 90
        fill.light = amb
        scene.rootNode.addChildNode(fill)

        scene.rootNode.addChildNode(tiltNode)
    }

    func look(from eye: SCNVector3, at target: SCNVector3) {
        cameraNode.position = eye
        cameraNode.look(at: target)
    }

    func applyTheme(_ t: MetalTheme) {
        theme = t
        restyle()
    }

    /// Subclasses refresh materials here.
    func restyle() {}

    /// Device tilt moves the key light and nudges the part, so reflections travel across the metal.
    func tilt(_ x: Float, _ y: Float) {
        tiltNode.eulerAngles = SCNVector3(baseTilt.x + y * 0.07, baseTilt.y + x * 0.09, baseTilt.z)
        key.eulerAngles = SCNVector3(-0.9 + y * 0.55, 0.6 + x * 0.9, 0)
    }
}

/// Smoothed device tilt for all parts on screen.
final class MotionLight {
    static let shared = MotionLight()
    private let mm = CMMotionManager()
    private let parts = NSHashTable<AnyObject>.weakObjects()
    private var x: Float = 0
    private var y: Float = 0

    func add(_ p: DeckPart) {
        parts.add(p)
        p.tilt(x, y)
        start()
    }

    func start() {
        guard mm.isDeviceMotionAvailable, !mm.isDeviceMotionActive, !LaunchArgs.uiTesting else { return }
        mm.deviceMotionUpdateInterval = 1.0 / 40.0
        mm.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let self, let g = m?.gravity else { return }
            let tx = Float(max(-1, min(1, g.x)))
            let ty = Float(max(-1, min(1, g.z + 0.55)))
            self.x += (tx - self.x) * 0.18
            self.y += (ty - self.y) * 0.18
            for case let p as DeckPart in self.parts.allObjects { p.tilt(self.x, self.y) }
        }
    }

    func stop() { mm.stopDeviceMotionUpdates() }
}

struct SceneHost: UIViewRepresentable {
    let part: DeckPart

    func makeUIView(context: Context) -> SCNView {
        let v = SCNView(frame: .zero)
        v.scene = part.scene
        v.pointOfView = part.cameraNode
        v.backgroundColor = .clear
        v.isOpaque = false
        v.antialiasingMode = .multisampling4X
        v.preferredFramesPerSecond = 120
        v.rendersContinuously = false
        v.isUserInteractionEnabled = false
        v.autoenablesDefaultLighting = false
        v.isJitteringEnabled = false
        MotionLight.shared.add(part)
        return v
    }

    func updateUIView(_ uiView: SCNView, context: Context) {}
}

enum Machining {
    static func gearPath(radius: CGFloat, teeth: Int, depth: CGFloat) -> UIBezierPath {
        let p = UIBezierPath()
        let steps = teeth * 4
        for i in 0..<steps {
            let a = CGFloat(i) / CGFloat(steps) * 2 * .pi
            let r = (i % 4 == 1 || i % 4 == 2) ? radius : radius - depth
            let pt = CGPoint(x: cos(a) * r, y: sin(a) * r)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.close()
        return p
    }

    static func circlePath(_ r: CGFloat) -> UIBezierPath {
        let p = UIBezierPath(ovalIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r))
        p.flatness = 0.002
        return p
    }

    /// Knurled cylinder standing on the y axis (centered at y = 0).
    static func knurled(radius: CGFloat, height: CGFloat, teeth: Int, depth: CGFloat, hole: CGFloat = 0, material: SCNMaterial) -> SCNNode {
        let path = gearPath(radius: radius, teeth: teeth, depth: depth)
        if hole > 0 {
            path.append(circlePath(hole).reversing())
            path.usesEvenOddFillRule = true
        }
        let shape = SCNShape(path: path, extrusionDepth: height)
        shape.materials = [material]
        let n = SCNNode(geometry: shape)
        n.eulerAngles.x = -.pi / 2
        let holder = SCNNode()
        holder.addChildNode(n)
        return holder
    }

    /// Rounded (chamfered) puck on the y axis. Top face gets `top`.
    static func puck(radius: CGFloat, height: CGFloat, chamfer: CGFloat, top: SCNMaterial, side: SCNMaterial) -> SCNNode {
        let shape = SCNShape(path: circlePath(radius), extrusionDepth: height)
        shape.chamferRadius = chamfer
        shape.chamferMode = .front
        shape.materials = [top, side, side, side, side]
        let n = SCNNode(geometry: shape)
        n.eulerAngles.x = -.pi / 2
        let holder = SCNNode()
        holder.addChildNode(n)
        return holder
    }

    static func disc(radius: CGFloat, height: CGFloat, material: SCNMaterial) -> SCNNode {
        let c = SCNCylinder(radius: radius, height: height)
        c.radialSegmentCount = 96
        c.materials = [material]
        return SCNNode(geometry: c)
    }

    static func box(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat, material: SCNMaterial, chamfer: CGFloat = 0) -> SCNNode {
        let b = SCNBox(width: w, height: h, length: l, chamferRadius: chamfer)
        b.materials = [material]
        return SCNNode(geometry: b)
    }

    static func animate(_ duration: Double, _ change: () -> Void) {
        SCNTransaction.begin()
        SCNTransaction.animationDuration = duration
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeOut)
        change()
        SCNTransaction.commit()
    }
}
