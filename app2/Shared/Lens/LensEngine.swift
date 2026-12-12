import CoreImage
import CoreImage.CIFilterBuiltins
import QuartzCore
import UIKit
import Vision

// R3: Lahza's own face lenses (SPEC §7). Every lens runs on the normal camera frames (the same full-field 4:3
// format at zoom 1, so zero zoom holds on both cameras) with Vision face landmarks. Art is drawn in code here,
// original to Lahza. The same render goes into the preview, the photo and the video, so what you see is what you get.

enum LensID: String, CaseIterable, Identifiable {
    case none, googly, bobble, squish, chatterbox, softGlow, freckleKiss, goldenHour, paperFold, neonWire, porcelain,
         liquidChrome, crownHalo, specsShop, hatRack, heartRain, snowGlobe
    var id: String { rawValue }

    static var lenses: [LensID] { allCases.filter { $0 != .none } }

    var name: String {
        switch self {
        case .none: return "None"
        case .googly: return "Googly"
        case .bobble: return "Bobble"
        case .squish: return "Squish"
        case .chatterbox: return "Chatterbox"
        case .softGlow: return "Soft Glow"
        case .freckleKiss: return "Freckle Kiss"
        case .goldenHour: return "Golden Hour"
        case .paperFold: return "Paper Fold"
        case .neonWire: return "Neon Wire"
        case .porcelain: return "Porcelain"
        case .liquidChrome: return "Liquid Chrome"
        case .crownHalo: return "Crown & Halo"
        case .specsShop: return "Specs Shop"
        case .hatRack: return "Hat Rack"
        case .heartRain: return "Heart Rain"
        case .snowGlobe: return "Snow Globe"
        }
    }

    var category: LensCategory {
        switch self {
        case .none: return .fun
        case .googly, .bobble, .squish, .chatterbox: return .fun
        case .softGlow, .freckleKiss, .goldenHour: return .glow
        case .paperFold, .neonWire, .porcelain, .liquidChrome: return .characters
        case .crownHalo, .specsShop, .hatRack: return .accessories
        case .heartRain, .snowGlobe: return .weather
        }
    }

    /// The hint shown under the lens name (how to play with it).
    var hint: String {
        switch self {
        case .googly: return "Blink to spin"
        case .squish, .chatterbox: return "Open your mouth"
        case .specsShop: return "Open your mouth for new frames"
        case .heartRain: return "Blink for hearts"
        case .bobble: return "Move your head"
        default: return ""
        }
    }
}

enum LensCategory: String, CaseIterable, Identifiable {
    case fun = "Fun", glow = "Glow", characters = "Characters", accessories = "Accessories", weather = "Weather"
    var id: String { rawValue }
}

/// Colours a lens borrows from the current camera world (SPEC §7.3 "theme styling").
struct LensStyle: Equatable {
    var worldID = "coral"
    var accent = UIColor(red: 0.55, green: 0.72, blue: 0.9, alpha: 1)
    var trim = UIColor(red: 0.85, green: 0.75, blue: 0.5, alpha: 1)
    var glow = UIColor(red: 1, green: 0.85, blue: 0.66, alpha: 1)
    var cream = UIColor(red: 0.97, green: 0.93, blue: 0.86, alpha: 1)
}

/// One tracked face, in normalised image coordinates (0…1, origin bottom-left like Core Image and Vision).
struct LensFace {
    var box: CGRect
    var contour: [CGPoint] = []
    var leftEye: [CGPoint] = []
    var rightEye: [CGPoint] = []
    var leftBrow: [CGPoint] = []
    var rightBrow: [CGPoint] = []
    var nose: [CGPoint] = []
    var outerLips: [CGPoint] = []
    var innerLips: [CGPoint] = []

    var leftEyeCenter: CGPoint { LensFace.mean(leftEye, fallback: CGPoint(x: box.minX + box.width * 0.3, y: box.minY + box.height * 0.62)) }
    var rightEyeCenter: CGPoint { LensFace.mean(rightEye, fallback: CGPoint(x: box.minX + box.width * 0.7, y: box.minY + box.height * 0.62)) }
    var mouthCenter: CGPoint { LensFace.mean(outerLips, fallback: CGPoint(x: box.midX, y: box.minY + box.height * 0.25)) }
    var noseTip: CGPoint { nose.min(by: { $0.y < $1.y }) ?? CGPoint(x: box.midX, y: box.minY + box.height * 0.45) }
    var center: CGPoint { CGPoint(x: box.midX, y: box.midY) }
    /// Head roll from the eye line (radians, image space).
    var roll: CGFloat { atan2(rightEyeCenter.y - leftEyeCenter.y, rightEyeCenter.x - leftEyeCenter.x) }
    var eyeDistance: CGFloat { hypot(rightEyeCenter.x - leftEyeCenter.x, rightEyeCenter.y - leftEyeCenter.y) }

