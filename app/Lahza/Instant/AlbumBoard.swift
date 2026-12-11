import SwiftUI
import UIKit

/// Build 18 (owner): the album board follows the selected camera. Every camera has its own original surface,
/// drawn once in code (no photos, no third-party art) and cached: a texture, a light from above and a soft
/// vignette for depth. The header and the empty-album note sit on dark glass chips so they read on any board.
enum BoardArt {
    /// The board kind for a camera: its mood (or occasion), else the classic cork board tinted by the body.
    static func kind(for t: CameraTheme) -> String { t.mood?.rawValue ?? "classic" }

    private static var cache: [String: UIImage] = [:]

    /// Fixed design size in points; the view scales it to fill the board (aspect fill).
    static let design = CGSize(width: 390, height: 844)

    static func image(for t: CameraTheme) -> UIImage {
        let k = kind(for: t)
        let tint = t.rgb(.body)
        let key = k == "classic" ? "classic-\(Int(tint.r * 255))-\(Int(tint.g * 255))-\(Int(tint.b * 255))" : k
        if let c = cache[key] { return c }
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 2
        fmt.opaque = true
        let img = UIGraphicsImageRenderer(size: design, format: fmt).image { ctx in
            draw(k, tint: tint, accent: t.rgb(.buttons), in: ctx.cgContext, size: design)
            // build 23 (owner: "kids' app"): calm every board into a grown-up surface: 40 % less saturation and a
            // soft graphite veil, so the prints are the brightest thing on screen
            let c = ctx.cgContext, r = CGRect(origin: .zero, size: design)
            c.saveGState()
            c.setBlendMode(.saturation); c.setFillColor(UIColor(white: 0.5, alpha: 0.4).cgColor); c.fill(r)
            c.setBlendMode(.normal); c.setFillColor(UIColor(red: 0.06, green: 0.06, blue: 0.065, alpha: 0.22).cgColor); c.fill(r)
            c.restoreGState()
        }
        if cache.count > 3 { cache.removeAll() } // health audit: each board is ~5 MB decoded (was up to 9 kept)
        cache[key] = img
        return img
    }

    /// Dark boards get the light print shadows tuned down and the pins brightened (used by the view).
    static func isDark(_ t: CameraTheme) -> Bool {
        switch kind(for: t) {
        case "love", "chill", "sad", "funny", "nostalgia", "classic", "birthday", "eid", "wedding", "kids", "engagement": return false
        default: return true
        }
    }

    // MARK: drawing

