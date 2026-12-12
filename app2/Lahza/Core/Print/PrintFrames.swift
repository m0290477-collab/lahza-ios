import SwiftUI
import UIKit

/// Build 18 (owner): the selected camera decides the print frame everywhere (the print coming out, the album,
/// the viewer, sharing and the file saved to Photos). Each camera gets its own original frame: paper tinted from
/// its body, its own pattern and a small "lahza" mark in the camera's accent. The frame is stored with every
/// print, so old prints keep theirs (prints made before build 18 keep the plain white frame).
struct PrintFrame: Codable, Equatable, Hashable {
    var paper: RGB
    var paper2: RGB
    var accent: RGB
    var mark: RGB
    var pattern: String

    /// The white frame every print had before build 18.
    static let classic = PrintFrame(paper: RGB(1, 1, 1), paper2: RGB(0.97, 0.965, 0.955), accent: RGB(0.85, 0.85, 0.85),
                                    mark: RGB(0.75, 0.72, 0.70), pattern: "classic")

    var isClassic: Bool { pattern == "classic" }
    var isDark: Bool { paper.luma < 0.35 }

    /// The frame for a camera world (its body colour, trim and controls; Customize colours included when it is
    /// the current camera).
    static func forWorld(_ w: ThemeWorld) -> PrintFrame {
        let cur = WorldStore.shared.world.id == w.id
        func c(_ s: PaintSlot) -> RGB { cur ? WorldStore.shared.color(s) : WorldStore.base(w, s) }
        let body = c(.body)
        let pattern = w.group == .classic ? "band" : w.id
        if body.luma < 0.32 {
            // dark cameras: a deep frame in the body colour, the trim / buttons colour as the mark
            var acc = c(.trim)
            if acc.contrast(body) < 3 { acc = c(.lens) }
            if acc.contrast(body) < 3 { acc = c(.buttons) }
            return PrintFrame(paper: body.tone(0.07), paper2: body.tone(-0.18), accent: acc, mark: acc, pattern: pattern)
        }
        let paper = body.tone(0.55)
        var acc = c(.lens)
        if acc.contrast(paper) < 1.6 { acc = c(.trim) }
        if acc.contrast(paper) < 1.6 { acc = body.tone(-0.35) }
        var mark = body.tone(-0.5)
        for _ in 0..<12 where mark.contrast(paper) < 4.5 { mark = mark.mixed(RGB(0.12, 0.10, 0.10), 0.2) }
        return PrintFrame(paper: paper, paper2: body.tone(0.38), accent: acc, mark: mark, pattern: pattern)
    }

    /// What a new print gets now: the camera's frame, or the white one when "Camera frames" is off.
    static var current: PrintFrame {
        let on = UserDefaults.standard.object(forKey: "themedFrames") as? Bool ?? true
        return on ? forWorld(WorldStore.shared.world) : .classic
    }
}

/// Draws a print card (frame + empty picture window). The same drawing serves the screen and the exports.
enum PrintFrameArt {
    private static var cache: [String: UIImage] = [:]
    private static var order: [String] = []