    /// 0 = closed, ~0.3 = open (height / width of the eye outline).
    static func openness(_ eye: [CGPoint]) -> CGFloat {
        guard eye.count >= 4 else { return 0.3 }
        let xs = eye.map(\.x), ys = eye.map(\.y)
        let w = (xs.max()! - xs.min()!), h = (ys.max()! - ys.min()!)
        return w > 0 ? h / w : 0.3
    }
    var eyesOpen: CGFloat { (LensFace.openness(leftEye) + LensFace.openness(rightEye)) / 2 }
    /// 0 = closed, ~0.6+ = wide open (inner lip gap over mouth width).
    var mouthOpen: CGFloat {
        guard innerLips.count >= 4, outerLips.count >= 4 else { return 0 }
        let ys = innerLips.map(\.y), xs = outerLips.map(\.x)
        let w = xs.max()! - xs.min()!
        return w > 0 ? min(1, max(0, (ys.max()! - ys.min()!) / w * 1.6)) : 0
    }

    static func mean(_ p: [CGPoint], fallback: CGPoint) -> CGPoint {
        guard !p.isEmpty else { return fallback }
        let s = p.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
        return CGPoint(x: s.x / CGFloat(p.count), y: s.y / CGFloat(p.count))
    }

    /// Smooths every point toward a new detection (adaptive: fast moves follow quickly, small jitter is held).
    mutating func blend(toward n: LensFace, dt: Double) {
        let speed = hypot(n.box.midX - box.midX, n.box.midY - box.midY) / max(0.001, CGFloat(dt))
        let a = min(1, max(0.25, 0.25 + speed * 0.6))
        func mix(_ a0: [CGPoint], _ b0: [CGPoint]) -> [CGPoint] {
            guard a0.count == b0.count else { return b0 }
            return zip(a0, b0).map { CGPoint(x: $0.x + ($1.x - $0.x) * a, y: $0.y + ($1.y - $0.y) * a) }
        }
        box = CGRect(x: box.minX + (n.box.minX - box.minX) * a, y: box.minY + (n.box.minY - box.minY) * a,
                     width: box.width + (n.box.width - box.width) * a, height: box.height + (n.box.height - box.height) * a)
        contour = mix(contour, n.contour); leftEye = mix(leftEye, n.leftEye); rightEye = mix(rightEye, n.rightEye)
        leftBrow = mix(leftBrow, n.leftBrow); rightBrow = mix(rightBrow, n.rightBrow); nose = mix(nose, n.nose)
        outerLips = mix(outerLips, n.outerLips); innerLips = mix(innerLips, n.innerLips)
    }
}

/// Detection + lens rendering. Thread-safe: the camera data queue feeds frames and renders; the main thread
/// picks the lens and the style.
final class LensEngine {
    static let shared = LensEngine()

    private let lock = NSLock()
    private var _lens: LensID = .none
    private var _style = LensStyle()
    private var faces: [LensFace] = []
    private var lastDetect: CFTimeInterval = 0
    private var lastDetectDone: CFTimeInterval = 0
    private var busy = false
    private let detectQueue = DispatchQueue(label: "lahza.lens.detect", qos: .userInitiated)
    private let context = CIContext(options: [.cacheIntermediates: false, .name: "lahza.lens"])
    private var sim = LensSim()
    private var overlay: CIImage?
    private var overlayAt: CFTimeInterval = 0
    /// Timing (ms) of the last detection and render, for the QA probe.
    private(set) var detectMs: Double = 0
    private(set) var renderMs: Double = 0
    /// Thermal: .serious halves detection and particles; .critical switches lenses off (the UI shows a toast).
    var onCritical: (() -> Void)?

    var lens: LensID {
        get { lock.lock(); defer { lock.unlock() }; return _lens }
        set { lock.lock(); _lens = newValue; if newValue == .none { faces = [] }; overlay = nil; sim = LensSim(); lock.unlock() }
    }
    var style: LensStyle {
        get { lock.lock(); defer { lock.unlock() }; return _style }
        set { lock.lock(); _style = newValue; overlay = nil; lock.unlock() }
    }
    var active: Bool { lens != .none }
    var faceCount: Int { lock.lock(); defer { lock.unlock() }; return faces.count }

