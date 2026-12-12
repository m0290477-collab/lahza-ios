import AVFoundation
import CoreImage
import SwiftUI
import UIKit

// Build 42 (owner): video extras in the video editor, every one burned into the export and shown live in the preview:
// - Developing: the clip starts milky white and develops in over about a second, like the print.
// - Speed: Boomerang (forward + back loop), Slow-mo, Time-lapse.
// - 8mm (Filters tab, video only): warm faded grade, animated grain, light leaks, a slight gate weave, flicker,
//   optional projector sound.
// - Moving stickers: falling snow, floating hearts, fireworks, sparkles (original, drawn in code).
// All per-frame work is Core Image on the GPU, off the main thread; the preview's moving stickers are one Canvas.

enum VideoSpeed: String, CaseIterable, Identifiable {
    case normal, boomerang, slow, fast
    var id: String { rawValue }
    var title: String {
        switch self {
        case .normal: return "Normal"
        case .boomerang: return "Boomerang"
        case .slow: return "Slow-mo"
        case .fast: return "Time-lapse"
        }
    }
    var icon: String {
        switch self {
        case .normal: return "play.fill"
        case .boomerang: return "arrow.left.arrow.right"
        case .slow: return "tortoise.fill"
        case .fast: return "hare.fill"
        }
    }
    /// Output seconds per source second (boomerang plays at 1x, in a ping-pong).
    var stretch: Double {
        switch self {
        case .slow: return 2
        case .fast: return 0.25
        default: return 1
        }
    }
    /// The longest source stretch a boomerang uses.
    static let boomerangSpan: Double = 1.6
}

enum MotionKind: String, CaseIterable, Identifiable {
    case snow, hearts, fireworks, sparkles
    var id: String { rawValue }
    var title: String {
        switch self {
        case .snow: return "Snow"
        case .hearts: return "Hearts"
        case .fireworks: return "Fireworks"
        case .sparkles: return "Sparkles"
        }
    }
    var icon: String {
        switch self {
        case .snow: return "snowflake"
        case .hearts: return "heart.fill"
        case .fireworks: return "fireworks"
        case .sparkles: return "sparkles"
        }
    }

    /// The camera's own moving sticker, for a template.
    static func forTheme(_ id: String, mood: String?) -> MotionKind? {
        switch mood ?? id {
        case "christmas", "chill", "sad": return .snow
        case "love", "wedding", "engagement": return .hearts
        case "newyear", "party", "eid", "birthday", "energy", "ramadan": return .fireworks
        case "luxury", "royal", "mystery", "funny", "kids", "graduation": return .sparkles
        default: return nil
        }
    }
}

extension EditRecipe {
    var speedMode: VideoSpeed { speed.flatMap(VideoSpeed.init(rawValue:)) ?? .normal }
    var motionKind: MotionKind? { motion.flatMap(MotionKind.init(rawValue:)) }
    var isEightMM: Bool { filter == "8mm" }
    /// Anything that changes with time inside a frame (the preview's Core Image pass must run for it).
    var hasTimeFX: Bool { develop == true || isEightMM }
}

// MARK: - deterministic noise

enum FXRand {
    /// 0...1 from an integer seed (stable across runs, so preview and export agree).
    static func r(_ i: Int, _ salt: Int = 0) -> Double {
        var x = UInt64(bitPattern: Int64(i &* 73_856_093 ^ salt &* 19_349_663)) &+ 0x9E37_79B9_7F4A_7C15
        x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
        x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
        x ^= x >> 31
        return Double(x % 1_000_000) / 1_000_000
    }
}

// MARK: - per-frame effects (Core Image)

enum VideoFX {
    static let developSeconds: Double = 1.3

    /// How undeveloped the picture is at `t` (1 = milky white, 0 = done).
    static func undeveloped(_ t: Double) -> Double {
        let x = max(0, min(1, t / developSeconds))
        let s = x * x * (3 - 2 * x)
        return 1 - s
    }

