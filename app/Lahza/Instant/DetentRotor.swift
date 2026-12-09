import QuartzCore
import SwiftUI

/// Physical model of a detented rotary control: drag, flick with inertia, spring into the nearest detent,
/// one click per detent crossed, hard end stops (or free wrap).
final class DetentRotor: NSObject, ObservableObject {
    @Published private(set) var position: Double
    var count: Int
    let wraps: Bool
    /// Called once per detent crossed, with the new index and a 0...1 speed-based intensity.
    var onStep: ((Int, Float) -> Void)?
    /// Called when motion settles on a detent.
    var onSettle: ((Int) -> Void)?
    var onLimit: (() -> Void)?
    var onPosition: ((Double) -> Void)?

    private var link: CADisplayLink?
    private var velocity: Double = 0
    private var target: Double?
    private var lastTime: CFTimeInterval = 0
    private var lastStepTime: CFTimeInterval = 0
    private var hitLimit = false
    private var dragging = false
    /// True while the rotor follows a value set by the camera (no clicks, no callbacks).
    private var quiet = false

    init(count: Int, index: Int = 0, wraps: Bool = false) {
        self.count = max(1, count)
        self.wraps = wraps
        position = Double(index)
        super.init()
    }

    var index: Int {
        let r = Int(position.rounded())
        if wraps { return ((r % count) + count) % count }
        return max(0, min(count - 1, r))
    }

    func setCount(_ c: Int, index i: Int) {
        count = max(1, c)
        stop()
        set(Double(i), notify: false)
    }

    func setIndex(_ i: Int, animated: Bool) {
        quiet = false
        guard i != index || abs(position - position.rounded()) > 0.001 else { return }
        if animated {
            var t = Double(i)
            if wraps {
                // nearest equivalent turn
                let base = (position / Double(count)).rounded(.down) * Double(count)
                t = base + Double(i)
                if t - position > Double(count) / 2 { t -= Double(count) }
                if position - t > Double(count) / 2 { t += Double(count) }
            }
            target = t
            velocity = 0
            startLink()
        } else {
            stop()
            set(Double(i), notify: false)
        }
    }

    /// Turn to an index the camera chose (e.g. the metered shutter speed) silently, without onStep.
    func follow(_ i: Int) {
        guard !dragging, link == nil || quiet else { return }
        guard i != index || abs(position - position.rounded()) > 0.001 else { return }
        quiet = true
        target = Double(max(0, min(count - 1, i)))
        velocity = 0
        startLink()
    }

    var isActive: Bool { dragging || (link != nil && !quiet) }

    func step(_ delta: Int) {
        quiet = false
        let cur = (target ?? position).rounded()
        var t = cur + Double(delta)
        if !wraps {
            if t < 0 || t > Double(count - 1) { onLimit?(); t = max(0, min(Double(count - 1), t)) }
        }
        target = t
        velocity = 0
        startLink()
    }

    func beginDrag() {
        quiet = false
        dragging = true
        hitLimit = false
        target = nil
        velocity = 0
        stopLink()
    }

    func drag(by delta: Double) {
        var p = position + delta
        if !wraps {
            let lo = -0.32, hi = Double(count - 1) + 0.32
            if p < lo { p = lo; limitOnce() }
            if p > hi { p = hi; limitOnce() }
        }
        set(p, notify: true)
    }

    func endDrag(velocity v: Double) {
        dragging = false
        velocity = max(-40, min(40, v))
        target = nil
        if abs(velocity) < 1.5 { target = clampedTarget(position.rounded()) }
        startLink()
    }

    private func limitOnce() {
        guard !hitLimit else { return }
        hitLimit = true
        onLimit?()
    }

    private func clampedTarget(_ t: Double) -> Double {
        wraps ? t : max(0, min(Double(count - 1), t))
    }

    private func set(_ p: Double, notify: Bool) {
        let old = Int(position.rounded())
        position = p
        onPosition?(p)
        let new = Int(p.rounded())
        guard notify, !quiet, new != old else { return }
        let inRange = wraps || (new >= 0 && new <= count - 1)
        if inRange {
            let now = CACurrentMediaTime()
            let dt = now - lastStepTime
            lastStepTime = now
            let intensity = Float(max(0.45, min(1.0, dt * 9)))
            onStep?(index, intensity)
        }
    }

    // MARK: animation

    private func startLink() {
        guard link == nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
        lastTime = CACurrentMediaTime()
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
    }

    func stop() {
        stopLink()
        target = nil
        velocity = 0
    }

    @objc private func tick(_ l: CADisplayLink) {
        let now = CACurrentMediaTime()
        let dt = min(1.0 / 30.0, max(1.0 / 240.0, now - lastTime))
        lastTime = now
        if target == nil {
            // inertia
            velocity *= pow(0.004, dt)
            var p = position + velocity * dt
            if !wraps {
                if p < 0 { p = 0; velocity = 0; limitOnce() }
                if p > Double(count - 1) { p = Double(count - 1); velocity = 0; limitOnce() }
            }
            set(p, notify: true)
            if abs(velocity) < 1.6 { target = clampedTarget(position.rounded()) }
            return
        }
        guard let t = target else { return }
        let diff = t - position
        if abs(diff) < 0.0015 {
            set(t, notify: true)
            stopLink()
            target = nil
            hitLimit = false
            if quiet { quiet = false; return }
            onSettle?(index)
            return
        }
        let k = min(1, dt * 20)
        set(position + diff * k, notify: true)
    }
}
