import CoreGraphics
import CoreImage
import UIKit

/// The drawn half of the lenses (sprites, lines, particles), all original shapes drawn here in Core Graphics into a
/// transparent layer at ≤ 720 px (origin bottom-left, like the face coordinates), then stretched over the frame.
enum LensArt {
    static let longSide: CGFloat = 720

    static func draw(lens: LensID, faces: [LensFace], sim: LensSim, style: LensStyle, aspect: CGFloat) -> CIImage? {
        switch lens {
        case .bobble, .squish, .chatterbox, .softGlow, .goldenHour, .liquidChrome: return chromeShine(lens: lens, faces: faces, aspect: aspect, style: style)
        default: break
        }
        let w = aspect >= 1 ? longSide : (longSide * aspect).rounded()
        let h = aspect >= 1 ? (longSide / aspect).rounded() : longSide
        guard w >= 8, h >= 8,
              let ctx = CGContext(data: nil, width: Int(w), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let size = CGSize(width: w, height: h)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for (i, f) in faces.enumerated() {
            let P = { (p: CGPoint) in CGPoint(x: p.x * size.width, y: p.y * size.height) }
            let fw = f.box.width * size.width
            switch lens {
            case .googly: googly(ctx, f, P, fw, sim, style, first: i == 0)
            case .freckleKiss: freckles(ctx, f, P, fw, style)
            case .paperFold: paper(ctx, f, P, fw, style)
            case .neonWire: neon(ctx, f, P, fw, style, trail: i == 0 ? sim.trail : [])
            case .porcelain: cracks(ctx, f, P, fw)
            case .crownHalo: crown(ctx, f, P, fw, style)
            case .specsShop: specs(ctx, f, P, fw, style, kind: sim.specs)
            case .hatRack: hat(ctx, f, P, fw, style)
            case .snowGlobe: dome(ctx, f, P, fw, style)
            default: break
            }
        }
        if lens == .heartRain || lens == .snowGlobe { particles(ctx, sim, size, style, hearts: lens == .heartRain) }
        guard let cg = ctx.makeImage() else { return nil }
        return CIImage(cgImage: cg)
    }

    // MARK: helpers

    static func cg(_ u: UIColor, _ a: CGFloat = 1) -> CGColor { u.withAlphaComponent(a).cgColor }

    static func rotate(_ ctx: CGContext, around c: CGPoint, by a: CGFloat, _ body: () -> Void) {
        ctx.saveGState()
        ctx.translateBy(x: c.x, y: c.y)
        ctx.rotate(by: a)
        ctx.translateBy(x: -c.x, y: -c.y)
        body()
        ctx.restoreGState()
    }

    static func poly(_ ctx: CGContext, _ pts: [CGPoint], close: Bool = false) {
        guard let f = pts.first else { return }
        ctx.move(to: f)
        for p in pts.dropFirst() { ctx.addLine(to: p) }
        if close { ctx.closePath() }
    }

    static func lighter(_ u: UIColor, _ k: CGFloat) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        u.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return UIColor(hue: h, saturation: s, brightness: min(1, max(0, b + k)), alpha: a)
    }