    private static func fillGradient(_ c: CGContext, _ size: CGSize, _ a: RGB, _ b: RGB) {
        let cs = CGColorSpaceCreateDeviceRGB()
        if let g = CGGradient(colorsSpace: cs, colors: [a.ui.cgColor, b.ui.cgColor] as CFArray, locations: [0, 1]) {
            c.drawLinearGradient(g, start: .zero, end: CGPoint(x: size.width * 0.25, y: size.height), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
    }

    private static func radial(_ c: CGContext, center: CGPoint, radius: CGFloat, color: UIColor, alpha: CGFloat) {
        let cs = CGColorSpaceCreateDeviceRGB()
        if let g = CGGradient(colorsSpace: cs, colors: [color.withAlphaComponent(alpha).cgColor, color.withAlphaComponent(0).cgColor] as CFArray,
                              locations: [0, 1]) {
            c.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
        }
    }

    /// Fine noise grain so flat colours never look like a vector fill.
    private static func grain(_ c: CGContext, _ size: CGSize, _ rng: inout SeededRNG, count: Int, light: Bool, alpha: ClosedRange<Double>, dot: CGFloat = 0.9) {
        for _ in 0..<count {
            let x = CGFloat(rng.next01()) * size.width, y = CGFloat(rng.next01()) * size.height
            let a = alpha.lowerBound + (alpha.upperBound - alpha.lowerBound) * rng.next01()
            c.setFillColor((light ? UIColor.white : UIColor.black).withAlphaComponent(a).cgColor)
            c.fill(CGRect(x: x, y: y, width: dot, height: dot))
        }
    }

    static func draw(_ kind: String, tint: RGB, accent: RGB, in c: CGContext, size: CGSize) {
        let w = size.width, h = size.height
        var rng = SeededRNG(seed: kind.unicodeScalars.reduce(UInt64(5)) { $0 &* 33 &+ UInt64($1.value) })
        func r(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * CGFloat(rng.next01()) }

        switch kind {
        case "love":
            // pink linen: warp and weft threads with slubs
            fillGradient(c, size, hexRGB(0xF9D3DF), hexRGB(0xEFB2C6))
            c.setLineWidth(0.6)
            var y: CGFloat = 0
            while y < h { c.setStrokeColor(UIColor.white.withAlphaComponent(r(0.05, 0.16)).cgColor); c.move(to: CGPoint(x: 0, y: y)); c.addLine(to: CGPoint(x: w, y: y + r(-0.6, 0.6))); c.strokePath(); y += r(1.4, 2.2) }
            var x: CGFloat = 0
            while x < w { c.setStrokeColor(UIColor(red: 0.6, green: 0.2, blue: 0.3, alpha: r(0.03, 0.09)).cgColor); c.move(to: CGPoint(x: x, y: 0)); c.addLine(to: CGPoint(x: x + r(-0.6, 0.6), y: h)); c.strokePath(); x += r(1.4, 2.2) }
            for _ in 0..<160 {
                c.setFillColor(UIColor.white.withAlphaComponent(r(0.08, 0.2)).cgColor)
                c.fill(CGRect(x: r(0, w), y: r(0, h), width: r(4, 14), height: 0.8))
            }
            grain(c, size, &rng, count: 9000, light: false, alpha: 0.02...0.06)
        case "rage":
            // charred steel plate: brushed streaks, scratches, rivets, an ember glow from below
            fillGradient(c, size, hexRGB(0x2A2224), hexRGB(0x151012))
            for _ in 0..<900 {
                let y = r(0, h)
                c.setStrokeColor(UIColor.white.withAlphaComponent(r(0.01, 0.05)).cgColor)
                c.setLineWidth(r(0.3, 0.9))
                c.move(to: CGPoint(x: r(-40, w), y: y)); c.addLine(to: CGPoint(x: r(0, w + 40), y: y + r(-1, 1))); c.strokePath()
            }
            c.setLineCap(.round)
            for _ in 0..<60 {
                let x = r(0, w), y = r(0, h), l = r(10, 60), a = r(-0.5, 0.5)
                c.setStrokeColor(UIColor.white.withAlphaComponent(r(0.05, 0.16)).cgColor)
                c.setLineWidth(r(0.4, 1.0))
                c.move(to: CGPoint(x: x, y: y)); c.addLine(to: CGPoint(x: x + cos(a) * l, y: y + sin(a) * l)); c.strokePath()
            }
            radial(c, center: CGPoint(x: w * 0.5, y: h * 1.08), radius: h * 0.55, color: UIColor(red: 0.85, green: 0.15, blue: 0.1, alpha: 1), alpha: 0.42)
            for yy in stride(from: CGFloat(18), to: h, by: 120) {
                for xx in [CGFloat(14), w - 14] {
                    c.setFillColor(UIColor.black.withAlphaComponent(0.5).cgColor); c.fillEllipse(in: CGRect(x: xx - 3.5, y: yy - 2.5, width: 7, height: 7))
                    c.setFillColor(UIColor(white: 0.45, alpha: 1).cgColor); c.fillEllipse(in: CGRect(x: xx - 3, y: yy - 3, width: 6, height: 6))
                    c.setFillColor(UIColor.white.withAlphaComponent(0.5).cgColor); c.fillEllipse(in: CGRect(x: xx - 2, y: yy - 2, width: 2, height: 2))
                }
            }
            grain(c, size, &rng, count: 9000, light: true, alpha: 0.02...0.06)
        case "luxury":
            // black velvet with gold dust and a warm spotlight
            fillGradient(c, size, hexRGB(0x1D1A17), hexRGB(0x0B0A09))
            for _ in 0..<26000 {
                c.setFillColor(UIColor(white: 1, alpha: r(0.0, 0.035)).cgColor)
                c.fill(CGRect(x: r(0, w), y: r(0, h), width: 0.7, height: 0.7))
            }
            for _ in 0..<900 {
                c.setFillColor(UIColor(red: 0.86, green: 0.70, blue: 0.36, alpha: r(0.15, 0.6)).cgColor)
                let d = r(0.4, 1.3)
                c.fillEllipse(in: CGRect(x: r(0, w), y: r(0, h), width: d, height: d))
            }
            radial(c, center: CGPoint(x: w * 0.5, y: -h * 0.05), radius: h * 0.7, color: UIColor(red: 1, green: 0.85, blue: 0.55, alpha: 1), alpha: 0.18)
            c.setStrokeColor(UIColor(red: 0.79, green: 0.64, blue: 0.30, alpha: 0.55).cgColor)
            c.setLineWidth(1.2)
            c.stroke(CGRect(origin: .zero, size: size).insetBy(dx: 9, dy: 9))
            c.setLineWidth(0.5)
            c.stroke(CGRect(origin: .zero, size: size).insetBy(dx: 13, dy: 13))
        case "royal":
            // plum velvet with a faint gold lattice
            fillGradient(c, size, hexRGB(0x3E1C5E), hexRGB(0x1F0D33))
            grain(c, size, &rng, count: 20000, light: true, alpha: 0.0...0.04, dot: 0.7)
            c.setStrokeColor(UIColor(red: 0.91, green: 0.76, blue: 0.35, alpha: 0.13).cgColor)
            c.setLineWidth(0.8)
            let s: CGFloat = 46
            var x: CGFloat = -h
            while x < w + h {
                c.move(to: CGPoint(x: x, y: 0)); c.addLine(to: CGPoint(x: x + h, y: h))
                c.move(to: CGPoint(x: x + h, y: 0)); c.addLine(to: CGPoint(x: x, y: h))
                x += s
            }
            c.strokePath()
            radial(c, center: CGPoint(x: w * 0.5, y: 0), radius: h * 0.6, color: UIColor(red: 1, green: 0.9, blue: 0.7, alpha: 1), alpha: 0.14)
        case "horror":
            // a foggy, damp concrete wall: stains, cracks and drifting fog bands
            fillGradient(c, size, hexRGB(0x2B3328), hexRGB(0x12160F))
            for _ in 0..<140 {
                let d = r(20, 120)
                c.setFillColor(UIColor.black.withAlphaComponent(r(0.04, 0.14)).cgColor)
                c.fillEllipse(in: CGRect(x: r(-40, w), y: r(-40, h), width: d, height: d * r(0.6, 1.5)))
            }
            c.setLineCap(.round)
            for _ in 0..<9 {
                var p = CGPoint(x: r(0, w), y: r(0, h))
                c.move(to: p)
                for _ in 0..<12 { p = CGPoint(x: p.x + r(-14, 14), y: p.y + r(4, 16)); c.addLine(to: p) }
                c.setStrokeColor(UIColor.black.withAlphaComponent(0.45).cgColor)
                c.setLineWidth(r(0.6, 1.4))
                c.strokePath()
            }
            for k in 0..<7 {
                let y = h * (0.15 + 0.13 * CGFloat(k)) + r(-20, 20)
                radial(c, center: CGPoint(x: r(0, w), y: y), radius: r(140, 260), color: UIColor(red: 0.75, green: 0.82, blue: 0.72, alpha: 1), alpha: r(0.07, 0.14))
            }
            grain(c, size, &rng, count: 14000, light: true, alpha: 0.02...0.07)
        case "party":
            // dark stage wall with out-of-focus party lights
            fillGradient(c, size, hexRGB(0x24123F), hexRGB(0x0E0720))
            let cols: [UIColor] = [UIColor(red: 1, green: 0.18, blue: 0.6, alpha: 1), UIColor(red: 0.13, green: 0.88, blue: 1, alpha: 1),
                                   UIColor(red: 1, green: 0.88, blue: 0.3, alpha: 1), UIColor(red: 0.6, green: 0.35, blue: 1, alpha: 1)]
            for i in 0..<46 {
                let d = r(18, 70)
                radial(c, center: CGPoint(x: r(0, w), y: r(0, h)), radius: d, color: cols[i % cols.count], alpha: r(0.12, 0.32))
            }
            grain(c, size, &rng, count: 9000, light: true, alpha: 0.02...0.05)
        case "nostalgia":
            // warm wooden planks with grain
            let plank: CGFloat = 78
            var x: CGFloat = 0
            var i = 0
            while x < w {
                let base = [hexRGB(0xB98A5A), hexRGB(0xA87A4B), hexRGB(0xC29566)][i % 3]
                c.setFillColor(base.ui.cgColor); c.fill(CGRect(x: x, y: 0, width: plank, height: h))
                for _ in 0..<70 {
                    let gx = x + r(2, plank - 2)
                    c.setStrokeColor(UIColor(red: 0.35, green: 0.2, blue: 0.1, alpha: r(0.06, 0.2)).cgColor)
                    c.setLineWidth(r(0.4, 1.2))
                    c.move(to: CGPoint(x: gx, y: 0))
                    var y: CGFloat = 0
                    while y < h { y += 40; c.addLine(to: CGPoint(x: gx + r(-1.6, 1.6), y: y)) }
                    c.strokePath()
                }
                c.setFillColor(UIColor(red: 0.2, green: 0.12, blue: 0.06, alpha: 0.5).cgColor); c.fill(CGRect(x: x + plank - 1.2, y: 0, width: 1.2, height: h))
                x += plank; i += 1
            }
            radial(c, center: CGPoint(x: w * 0.45, y: h * 0.1), radius: h * 0.7, color: UIColor(red: 1, green: 0.85, blue: 0.6, alpha: 1), alpha: 0.18)
        case "chill":
            // sea-glass linen with soft waves
            fillGradient(c, size, hexRGB(0xD5F3EC), hexRGB(0xA9DDD3))
            c.setLineWidth(0.5)
            var y: CGFloat = 0
            while y < h { c.setStrokeColor(UIColor.white.withAlphaComponent(r(0.08, 0.2)).cgColor); c.move(to: CGPoint(x: 0, y: y)); c.addLine(to: CGPoint(x: w, y: y)); c.strokePath(); y += r(1.6, 2.4) }
            c.setLineWidth(1.4)
            var yy: CGFloat = 30
            while yy < h {
                c.setStrokeColor(UIColor(red: 0.18, green: 0.56, blue: 0.62, alpha: 0.12).cgColor)
                c.move(to: CGPoint(x: 0, y: yy))
                var xx: CGFloat = 0
                while xx < w { c.addQuadCurve(to: CGPoint(x: xx + 40, y: yy), control: CGPoint(x: xx + 20, y: yy - 8)); xx += 40 }
                c.strokePath(); yy += 52
            }
            grain(c, size, &rng, count: 8000, light: false, alpha: 0.02...0.05)
        case "mystery":
            // night sky with mist and stars
            fillGradient(c, size, hexRGB(0x1F1A35), hexRGB(0x0A0814))
            for _ in 0..<5 { radial(c, center: CGPoint(x: r(0, w), y: r(0, h)), radius: r(160, 300), color: UIColor(red: 0.45, green: 0.38, blue: 0.75, alpha: 1), alpha: r(0.07, 0.14)) }
            for _ in 0..<420 {
                let d = r(0.5, 1.8)
                c.setFillColor(UIColor.white.withAlphaComponent(r(0.2, 0.85)).cgColor)
                c.fillEllipse(in: CGRect(x: r(0, w), y: r(0, h), width: d, height: d))
            }
        case "sad":
            // rainy window: blue-grey paper, streaks and drops
            fillGradient(c, size, hexRGB(0xC9D4DF), hexRGB(0x9FB0C2))
            c.setLineCap(.round)
            for _ in 0..<260 {
                let x = r(0, w), y = r(0, h), l = r(14, 50)
                c.setStrokeColor(UIColor.white.withAlphaComponent(r(0.12, 0.3)).cgColor)
                c.setLineWidth(r(0.5, 1.2))
                c.move(to: CGPoint(x: x, y: y)); c.addLine(to: CGPoint(x: x - l * 0.12, y: y + l)); c.strokePath()
            }
            for _ in 0..<120 {
                let d = r(2, 6)
                c.setFillColor(UIColor(red: 0.25, green: 0.33, blue: 0.43, alpha: 0.2).cgColor)
                c.fillEllipse(in: CGRect(x: r(0, w), y: r(0, h), width: d, height: d * 1.2))
            }
            grain(c, size, &rng, count: 8000, light: false, alpha: 0.02...0.05)
        case "energy":
            // dark asphalt with lime hazard edges
            fillGradient(c, size, hexRGB(0x24261F), hexRGB(0x121410))
            grain(c, size, &rng, count: 30000, light: true, alpha: 0.02...0.09, dot: 1.1)
            c.saveGState()
            for band in [CGRect(x: 0, y: 0, width: w, height: 12), CGRect(x: 0, y: h - 12, width: w, height: 12)] {
                c.saveGState(); c.clip(to: band)
                c.setFillColor(UIColor(red: 0.78, green: 0.96, blue: 0.2, alpha: 0.85).cgColor)
                var x: CGFloat = -20
                while x < w { c.move(to: CGPoint(x: x, y: band.maxY)); c.addLine(to: CGPoint(x: x + 10, y: band.maxY)); c.addLine(to: CGPoint(x: x + 22, y: band.minY)); c.addLine(to: CGPoint(x: x + 12, y: band.minY)); c.closePath(); c.fillPath(); x += 22 }
                c.restoreGState()
            }
            c.restoreGState()
            radial(c, center: CGPoint(x: w * 0.5, y: h * 0.5), radius: h * 0.5, color: UIColor(red: 0.78, green: 0.96, blue: 0.2, alpha: 1), alpha: 0.08)
        case "christmas":
            // deep pine wall, warm string lights draped across the top, a few snow specks
            fillGradient(c, size, hexRGB(0x17382A), hexRGB(0x0B1F17))
            grain(c, size, &rng, count: 16000, light: true, alpha: 0.0...0.05, dot: 0.8)
            for row in 0..<2 {
                let y0: CGFloat = 26 + CGFloat(row) * 34
                c.setStrokeColor(UIColor(white: 0.05, alpha: 0.8).cgColor)
                c.setLineWidth(1.2)
                c.move(to: CGPoint(x: -10, y: y0))
                c.addQuadCurve(to: CGPoint(x: w + 10, y: y0), control: CGPoint(x: w / 2, y: y0 + 46))
                c.strokePath()
                let bulbs: [UIColor] = [UIColor(red: 1, green: 0.78, blue: 0.35, alpha: 1), UIColor(red: 0.95, green: 0.25, blue: 0.22, alpha: 1),
                                        UIColor(red: 1, green: 0.93, blue: 0.75, alpha: 1), UIColor(red: 0.4, green: 0.85, blue: 0.5, alpha: 1)]
                for k in 0..<12 {
                    let t = (CGFloat(k) + 0.5 + CGFloat(row) * 0.5) / 12
                    let x = -10 + (w + 20) * t
                    let y = (1 - t) * (1 - t) * y0 + 2 * (1 - t) * t * (y0 + 46) + t * t * y0 + 4
                    let col = bulbs[(k + row) % bulbs.count]
                    radial(c, center: CGPoint(x: x, y: y), radius: 26, color: col, alpha: 0.35)
                    c.setFillColor(col.cgColor); c.fillEllipse(in: CGRect(x: x - 3, y: y - 2, width: 6, height: 8))
                    c.setFillColor(UIColor.white.withAlphaComponent(0.7).cgColor); c.fillEllipse(in: CGRect(x: x - 1.2, y: y - 0.5, width: 2, height: 2.5))
                }
            }
            for _ in 0..<240 {
                let d = r(0.8, 2.6)
                c.setFillColor(UIColor.white.withAlphaComponent(r(0.25, 0.7)).cgColor)
                c.fillEllipse(in: CGRect(x: r(0, w), y: r(90, h), width: d, height: d))
            }
            radial(c, center: CGPoint(x: w * 0.5, y: h * 0.25), radius: h * 0.6, color: UIColor(red: 1, green: 0.75, blue: 0.4, alpha: 1), alpha: 0.1)
        case "ramadan":
            // midnight-blue wall with a faint star lattice, warm lantern glows along the top
            fillGradient(c, size, hexRGB(0x1A2550), hexRGB(0x0A1128))
            grain(c, size, &rng, count: 14000, light: true, alpha: 0.0...0.04, dot: 0.8)
            c.setStrokeColor(UIColor(red: 0.85, green: 0.7, blue: 0.37, alpha: 0.12).cgColor)
            c.setLineWidth(0.8)
            var yy: CGFloat = 40
            var row = 0
            while yy < h {
                var xx: CGFloat = row % 2 == 0 ? 30 : 70
                while xx < w {
                    c.addPath(EightStar().path(in: CGRect(x: xx - 16, y: yy - 16, width: 32, height: 32)).cgPath)
                    xx += 80
                }
                yy += 70; row += 1
            }
            c.strokePath()
            for k in 0..<4 {
                let x = w * (0.14 + 0.24 * CGFloat(k)), y = 54 + CGFloat(k % 2) * 26
                c.setStrokeColor(UIColor(red: 0.85, green: 0.7, blue: 0.37, alpha: 0.6).cgColor); c.setLineWidth(0.8)
                c.move(to: CGPoint(x: x, y: 0)); c.addLine(to: CGPoint(x: x, y: y - 10)); c.strokePath()
                radial(c, center: CGPoint(x: x, y: y), radius: 70, color: UIColor(red: 1, green: 0.75, blue: 0.35, alpha: 1), alpha: 0.35)
                c.setFillColor(UIColor(red: 1, green: 0.86, blue: 0.5, alpha: 1).cgColor)
                c.fill(CGRect(x: x - 5, y: y - 8, width: 10, height: 15))
                c.setFillColor(UIColor(red: 0.85, green: 0.7, blue: 0.37, alpha: 1).cgColor)
                c.fill(CGRect(x: x - 6, y: y - 11, width: 12, height: 3)); c.fill(CGRect(x: x - 6, y: y + 7, width: 12, height: 3))
            }
        case "birthday":
            // pastel sky paper, bunting across the top, balloons drifting up the sides
            fillGradient(c, size, hexRGB(0xE3F3FF), hexRGB(0xC3E3FA))
            grain(c, size, &rng, count: 8000, light: false, alpha: 0.02...0.05)
            let cols: [UIColor] = [UIColor(red: 1, green: 0.36, blue: 0.6, alpha: 1), UIColor(red: 1, green: 0.82, blue: 0.25, alpha: 1),
                                   UIColor(red: 0.45, green: 0.78, blue: 0.95, alpha: 1), UIColor(red: 0.7, green: 0.55, blue: 1, alpha: 1)]
            c.setStrokeColor(UIColor(white: 1, alpha: 0.9).cgColor); c.setLineWidth(1)
            c.move(to: CGPoint(x: 0, y: 22)); c.addQuadCurve(to: CGPoint(x: w, y: 22), control: CGPoint(x: w / 2, y: 62)); c.strokePath()
            for k in 0..<12 {
                let t = (CGFloat(k) + 0.5) / 12
                let x: CGFloat = w * t
                let u1: CGFloat = 1 - t
                let y: CGFloat = u1 * u1 * 22 + 2 * u1 * t * 62 + t * t * 22
                c.setFillColor(cols[k % cols.count].cgColor)
                c.move(to: CGPoint(x: x - 11, y: y)); c.addLine(to: CGPoint(x: x + 11, y: y)); c.addLine(to: CGPoint(x: x, y: y + 22)); c.closePath(); c.fillPath()
            }
            for k in 0..<7 {
                let x = k % 2 == 0 ? r(10, 60) : r(w - 60, w - 10), y = r(140, h - 80), d = r(26, 40)
                radial(c, center: CGPoint(x: x, y: y + d * 0.3), radius: d, color: UIColor.black, alpha: 0.06)
                c.setFillColor(cols[k % cols.count].withAlphaComponent(0.85).cgColor)
                c.fillEllipse(in: CGRect(x: x - d / 2, y: y - d * 0.6, width: d, height: d * 1.18))
                c.setFillColor(UIColor.white.withAlphaComponent(0.5).cgColor)
                c.fillEllipse(in: CGRect(x: x - d * 0.28, y: y - d * 0.45, width: d * 0.22, height: d * 0.3))
                c.setStrokeColor(UIColor.white.withAlphaComponent(0.8).cgColor); c.setLineWidth(0.7)
                c.move(to: CGPoint(x: x, y: y + d * 0.6)); c.addQuadCurve(to: CGPoint(x: x + 4, y: y + d * 2.2), control: CGPoint(x: x - 8, y: y + d * 1.4)); c.strokePath()
            }
        case "eid":
            // morning-mint wall, a gold garland of stars and crescents across the top, a faint star lattice
            fillGradient(c, size, hexRGB(0xE9F7EF), hexRGB(0xBFE2D0))
            grain(c, size, &rng, count: 9000, light: false, alpha: 0.015...0.04)
            c.setStrokeColor(UIColor(red: 0.75, green: 0.6, blue: 0.25, alpha: 0.12).cgColor)
            c.setLineWidth(0.8)
            var yy: CGFloat = 150
            var row = 0
            while yy < h {
                var xx: CGFloat = row % 2 == 0 ? 40 : 90
                while xx < w {
                    c.addPath(EightStar().path(in: CGRect(x: xx - 14, y: yy - 14, width: 28, height: 28)).cgPath)
                    xx += 100
                }
                yy += 90; row += 1
            }
            c.strokePath()
            let gold = UIColor(red: 0.85, green: 0.66, blue: 0.25, alpha: 1)
            c.setStrokeColor(gold.withAlphaComponent(0.8).cgColor); c.setLineWidth(1)
            c.move(to: CGPoint(x: 0, y: 26)); c.addQuadCurve(to: CGPoint(x: w, y: 26), control: CGPoint(x: w / 2, y: 70)); c.strokePath()
            for k in 0..<9 {
                let t = (CGFloat(k) + 0.5) / 9
                let x: CGFloat = w * t
                let u1: CGFloat = 1 - t
                let y: CGFloat = u1 * u1 * 26 + 2 * u1 * t * 70 + t * t * 26
                let drop: CGFloat = k % 2 == 0 ? 30 : 18
                c.setStrokeColor(gold.withAlphaComponent(0.7).cgColor); c.setLineWidth(0.7)
                c.move(to: CGPoint(x: x, y: y)); c.addLine(to: CGPoint(x: x, y: y + drop)); c.strokePath()
                radial(c, center: CGPoint(x: x, y: y + drop + 8), radius: 26, color: UIColor(red: 1, green: 0.85, blue: 0.45, alpha: 1), alpha: 0.35)
                c.setFillColor(gold.cgColor)
                let rect = CGRect(x: x - 9, y: y + drop, width: 18, height: 18)
                c.addPath((k % 2 == 0 ? EightStar().path(in: rect) : Crescent().path(in: rect)).cgPath); c.fillPath()
            }
        case "wedding":
            // ivory-to-blush linen, a string of warm fairy lights across the top, faint blossoms
            fillGradient(c, size, hexRGB(0xFBF4EF), hexRGB(0xEED6CE))
            c.setLineWidth(0.5)
            var ly: CGFloat = 0
            while ly < h { c.setStrokeColor(UIColor.white.withAlphaComponent(r(0.06, 0.18)).cgColor); c.move(to: CGPoint(x: 0, y: ly)); c.addLine(to: CGPoint(x: w, y: ly + r(-0.5, 0.5))); c.strokePath(); ly += r(1.6, 2.4) }
            c.setLineWidth(0.8)
            for _ in 0..<18 {
                let R = r(10, 18)
                c.setStrokeColor(UIColor(red: 0.8, green: 0.62, blue: 0.45, alpha: r(0.12, 0.22)).cgColor)
                c.addPath(Blossom().path(in: CGRect(x: r(0, w) - R, y: r(120, h) - R, width: R * 2, height: R * 2)).cgPath); c.strokePath()
            }
            c.setStrokeColor(UIColor(red: 0.55, green: 0.45, blue: 0.38, alpha: 0.5).cgColor); c.setLineWidth(0.8)
            c.move(to: CGPoint(x: -10, y: 30)); c.addQuadCurve(to: CGPoint(x: w + 10, y: 30), control: CGPoint(x: w / 2, y: 84)); c.strokePath()
            for k in 0..<11 {
                let t = (CGFloat(k) + 0.5) / 11
                let x: CGFloat = -10 + (w + 20) * t
                let u1: CGFloat = 1 - t
                let y: CGFloat = u1 * u1 * 30 + 2 * u1 * t * 84 + t * t * 30
                radial(c, center: CGPoint(x: x, y: y + 4), radius: 30, color: UIColor(red: 1, green: 0.82, blue: 0.5, alpha: 1), alpha: 0.4)
                c.setFillColor(UIColor(red: 1, green: 0.95, blue: 0.8, alpha: 1).cgColor)
                c.fillEllipse(in: CGRect(x: x - 3, y: y, width: 6, height: 8))
            }
        case "newyear":
            // midnight sky, gold and silver fireworks with soft glows, falling confetti
            fillGradient(c, size, hexRGB(0x182040), hexRGB(0x05070F))
            grain(c, size, &rng, count: 12000, light: true, alpha: 0.0...0.035, dot: 0.8)
            let gold = UIColor(red: 0.98, green: 0.8, blue: 0.38, alpha: 1), silver = UIColor(red: 0.82, green: 0.86, blue: 0.96, alpha: 1)
            let bursts: [(CGFloat, CGFloat, CGFloat)] = [(0.2, 0.12, 70), (0.72, 0.08, 56), (0.86, 0.3, 44), (0.12, 0.42, 40)]
            for (i, b) in bursts.enumerated() {
                let col = i % 2 == 0 ? gold : silver
                let cx = w * b.0, cy = h * b.1
                radial(c, center: CGPoint(x: cx, y: cy), radius: b.2 * 1.6, color: col, alpha: 0.22)
                c.setLineCap(.round)
                for k in 0..<24 {
                    let a = CGFloat(k) * .pi / 12 + r(-0.05, 0.05)
                    let l = b.2 * r(0.8, 1.05)
                    c.setStrokeColor(col.withAlphaComponent(r(0.45, 0.85)).cgColor); c.setLineWidth(r(0.8, 1.6))
                    c.move(to: CGPoint(x: cx + cos(a) * l * 0.25, y: cy + sin(a) * l * 0.25))
                    c.addLine(to: CGPoint(x: cx + cos(a) * l, y: cy + sin(a) * l)); c.strokePath()
                    c.setFillColor(col.cgColor)
                    c.fillEllipse(in: CGRect(x: cx + cos(a) * l * 1.1 - 1, y: cy + sin(a) * l * 1.1 - 1, width: 2, height: 2))
                }
            }
            for i in 0..<120 {
                let x = r(0, w), y = r(0, h), a = r(0, .pi), l = r(3, 6)
                c.setStrokeColor((i % 2 == 0 ? gold : silver).withAlphaComponent(r(0.2, 0.55)).cgColor); c.setLineWidth(1.4)
                c.move(to: CGPoint(x: x, y: y)); c.addLine(to: CGPoint(x: x + cos(a) * l, y: y + sin(a) * l)); c.strokePath()
            }
        case "kids":
            // cream drawing paper with crayon doodles: a sun, stars, zigzags and a rainbow
            fillGradient(c, size, hexRGB(0xFFF9EA), hexRGB(0xFBE7BC))
            grain(c, size, &rng, count: 9000, light: false, alpha: 0.02...0.05)
            let cols: [UIColor] = [UIColor(red: 1, green: 0.29, blue: 0.24, alpha: 1), UIColor(red: 1, green: 0.7, blue: 0.1, alpha: 1),
                                   UIColor(red: 0.18, green: 0.49, blue: 0.96, alpha: 1), UIColor(red: 0.24, green: 0.72, blue: 0.4, alpha: 1)]
            c.setLineCap(.round); c.setLineJoin(.round)
            // sun in the top-left corner
            c.setStrokeColor(cols[1].withAlphaComponent(0.7).cgColor); c.setLineWidth(3)
            c.strokeEllipse(in: CGRect(x: 18, y: 18, width: 44, height: 44))
            for k in 0..<10 {
                let a = CGFloat(k) * .pi / 5
                c.move(to: CGPoint(x: 40 + cos(a) * 30, y: 40 + sin(a) * 30)); c.addLine(to: CGPoint(x: 40 + cos(a) * 42, y: 40 + sin(a) * 42))
            }
            c.strokePath()
            // rainbow in the top-right corner
            for k in 0..<4 {
                c.setStrokeColor(cols[k].withAlphaComponent(0.55).cgColor); c.setLineWidth(5)
                c.addArc(center: CGPoint(x: w - 40, y: 90), radius: 56 - CGFloat(k) * 7, startAngle: .pi, endAngle: 0, clockwise: false); c.strokePath()
            }
            for i in 0..<16 {
                let x = r(0, w - 60), y = r(130, h), l = r(40, 70)
                c.setStrokeColor(cols[i % cols.count].withAlphaComponent(r(0.25, 0.45)).cgColor); c.setLineWidth(2.4)
                c.move(to: CGPoint(x: x, y: y))
                for j in 1...6 { c.addLine(to: CGPoint(x: x + l * CGFloat(j) / 6, y: y + (j % 2 == 0 ? 0 : 9))) }
                c.strokePath()
            }
            for i in 0..<10 {
                let s = r(18, 30)
                c.setStrokeColor(cols[(i + 1) % cols.count].withAlphaComponent(0.4).cgColor); c.setLineWidth(2)
                c.addPath(StarShape().path(in: CGRect(x: r(0, w - s), y: r(120, h - s), width: s, height: s)).cgPath); c.strokePath()
            }
        case "graduation":
            // navy felt, a gold-and-ivory pennant string across the top, gold stars drifting down
            fillGradient(c, size, hexRGB(0x1A2C50), hexRGB(0x0A1326))
            grain(c, size, &rng, count: 14000, light: true, alpha: 0.0...0.04, dot: 0.8)
            let gold = UIColor(red: 0.91, green: 0.76, blue: 0.35, alpha: 1), ivory = UIColor(red: 0.96, green: 0.94, blue: 0.89, alpha: 1)
            c.setStrokeColor(ivory.withAlphaComponent(0.7).cgColor); c.setLineWidth(0.8)
            c.move(to: CGPoint(x: 0, y: 22)); c.addQuadCurve(to: CGPoint(x: w, y: 22), control: CGPoint(x: w / 2, y: 62)); c.strokePath()
            for k in 0..<12 {
                let t = (CGFloat(k) + 0.5) / 12
                let x: CGFloat = w * t
                let u1: CGFloat = 1 - t
                let y: CGFloat = u1 * u1 * 22 + 2 * u1 * t * 62 + t * t * 22
                c.setFillColor((k % 2 == 0 ? gold : ivory).cgColor)
                c.move(to: CGPoint(x: x - 11, y: y)); c.addLine(to: CGPoint(x: x + 11, y: y)); c.addLine(to: CGPoint(x: x, y: y + 24)); c.closePath(); c.fillPath()
            }
            for _ in 0..<40 {
                let s = r(6, 16)
                c.setFillColor(gold.withAlphaComponent(r(0.2, 0.55)).cgColor)
                c.addPath(StarShape().path(in: CGRect(x: r(0, w), y: r(90, h), width: s, height: s)).cgPath); c.fillPath()
            }
            radial(c, center: CGPoint(x: w * 0.5, y: h * 0.3), radius: h * 0.6, color: UIColor(red: 1, green: 0.85, blue: 0.5, alpha: 1), alpha: 0.08)
        case "engagement":
            // blush satin with a soft sheen, a string of little hearts across the top, sparkles
            fillGradient(c, size, hexRGB(0xFCE6EA), hexRGB(0xEFC1CB))
            radial(c, center: CGPoint(x: w * 0.3, y: h * 0.35), radius: h * 0.5, color: UIColor.white, alpha: 0.35)
            radial(c, center: CGPoint(x: w * 0.8, y: h * 0.8), radius: h * 0.4, color: UIColor.white, alpha: 0.2)
            grain(c, size, &rng, count: 7000, light: true, alpha: 0.02...0.06)
            let rose = UIColor(red: 0.79, green: 0.51, blue: 0.48, alpha: 1)
            c.setStrokeColor(rose.withAlphaComponent(0.6).cgColor); c.setLineWidth(0.8)
            c.move(to: CGPoint(x: 0, y: 24)); c.addQuadCurve(to: CGPoint(x: w, y: 24), control: CGPoint(x: w / 2, y: 66)); c.strokePath()
            for k in 0..<10 {
                let t = (CGFloat(k) + 0.5) / 10
                let x: CGFloat = w * t
                let u1: CGFloat = 1 - t
                let y: CGFloat = u1 * u1 * 24 + 2 * u1 * t * 66 + t * t * 24
                c.setFillColor((k % 2 == 0 ? rose : UIColor(red: 0.95, green: 0.48, blue: 0.58, alpha: 1)).cgColor)
                c.addPath(MoodHeart().path(in: CGRect(x: x - 9, y: y + 2, width: 18, height: 17)).cgPath); c.fillPath()
            }
            for _ in 0..<30 {
                let s = r(6, 14)
                c.setFillColor(UIColor.white.withAlphaComponent(r(0.5, 0.9)).cgColor)
                c.addPath(StarShape(points: 4, inner: 0.25).path(in: CGRect(x: r(0, w), y: r(90, h), width: s, height: s)).cgPath); c.fillPath()
            }
        case "halloween":
            // dusk-purple boards, orange fog rising, cobweb corner
            fillGradient(c, size, hexRGB(0x2A1838), hexRGB(0x120A18))
            let plank: CGFloat = 64
            var x: CGFloat = 0
            while x < w { c.setFillColor(UIColor.black.withAlphaComponent(0.35).cgColor); c.fill(CGRect(x: x + plank - 1.5, y: 0, width: 1.5, height: h)); x += plank }
            for _ in 0..<400 {
                c.setStrokeColor(UIColor.black.withAlphaComponent(r(0.05, 0.16)).cgColor); c.setLineWidth(r(0.4, 1))
                let gx = r(0, w); c.move(to: CGPoint(x: gx, y: r(0, h))); c.addLine(to: CGPoint(x: gx + r(-1, 1), y: r(0, h))); c.strokePath()
            }
            for k in 0..<6 {
                radial(c, center: CGPoint(x: r(0, w), y: h * (0.75 + 0.06 * CGFloat(k))), radius: r(160, 260), color: UIColor(red: 1, green: 0.5, blue: 0.1, alpha: 1), alpha: r(0.1, 0.2))
            }
            // cobweb in the top-right corner
            c.setStrokeColor(UIColor.white.withAlphaComponent(0.22).cgColor)
            c.setLineWidth(0.6)
            let o = CGPoint(x: w, y: 0)
            for a in stride(from: CGFloat.pi * 0.5, through: CGFloat.pi, by: CGFloat.pi / 10) {
                c.move(to: o); c.addLine(to: CGPoint(x: o.x + cos(a) * 130, y: o.y + sin(a) * 130))
            }
            c.strokePath()
            for rr in stride(from: CGFloat(22), through: 120, by: 20) {
                c.move(to: CGPoint(x: o.x + cos(.pi * 0.5) * rr, y: o.y + sin(.pi * 0.5) * rr))
                for a in stride(from: CGFloat.pi * 0.6, through: CGFloat.pi, by: CGFloat.pi / 10) {
                    c.addQuadCurve(to: CGPoint(x: o.x + cos(a) * rr, y: o.y + sin(a) * rr),
                                   control: CGPoint(x: o.x + cos(a - .pi / 20) * rr * 0.86, y: o.y + sin(a - .pi / 20) * rr * 0.86))
                }
                c.strokePath()
            }
            grain(c, size, &rng, count: 9000, light: true, alpha: 0.02...0.05)
        default:
            // classic: a cork board warmed by the camera's body colour
            let cork = hexRGB(0xC89B6A).mixed(tint, 0.18)
            fillGradient(c, size, cork.tone(0.06), cork.tone(-0.12))
            for _ in 0..<9000 {
                let d = r(0.8, 2.6)
                let dark = rng.next01() < 0.55
                c.setFillColor((dark ? UIColor(red: 0.35, green: 0.2, blue: 0.1, alpha: r(0.12, 0.35)) : UIColor(red: 1, green: 0.9, blue: 0.75, alpha: r(0.1, 0.3))).cgColor)
                c.fillEllipse(in: CGRect(x: r(0, w), y: r(0, h), width: d, height: d * r(0.6, 1.3)))
            }
            radial(c, center: CGPoint(x: w * 0.5, y: 0), radius: h * 0.7, color: UIColor(red: 1, green: 0.95, blue: 0.85, alpha: 1), alpha: 0.16)
        }
        // common: vignette for depth
        let cs = CGColorSpaceCreateDeviceRGB()
        if let g = CGGradient(colorsSpace: cs, colors: [UIColor.black.withAlphaComponent(0).cgColor, UIColor.black.withAlphaComponent(0.38).cgColor] as CFArray,
                              locations: [0.55, 1]) {
            c.drawRadialGradient(g, startCenter: CGPoint(x: w / 2, y: h * 0.42), startRadius: 0,
                                 endCenter: CGPoint(x: w / 2, y: h * 0.42), endRadius: max(w, h) * 0.72, options: [.drawsAfterEndLocation])
        }
    }
}

/// The textured board behind the album, with a soft light from the top and an inset edge.
struct AlbumBoardView: View {
    @ObservedObject private var store = ThemeStore.shared

    var body: some View {
        let t = store.theme
        let shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
        Image(uiImage: BoardArt.image(for: t))
            .resizable()
            .scaledToFill()
            .clipShape(shape)
            .overlay(
                // inset edge: a dark rim and a faint top highlight, so the board reads as a real surface
                shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.28), Color.black.opacity(0.35)], startPoint: .top, endPoint: .bottom), lineWidth: 3)
            )
            .shadow(color: Color.black.opacity(0.45), radius: 18, y: 10)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .accessibilityIdentifier("roll.board")
            .accessibilityValue(BoardArt.kind(for: t))
    }
}