    /// Gate weave of the 8mm look: a small wander of the picture, in fractions of its width.
    static func weave(_ t: Double) -> CGVector {
        let f = Int(t * 18)
        return CGVector(dx: (FXRand.r(f, 3) - 0.5) * 0.004 + sin(t * 1.7) * 0.0015,
                        dy: (FXRand.r(f, 7) - 0.5) * 0.005 + sin(t * 2.3) * 0.002)
    }

    private static let grainBase: CIImage = CIFilter(name: "CIRandomGenerator")?.outputImage ?? CIImage(color: .gray)

    /// The time-based effects on a colour-graded picture whose extent is `rect` (the print window or the clip).
    static func apply(_ img: CIImage, _ r: EditRecipe, t: Double) -> CIImage {
        let rect = img.extent
        guard rect.width > 2, rect.height > 2 else { return img }
        var out = img
        if r.isEightMM {
            // gate weave: the picture wanders a hair inside its gate
            let wv = weave(t)
            out = out.clampedToExtent().transformed(by: CGAffineTransform(translationX: wv.dx * rect.width, y: wv.dy * rect.width)).cropped(to: rect)
            // flicker
            let f = Int(t * 24)
            let ev = (FXRand.r(f, 11) - 0.5) * 0.12
            out = out.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: ev])
            // grain: a new noise field every frame, gray, soft-light blended
            let off = CGPoint(x: FXRand.r(f, 1) * 900, y: FXRand.r(f, 2) * 900)
            let scale = max(1, rect.width / 900)
            let grain = grainBase
                .transformed(by: CGAffineTransform(translationX: -off.x, y: -off.y).concatenating(CGAffineTransform(scaleX: scale, y: scale)))
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 0.33, y: 0.33, z: 0.33, w: 0),
                    "inputGVector": CIVector(x: 0.33, y: 0.33, z: 0.33, w: 0),
                    "inputBVector": CIVector(x: 0.33, y: 0.33, z: 0.33, w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0.32),
                ])
                .transformed(by: CGAffineTransform(translationX: rect.minX, y: rect.minY))
                .cropped(to: rect)
            out = grain.applyingFilter("CISoftLightBlendMode", parameters: [kCIInputBackgroundImageKey: out])
            // a warm light leak drifting along one edge, breathing in and out
            let k = 0.5 + 0.5 * sin(t * 0.9 + 1.3)
            let leakA = 0.18 + 0.32 * k * k
            let cx = rect.minX + rect.width * (0.92 + 0.08 * sin(t * 0.37))
            let cy = rect.minY + rect.height * (0.25 + 0.5 * (0.5 + 0.5 * sin(t * 0.21)))
            if let leak = CIFilter(name: "CIRadialGradient", parameters: [
                "inputCenter": CIVector(x: cx, y: cy),
                "inputRadius0": rect.width * 0.05,
                "inputRadius1": rect.width * 0.62,
                "inputColor0": CIColor(red: 1, green: 0.45, blue: 0.12, alpha: leakA),
                "inputColor1": CIColor(red: 1, green: 0.3, blue: 0.1, alpha: 0),
            ])?.outputImage?.cropped(to: rect) {
                out = leak.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: out])
            }
            out = out.applyingFilter("CIVignetteEffect", parameters: [
                kCIInputCenterKey: CIVector(x: rect.midX, y: rect.midY),
                kCIInputRadiusKey: max(rect.width, rect.height) * 0.62,
                kCIInputIntensityKey: 0.55,
            ])
        }
        if r.develop == true {
            let u = undeveloped(t)
            if u > 0.001 {
                // undeveloped chemistry: milky cream with a faint blue cast, colour arriving last
                out = out.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1 - 0.9 * u, kCIInputContrastKey: 1 - 0.3 * u])
                if let milk = CIFilter(name: "CILinearGradient", parameters: [
                    "inputPoint0": CIVector(x: rect.minX, y: rect.maxY),
                    "inputPoint1": CIVector(x: rect.maxX, y: rect.minY),
                    "inputColor0": CIColor(red: 0.95, green: 0.94, blue: 0.88, alpha: 1),
                    "inputColor1": CIColor(red: 0.86, green: 0.9, blue: 0.92, alpha: 1),
                ])?.outputImage?.cropped(to: rect) {
                    out = milk.applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: out, kCIInputTimeKey: 1 - min(1, u * 1.05)])
                }
            }
        }
        return out.cropped(to: rect)
    }
}