    private var thermal: ProcessInfo.ThermalState { ProcessInfo.processInfo.thermalState }

    // MARK: detection (30 Hz, 15 Hz when hot), on its own queue so the frame path never waits

    func feed(_ image: CIImage) {
        guard active else { return }
        if thermal == .critical {
            lens = .none
            DispatchQueue.main.async { self.onCritical?() }
            return
        }
        let now = CACurrentMediaTime()
        let interval = thermal == .serious ? 1.0 / 15 : 1.0 / 30
        lock.lock()
        let go = !busy && now - lastDetect >= interval
        if go { busy = true; lastDetect = now }
        lock.unlock()
        guard go else { return }
        let small = Self.downscale(image, to: 480)
        detectQueue.async { [weak self] in
            guard let self else { return }
            let t0 = CACurrentMediaTime()
            let found = Self.detect(small)
            let t1 = CACurrentMediaTime()
            self.lock.lock()
            let dt = t1 - self.lastDetectDone
            self.lastDetectDone = t1
            self.faces = Self.track(old: self.faces, new: found, dt: dt)
            self.detectMs = (t1 - t0) * 1000
            self.busy = false
            self.lock.unlock()
        }
    }

    static func downscale(_ image: CIImage, to long: CGFloat) -> CIImage {
        let l = max(image.extent.width, image.extent.height)
        guard l > long, l.isFinite else { return image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY)) }
        let k = long / l
        let s = image.transformed(by: CGAffineTransform(scaleX: k, y: k))
        return s.transformed(by: CGAffineTransform(translationX: -s.extent.minX, y: -s.extent.minY))
    }

    /// Vision face landmarks (revision 3), up to two faces, largest first, in normalised image coordinates.
    static func detect(_ image: CIImage) -> [LensFace] {
        let req = VNDetectFaceLandmarksRequest()
        if VNDetectFaceLandmarksRequest.supportedRevisions.contains(VNDetectFaceLandmarksRequestRevision3) {
            req.revision = VNDetectFaceLandmarksRequestRevision3
        }
        let h = VNImageRequestHandler(ciImage: image, options: [:])
        guard (try? h.perform([req])) != nil, let obs = req.results else { return [] }
        return obs.sorted { $0.boundingBox.width > $1.boundingBox.width }.prefix(2).map { o in
            let b = o.boundingBox
            func pts(_ r: VNFaceLandmarkRegion2D?) -> [CGPoint] {
                (r?.normalizedPoints ?? []).map { CGPoint(x: b.minX + $0.x * b.width, y: b.minY + $0.y * b.height) }
            }
            let l = o.landmarks
            return LensFace(box: b, contour: pts(l?.faceContour), leftEye: pts(l?.leftEye), rightEye: pts(l?.rightEye),
                            leftBrow: pts(l?.leftEyebrow), rightBrow: pts(l?.rightEyebrow), nose: pts(l?.nose),
                            outerLips: pts(l?.outerLips), innerLips: pts(l?.innerLips))
        }
    }

    static func track(old: [LensFace], new: [LensFace], dt: Double) -> [LensFace] {
        new.map { n in
            guard var o = old.min(by: { hypot($0.box.midX - n.box.midX, $0.box.midY - n.box.midY) < hypot($1.box.midX - n.box.midX, $1.box.midY - n.box.midY) }),
                  hypot(o.box.midX - n.box.midX, o.box.midY - n.box.midY) < 0.15 else { return n }
            o.blend(toward: n, dt: dt)
            return o
        }
    }

    /// Test / QA hook: puts a face in without Vision (the demo source has no face).
    func inject(_ f: [LensFace]) { lock.lock(); faces = f; lock.unlock() }

    // MARK: render

    /// Applies the current lens to a frame (preview or video). Returns the frame unchanged with no lens / no face.
    func apply(_ image: CIImage, time: CFTimeInterval = CACurrentMediaTime()) -> CIImage {
        lock.lock()
        let lens = _lens, style = _style, fs = faces
        lock.unlock()
        guard lens != .none, !fs.isEmpty else { return image }
        let t0 = CACurrentMediaTime()
        var out = image
        let ext = image.extent
        for f in fs { out = LensFX.warp(out, face: f, lens: lens, extent: ext, sim: sim, style: style) }
        // the drawn layer (sprites, particles, lines) at ≤ 720 px, refreshed at ≤ 30 Hz and stretched to the frame
        lock.lock()
        let hot = thermal == .serious
        sim.step(time: time, faces: fs, lens: lens, particles: hot ? 0.5 : 1)
        let simNow = sim
        let reuse = overlay != nil && time - overlayAt < (1.0 / 30)
        let ov = reuse ? overlay : nil
        lock.unlock()
        let layer: CIImage? = ov ?? {
            let l = LensArt.draw(lens: lens, faces: fs, sim: simNow, style: style, aspect: ext.width / max(1, ext.height))
            lock.lock(); overlay = l; overlayAt = time; lock.unlock()
            return l
        }()
        if let layer {
            let k = ext.width / max(1, layer.extent.width)
            let placed = layer.transformed(by: CGAffineTransform(scaleX: k, y: k)).transformed(by: CGAffineTransform(translationX: ext.minX, y: ext.minY))
            out = placed.composited(over: out)
        }
        renderMs = (CACurrentMediaTime() - t0) * 1000
        return out.cropped(to: ext)
    }

    /// The photo: detection runs again on the still itself (full resolution, upright), then the same render.
    func renderStill(data: Data) -> Data? {
        let lens = self.lens
        guard lens != .none,
              let src = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(src),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any],
              let input = CIImage(data: data, options: [.applyOrientationProperty: true]) else { return nil }
        let img = input.transformed(by: CGAffineTransform(translationX: -input.extent.minX, y: -input.extent.minY))
        let found = Self.detect(Self.downscale(img, to: 960))
        guard !found.isEmpty else { return nil }
        lock.lock()
        let keepFaces = faces
        faces = found
        overlay = nil
        lock.unlock()
        let out = apply(img)
        lock.lock(); faces = keepFaces; overlay = nil; lock.unlock()
        let cs = input.colorSpace ?? CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        guard let cg = context.createCGImage(out, from: img.extent, format: .RGBA8, colorSpace: cs) else { return nil }
        let md = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(md as CFMutableData, type, 1, nil) else { return nil }
        var p = props
        p[kCGImagePropertyOrientation as String] = 1
        p[kCGImagePropertyPixelWidth as String] = cg.width
        p[kCGImagePropertyPixelHeight as String] = cg.height
        p[kCGImageDestinationLossyCompressionQuality as String] = 0.92
        CGImageDestinationAddImage(dest, cg, p as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return md as Data
    }
}