    /// The card at `width` points (cached; drawn once per frame and size).
    static func card(_ f: PrintFrame, width: CGFloat, scale: CGFloat = 0) -> UIImage {
        let sc = scale > 0 ? scale : min(3, UIScreen.main.scale)
        let key = "\(f.hashValue)-\(Int(width.rounded()))-\(sc)"
        if let c = cache[key] { return c }
        let size = PrintGeo.size(width)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = sc
        fmt.opaque = false
        let img = UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            draw(f, in: ctx.cgContext, size: size)
        }
        cache[key] = img
        order.append(key)
        if order.count > 40 { cache[order.removeFirst()] = nil }
        return img
    }

    /// Paper, pattern, picture window and the mark, in a card of `size` (width w, height 1.15 w).
    static func draw(_ f: PrintFrame, in c: CGContext, size: CGSize) {
        let w = size.width
        let rect = CGRect(origin: .zero, size: size)
        let card = UIBezierPath(roundedRect: rect, cornerRadius: w * 0.025)
        c.saveGState()
        card.addClip()
        let cs = CGColorSpaceCreateDeviceRGB()
        if let g = CGGradient(colorsSpace: cs, colors: [f.paper.ui.cgColor, f.paper2.ui.cgColor] as CFArray, locations: [0, 1]) {
            // build 27: fill the whole card (without these options the bottom-right corner past the gradient's end
            // line stayed empty: the diagonal "cut" the owner saw on every print)
            c.drawLinearGradient(g, start: .zero, end: CGPoint(x: w * 0.3, y: size.height), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        if !f.isClassic {
            pattern(f, c, size)
            grain(f, c, size)
        }
        c.restoreGState()
        // picture window (the photo is drawn over it)
        let win = PrintGeo.window(w)
        UIColor(red: 0.36, green: 0.33, blue: 0.36, alpha: 1).setFill()
        c.fill(win)
        if !f.isClassic {
            // a thin inner rule around the window in the accent, and the mark in the bottom margin
            c.setStrokeColor(f.accent.ui.withAlphaComponent(f.isDark ? 0.85 : 0.7).cgColor)
            c.setLineWidth(max(1, w * 0.004))
            c.stroke(win.insetBy(dx: -w * 0.012, dy: -w * 0.012))
            mark(f, c, size)
        }
        UIColor(white: 0, alpha: f.isDark ? 0.25 : 0.06).setStroke()
        card.lineWidth = max(1, w / 360)
        card.stroke()
    }

    private static func mark(_ f: PrintFrame, _ c: CGContext, _ size: CGSize) {
        let w = size.width
        let top = PrintGeo.window(w).maxY
        let midY = top + (size.height - top) / 2
        let font = UIFont.systemFont(ofSize: w * 0.055, weight: .heavy)
        let rounded = font.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: w * 0.055) } ?? font
        let attrs: [NSAttributedString.Key: Any] = [.font: rounded, .foregroundColor: f.mark.ui, .kern: w * 0.002]
        // build 27 (owner): no "lahza" wordmark on people's prints; only the small accent badge stays
        _ = attrs
        // a small accent badge on the left: dot + bar
        let d = w * 0.032
        c.setFillColor(f.accent.ui.cgColor)
        c.fillEllipse(in: CGRect(x: w * PrintGeo.inset, y: midY - d / 2, width: d, height: d))
        c.fill(CGRect(x: w * PrintGeo.inset + d * 1.4, y: midY - d * 0.14, width: w * 0.09, height: d * 0.28))
    }

    /// Fine paper grain (deterministic).
    private static func grain(_ f: PrintFrame, _ c: CGContext, _ size: CGSize) {
        var rng = SeededRNG(seed: 7)
        let n = Int(size.width * size.height / 900)
        let dark = f.isDark
        for _ in 0..<n {
            let x = CGFloat(rng.next01()) * size.width, y = CGFloat(rng.next01()) * size.height
            let a = CGFloat(0.03 + 0.05 * rng.next01())
            c.setFillColor((dark ? UIColor.white : UIColor.black).withAlphaComponent(a).cgColor)
            let r = size.width * 0.0025
            c.fill(CGRect(x: x, y: y, width: r, height: r))
        }
    }

    private static func pattern(_ f: PrintFrame, _ c: CGContext, _ size: CGSize) {
        let w = size.width, h = size.height
        var rng = SeededRNG(seed: f.pattern.unicodeScalars.reduce(UInt64(11)) { $0 &* 31 &+ UInt64($1.value) })
        let acc = f.accent.ui
        let mk = f.mark.ui
        func rnd(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * CGFloat(rng.next01()) }
        switch f.pattern {
        case "funny":
            // confetti
            let cols: [UIColor] = [acc, UIColor(red: 1, green: 0.37, blue: 0.64, alpha: 1), UIColor(red: 1, green: 0.48, blue: 0.1, alpha: 1), mk]
            for i in 0..<90 {
                c.saveGState()
                let x = rnd(0, w), y = rnd(0, h)
                c.translateBy(x: x, y: y)
                c.rotate(by: rnd(0, .pi))
                c.setFillColor(cols[i % cols.count].withAlphaComponent(0.6).cgColor)
                let s = w * rnd(0.01, 0.018)
                c.fill(CGRect(x: -s, y: -s * 0.35, width: s * 2, height: s * 0.7))
                c.restoreGState()
            }
        case "love":
            for _ in 0..<44 {
                let s = w * rnd(0.018, 0.034)
                heart(c, center: CGPoint(x: rnd(0, w), y: rnd(0, h)), size: s, color: acc.withAlphaComponent(rnd(0.25, 0.5)))
            }
        case "rage":
            c.setLineCap(.round)
            for _ in 0..<60 {
                let x = rnd(-w * 0.1, w), y = rnd(0, h), l = w * rnd(0.04, 0.14)
                c.setStrokeColor(acc.withAlphaComponent(rnd(0.12, 0.3)).cgColor)
                c.setLineWidth(w * rnd(0.002, 0.005))
                c.move(to: CGPoint(x: x, y: y)); c.addLine(to: CGPoint(x: x + l, y: y - l * 0.55)); c.strokePath()
            }
        case "luxury":
            // gold double rule + fine gold dust
            c.setStrokeColor(acc.withAlphaComponent(0.9).cgColor)
            c.setLineWidth(w * 0.004)
            c.stroke(CGRect(origin: .zero, size: CGSize(width: w, height: h)).insetBy(dx: w * 0.022, dy: w * 0.022))
            c.setLineWidth(w * 0.0018)
            c.stroke(CGRect(origin: .zero, size: CGSize(width: w, height: h)).insetBy(dx: w * 0.034, dy: w * 0.034))
            for _ in 0..<500 {
                c.setFillColor(acc.withAlphaComponent(rnd(0.1, 0.4)).cgColor)
                let r = w * rnd(0.002, 0.004)
                c.fillEllipse(in: CGRect(x: rnd(0, w), y: rnd(0, h), width: r, height: r))
            }
        case "royal", "mystery":
            for _ in 0..<(f.pattern == "royal" ? 34 : 70) {
                star(c, center: CGPoint(x: rnd(0, w), y: rnd(0, h)), r: w * rnd(0.008, 0.02),
                     color: (f.pattern == "royal" ? acc : UIColor.white).withAlphaComponent(rnd(0.35, 0.75)))
            }
        case "horror":
            for _ in 0..<220 {
                let r = w * rnd(0.003, 0.02)
                c.setFillColor(UIColor.black.withAlphaComponent(rnd(0.08, 0.25)).cgColor)
                c.fillEllipse(in: CGRect(x: rnd(0, w), y: rnd(0, h), width: r, height: r * rnd(0.6, 1.4)))
            }
            // drips from the top edge
            c.setFillColor(acc.withAlphaComponent(0.45).cgColor)
            for _ in 0..<7 {
                let x = rnd(w * 0.05, w * 0.95), len = h * rnd(0.02, 0.06), ww = w * rnd(0.01, 0.02)
                c.fill(CGRect(x: x, y: 0, width: ww, height: len))
                c.fillEllipse(in: CGRect(x: x - ww * 0.2, y: len - ww * 0.6, width: ww * 1.4, height: ww * 1.4))
            }
        case "party":
            let cols: [UIColor] = [acc, UIColor(red: 1, green: 0.18, blue: 0.6, alpha: 1), UIColor(red: 1, green: 0.88, blue: 0.3, alpha: 1)]
            for i in 0..<50 {
                let r = w * rnd(0.01, 0.03)
                c.setFillColor(cols[i % 3].withAlphaComponent(rnd(0.35, 0.7)).cgColor)
                c.fillEllipse(in: CGRect(x: rnd(0, w), y: rnd(0, h), width: r, height: r))
            }
        case "nostalgia":
            c.setLineWidth(w * 0.0015)
            for _ in 0..<160 {
                let x = rnd(0, w), y = rnd(0, h), l = w * rnd(0.01, 0.04), a = rnd(0, .pi)
                c.setStrokeColor(mk.withAlphaComponent(0.12).cgColor)
                c.move(to: CGPoint(x: x, y: y)); c.addLine(to: CGPoint(x: x + cos(a) * l, y: y + sin(a) * l)); c.strokePath()
            }
        case "chill":
            c.setLineWidth(w * 0.004)
            c.setStrokeColor(acc.withAlphaComponent(0.3).cgColor)
            var y: CGFloat = w * 0.03
            while y < h {
                c.move(to: CGPoint(x: 0, y: y))
                var x: CGFloat = 0
                while x < w { c.addQuadCurve(to: CGPoint(x: x + w * 0.08, y: y), control: CGPoint(x: x + w * 0.04, y: y - w * 0.018)); x += w * 0.08 }
                c.strokePath()
                y += w * 0.07
            }
        case "sad":
            c.setLineCap(.round)
            c.setLineWidth(w * 0.003)
            for _ in 0..<110 {
                let x = rnd(0, w), y = rnd(0, h), l = w * rnd(0.015, 0.035)
                c.setStrokeColor(mk.withAlphaComponent(rnd(0.12, 0.25)).cgColor)
                c.move(to: CGPoint(x: x, y: y)); c.addLine(to: CGPoint(x: x - l * 0.3, y: y + l)); c.strokePath()
            }
        case "energy":
            c.setFillColor(mk.withAlphaComponent(0.14).cgColor)
            var x: CGFloat = -h
            while x < w {
                c.move(to: CGPoint(x: x, y: h)); c.addLine(to: CGPoint(x: x + w * 0.05, y: h))
                c.addLine(to: CGPoint(x: x + w * 0.05 + h, y: 0)); c.addLine(to: CGPoint(x: x + h, y: 0)); c.closePath(); c.fillPath()
                x += w * 0.13
            }
        case "christmas":
            // snowflakes on cranberry paper, a pine-green ribbon across the bottom margin with a gold bow dot
            c.setLineCap(.round)
            for _ in 0..<38 {
                let cx = rnd(0, w), cy = rnd(0, h), R = w * rnd(0.01, 0.022)
                c.setStrokeColor(UIColor.white.withAlphaComponent(rnd(0.35, 0.7)).cgColor)
                c.setLineWidth(max(1, w * 0.0025))
                for k in 0..<6 {
                    let a = CGFloat(k) * .pi / 3
                    c.move(to: CGPoint(x: cx, y: cy)); c.addLine(to: CGPoint(x: cx + R * cos(a), y: cy + R * sin(a)))
                }
                c.strokePath()
            }
            let top = PrintGeo.window(w).maxY + w * 0.035
            c.setFillColor(UIColor(red: 0.12, green: 0.36, blue: 0.24, alpha: 0.85).cgColor)
            c.fill(CGRect(x: 0, y: top, width: w, height: w * 0.022))
        case "ramadan":
            // gold eight-point stars and a crescent on midnight paper
            for _ in 0..<26 {
                let R = w * rnd(0.012, 0.026)
                let rect = CGRect(x: rnd(0, w) - R, y: rnd(0, h) - R, width: R * 2, height: R * 2)
                c.setFillColor(acc.withAlphaComponent(rnd(0.3, 0.6)).cgColor)
                c.addPath(EightStar().path(in: rect).cgPath); c.fillPath()
            }
            let top = PrintGeo.window(w).maxY
            let R = w * 0.05
            c.setFillColor(acc.withAlphaComponent(0.9).cgColor)
            c.addPath(Crescent().path(in: CGRect(x: w * PrintGeo.inset + w * 0.12, y: top + (h - top) / 2 - R, width: R * 2, height: R * 2)).cgPath)
            c.fillPath()
        case "birthday":
            // sprinkles and a bunting line along the top edge
            let cols: [UIColor] = [UIColor(red: 1, green: 0.36, blue: 0.6, alpha: 1), UIColor(red: 1, green: 0.82, blue: 0.25, alpha: 1),
                                   UIColor(red: 0.45, green: 0.78, blue: 0.95, alpha: 1), UIColor(red: 0.7, green: 0.55, blue: 1, alpha: 1)]
            c.setLineCap(.round)
            for i in 0..<120 {
                let x = rnd(0, w), y = rnd(0, h), a = rnd(0, .pi), l = w * rnd(0.012, 0.02)
                c.setStrokeColor(cols[i % cols.count].withAlphaComponent(0.85).cgColor)
                c.setLineWidth(w * 0.006)
                c.move(to: CGPoint(x: x, y: y)); c.addLine(to: CGPoint(x: x + cos(a) * l, y: y + sin(a) * l)); c.strokePath()
            }
        case "eid":
            // gold crescents and dots on mint paper
            for _ in 0..<16 {
                let R = w * rnd(0.014, 0.026)
                c.setFillColor(acc.withAlphaComponent(rnd(0.35, 0.6)).cgColor)
                c.addPath(Crescent().path(in: CGRect(x: rnd(0, w) - R, y: rnd(0, h) - R, width: R * 2, height: R * 2)).cgPath); c.fillPath()
            }
            for _ in 0..<40 {
                let d = w * rnd(0.004, 0.008)
                c.setFillColor(acc.withAlphaComponent(rnd(0.25, 0.45)).cgColor)
                c.fillEllipse(in: CGRect(x: rnd(0, w), y: rnd(0, h), width: d, height: d))
            }
        case "wedding":
            // blossoms and seed pearls on ivory paper
            c.setLineWidth(max(0.8, w * 0.002))
            for _ in 0..<18 {
                let R = w * rnd(0.016, 0.028)
                c.setStrokeColor(acc.withAlphaComponent(rnd(0.35, 0.55)).cgColor)
                c.addPath(Blossom().path(in: CGRect(x: rnd(0, w) - R, y: rnd(0, h) - R, width: R * 2, height: R * 2)).cgPath); c.strokePath()
            }
            for _ in 0..<30 {
                let d = w * rnd(0.006, 0.01)
                c.setFillColor(UIColor.white.cgColor)
                c.fillEllipse(in: CGRect(x: rnd(0, w), y: rnd(0, h), width: d, height: d))
            }
        case "newyear":
            // gold and silver confetti on midnight paper
            let cols: [UIColor] = [UIColor(red: 0.95, green: 0.76, blue: 0.31, alpha: 1), UIColor(red: 0.85, green: 0.86, blue: 0.9, alpha: 1)]
            c.setLineCap(.round)
            for i in 0..<90 {
                let x = rnd(0, w), y = rnd(0, h), a = rnd(0, .pi), l = w * rnd(0.01, 0.018)
                c.setStrokeColor(cols[i % 2].withAlphaComponent(rnd(0.45, 0.8)).cgColor)
                c.setLineWidth(w * 0.005)
                c.move(to: CGPoint(x: x, y: y)); c.addLine(to: CGPoint(x: x + cos(a) * l, y: y + sin(a) * l)); c.strokePath()
            }
        case "kids":
            // crayon zigzags in four colours
            let cols: [UIColor] = [UIColor(red: 1, green: 0.29, blue: 0.24, alpha: 1), UIColor(red: 1, green: 0.78, blue: 0.15, alpha: 1),
                                   UIColor(red: 0.18, green: 0.49, blue: 0.96, alpha: 1), UIColor(red: 0.24, green: 0.72, blue: 0.4, alpha: 1)]
            c.setLineCap(.round); c.setLineJoin(.round)
            for i in 0..<22 {
                let x = rnd(-w * 0.05, w), y = rnd(0, h), l = w * rnd(0.05, 0.09), zz = w * 0.012
                c.setStrokeColor(cols[i % cols.count].withAlphaComponent(rnd(0.45, 0.7)).cgColor)
                c.setLineWidth(w * 0.006)
                c.move(to: CGPoint(x: x, y: y))
                for j in 1...5 { c.addLine(to: CGPoint(x: x + l * CGFloat(j) / 5, y: y + (j % 2 == 0 ? 0 : zz))) }
                c.strokePath()
            }
        case "graduation":
            // gold stars on navy paper
            for _ in 0..<22 {
                star(c, center: CGPoint(x: rnd(0, w), y: rnd(0, h)), r: w * rnd(0.008, 0.018), color: acc.withAlphaComponent(rnd(0.4, 0.75)))
            }
        case "engagement":
            // small hearts and sparkles on blush paper
            for _ in 0..<16 {
                heart(c, center: CGPoint(x: rnd(0, w), y: rnd(0, h)), size: w * rnd(0.016, 0.028), color: acc.withAlphaComponent(rnd(0.3, 0.55)))
            }
            for _ in 0..<14 {
                let s = w * rnd(0.014, 0.026)
                c.setFillColor(UIColor.white.withAlphaComponent(rnd(0.6, 0.9)).cgColor)
                c.addPath(StarShape(points: 4, inner: 0.25).path(in: CGRect(x: rnd(0, w), y: rnd(0, h), width: s, height: s)).cgPath); c.fillPath()
            }
        case "halloween":
            // bats and a cobweb corner on pumpkin paper
            c.setStrokeColor(UIColor(red: 0.11, green: 0.08, blue: 0.13, alpha: 0.35).cgColor)
            c.setLineWidth(max(1, w * 0.0018))
            let o = CGPoint(x: w, y: 0)
            for k in 0...6 {
                let a = CGFloat.pi * (0.5 + 0.5 * CGFloat(k) / 6)
                c.move(to: o); c.addLine(to: CGPoint(x: o.x + cos(a) * w * 0.3, y: o.y + sin(a) * w * 0.3))
            }
            for rr in stride(from: w * 0.06, through: w * 0.28, by: w * 0.055) {
                c.move(to: CGPoint(x: o.x, y: o.y + rr))
                for k in 1...6 {
                    let a = CGFloat.pi * (0.5 + 0.5 * CGFloat(k) / 6)
                    c.addLine(to: CGPoint(x: o.x + cos(a) * rr, y: o.y + sin(a) * rr))
                }
            }
            c.strokePath()
            for _ in 0..<9 {
                let bw = w * rnd(0.05, 0.08)
                let rect = CGRect(x: rnd(0, w - bw), y: rnd(0, h), width: bw, height: bw * 0.42)
                c.setFillColor(UIColor(red: 0.11, green: 0.08, blue: 0.13, alpha: rnd(0.4, 0.7)).cgColor)
                c.addPath(BatShape().path(in: rect).cgPath)
                c.fillPath()
            }
        default:
            // classic colourways: an accent band across the bottom margin, two pin stripes
            let top = PrintGeo.window(w).maxY + w * 0.03
            c.setFillColor(acc.withAlphaComponent(0.22).cgColor)
            c.fill(CGRect(x: 0, y: top, width: w, height: h - top))
            c.setFillColor(acc.withAlphaComponent(0.55).cgColor)
            c.fill(CGRect(x: 0, y: top, width: w, height: w * 0.006))
            c.fill(CGRect(x: 0, y: top + w * 0.012, width: w, height: w * 0.003))
        }
    }

    private static func heart(_ c: CGContext, center p: CGPoint, size s: CGFloat, color: UIColor) {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: p.x, y: p.y + s * 0.35))
        path.addCurve(to: CGPoint(x: p.x - s * 0.5, y: p.y - s * 0.1), controlPoint1: CGPoint(x: p.x - s * 0.2, y: p.y + s * 0.15), controlPoint2: CGPoint(x: p.x - s * 0.5, y: p.y + s * 0.1))
        path.addArc(withCenter: CGPoint(x: p.x - s * 0.25, y: p.y - s * 0.12), radius: s * 0.25, startAngle: .pi, endAngle: 0, clockwise: true)
        path.addArc(withCenter: CGPoint(x: p.x + s * 0.25, y: p.y - s * 0.12), radius: s * 0.25, startAngle: .pi, endAngle: 0, clockwise: true)
        path.addCurve(to: CGPoint(x: p.x, y: p.y + s * 0.35), controlPoint1: CGPoint(x: p.x + s * 0.5, y: p.y + s * 0.1), controlPoint2: CGPoint(x: p.x + s * 0.2, y: p.y + s * 0.15))
        path.close()
        c.setFillColor(color.cgColor)
        c.addPath(path.cgPath)
        c.fillPath()
    }

    private static func star(_ c: CGContext, center p: CGPoint, r: CGFloat, color: UIColor) {
        c.setFillColor(color.cgColor)
        c.move(to: CGPoint(x: p.x, y: p.y - r))
        c.addQuadCurve(to: CGPoint(x: p.x + r, y: p.y), control: CGPoint(x: p.x + r * 0.15, y: p.y - r * 0.15))
        c.addQuadCurve(to: CGPoint(x: p.x, y: p.y + r), control: CGPoint(x: p.x + r * 0.15, y: p.y + r * 0.15))
        c.addQuadCurve(to: CGPoint(x: p.x - r, y: p.y), control: CGPoint(x: p.x - r * 0.15, y: p.y + r * 0.15))
        c.addQuadCurve(to: CGPoint(x: p.x, y: p.y - r), control: CGPoint(x: p.x - r * 0.15, y: p.y - r * 0.15))
        c.fillPath()
    }
}

/// Small deterministic generator for the art (same picture every time).
struct SeededRNG {
    private var s: UInt64
    init(seed: UInt64) { s = seed &* 0x9E3779B97F4A7C15 &+ 1 }
    mutating func next() -> UInt64 {
        s &+= 0x9E3779B97F4A7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func next01() -> Double { Double(next() >> 11) / Double(1 << 53) }
}
