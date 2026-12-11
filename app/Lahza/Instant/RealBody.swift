import CoreMotion
import SwiftUI
import UIKit

// Real body (owner, 2026-12-10: "theirs looks real, ours looks drawn / like a kids' app").
// For the Sunny and Night colourways the camera is drawn from photoreal Cycles renders (tools/realbody.py):
// a body plate plus separate parts (window bezel, shutter up / pressed, dial, album button, flip switch, flash,
// strap, drop shadow) so every control still moves. Renders are in body widths W on the 1.95 W portrait body;
// the plate is cut into bands that follow BodyLayout's stretch, so every part lines up with the live controls.

enum RealSkin {
    /// Build 23+: every unedited preset whose renders ship in the app uses the real body (part-by-part edits in
    /// Customize fall back to the drawn body). Sunny / Night since build 22, then the classics, moods, occasions.
    private static let lock = NSLock()
    private static var onCache: [String: Bool] = [:]
    static func on(_ t: CameraTheme) -> Bool {
        guard !LaunchArgs.has("--drawnBody"),
              let p = CameraTheme.presets.first(where: { $0.id == t.id }), p.colors == t.colors, p.shape == t.shape else { return false }
        return ships(t.id)
    }

    /// The renders for this camera are in the bundle (a file check, no decoding).
    static func ships(_ id: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if let c = onCache[id] { return c }
        let ok = Art.url("rb_\(id)_plate.webp") != nil
        onCache[id] = ok
        return ok
    }

    /// Height of the rendered flash housing (its lift above the body + the collar), in body widths.
    static func flashH(_ t: CameraTheme) -> CGFloat { 0.14 * t.shape.flashLift + 0.065 }
    /// Room the rendered toppers take above the flash / body (the top pass spans this much above the body).
    static func topAbove(_ t: CameraTheme) -> CGFloat { 0.14 * t.shape.flashLift + 0.13 }

    /// A small rendered picture of the whole camera (picker cards, Customize, Settings hero).
    static func thumb(_ t: CameraTheme) -> UIImage? {
        guard on(t) else { return nil }
        return Art.image("rb_\(t.id)_thumb.webp")
    }

    static func image(_ t: CameraTheme, _ part: String) -> UIImage? { Art.image("rb_\(t.id)_\(part).webp") }

    /// Ink for printed labels on the body (engraved look).
    static func ink(_ t: CameraTheme) -> Color {
        t.rgb(.body).muted.luma < 0.45 ? Color(white: 0.86) : Color(red: 0.16, green: 0.14, blue: 0.11)
    }

    /// Plate bands (in mockup body widths) and how much of the stretch each gap takes (BodyLayout.ky).
    static let plateTop: CGFloat = -0.02
    static let plateBottom: CGFloat = 1.97

    /// The plate bands RealPlate draws, and the 2-px filler rows over each stretch gap.
    static let bandSpans: [(CGFloat, CGFloat)] = [(plateTop, 0.10), (0.10, 1.25), (1.25, 1.66), (1.66, plateBottom)]
    static let gapRows: [CGFloat] = [0.10, 1.25, 1.66]
    static var slices: [(CGFloat, CGFloat)] { bandSpans + gapRows.map { ($0 - 0.004, $0) } }

    /// Every rendered part a real body draws (the plate is drawn only as bands).
    static let parts = ["bezel", "shadow", "top", "strap", "dial", "shutter_up", "shutter_down", "album", "flash",
                        "fliptrack", "flipknob", "thumb"]

    /// A mockup y (body widths) on screen, consistent with how the plate bands are placed.
    static func y(_ k: CGFloat, _ lay: BodyLayout) -> CGFloat {
        let W = lay.body.width, e = lay.stretch
        if k <= 0.10 { return lay.body.minY + k * W }
        if k <= 1.25 { return lay.body.minY + k * W + 0.35 * e }
        if k <= 1.66 { return lay.body.minY + k * W + 0.60 * e }
        return lay.body.minY + k * W + e
    }