// MARK: - moving stickers

struct MotionParticle {
    /// Centre as fractions of the print (x of width, y of height, top-left origin).
    var x: Double
    var y: Double
    /// Size as a fraction of the print width.
    var size: Double
    var angle: Double
    var alpha: Double
    var sprite: Int
}

enum MotionStickers {
    /// The particles of `kind` at `t` seconds over a print of aspect `heightK` (height / width).
    static func particles(_ kind: MotionKind, t: Double, heightK: Double = Double(PrintGeo.heightK)) -> [MotionParticle] {
        var out: [MotionParticle] = []
        switch kind {
        case .snow:
            for i in 0..<34 {
                let speed = 0.09 + FXRand.r(i, 1) * 0.1
                let phase = FXRand.r(i, 2)
                let y = (phase + t * speed).truncatingRemainder(dividingBy: 1.1) - 0.05
                let x = FXRand.r(i, 3) + sin(t * (0.6 + FXRand.r(i, 4)) + Double(i)) * 0.03
                out.append(MotionParticle(x: x.truncatingRemainder(dividingBy: 1), y: y, size: 0.025 + FXRand.r(i, 5) * 0.035,
                                          angle: t * 30 * (FXRand.r(i, 6) - 0.5), alpha: 0.75 + 0.25 * FXRand.r(i, 7), sprite: 0))
            }
        case .hearts:
            for i in 0..<14 {
                let speed = 0.07 + FXRand.r(i, 1) * 0.06
                let phase = FXRand.r(i, 2)
                let p = (phase + t * speed).truncatingRemainder(dividingBy: 1.15)
                let y = 1.05 - p
                let x = FXRand.r(i, 3) * 0.9 + 0.05 + sin(t * 1.4 + Double(i) * 2) * 0.035
                let fade = min(1, min(p * 5, (1.15 - p) * 5))
                out.append(MotionParticle(x: x, y: y, size: 0.045 + FXRand.r(i, 5) * 0.045, angle: sin(t * 2 + Double(i)) * 14,
                                          alpha: 0.9 * fade, sprite: i % 2 == 0 ? 1 : 2))
            }
        case .sparkles:
            for i in 0..<18 {
                let period = 1.4 + FXRand.r(i, 1) * 1.2
                let cyc = (t + FXRand.r(i, 2) * period) / period
                let n = Int(cyc)
                let f = cyc - Double(n)
                let tw = sin(f * .pi)
                out.append(MotionParticle(x: FXRand.r(i &* 31 &+ n, 3) * 0.9 + 0.05, y: FXRand.r(i &* 17 &+ n, 4) * 0.9 + 0.05,
                                          size: (0.03 + FXRand.r(i, 5) * 0.04) * (0.4 + 0.6 * tw), angle: f * 90,
                                          alpha: tw, sprite: 3))
            }
        case .fireworks:
            let period = 1.8
            for b in 0..<3 {
                let local = t + Double(b) * period / 3
                let n = Int(local / period)
                let f = (local - Double(n) * period) / period
                let seed = b &* 101 &+ n
                let cx = 0.2 + FXRand.r(seed, 1) * 0.6, cy = 0.15 + FXRand.r(seed, 2) * 0.4
                let colour = 4 + Int(FXRand.r(seed, 3) * 4) % 4
                let reach = 0.16 + FXRand.r(seed, 4) * 0.1
                let e = 1 - pow(1 - min(1, f * 1.6), 3)
                let fade = f < 0.65 ? 1 : max(0, 1 - (f - 0.65) / 0.35)
                for k in 0..<16 {
                    let a = Double(k) / 16 * 2 * .pi + FXRand.r(seed, 5)
                    let d = reach * e
                    let x = cx + cos(a) * d
                    let y = cy + sin(a) * d / heightK + f * f * 0.06
                    out.append(MotionParticle(x: x, y: y, size: 0.022 * (1 - 0.4 * f), angle: 0, alpha: fade, sprite: colour))
                }
            }
        }
        return out
    }