    /// A gentle highlight for the warp / skin lenses, so they read as a finished effect (chrome gets its specular).
    static func chromeShine(lens: LensID, faces: [LensFace], aspect: CGFloat, style: LensStyle) -> CIImage? {
        guard lens == .liquidChrome else { return nil }
        let w = aspect >= 1 ? longSide : (longSide * aspect).rounded()
        let h = aspect >= 1 ? (longSide / aspect).rounded() : longSide
        guard let ctx = CGContext(data: nil, width: Int(w), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        for f in faces {
            let c = CGPoint(x: (f.box.midX - f.box.width * 0.18) * w, y: (f.box.midY + f.box.height * 0.22) * h)
            let r = f.box.width * w * 0.16
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [UIColor.white.withAlphaComponent(0.7).cgColor, UIColor.white.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
            ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
        }
        guard let cgImg = ctx.makeImage() else { return nil }
        return CIImage(cgImage: cgImg)
    }

    // MARK: lenses

    // 1 Googly: white eyes with a rim in the camera's trim colour; pupils hang and swing; a blink spins them
    static func googly(_ ctx: CGContext, _ f: LensFace, _ P: (CGPoint) -> CGPoint, _ fw: CGFloat, _ sim: LensSim, _ st: LensStyle, first: Bool) {
        let r = fw * 0.19
        for (i, e) in [f.leftEyeCenter, f.rightEyeCenter].enumerated() {
            let c = P(e)
            ctx.setShadow(offset: CGSize(width: 0, height: -r * 0.12), blur: r * 0.25, color: UIColor.black.withAlphaComponent(0.35).cgColor)
            ctx.setFillColor(cg(st.trim))
            ctx.fillEllipse(in: CGRect(x: c.x - r * 1.1, y: c.y - r * 1.1, width: r * 2.2, height: r * 2.2))
            ctx.setShadow(offset: .zero, blur: 0)
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            let off = first ? sim.pupil[i] : .zero
            let s = CGFloat(sim.spin)
            let k = fw / max(0.001, f.box.width)
            var pc = CGPoint(x: c.x + off.x * k, y: c.y + off.y * k)
            if abs(sim.spinV) > 0.5 { pc = CGPoint(x: c.x + cos(s) * r * 0.42, y: c.y + sin(s) * r * 0.42) }
            ctx.setFillColor(UIColor(white: 0.06, alpha: 1).cgColor)
            ctx.fillEllipse(in: CGRect(x: pc.x - r * 0.48, y: pc.y - r * 0.48, width: r * 0.96, height: r * 0.96))
            ctx.setFillColor(UIColor.white.withAlphaComponent(0.85).cgColor)
            ctx.fillEllipse(in: CGRect(x: c.x - r * 0.55, y: c.y + r * 0.25, width: r * 0.38, height: r * 0.26))
        }
    }

    // 6 Freckle Kiss: hand-placed freckles across the nose and cheeks, soft blush in the world's hue
    static func freckles(_ ctx: CGContext, _ f: LensFace, _ P: (CGPoint) -> CGPoint, _ fw: CGFloat, _ st: LensStyle) {
        let nose = P(f.noseTip)
        let le = P(f.leftEyeCenter), re = P(f.rightEyeCenter)
        let cheekY = nose.y + (le.y - nose.y) * 0.1
        let cheeks = [CGPoint(x: le.x - fw * 0.04, y: cheekY - fw * 0.06), CGPoint(x: re.x + fw * 0.04, y: cheekY - fw * 0.06)]
        let blush = lighter(st.accent, 0.1).withAlphaComponent(0.35)
        for c in cheeks {
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [blush.cgColor, blush.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
            ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: fw * 0.16, options: [])
        }
        var seed: UInt64 = 42
        func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1; return CGFloat((seed >> 33) & 0xFFFF) / 65535 }
        ctx.setFillColor(UIColor(red: 0.45, green: 0.27, blue: 0.18, alpha: 0.55).cgColor)
        for i in 0..<34 {
            let side: CGFloat = i % 2 == 0 ? -1 : 1
            let x = nose.x + side * (fw * 0.03 + rnd() * fw * 0.24)
            let y = cheekY + (rnd() - 0.4) * fw * 0.14
            let s = fw * (0.008 + rnd() * 0.01)
            ctx.fillEllipse(in: CGRect(x: x - s, y: y - s, width: s * 2, height: s * 1.7))
        }
    }

    /// The face outline closed over the forehead (Vision's contour stops at the brows).
    static func outline(_ f: LensFace, _ P: (CGPoint) -> CGPoint) -> [CGPoint] {
        guard f.contour.count >= 5 else {
            let b = f.box
            return (0..<20).map { i in
                let a = Double(i) / 20 * 2 * .pi
                return P(CGPoint(x: b.midX + cos(a) * b.width * 0.48, y: b.midY + sin(a) * b.height * 0.55))
            }
        }
        let c = f.contour.map(P)
        let browTop = (f.leftBrow + f.rightBrow).map(P).max(by: { $0.y < $1.y })?.y ?? (c.map(\.y).max() ?? 0)
        let rise = (browTop - (c.map(\.y).min() ?? 0)) * 0.42
        let a = c.first!, z = c.last!
        let mid = CGPoint(x: (a.x + z.x) / 2, y: browTop + rise)
        var top: [CGPoint] = []
        for i in 1..<8 {
            let t = CGFloat(i) / 8
            let x = z.x + (a.x - z.x) * t
            let y = mid.y - pow(abs(t - 0.5) * 2, 2) * (mid.y - max(a.y, z.y)) * 0.9
            top.append(CGPoint(x: x, y: y))
        }
        return c + top
    }

    // 8 Paper Fold: an origami mask of folded facets fanned from the nose, shaded like paper under a side light
    static func paper(_ ctx: CGContext, _ f: LensFace, _ P: (CGPoint) -> CGPoint, _ fw: CGFloat, _ st: LensStyle) {
        let ring = outline(f, P)
        guard ring.count > 4 else { return }
        let hub = P(f.noseTip)
        let base = st.worldID == "coral" || st.worldID == "allcream" ? st.cream : lighter(st.cream, -0.02)
        for i in 0..<ring.count {
            let a = ring[i], b = ring[(i + 1) % ring.count]
            let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            let lightK = (mid.x - hub.x) / max(1, fw) * -0.25 + (i % 2 == 0 ? 0.05 : -0.06)
            ctx.setFillColor(lighter(base, lightK).withAlphaComponent(0.93).cgColor)
            poly(ctx, [hub, a, b], close: true)
            ctx.fillPath()
            ctx.setStrokeColor(lighter(base, -0.25).withAlphaComponent(0.6).cgColor)
            ctx.setLineWidth(max(0.6, fw * 0.004))
            poly(ctx, [hub, a])
            ctx.strokePath()
        }
        // eye cut-outs and a folded mouth line in the accent colour
        ctx.setBlendMode(.clear)
        for e in [f.leftEye, f.rightEye] where e.count > 3 { poly(ctx, e.map(P), close: true); ctx.fillPath() }
        if f.innerLips.count > 3 { poly(ctx, f.innerLips.map(P), close: true); ctx.fillPath() }
        ctx.setBlendMode(.normal)
        ctx.setStrokeColor(cg(st.accent, 0.9))
        ctx.setLineWidth(max(1, fw * 0.01))
        poly(ctx, ring, close: true)
        ctx.strokePath()
    }

    // 9 Neon Wire: glowing wireframe (outline, brows, eyes, nose, lips, spokes) in the accent colour, with a light trail
    static func neon(_ ctx: CGContext, _ f: LensFace, _ P: (CGPoint) -> CGPoint, _ fw: CGFloat, _ st: LensStyle, trail: [[CGPoint]]) {
        let col = lighter(st.accent, 0.15)
        for (i, t) in trail.dropLast().enumerated() where t.count > 2 {
            ctx.setStrokeColor(cg(col, 0.12 + CGFloat(i) * 0.06))
            ctx.setLineWidth(fw * 0.008)
            poly(ctx, t.map(P))
            ctx.strokePath()
        }
        let ring = outline(f, P)
        let hub = P(f.noseTip)
        var lines: [[CGPoint]] = [ring + [ring.first ?? hub]]
        for r in [f.leftBrow, f.rightBrow, f.nose] where r.count > 1 { lines.append(r.map(P)) }
        for r in [f.leftEye, f.rightEye, f.outerLips, f.innerLips] where r.count > 2 { lines.append(r.map(P) + [P(r[0])]) }
        for (i, p) in ring.enumerated() where i % 2 == 0 { lines.append([hub, p]) }
        for pass in 0..<2 {
            ctx.setStrokeColor(cg(col, pass == 0 ? 0.28 : 1))
            ctx.setLineWidth(pass == 0 ? fw * 0.03 : fw * 0.007)
            if pass == 1 { ctx.setShadow(offset: .zero, blur: fw * 0.03, color: cg(col, 0.9)) }
            for l in lines { poly(ctx, l); ctx.strokePath() }
        }
        ctx.setShadow(offset: .zero, blur: 0)
    }

    // 10 Porcelain: fine hairline cracks over the doll-white skin (the skin itself is done in LensFX)
    static func cracks(_ ctx: CGContext, _ f: LensFace, _ P: (CGPoint) -> CGPoint, _ fw: CGFloat) {
        var seed: UInt64 = 9
        func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1; return CGFloat((seed >> 33) & 0xFFFF) / 65535 }
        ctx.setStrokeColor(UIColor(white: 0.25, alpha: 0.55).cgColor)
        ctx.setLineWidth(max(0.6, fw * 0.003))
        let starts = [P(CGPoint(x: f.box.minX + f.box.width * 0.18, y: f.box.maxY - f.box.height * 0.1)),
                      P(CGPoint(x: f.box.maxX - f.box.width * 0.1, y: f.box.midY)),
                      P(CGPoint(x: f.box.midX + f.box.width * 0.1, y: f.box.minY + f.box.height * 0.08))]
        for s in starts {
            var p = s
            var a = atan2(P(f.center).y - s.y, P(f.center).x - s.x)
            ctx.move(to: p)
            for i in 0..<9 {
                a += (rnd() - 0.5) * 1.1
                p = CGPoint(x: p.x + cos(a) * fw * 0.035, y: p.y + sin(a) * fw * 0.035)
                ctx.addLine(to: p)
                if i == 4 {
                    let b = a + (rnd() > 0.5 ? 0.9 : -0.9)
                    ctx.move(to: p); ctx.addLine(to: CGPoint(x: p.x + cos(b) * fw * 0.07, y: p.y + sin(b) * fw * 0.07)); ctx.move(to: p)
                }
            }
            ctx.strokePath()
        }
        // rosy doll cheeks
        let nose = P(f.noseTip)
        for c in [CGPoint(x: nose.x - fw * 0.22, y: nose.y), CGPoint(x: nose.x + fw * 0.22, y: nose.y)] {
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [UIColor(red: 0.95, green: 0.55, blue: 0.6, alpha: 0.35).cgColor, UIColor(red: 0.95, green: 0.55, blue: 0.6, alpha: 0).cgColor] as CFArray, locations: [0, 1])!
            ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: fw * 0.11, options: [])
        }
    }

    /// The point above the head where a hat / crown sits, and the head's width there.
    static func crownPoint(_ f: LensFace, _ P: (CGPoint) -> CGPoint, _ fw: CGFloat) -> CGPoint {
        let brows = (f.leftBrow + f.rightBrow).map(P)
        let top = brows.map(\.y).max() ?? P(CGPoint(x: f.box.midX, y: f.box.maxY)).y
        let mid = P(f.center)
        let up = CGPoint(x: -sin(f.roll), y: cos(f.roll))
        let d = max(fw * 0.38, top - mid.y + fw * 0.42)
        return CGPoint(x: mid.x + up.x * d, y: mid.y + up.y * d)
    }

    // 12 Crown & Halo: Royal crown, Luxury gold halo, Eid crescent and star, Graduation laurel, a soft halo elsewhere
    static func crown(_ ctx: CGContext, _ f: LensFace, _ P: (CGPoint) -> CGPoint, _ fw: CGFloat, _ st: LensStyle) {
        let c = crownPoint(f, P, fw)
        let gold = UIColor(red: 0.93, green: 0.76, blue: 0.33, alpha: 1)
        rotate(ctx, around: c, by: f.roll) {
            switch st.worldID {
            case "royal", "engagement":
                let w = fw * 0.75, h = fw * 0.42
                let base = CGRect(x: c.x - w / 2, y: c.y - h * 0.15, width: w, height: h * 0.28)
                ctx.setShadow(offset: CGSize(width: 0, height: -fw * 0.01), blur: fw * 0.02, color: UIColor.black.withAlphaComponent(0.4).cgColor)
                ctx.setFillColor(gold.cgColor)
                ctx.fill(base)
                poly(ctx, [CGPoint(x: base.minX, y: base.maxY), CGPoint(x: base.minX + w * 0.1, y: base.maxY + h * 0.7), CGPoint(x: base.minX + w * 0.3, y: base.maxY + h * 0.25),
                           CGPoint(x: c.x, y: base.maxY + h * 0.85), CGPoint(x: base.maxX - w * 0.3, y: base.maxY + h * 0.25), CGPoint(x: base.maxX - w * 0.1, y: base.maxY + h * 0.7),
                           CGPoint(x: base.maxX, y: base.maxY)], close: true)
                ctx.fillPath()
                ctx.setShadow(offset: .zero, blur: 0)
                ctx.setFillColor(cg(st.accent))
                for x in [0.2, 0.5, 0.8] { ctx.fillEllipse(in: CGRect(x: base.minX + w * CGFloat(x) - fw * 0.03, y: base.midY - fw * 0.03, width: fw * 0.06, height: fw * 0.06)) }
            case "eid", "ramadan":
                ctx.setFillColor(gold.cgColor)
                let r = fw * 0.16
                ctx.addEllipse(in: CGRect(x: c.x - r, y: c.y, width: r * 2, height: r * 2))
                ctx.fillPath()
                ctx.setBlendMode(.clear)
                ctx.fillEllipse(in: CGRect(x: c.x - r * 0.55, y: c.y + r * 0.3, width: r * 1.9, height: r * 1.9))
                ctx.setBlendMode(.normal)
                star(ctx, CGPoint(x: c.x + r * 0.9, y: c.y + r * 1.1), r * 0.4, gold)
            case "graduation":
                ctx.setStrokeColor(UIColor(red: 0.55, green: 0.66, blue: 0.3, alpha: 1).cgColor)
                ctx.setFillColor(UIColor(red: 0.6, green: 0.72, blue: 0.32, alpha: 1).cgColor)
                for side in [-1.0, 1.0] {
                    for i in 0..<6 {
                        let a = CGFloat(i) * 0.28
                        let p = CGPoint(x: c.x + CGFloat(side) * cos(a) * fw * 0.36, y: c.y - fw * 0.05 + sin(a) * fw * 0.2)
                        rotate(ctx, around: p, by: CGFloat(side) * (a + 0.6)) {
                            ctx.fillEllipse(in: CGRect(x: p.x - fw * 0.05, y: p.y - fw * 0.022, width: fw * 0.1, height: fw * 0.044))
                        }
                    }
                }
            default:
                let col = st.worldID == "luxury" ? gold : lighter(st.glow, 0.1)
                ctx.setShadow(offset: .zero, blur: fw * 0.05, color: cg(col, 0.9))
                ctx.setStrokeColor(cg(col))
                ctx.setLineWidth(fw * 0.04)
                ctx.strokeEllipse(in: CGRect(x: c.x - fw * 0.36, y: c.y + fw * 0.02, width: fw * 0.72, height: fw * 0.16))
                ctx.setShadow(offset: .zero, blur: 0)
            }
        }
    }

    static func star(_ ctx: CGContext, _ c: CGPoint, _ r: CGFloat, _ col: UIColor) {
        var pts: [CGPoint] = []
        for i in 0..<10 {
            let a = CGFloat(i) / 10 * 2 * .pi + .pi / 2
            let rr = i % 2 == 0 ? r : r * 0.45
            pts.append(CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr))
        }
        ctx.setFillColor(col.cgColor)
        poly(ctx, pts, close: true)
        ctx.fillPath()
    }

    static func heart(_ ctx: CGContext, _ c: CGPoint, _ s: CGFloat, _ col: UIColor) {
        ctx.setFillColor(col.cgColor)
        ctx.move(to: CGPoint(x: c.x, y: c.y - s * 0.55))
        ctx.addCurve(to: CGPoint(x: c.x - s * 0.5, y: c.y + s * 0.15), control1: CGPoint(x: c.x - s * 0.15, y: c.y - s * 0.3), control2: CGPoint(x: c.x - s * 0.55, y: c.y - s * 0.15))
        ctx.addArc(center: CGPoint(x: c.x - s * 0.25, y: c.y + s * 0.2), radius: s * 0.26, startAngle: .pi, endAngle: 0, clockwise: true)
        ctx.addArc(center: CGPoint(x: c.x + s * 0.25, y: c.y + s * 0.2), radius: s * 0.26, startAngle: .pi, endAngle: 0, clockwise: true)
        ctx.addCurve(to: CGPoint(x: c.x, y: c.y - s * 0.55), control1: CGPoint(x: c.x + s * 0.55, y: c.y - s * 0.15), control2: CGPoint(x: c.x + s * 0.15, y: c.y - s * 0.3))
        ctx.fillPath()
    }

    // 13 Specs Shop: six frames (round, square, cat-eye, aviator, star, heart), material from the camera's trim
    static func specs(_ ctx: CGContext, _ f: LensFace, _ P: (CGPoint) -> CGPoint, _ fw: CGFloat, _ st: LensStyle, kind: Int) {
        let l = P(f.leftEyeCenter), r = P(f.rightEyeCenter)
        let mid = CGPoint(x: (l.x + r.x) / 2, y: (l.y + r.y) / 2)
        let d = hypot(r.x - l.x, r.y - l.y)
        let s = d * 0.42
        let frame = kind == 4 ? st.accent : (kind == 5 ? UIColor(red: 0.9, green: 0.3, blue: 0.45, alpha: 1) : st.trim)
        rotate(ctx, around: mid, by: f.roll) {
            let L = CGPoint(x: mid.x - d / 2, y: mid.y), R = CGPoint(x: mid.x + d / 2, y: mid.y)
            ctx.setStrokeColor(lighter(frame, -0.2).cgColor)
            ctx.setLineWidth(max(1.5, d * 0.07))
            ctx.setFillColor(UIColor(white: 0.1, alpha: kind == 3 ? 0.55 : 0.12).cgColor)
            for c in [L, R] {
                let rect = CGRect(x: c.x - s, y: c.y - s * 0.8, width: s * 2, height: s * 1.6)
                switch kind {
                case 0: ctx.addEllipse(in: rect.insetBy(dx: 0, dy: -s * 0.2))
                case 1: ctx.addPath(CGPath(roundedRect: rect, cornerWidth: s * 0.2, cornerHeight: s * 0.2, transform: nil))
                case 2: poly(ctx, [CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY + s * 0.2), CGPoint(x: rect.maxX - s * 0.3, y: rect.minY), CGPoint(x: rect.minX + s * 0.2, y: rect.minY + s * 0.1)], close: true)
                case 3: ctx.addPath(CGPath(roundedRect: rect.insetBy(dx: 0, dy: -s * 0.15), cornerWidth: s * 0.8, cornerHeight: s * 0.9, transform: nil))
                case 4:
                    var pts: [CGPoint] = []
                    for i in 0..<10 { let a = CGFloat(i) / 10 * 2 * .pi + .pi / 2; let rr = i % 2 == 0 ? s * 1.15 : s * 0.55; pts.append(CGPoint(x: c.x + cos(a) * rr, y: c.y + sin(a) * rr)) }
                    poly(ctx, pts, close: true)
                default:
                    ctx.move(to: CGPoint(x: c.x, y: c.y - s * 0.9))
                    ctx.addCurve(to: CGPoint(x: c.x, y: c.y + s * 0.5), control1: CGPoint(x: c.x - s * 1.6, y: c.y), control2: CGPoint(x: c.x - s * 0.6, y: c.y + s * 1.2))
                    ctx.addCurve(to: CGPoint(x: c.x, y: c.y - s * 0.9), control1: CGPoint(x: c.x + s * 0.6, y: c.y + s * 1.2), control2: CGPoint(x: c.x + s * 1.6, y: c.y))
                    ctx.closePath()
                }
                ctx.drawPath(using: .fillStroke)
            }
            ctx.move(to: CGPoint(x: L.x + s, y: mid.y + s * 0.15))
            ctx.addQuadCurve(to: CGPoint(x: R.x - s, y: mid.y + s * 0.15), control: CGPoint(x: mid.x, y: mid.y + s * 0.45))
            ctx.strokePath()
            ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.55).cgColor)
            ctx.setLineWidth(max(1, d * 0.025))
            for c in [L, R] { ctx.move(to: CGPoint(x: c.x - s * 0.5, y: c.y + s * 0.35)); ctx.addLine(to: CGPoint(x: c.x - s * 0.15, y: c.y + s * 0.55)) }
            ctx.strokePath()
        }
    }

    // 14 Hat Rack: knit hat (Christmas), witch hat (Halloween), mortarboard (Graduation), party cone (Birthday),
    // flower crown (Wedding, Engagement), a beanie in the camera's colours elsewhere
    static func hat(_ ctx: CGContext, _ f: LensFace, _ P: (CGPoint) -> CGPoint, _ fw: CGFloat, _ st: LensStyle) {
        let c = crownPoint(f, P, fw)
        let base = CGPoint(x: c.x, y: c.y - fw * 0.12)
        rotate(ctx, around: base, by: f.roll) {
            ctx.setShadow(offset: CGSize(width: 0, height: -fw * 0.015), blur: fw * 0.03, color: UIColor.black.withAlphaComponent(0.35).cgColor)
            switch st.worldID {
            case "halloween":
                ctx.setFillColor(UIColor(white: 0.08, alpha: 1).cgColor)
                ctx.fillEllipse(in: CGRect(x: base.x - fw * 0.65, y: base.y - fw * 0.06, width: fw * 1.3, height: fw * 0.18))
                poly(ctx, [CGPoint(x: base.x - fw * 0.32, y: base.y), CGPoint(x: base.x + fw * 0.32, y: base.y), CGPoint(x: base.x + fw * 0.12, y: base.y + fw * 0.7), CGPoint(x: base.x + fw * 0.35, y: base.y + fw * 0.9)], close: true)
                ctx.fillPath()
                ctx.setFillColor(UIColor(red: 0.9, green: 0.45, blue: 0.1, alpha: 1).cgColor)
                ctx.fill(CGRect(x: base.x - fw * 0.31, y: base.y + fw * 0.04, width: fw * 0.62, height: fw * 0.07))
            case "graduation":
                ctx.setFillColor(UIColor(red: 0.08, green: 0.1, blue: 0.2, alpha: 1).cgColor)
                ctx.fill(CGRect(x: base.x - fw * 0.3, y: base.y - fw * 0.02, width: fw * 0.6, height: fw * 0.16))
                poly(ctx, [CGPoint(x: base.x - fw * 0.62, y: base.y + fw * 0.16), CGPoint(x: base.x, y: base.y + fw * 0.32), CGPoint(x: base.x + fw * 0.62, y: base.y + fw * 0.16), CGPoint(x: base.x, y: base.y + fw * 0.02)], close: true)
                ctx.fillPath()
                ctx.setStrokeColor(UIColor(red: 0.93, green: 0.76, blue: 0.33, alpha: 1).cgColor)
                ctx.setLineWidth(fw * 0.015)
                ctx.move(to: CGPoint(x: base.x, y: base.y + fw * 0.17)); ctx.addLine(to: CGPoint(x: base.x + fw * 0.45, y: base.y + fw * 0.1)); ctx.addLine(to: CGPoint(x: base.x + fw * 0.47, y: base.y - fw * 0.15))
                ctx.strokePath()
            case "birthday":
                let col = st.accent
                ctx.setFillColor(col.cgColor)
                poly(ctx, [CGPoint(x: base.x - fw * 0.26, y: base.y), CGPoint(x: base.x + fw * 0.26, y: base.y), CGPoint(x: base.x, y: base.y + fw * 0.7)], close: true)
                ctx.fillPath()
                ctx.setFillColor(UIColor.white.withAlphaComponent(0.8).cgColor)
                for i in 0..<5 { ctx.fillEllipse(in: CGRect(x: base.x - fw * 0.15 + CGFloat(i % 3) * fw * 0.1, y: base.y + fw * (0.08 + CGFloat(i) * 0.1), width: fw * 0.05, height: fw * 0.05)) }
                ctx.setFillColor(cg(st.glow))
                ctx.fillEllipse(in: CGRect(x: base.x - fw * 0.07, y: base.y + fw * 0.66, width: fw * 0.14, height: fw * 0.14))
            case "wedding", "engagement":
                for i in 0..<9 {
                    let a = CGFloat(i) / 8 * .pi
                    let p = CGPoint(x: base.x - cos(a) * fw * 0.5, y: base.y + sin(a) * fw * 0.08)
                    let petal = i % 2 == 0 ? UIColor(red: 1, green: 0.85, blue: 0.88, alpha: 1) : UIColor.white
                    for k in 0..<5 {
                        let b = CGFloat(k) / 5 * 2 * .pi
                        ctx.setFillColor(petal.cgColor)
                        ctx.fillEllipse(in: CGRect(x: p.x + cos(b) * fw * 0.035 - fw * 0.03, y: p.y + sin(b) * fw * 0.035 - fw * 0.03, width: fw * 0.06, height: fw * 0.06))
                    }
                    ctx.setFillColor(UIColor(red: 0.98, green: 0.8, blue: 0.35, alpha: 1).cgColor)
                    ctx.fillEllipse(in: CGRect(x: p.x - fw * 0.02, y: p.y - fw * 0.02, width: fw * 0.04, height: fw * 0.04))
                }
            default:
                // knit beanie (Christmas red with white rib and pompom; other worlds take their accent)
                let col = st.worldID == "christmas" ? UIColor(red: 0.72, green: 0.12, blue: 0.16, alpha: 1) : st.accent
                ctx.setFillColor(col.cgColor)
                ctx.addArc(center: CGPoint(x: base.x, y: base.y + fw * 0.05), radius: fw * 0.42, startAngle: 0, endAngle: .pi, clockwise: false)
                ctx.fillPath()
                ctx.setShadow(offset: .zero, blur: 0)
                ctx.setStrokeColor(lighter(col, -0.15).cgColor)
                ctx.setLineWidth(fw * 0.012)
                for i in -3...3 { ctx.move(to: CGPoint(x: base.x + CGFloat(i) * fw * 0.1, y: base.y + fw * 0.1)); ctx.addLine(to: CGPoint(x: base.x + CGFloat(i) * fw * 0.08, y: base.y + fw * 0.38)) }
                ctx.strokePath()
                ctx.setFillColor((st.worldID == "christmas" ? UIColor.white : st.cream).cgColor)
                ctx.addPath(CGPath(roundedRect: CGRect(x: base.x - fw * 0.46, y: base.y - fw * 0.04, width: fw * 0.92, height: fw * 0.14), cornerWidth: fw * 0.06, cornerHeight: fw * 0.06, transform: nil))
                ctx.fillPath()
                ctx.fillEllipse(in: CGRect(x: base.x - fw * 0.09, y: base.y + fw * 0.4, width: fw * 0.18, height: fw * 0.18))
            }
            ctx.setShadow(offset: .zero, blur: 0)
        }
    }

    // 16 Snow Globe: the glass dome around the head (reflection + rim); the flakes are particles
    static func dome(_ ctx: CGContext, _ f: LensFace, _ P: (CGPoint) -> CGPoint, _ fw: CGFloat, _ st: LensStyle) {
        let c = P(f.center)
        let r = fw * 1.05
        ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.35).cgColor)
        ctx.setLineWidth(fw * 0.02)
        ctx.strokeEllipse(in: CGRect(x: c.x - r, y: c.y - r * 0.9, width: r * 2, height: r * 2))
        ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.6).cgColor)
        ctx.setLineWidth(fw * 0.035)
        ctx.addArc(center: CGPoint(x: c.x, y: c.y + r * 0.1), radius: r * 0.9, startAngle: .pi * 0.62, endAngle: .pi * 0.85, clockwise: false)
        ctx.strokePath()
    }

    static func particles(_ ctx: CGContext, _ sim: LensSim, _ size: CGSize, _ st: LensStyle, hearts: Bool) {
        for p in sim.particles {
            let c = CGPoint(x: p.p.x * size.width, y: p.p.y * size.height)
            let s = p.size * size.width
            let alpha = CGFloat(min(1, p.life / 0.6))
            if hearts {
                let cols = [st.accent, UIColor(red: 0.95, green: 0.35, blue: 0.5, alpha: 1), lighter(st.accent, 0.2)]
                rotate(ctx, around: c, by: CGFloat(sin(p.spin)) * 0.3) { heart(ctx, c, s, cols[p.hue % 3].withAlphaComponent(alpha)) }
            } else {
                switch st.worldID {
                case "birthday":
                    let cols = [st.accent, st.glow, UIColor(red: 0.4, green: 0.7, blue: 0.95, alpha: 1)]
                    rotate(ctx, around: c, by: CGFloat(p.spin)) {
                        ctx.setFillColor(cols[p.hue % 3].withAlphaComponent(alpha).cgColor)
                        ctx.fill(CGRect(x: c.x - s, y: c.y - s * 0.4, width: s * 2, height: s * 0.8))
                    }
                case "newyear":
                    star(ctx, c, s * 1.2, UIColor(red: 1, green: 0.85, blue: 0.4, alpha: alpha))
                case "wedding", "engagement":
                    rotate(ctx, around: c, by: CGFloat(p.spin)) {
                        ctx.setFillColor(UIColor(red: 1, green: 0.84, blue: 0.88, alpha: alpha).cgColor)
                        ctx.fillEllipse(in: CGRect(x: c.x - s * 1.2, y: c.y - s * 0.6, width: s * 2.4, height: s * 1.2))
                    }
                default:
                    ctx.setFillColor(UIColor.white.withAlphaComponent(0.9 * alpha).cgColor)
                    ctx.fillEllipse(in: CGRect(x: c.x - s, y: c.y - s, width: s * 2, height: s * 2))
                }
            }
        }
    }
}