// MARK: - simulation (googly pupils, bobble spring, particles, blink / mouth triggers)

struct LensParticle {
    var p: CGPoint
    var v: CGPoint
    var life: Double
    var spin: Double
    var size: CGFloat
    var hue: Int
}

struct LensSim {
    var last: CFTimeInterval = 0
    var pupil: [CGPoint] = [.zero, .zero]
    var pupilV: [CGPoint] = [.zero, .zero]
    var spin: Double = 0
    var spinV: Double = 0
    var lastEyes: [CGPoint] = []
    var wasOpen = true
    var mouthWasOpen = false
    var specs = 0
    var bob: CGPoint = .zero
    var bobV: CGPoint = .zero
    var lastCenter: CGPoint?
    var particles: [LensParticle] = []
    var trail: [[CGPoint]] = []
    var seed: UInt64 = 7

    mutating func rand() -> Double {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Double((seed >> 33) & 0xFFFFFF) / Double(0xFFFFFF)
    }

    mutating func step(time: CFTimeInterval, faces: [LensFace], lens: LensID, particles scale: Double) {
        let dt = last == 0 ? 1.0 / 30 : min(0.1, max(0.001, time - last))
        last = time
        guard let f = faces.first else { return }
        let eyes = [f.leftEyeCenter, f.rightEyeCenter]
        // googly: pupils hang under gravity and swing when the eye moves; a blink spins them
        let r = f.eyeDistance * 0.16
        for i in 0..<2 {
            let move = lastEyes.count == 2 ? CGPoint(x: eyes[i].x - lastEyes[i].x, y: eyes[i].y - lastEyes[i].y) : .zero
            var p = pupil[i], v = pupilV[i]
            v.x += (-p.x * 60 - move.x / CGFloat(dt) * 0.8) * CGFloat(dt)
            v.y += (-(p.y + r * 0.45) * 60 - move.y / CGFloat(dt) * 0.8) * CGFloat(dt)
            v.x *= 0.9; v.y *= 0.9
            p.x += v.x * CGFloat(dt); p.y += v.y * CGFloat(dt)
            let d = hypot(p.x, p.y)
            if d > r * 0.55 { p.x *= r * 0.55 / d; p.y *= r * 0.55 / d }
            pupil[i] = p; pupilV[i] = v
        }
        lastEyes = eyes
        let open = f.eyesOpen > 0.16
        let blink = wasOpen && !open
        wasOpen = open
        if blink { spinV += 14 }
        spin += spinV * dt
        spinV *= pow(0.2, dt)
        // mouth open edge: Specs Shop changes frames
        let mouth = f.mouthOpen > 0.35
        if mouth && !mouthWasOpen { specs = (specs + 1) % 6 }
        mouthWasOpen = mouth
        // bobble: a spring that lags the head
        let c = f.center
        if let lc = lastCenter {
            bobV.x += (-(bob.x) * 40 - (c.x - lc.x) / CGFloat(dt) * 2) * CGFloat(dt)
            bobV.y += (-(bob.y) * 40 - (c.y - lc.y) / CGFloat(dt) * 2) * CGFloat(dt)
            bobV.x *= 0.88; bobV.y *= 0.88
            bob.x += bobV.x * CGFloat(dt); bob.y += bobV.y * CGFloat(dt)
        }
        lastCenter = c
        // neon trail: the last few contours
        if lens == .neonWire {
            trail.append(f.contour)
            if trail.count > 4 { trail.removeFirst() }
        }
        // particles
        if lens == .heartRain && blink {
            for _ in 0..<Int(10 * scale) {
                particles.append(LensParticle(p: CGPoint(x: f.box.minX + CGFloat(rand()) * f.box.width, y: f.box.maxY - f.box.height * 0.2),
                                              v: CGPoint(x: CGFloat(rand() - 0.5) * 0.08, y: 0.12 + CGFloat(rand()) * 0.1),
                                              life: 2.2, spin: rand() * 6, size: f.box.width * (0.08 + CGFloat(rand()) * 0.06), hue: Int(rand() * 3)))
            }
        }
        if lens == .snowGlobe {
            let want = Int(46 * scale)
            while particles.count < want {
                let a = rand() * 2 * .pi
                let rr = f.box.width * 0.95 * CGFloat(sqrt(rand()))
                particles.append(LensParticle(p: CGPoint(x: c.x + cos(a) * rr, y: c.y + f.box.height * 0.9),
                                              v: CGPoint(x: CGFloat(rand() - 0.5) * 0.03, y: -(0.05 + CGFloat(rand()) * 0.05)),
                                              life: 4, spin: rand() * 6, size: f.box.width * (0.018 + CGFloat(rand()) * 0.02), hue: Int(rand() * 3)))
            }
        }
        for i in particles.indices {
            particles[i].p.x += particles[i].v.x * CGFloat(dt) + (lens == .heartRain ? CGFloat(sin(time * 3 + Double(i))) * 0.0015 : CGFloat(sin(time + Double(i))) * 0.0006)
            particles[i].p.y += particles[i].v.y * CGFloat(dt)
            particles[i].life -= dt
            particles[i].spin += dt * 2
            if lens == .snowGlobe, hypot(particles[i].p.x - c.x, particles[i].p.y - c.y) > f.box.width * 1.15 { particles[i].life = 0 }
        }
        particles.removeAll { $0.life <= 0 }
        if lens != .heartRain && lens != .snowGlobe { particles.removeAll() }
    }
}