    private static func sliceKey(_ id: String, _ k0: CGFloat, _ k1: CGFloat) -> String { "slice_\(id)_\(k0)_\(k1)" }

    /// A horizontal band of the plate image between two mockup ys.
    static func band(_ t: CameraTheme, _ k0: CGFloat, _ k1: CGFloat) -> UIImage? {
        let key = sliceKey(t.id, k0, k1)
        if let i = Art.cached(key) { return i }
        // not prepared yet (first screen of a launch): cut it now from the plate
        guard let img = image(t, "plate"), let out = cut(img, k0, k1) else { return nil }
        Art.store(out, key)
        return out
    }

    private static func cut(_ img: UIImage, _ k0: CGFloat, _ k1: CGFloat) -> UIImage? {
        guard let cg = img.cgImage else { return nil }
        let ppw = CGFloat(cg.height) / (plateBottom - plateTop)
        let y0 = max(0, ((k0 - plateTop) * ppw).rounded(.down))
        let y1 = min(CGFloat(cg.height), ((k1 - plateTop) * ppw).rounded(.up))
        guard y1 > y0, let c = cg.cropping(to: CGRect(x: 0, y: y0, width: CGFloat(cg.width), height: y1 - y0)) else { return nil }
        let out = UIImage(cgImage: c, scale: img.scale, orientation: .up)
        // its own display-ready bitmap, so drawing a band never touches the plate again
        return out.preparingForDisplay() ?? out
    }

    // MARK: build 37: decode ahead, off the main thread

    private static let queue: OperationQueue = {
        let q = OperationQueue()
        q.name = "lahza.realbody.prepare"
        q.maxConcurrentOperationCount = 2
        q.qualityOfService = .userInitiated
        return q
    }()
    /// Main thread only.
    private static var pending: [String: (op: Operation, done: [() -> Void])] = [:]

    /// Everything this camera's real body draws is decoded and cached (main thread).
    static func isReady(_ t: CameraTheme) -> Bool {
        guard on(t) else { return true }
        let id = t.id
        for s in slices where Art.cached(sliceKey(id, s.0, s.1)) == nil { return false }
        for p in parts {
            let n = "rb_\(id)_\(p).webp"
            if Art.cached(n) == nil, Art.url(n) != nil { return false }
        }
        return true
    }

    /// Decode a camera's body in the background; `done` runs on the main thread once it can be drawn at once.
    static func prepare(_ t: CameraTheme, urgent: Bool = false, done: (() -> Void)? = nil) {
        dispatchPrecondition(condition: .onQueue(.main))
        _ = Art.rbFactor // read UIScreen on the main thread
        if isReady(t) { done?(); return }
        let id = t.id
        if var p = pending[id], !p.op.isCancelled {
            if let done { p.done.append(done) }
            if urgent { p.op.queuePriority = .veryHigh }
            pending[id] = p
            return
        }
        let op = BlockOperation()
        op.addExecutionBlock { [weak op] in
            if op?.isCancelled == true { return }
            if let plate = Art.decode("rb_\(id)_plate.webp") {
                for s in RealSkin.slices {
                    let key = RealSkin.sliceKey(id, s.0, s.1)
                    if Art.cached(key) == nil, let b = RealSkin.cut(plate, s.0, s.1) { Art.store(b, key) }
                }
            }
            for p in RealSkin.parts {
                if op?.isCancelled == true { return }
                let n = "rb_\(id)_\(p).webp"
                if Art.cached(n) == nil, let i = Art.decode(n) { Art.store(i, n) }
            }
        }
        // strong: Foundation clears completionBlock once it starts, so this is no retain cycle
        op.completionBlock = {
            DispatchQueue.main.async {
                guard let p = RealSkin.pending[id], p.op === op else { return }
                RealSkin.pending[id] = nil
                p.done.forEach { $0() }
            }
        }
        op.queuePriority = urgent ? .veryHigh : .normal
        pending[id] = (op, done.map { [$0] } ?? [])
        queue.addOperation(op)
    }