    // sprites: 0 snowflake, 1 red heart, 2 pink heart, 3 sparkle, 4...7 firework sparks (gold, rose, mint, sky)
    static let spriteCount = 8

    static func spriteImage(_ i: Int, px: CGFloat = 128) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: px, height: px), format: fmt).image { ctx in
            let c = ctx.cgContext
            let m = px / 2
            switch i {
            case 0:
                c.setShadow(offset: .zero, blur: px * 0.08, color: UIColor.white.withAlphaComponent(0.9).cgColor)
                c.setStrokeColor(UIColor.white.cgColor)
                c.setLineWidth(px * 0.07)
                c.setLineCap(.round)
                for k in 0..<6 {
                    let a = CGFloat(k) * .pi / 3
                    let p = CGPoint(x: m + cos(a) * px * 0.38, y: m + sin(a) * px * 0.38)
                    c.move(to: CGPoint(x: m, y: m)); c.addLine(to: p)
                    for s in [-1.0, 1.0] {
                        let q = CGPoint(x: m + cos(a) * px * 0.24, y: m + sin(a) * px * 0.24)
                        let b = a + CGFloat(s) * 0.7
                        c.move(to: q); c.addLine(to: CGPoint(x: q.x + cos(b) * px * 0.11, y: q.y + sin(b) * px * 0.11))
                    }
                }
                c.strokePath()
            case 1, 2:
                let col = i == 1 ? UIColor(red: 0.9, green: 0.16, blue: 0.3, alpha: 1) : UIColor(red: 1, green: 0.5, blue: 0.68, alpha: 1)
                let p = UIBezierPath()
                p.move(to: CGPoint(x: m, y: px * 0.86))
                p.addCurve(to: CGPoint(x: px * 0.08, y: px * 0.36), controlPoint1: CGPoint(x: px * 0.36, y: px * 0.66), controlPoint2: CGPoint(x: px * 0.08, y: px * 0.56))
                p.addArc(withCenter: CGPoint(x: px * 0.29, y: px * 0.34), radius: px * 0.21, startAngle: .pi, endAngle: -0.15, clockwise: true)
                p.addArc(withCenter: CGPoint(x: px * 0.71, y: px * 0.34), radius: px * 0.21, startAngle: .pi + 0.15, endAngle: 0, clockwise: true)
                p.addCurve(to: CGPoint(x: m, y: px * 0.86), controlPoint1: CGPoint(x: px * 0.92, y: px * 0.56), controlPoint2: CGPoint(x: px * 0.64, y: px * 0.66))
                p.close()
                c.setShadow(offset: CGSize(width: 0, height: px * 0.02), blur: px * 0.05, color: UIColor.black.withAlphaComponent(0.25).cgColor)
                col.setFill()
                p.fill()
                c.setShadow(offset: .zero, blur: 0, color: nil)
                UIColor.white.withAlphaComponent(0.55).setFill()
                UIBezierPath(ovalIn: CGRect(x: px * 0.2, y: px * 0.22, width: px * 0.14, height: px * 0.1)).fill()
            case 3:
                c.setShadow(offset: .zero, blur: px * 0.12, color: UIColor(red: 1, green: 0.9, blue: 0.55, alpha: 1).cgColor)
                let p = UIBezierPath()
                let r1 = px * 0.46, r2 = px * 0.09
                for k in 0..<8 {
                    let a = CGFloat(k) * .pi / 4 - .pi / 2
                    let r = k % 2 == 0 ? r1 : r2
                    let pt = CGPoint(x: m + cos(a) * r, y: m + sin(a) * r)
                    if k == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                }
                p.close()
                UIColor(red: 1, green: 0.97, blue: 0.8, alpha: 1).setFill()
                p.fill()
            default:
                let cols = [UIColor(red: 1, green: 0.82, blue: 0.3, alpha: 1), UIColor(red: 1, green: 0.42, blue: 0.6, alpha: 1),
                            UIColor(red: 0.5, green: 1, blue: 0.8, alpha: 1), UIColor(red: 0.5, green: 0.8, blue: 1, alpha: 1)]
                let col = cols[(i - 4) % 4]
                c.setShadow(offset: .zero, blur: px * 0.22, color: col.cgColor)
                col.setFill()
                UIBezierPath(ovalIn: CGRect(x: px * 0.32, y: px * 0.32, width: px * 0.36, height: px * 0.36)).fill()
                UIColor.white.withAlphaComponent(0.9).setFill()
                UIBezierPath(ovalIn: CGRect(x: px * 0.42, y: px * 0.42, width: px * 0.16, height: px * 0.16)).fill()
            }
        }
    }

    static let sprites: [UIImage] = (0..<spriteCount).map { spriteImage($0) }
    static let ciSprites: [CIImage] = sprites.map { $0.cgImage.map { CIImage(cgImage: $0) } ?? CIImage.empty() }

    /// The particles composited over an output frame of `size` (Core Image, origin bottom-left).
    static func composite(_ kind: MotionKind, t: Double, over img: CIImage, size: CGSize) -> CIImage {
        var out = img
        let w = size.width, h = size.height
        for p in particles(kind, t: t, heightK: Double(h / max(1, w))) where p.alpha > 0.02 {
            let sp = ciSprites[p.sprite]
            let px = CGFloat(p.size) * w
            let k = px / max(1, sp.extent.width)
            let cx = CGFloat(p.x) * w, cy = h - CGFloat(p.y) * h
            var tr = CGAffineTransform(translationX: -sp.extent.width / 2, y: -sp.extent.height / 2)
            tr = tr.concatenating(CGAffineTransform(rotationAngle: CGFloat(-p.angle * .pi / 180)))
            tr = tr.concatenating(CGAffineTransform(scaleX: k, y: k))
            tr = tr.concatenating(CGAffineTransform(translationX: cx, y: cy))
            var s = sp.transformed(by: tr)
            if p.alpha < 0.99 {
                s = s.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(p.alpha))])
            }
            out = s.composited(over: out)
        }
        return out.cropped(to: CGRect(origin: .zero, size: size))
    }
}