// MARK: - warps and masked looks (Core Image)

enum LensFX {
    static func ci(_ u: UIColor, _ alpha: CGFloat) -> CIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        u.getRed(&r, green: &g, blue: &b, alpha: &a)
        return CIColor(red: r, green: g, blue: b, alpha: alpha)
    }
    static func px(_ p: CGPoint, _ e: CGRect) -> CGPoint { CGPoint(x: e.minX + p.x * e.width, y: e.minY + p.y * e.height) }

    /// A soft white ellipse over the face (mask for skin looks).
    static func faceMask(_ f: LensFace, _ e: CGRect, grow: CGFloat = 1.0) -> CIImage {
        let c = px(f.center, e)
        let r = max(f.box.width * e.width, f.box.height * e.height) * 0.55 * grow
        let g = CIFilter.radialGradient()
        g.center = c
        g.radius0 = Float(r * 0.6)
        g.radius1 = Float(r)
        g.color0 = CIColor.white
        g.color1 = CIColor(red: 0, green: 0, blue: 0, alpha: 0)
        let sx = (f.box.width * e.width) / max(1, f.box.height * e.height)
        let img = (g.outputImage ?? CIImage.empty())
            .transformed(by: CGAffineTransform(translationX: -c.x, y: -c.y).concatenating(CGAffineTransform(scaleX: min(1.2, max(0.7, sx)), y: 1.15)).concatenating(CGAffineTransform(translationX: c.x, y: c.y)))
        return img.cropped(to: e)
    }

    static func warp(_ img: CIImage, face f: LensFace, lens: LensID, extent e: CGRect, sim: LensSim, style: LensStyle) -> CIImage {
        let fw = f.box.width * e.width
        switch lens {
        case .bobble:
            let b = CIFilter.bumpDistortion()
            b.inputImage = img
            b.center = px(CGPoint(x: f.center.x + sim.bob.x, y: f.center.y + sim.bob.y), e)
            b.radius = Float(fw * 0.85)
            b.scale = 0.42
            return b.outputImage?.cropped(to: e) ?? img
        case .squish:
            let m = f.mouthOpen
            let b = CIFilter.bumpDistortionLinear()
            b.inputImage = img
            b.center = px(f.center, e)
            b.radius = Float(fw * 0.9)
            b.angle = Float(f.roll)
            b.scale = Float(-0.35 + m * 1.1)
            return b.outputImage?.cropped(to: e) ?? img
        case .chatterbox:
            let b = CIFilter.bumpDistortion()
            b.inputImage = img
            b.center = px(f.mouthCenter, e)
            b.radius = Float(fw * 0.38)
            b.scale = Float(0.15 + f.mouthOpen * 0.85)
            return b.outputImage?.cropped(to: e) ?? img
        case .softGlow:
            let blur = img.clampedToExtent().applyingGaussianBlur(sigma: Double(fw * 0.012)).cropped(to: e)
            let smooth = blur.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: img, kCIInputMaskImageKey: faceMask(f, e, grow: 0.9)])
            let mixed = smooth.applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: img, kCIInputTimeKey: 0.35])
            let bloom = mixed.applyingFilter("CIBloom", parameters: [kCIInputRadiusKey: fw * 0.04, kCIInputIntensityKey: 0.35]).cropped(to: e)
            let tint = CIImage(color: LensFX.ci(style.glow, 0.10)).cropped(to: e)
            return tint.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: e), kCIInputMaskImageKey: faceMask(f, e, grow: 1.4)])
                .applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: bloom]).cropped(to: e)
        case .goldenHour:
            let side = px(CGPoint(x: f.box.minX - f.box.width * 0.2, y: f.center.y + f.box.height * 0.1), e)
            let g = CIFilter.radialGradient()
            g.center = side
            g.radius0 = Float(fw * 0.1)
            g.radius1 = Float(fw * 1.3)
            g.color0 = LensFX.ci(style.glow, 0.55)
            g.color1 = CIColor(red: 0, green: 0, blue: 0, alpha: 0)
            let light = (g.outputImage ?? CIImage.empty()).cropped(to: e)
            let masked = light.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: e), kCIInputMaskImageKey: faceMask(f, e, grow: 1.5)])
            return masked.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: img.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: 5600, y: 0)])]).cropped(to: e)
        case .porcelain:
            let skin = img.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0.12, kCIInputBrightnessKey: 0.12, kCIInputContrastKey: 1.08])
                .clampedToExtent().applyingGaussianBlur(sigma: Double(fw * 0.006)).cropped(to: e)
            return skin.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: img, kCIInputMaskImageKey: faceMask(f, e, grow: 0.95)])
        case .liquidChrome:
            let gray = img.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 1.4])
            let banded = gray.applyingFilter("CIToneCurve", parameters: [
                "inputPoint0": CIVector(x: 0, y: 0.08), "inputPoint1": CIVector(x: 0.25, y: 0.92), "inputPoint2": CIVector(x: 0.5, y: 0.18),
                "inputPoint3": CIVector(x: 0.75, y: 1.0), "inputPoint4": CIVector(x: 1, y: 0.55)])
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            style.trim.getRed(&r, green: &g, blue: &b, alpha: &a)
            let tinted = banded.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0.6 + r * 0.4, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0.6 + g * 0.4, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 0.6 + b * 0.4, w: 0)])
            return tinted.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: img, kCIInputMaskImageKey: faceMask(f, e, grow: 0.92)])
        default:
            return img
        }
    }
}