    /// The selected camera first, then its neighbours (±2), so the next swipe or tap shows at once.
    /// Queued work for cameras far from the selection is dropped.
    static func prefetch(around id: String) {
        dispatchPrecondition(condition: .onQueue(.main))
        let list = CameraTheme.presets
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        let order = [0, 1, -1, 2, -2].map { i + $0 }.filter { list.indices.contains($0) }
        let keep = Set(order.map { list[$0].id })
        for (k, p) in pending where !keep.contains(k) && p.done.isEmpty && !p.op.isExecuting {
            p.op.cancel()
        }
        for (n, j) in order.enumerated() {
            prepare(list[j], urgent: n == 0)
        }
    }

    /// The small rendered cameras on the picker cards, decoded in the background.
    static func prefetchThumbs() {
        _ = Art.rbFactor
        let ids = CameraTheme.presets.map(\.id)
        DispatchQueue.global(qos: .utility).async {
            for id in ids {
                let n = "rb_\(id)_thumb.webp"
                if Art.cached(n) == nil, let i = Art.decode(n) { Art.store(i, n) }
            }
        }
    }
}

/// Device tilt for moving reflections (low-passed, 20 Hz, only while a real-body view is on screen).
final class RealMotion: ObservableObject {
    static let shared = RealMotion()
    @Published private(set) var tilt: CGSize = .zero
    private let mm = CMMotionManager()
    private var users = 0

    func start() {
        users += 1
        if users == 1 { run() }
    }

    /// Starts the motion updates if anyone is watching, nothing holds them and they are not already running.
    private func run() {
        guard users > 0, !suspended, !mm.isDeviceMotionActive, mm.isDeviceMotionAvailable,
              !ProcessInfo.processInfo.arguments.contains("-UITests") else { return }
        mm.deviceMotionUpdateInterval = 1.0 / 15
        mm.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let self, let m else { return }
            let x = CGFloat(max(-1, min(1, m.gravity.x / 0.5)))
            let y = CGFloat(max(-1, min(1, (m.gravity.z + 0.55) / 0.5)))
            // heat: every tilt publish recomposites the whole body over the live picture. Small moves and
            // anything while the phone is hot are left out.
            let th = ProcessInfo.processInfo.thermalState
            if th == .serious || th == .critical { return }
            let n = CGSize(width: self.tilt.width * 0.75 + x * 0.25, height: self.tilt.height * 0.75 + y * 0.25)
            if abs(n.width - self.tilt.width) + abs(n.height - self.tilt.height) > 0.015 { self.tilt = n }
        }
    }

    func stop() {
        users = max(0, users - 1)
        if users == 0 { mm.stopDeviceMotionUpdates() }
    }

    /// Build 55 (idle power): no motion updates while the camera rests or in Low Power Mode.
    private var suspended = false
    func setSuspended(_ s: Bool) {
        guard s != suspended else { return }
        suspended = s
        if s {
            if mm.isDeviceMotionActive { mm.stopDeviceMotionUpdates() }
        } else {
            // (audit M2: this used to go through start(), which never restarted with two or more users)
            run()
        }
    }
}

/// The plate (body, frame, nameplate, screws, slot, seats) in bands, plus the drop shadow under it.
struct RealPlate: View {
    let t: CameraTheme
    let lay: BodyLayout

