import SwiftUI

/// Angle (radians, screen space, clockwise positive) of a point around a center.
func screenAngle(_ p: CGPoint, _ c: CGPoint) -> Double {
    atan2(Double(p.y - c.y), Double(p.x - c.x))
}

func wrapAngle(_ d: Double) -> Double {
    var x = d
    while x > .pi { x -= 2 * .pi }
    while x < -.pi { x += 2 * .pi }
    return x
}

/// A rendered part that turns with its rotor (only this small view redraws while it turns).
struct RotorArt: View {
    @ObservedObject var rotor: DetentRotor
    let name: String
    /// Degrees per detent. Positive: clockwise as the index grows.
    let degPerStep: Double

    var body: some View {
        Art.view(name)
            .resizable()
            .interpolation(.high)
            .rotationEffect(.degrees(rotor.position * degPerStep))
            .allowsHitTesting(false)
    }
}

/// Turn a round control with a circular drag (with inertia on release); tap the right half to step up,
/// the left half to step down.
struct RotaryControl: ViewModifier {
    let rotor: DetentRotor
    let degPerStep: Double
    let size: CGFloat
    @State private var last: Double?
    @State private var lastTime = Date.distantPast
    @State private var speed: Double = 0

    func body(content: Content) -> some View {
        content
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 3)
                .onChanged { v in
                    let a = screenAngle(v.location, CGPoint(x: size / 2, y: size / 2))
                    let now = Date()
                    if let la = last {
                        let dp = wrapAngle(a - la) / (degPerStep * .pi / 180)
                        let dt = max(0.004, now.timeIntervalSince(lastTime))
                        speed = dp / dt
                        rotor.drag(by: dp)
                    } else {
                        rotor.beginDrag()
                    }
                    lastTime = now
                    last = a
                }
                .onEnded { _ in
                    last = nil
                    rotor.endDrag(velocity: speed * 0.55)
                    speed = 0
                })
            .simultaneousGesture(SpatialTapGesture().onEnded { v in
                rotor.step(v.location.x >= size / 2 ? 1 : -1)
            })
            .accessibilityAdjustableAction { dir in rotor.step(dir == .increment ? 1 : -1) }
    }
}

extension View {
    func rotary(_ rotor: DetentRotor, degPerStep: Double, size: CGFloat) -> some View {
        modifier(RotaryControl(rotor: rotor, degPerStep: degPerStep, size: size))
    }
}