/// The preview's moving stickers over the print (one Canvas, redrawn at up to 30 fps only while shown).
struct MotionOverlay: View {
    let kind: MotionKind
    let size: CGSize
    /// Build 54: held still while a save runs (the GPU and memory go to the export).
    var paused = false
    @State private var start = Date()
    /// Also still while Lahza is not the active app (no redraws in the background or under Control Centre).
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: paused || scenePhase != .active)) { tl in
            let t = tl.date.timeIntervalSince(start)
            Canvas { ctx, sz in
                let imgs = (0..<MotionStickers.spriteCount).map { ctx.resolve(Image(uiImage: MotionStickers.sprites[$0])) }
                for p in MotionStickers.particles(kind, t: t, heightK: Double(sz.height / max(1, sz.width))) where p.alpha > 0.02 {
                    let px = CGFloat(p.size) * sz.width
                    var c = ctx
                    c.opacity = p.alpha
                    c.translateBy(x: CGFloat(p.x) * sz.width, y: CGFloat(p.y) * sz.height)
                    c.rotate(by: .degrees(p.angle))
                    c.draw(imgs[p.sprite], in: CGRect(x: -px / 2, y: -px / 2, width: px, height: px))
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - projector sound

enum ProjectorSound {
    /// A short, seamless projector loop (shutter clatter at 18 frames a second over a motor hum), as 16-bit mono PCM.
    static func samples(rate: Double, seconds: Double) -> [Int16] {
        let n = Int(rate * seconds)
        var out = [Int16](repeating: 0, count: n)
        var noise: UInt32 = 22_222
        for i in 0..<n {
            let t = Double(i) / rate
            noise = noise &* 1_664_525 &+ 1_013_904_223
            let wn = Double(Int32(bitPattern: noise)) / Double(Int32.max)
            let ph = (t * 18).truncatingRemainder(dividingBy: 1)
            let click = exp(-ph * 38) * wn * 0.55 + exp(-ph * 90) * sin(t * 2 * .pi * 1900) * 0.2
            let hum = sin(t * 2 * .pi * 60) * 0.05 + sin(t * 2 * .pi * 120) * 0.03 + wn * 0.025
            out[i] = Int16(max(-1, min(1, (click + hum) * 0.6)) * 32_000)
        }
        return out
    }

    /// Adds the loop into a 16-bit interleaved PCM sample buffer, in place, at the buffer's own time.
    static func mix(into sb: CMSampleBuffer, loop: [Int16], rate: Double, channels: Int) {
        guard !loop.isEmpty, let bb = CMSampleBufferGetDataBuffer(sb) else { return }
        var len = 0
        var ptr: UnsafeMutablePointer<CChar>?
        guard CMBlockBufferGetDataPointer(bb, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &len, dataPointerOut: &ptr) == kCMBlockBufferNoErr,
              let ptr, CMBlockBufferIsRangeContiguous(bb, atOffset: 0, length: len) else { return }
        let start = Int((CMSampleBufferGetPresentationTimeStamp(sb).seconds * rate).rounded())
        let ch = max(1, channels)
        let frames = len / 2 / ch
        ptr.withMemoryRebound(to: Int16.self, capacity: frames * ch) { p in
            for f in 0..<frames {
                let add = Int32(loop[((start + f) % loop.count + loop.count) % loop.count]) / 2
                for c in 0..<ch {
                    let i = f * ch + c
                    p[i] = Int16(max(-32_768, min(32_767, Int32(p[i]) + add)))
                }
            }
        }
    }

    /// A mono 16-bit PCM sample buffer.
    static func buffer(_ s: [Int16], rate: Double, at pts: CMTime) -> CMSampleBuffer? {
        var asbd = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
                                               mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
                                               mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1,
                                               mBitsPerChannel: 16, mReserved: 0)
        var fmt: CMAudioFormatDescription?
        guard CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil,
                                             extensions: nil, formatDescriptionOut: &fmt) == noErr, let fmt else { return nil }
        var block: CMBlockBuffer?
        let bytes = s.count * 2
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil,
                                                 customBlockSource: nil, offsetToData: 0, dataLength: bytes,
                                                 flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == kCMBlockBufferNoErr,
              let block else { return nil }
        let ok = s.withUnsafeBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            return CMBlockBufferReplaceDataBytes(with: base, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes) == kCMBlockBufferNoErr
        }
        guard ok else { return nil }
        var sb: CMSampleBuffer?
        guard CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block, formatDescription: fmt,
                                                                   sampleCount: s.count, presentationTimeStamp: pts,
                                                                   packetDescriptions: nil, sampleBufferOut: &sb) == noErr else { return nil }
        return sb
    }

    /// A WAV of the loop in the temporary folder (made once), for the preview.
    static let previewURL: URL? = {
        let rate = 44_100.0
        let s = samples(rate: rate, seconds: 2)
        var d = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
        d.append(Data("RIFF".utf8)); u32(UInt32(36 + s.count * 2)); d.append(Data("WAVE".utf8))
        d.append(Data("fmt ".utf8)); u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate) * 2); u16(2); u16(16)
        d.append(Data("data".utf8)); u32(UInt32(s.count * 2))
        s.withUnsafeBufferPointer { d.append(Data(buffer: $0)) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lahza-projector.wav")
        return (try? d.write(to: url)) != nil ? url : nil
    }()
}