    var body: some View {
        let W = lay.body.width, e = lay.stretch
        let x0 = lay.body.minX - 0.02 * W, pw = 1.04 * W
        // bands: [k0, k1] drawn at RealSkin.y, then a 2-px filler row stretched over each stretch gap
        let bands: [(CGFloat, CGFloat, CGFloat)] = [(RealSkin.bandSpans[0].0, RealSkin.bandSpans[0].1, 0), (RealSkin.bandSpans[1].0, RealSkin.bandSpans[1].1, 0.35 * e),
                                                     (RealSkin.bandSpans[2].0, RealSkin.bandSpans[2].1, 0.60 * e), (RealSkin.bandSpans[3].0, RealSkin.bandSpans[3].1, e)]
        let gaps: [(CGFloat, CGFloat)] = [(0.10, 0.35 * e), (1.25, 0.25 * e), (1.66, 0.40 * e)]
        ZStack(alignment: .topLeading) {
            if let sh = RealSkin.image(t, "shadow") {
                Image(uiImage: sh).resizable()
                    .frame(width: 1.6 * W, height: 2.65 * W + e)
                    .offset(x: lay.body.minX - 0.3 * W, y: lay.body.minY - 0.3 * W)
            }
            ForEach(Array(gaps.enumerated()), id: \.offset) { _, g in
                if g.1 > 0.5, let row = RealSkin.band(t, g.0 - 0.004, g.0) {
                    Image(uiImage: row).resizable()
                        .frame(width: pw, height: g.1 + 2)
                        .offset(x: x0, y: RealSkin.y(g.0 - 0.0001, lay) - 1)
                }
            }
            ForEach(Array(bands.enumerated()), id: \.offset) { _, b in
                if let img = RealSkin.band(t, b.0, b.1) {
                    let top = lay.body.minY + b.0 * W + b.2
                    Image(uiImage: img).resizable()
                        .frame(width: pw, height: (b.1 - b.0) * W + 0.6)
                        .offset(x: x0, y: top)
                }
            }
        }
        .frame(width: lay.size.width, height: lay.size.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A broad soft light that slides across the body as the phone tilts (satin paint / leather sheen).
struct RealSheen: View {
    let lay: BodyLayout
    @ObservedObject private var motion = RealMotion.shared

    var body: some View {
        let b = lay.body, W = b.width
        let tx = motion.tilt.width, ty = motion.tilt.height
        RoundedRectangle(cornerRadius: lay.corner, style: .continuous)
            .fill(RadialGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.0)],
                                 center: UnitPoint(x: 0.3 - 0.35 * tx, y: 0.22 - 0.18 * ty), startRadius: 0, endRadius: W * 0.95))
            .blendMode(.softLight)
            .overlay(
                // a thin highlight running along the frame's top edge, brightest where the light is
                RoundedRectangle(cornerRadius: lay.corner, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.28), Color.white.opacity(0)],
                                                 startPoint: UnitPoint(x: 0.3 - 0.4 * tx, y: 0), endPoint: UnitPoint(x: 0.7 - 0.4 * tx, y: 0.25)),
                                  lineWidth: 0.008 * W)
                    .blendMode(.screen)
            )
            .frame(width: b.width, height: b.height)
            .position(x: b.midX, y: b.midY)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear { RealMotion.shared.start() }
            .onDisappear { RealMotion.shared.stop() }
    }
}

/// Reflections on the viewfinder glass that move with the phone (a sky band and a soft corner bloom).
struct RealGlass: View {
    @ObservedObject private var motion = RealMotion.shared
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let tx = motion.tilt.width, ty = motion.tilt.height
            ZStack {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: Color.white.opacity(0.10), location: 0.42),
                    .init(color: Color.white.opacity(0.03), location: 0.5),
                    .init(color: .clear, location: 0.62),
                ], startPoint: UnitPoint(x: -0.2 - 0.5 * tx, y: -0.1 - 0.3 * ty), endPoint: UnitPoint(x: 1.0 - 0.5 * tx, y: 0.9 - 0.3 * ty))
                RadialGradient(colors: [Color.white.opacity(0.12), .clear], center: UnitPoint(x: 0.15 - 0.3 * tx, y: 0.08 - 0.2 * ty),
                               startRadius: 0, endRadius: w * 0.45)
                // inner shade where the glass meets the bezel (depth)
                RoundedRectangle(cornerRadius: w * 0.04, style: .continuous)
                    .stroke(Color.black.opacity(0.55), lineWidth: 6).blur(radius: 4)
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .allowsHitTesting(false)
    }
}

/// A rendered part placed by its centre (render squares are centred on the part).
struct RealPart: View {
    let t: CameraTheme
    let name: String
    let size: CGSize
    var body: some View {
        if let i = RealSkin.image(t, name) {
            Image(uiImage: i).resizable().interpolation(.high).frame(width: size.width, height: size.height)
        }
    }
}

/// The PRO pull tab on a real body: a small black rubber tab with a fine label.
struct RealTab: View {
    let t: CameraTheme
    let open: Bool
    let u: CGFloat
    var body: some View {
        GeometryReader { g in
            let h = g.size.height
            ZStack {
                RoundedRectangle(cornerRadius: h * 0.28, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.17), Color(white: 0.07)], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: h * 0.28, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.22), Color.black.opacity(0.4)], startPoint: .top, endPoint: .bottom), lineWidth: 0.8))
                    .shadow(color: .black.opacity(0.45), radius: 1.5 * u, y: 1.5 * u)
                HStack(spacing: 4 * u) {
                    Image(systemName: open ? "chevron.down" : "chevron.up").font(.system(size: h * 0.28, weight: .semibold))
                    Text(verbatim: "PRO").font(.system(size: h * 0.32, weight: .semibold)).tracking(h * 0.08)
                }
                .foregroundStyle(Color.white.opacity(0.78))
            }
        }
    }
}

/// Mechanical counter digits for a real body (white numerals on black wheels).
struct RealCounter: View {
    let value: Int
    let w: CGFloat
    let h: CGFloat
    var body: some View {
        let digits = String(format: "%03d", min(999, value))
        HStack(spacing: h * 0.07) {
            ForEach(Array(digits.enumerated()), id: \.offset) { _, ch in
                Text(verbatim: String(ch))
                    .font(.system(size: h * 0.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color(white: 0.92))
                    .frame(width: h * 0.42, height: h * 0.66)
                    .background(LinearGradient(colors: [Color(white: 0.02), Color(white: 0.14), Color(white: 0.02)], startPoint: .top, endPoint: .bottom))
                    .clipShape(RoundedRectangle(cornerRadius: 1.2))
            }
        }
        .frame(width: w, height: h)
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Self-timer mini button on a real body: a small black rubber key with a fine label.
struct RealTimerKey: View {
    let seconds: Int
    let d: CGFloat
    var body: some View {
        HStack(spacing: d * 0.08) {
            Image(systemName: "timer").font(.system(size: d * 0.36, weight: .medium))
            Text(verbatim: seconds == 0 ? "OFF" : "\(seconds)s").font(.system(size: d * 0.3, weight: .semibold)).tracking(d * 0.02)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .foregroundStyle(Color.white.opacity(0.8))
        .padding(.horizontal, d * 0.2)
        .frame(width: d * 2.1, height: d * 0.82)
        .background(RoundedRectangle(cornerRadius: d * 0.2, style: .continuous)
            .fill(LinearGradient(colors: [Color(white: 0.2), Color(white: 0.08)], startPoint: .top, endPoint: .bottom))
            .shadow(color: .black.opacity(0.5), radius: d * 0.05, y: d * 0.05))
        .overlay(RoundedRectangle(cornerRadius: d * 0.2, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.7))
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// A tiny specular glint on the machined shutter cap that follows the phone's tilt.
struct RealGlint: View {
    let d: CGFloat
    @ObservedObject private var motion = RealMotion.shared
    var body: some View {
        Ellipse().fill(RadialGradient(colors: [Color.white.opacity(0.55), Color.white.opacity(0)], center: .center, startRadius: 0, endRadius: d * 0.16))
            .frame(width: d * 0.34, height: d * 0.2)
            .rotationEffect(.degrees(-30))
            .offset(x: -d * 0.16 - d * 0.14 * motion.tilt.width, y: -d * 0.2 - d * 0.1 * motion.tilt.height)
            .blendMode(.screen)
            .allowsHitTesting(false)
    }
}

/// Look marks engraved on the real dial's top, turning with the detent rotor.
struct RealDialMarks: View {
    @ObservedObject var rotor: DetentRotor
    let count: Int
    let d: CGFloat
    let marks: [String]
    let ink: Color
    var body: some View {
        DialIconRing(rotor: rotor, count: count, d: d, marks: marks, ink: ink, radius: 0.29, tickRadius: 0.405)
    }
}

/// Build 27 (owner: the icon ring read as scribble): one icon per look, evenly spaced (one detent each), a tick
/// mark under each. Only the look under the pointer and its neighbour each side are shown, sized up; the
/// selected one is full strength and larger, the others fade with distance, so nothing ever overlaps.
struct DialIconRing: View {
    @ObservedObject var rotor: DetentRotor
    let count: Int
    let d: CGFloat
    let marks: [String]
    let ink: Color
    var radius: CGFloat = 0.28
    var tickRadius: CGFloat = 0.40
    var body: some View {
        let n = max(1, count)
        let step = 360.0 / Double(max(n, 8))
        let slots = max(n, 8)
        ZStack {
            ForEach(0..<n, id: \.self) { k in
                let dist = Self.distance(Double(k), rotor.position, slots)
                // tick for every look
                Capsule().fill(ink.opacity(dist < 0.5 ? 0.85 : 0.35))
                    .frame(width: max(1, d * (dist < 0.5 ? 0.016 : 0.010)), height: d * (dist < 0.5 ? 0.06 : 0.035))
                    .offset(y: -d * tickRadius)
                    .rotationEffect(.degrees(-Double(k) * step))
                if dist < 1.5 {
                    Image(systemName: marks.indices.contains(k) ? marks[k] : "circle")
                        .font(.system(size: d * (dist < 0.5 ? 0.125 : 0.095), weight: .semibold))
                        .foregroundStyle(ink.opacity(dist < 0.5 ? 0.95 : (dist < 1.5 ? 0.5 : 0.22)))
                        .shadow(color: Color.white.opacity(0.3), radius: 0, y: 0.6)
                        .frame(width: d * 0.15, height: d * 0.15)
                        .offset(y: -d * radius)
                        .rotationEffect(.degrees(-Double(k) * step))
                }
            }
        }
        .frame(width: d, height: d)
        .rotationEffect(.degrees(rotor.position * step))
        .animation(.easeOut(duration: 0.15), value: Int(rotor.position.rounded()))
        .allowsHitTesting(false)
    }

    /// Detents between look k and the dial position, around the ring.
    static func distance(_ k: Double, _ pos: Double, _ slots: Int) -> Double {
        let s = Double(slots)
        var x = (k - pos).truncatingRemainder(dividingBy: s)
        if x < 0 { x += s }
        return min(x, s - x)
    }
}

/// Leather wrist strap from a steel ring on the left side (rendered with its own shadow).
struct RealStrap: View {
    let t: CameraTheme
    let lay: BodyLayout
    var body: some View {
        let W = lay.body.width
        ZStack(alignment: .topLeading) {
            if let i = RealSkin.image(t, "strap") {
                Image(uiImage: i).resizable()
                    .frame(width: 0.13 * W, height: 1.334 * W)
                    .offset(x: lay.body.minX - 0.10 * W, y: lay.lug.y - 0.05 * W)
            }
        }
        .frame(width: lay.size.width, height: lay.size.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Modelled mood / occasion decorations that stand above or hang onto the body (rendered "top" pass).
struct RealTop: View {
    let t: CameraTheme
    let lay: BodyLayout
    var body: some View {
        let W = lay.body.width, above = RealSkin.topAbove(t)
        ZStack(alignment: .topLeading) {
            if let i = RealSkin.image(t, "top") {
                Image(uiImage: i).resizable()
                    .frame(width: 1.24 * W, height: (above + 0.25) * W)
                    .offset(x: lay.body.minX - 0.12 * W, y: lay.body.minY - above * W)
            }
        }
        .frame(width: lay.size.width, height: lay.size.height, alignment: .topLeading)
        .allowsHitTesting(false)
        // the mood stays visible to UI tests exactly as with the drawn decorations
        .accessibilityElement()
        .accessibilityIdentifier("camera.mood")
        .accessibilityLabel("mood")
        .accessibilityValue(t.mood?.rawValue ?? "")
    }
}
