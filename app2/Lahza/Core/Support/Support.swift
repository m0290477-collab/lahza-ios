import SwiftUI
import UIKit

/// A plain sRGB colour that can be saved (moved unchanged from the old Theme.swift: PrintFrame and every print stored
/// since build 18 encode their colours with it, so the Codable shape must not change).
struct RGB: Codable, Equatable, Hashable {
    var r: Double
    var g: Double
    var b: Double

    init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }

    init(_ c: Color) {
        var rr: CGFloat = 0, gg: CGFloat = 0, bb: CGFloat = 0, aa: CGFloat = 0
        UIColor(c).getRed(&rr, green: &gg, blue: &bb, alpha: &aa)
        r = Double(max(0, min(1, rr))); g = Double(max(0, min(1, gg))); b = Double(max(0, min(1, bb)))
    }

    var color: Color { Color(red: r, green: g, blue: b) }
    var ui: UIColor { UIColor(red: r, green: g, blue: b, alpha: 1) }
    var luma: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }

    /// Lighter (k > 0, towards a warm white) or deeper (k < 0, towards a warm shade) tone of the same colour.
    func tone(_ k: Double) -> RGB {
        if k >= 0 {
            return RGB(r + (1.0 - r) * k, g + (0.99 - g) * k, b + (0.96 - b) * k)
        }
        let d = -k
        return RGB(r * (1 - d) + 0.22 * d * r, g * (1 - d * 1.08) + 0.05 * d, b * (1 - d * 1.12) + 0.04 * d).clamped
    }

    var clamped: RGB { RGB(max(0, min(1, r)), max(0, min(1, g)), max(0, min(1, b))) }
}

func hexRGB(_ h: UInt32) -> RGB { RGB(Double((h >> 16) & 0xFF) / 255, Double((h >> 8) & 0xFF) / 255, Double(h & 0xFF) / 255) }

extension RGB {
    /// A grown-up version of a colour: saturation pulled ~35 % towards its own grey and very bright tones calmed.
    var muted: RGB {
        let l = luma
        var m = mixed(RGB(l, l, l), 0.35)
        if l > 0.72 { m = m.mixed(RGB(0.78, 0.76, 0.72), 0.25) }
        return m.clamped
    }
    func mixed(_ o: RGB, _ k: Double) -> RGB { RGB(r + (o.r - r) * k, g + (o.g - g) * k, b + (o.b - b) * k) }
    /// WCAG relative luminance and contrast ratio.
    var relativeLuminance: Double {
        func f(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b)
    }
    func contrast(_ o: RGB) -> Double {
        let a = relativeLuminance, b = o.relativeLuminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

extension Color {
    /// Linear mix of two colours (sRGB).
    func mixedWith(_ o: Color, _ k: Double) -> Color { RGB(self).mixed(RGB(o), k).color }
}

// MARK: - small original shapes used by print frames and stickers

struct StarShape: Shape {
    var points = 5
    var inner: CGFloat = 0.45
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2
        for i in 0..<(2 * points) {
            let a = (-90 + Double(i) * 180 / Double(points)) * .pi / 180
            let rr = i % 2 == 0 ? R : R * inner
            let pt = CGPoint(x: c.x + rr * CGFloat(cos(a)), y: c.y + rr * CGFloat(sin(a)))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

struct BatShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height
        func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * w, y: r.minY + y * h) }
        p.move(to: q(0.5, 0.25))
        p.addLine(to: q(0.46, 0.05)); p.addLine(to: q(0.43, 0.3))
        p.addQuadCurve(to: q(0.0, 0.2), control: q(0.2, 0.05))
        p.addQuadCurve(to: q(0.12, 0.62), control: q(0.1, 0.45))
        p.addQuadCurve(to: q(0.26, 0.58), control: q(0.2, 0.5))
        p.addQuadCurve(to: q(0.38, 0.7), control: q(0.33, 0.58))
        p.addQuadCurve(to: q(0.5, 1.0), control: q(0.45, 0.78))
        p.addQuadCurve(to: q(0.62, 0.7), control: q(0.55, 0.78))
        p.addQuadCurve(to: q(0.74, 0.58), control: q(0.67, 0.58))
        p.addQuadCurve(to: q(0.88, 0.62), control: q(0.8, 0.5))
        p.addQuadCurve(to: q(1.0, 0.2), control: q(0.9, 0.45))
        p.addQuadCurve(to: q(0.57, 0.3), control: q(0.8, 0.05))
        p.addLine(to: q(0.54, 0.05))
        p.closeSubpath()
        return p
    }
}

struct EightStar: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2
        for i in 0..<16 {
            let a = (-90 + Double(i) * 22.5) * .pi / 180
            let rr = i % 2 == 0 ? R : R * 0.72
            let pt = CGPoint(x: c.x + rr * CGFloat(cos(a)), y: c.y + rr * CGFloat(sin(a)))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

struct Crescent: Shape {
    func path(in r: CGRect) -> Path {
        let R = min(r.width, r.height) / 2
        let c = CGPoint(x: r.midX, y: r.midY)
        var outer = Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: R * 2, height: R * 2))
        let inner = Path(ellipseIn: CGRect(x: c.x - R * 0.55, y: c.y - R * 1.02, width: R * 1.8, height: R * 1.8))
        outer = outer.subtracting(inner)
        return outer
    }
}

struct Blossom: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2
        for i in 0..<5 {
            let a = Double(i) * 2 * .pi / 5 - .pi / 2
            let pc = CGPoint(x: c.x + R * 0.5 * CGFloat(cos(a)), y: c.y + R * 0.5 * CGFloat(sin(a)))
            p.addEllipse(in: CGRect(x: pc.x - R * 0.5, y: pc.y - R * 0.5, width: R, height: R))
        }
        return p
    }
}

enum Insets {
    static var current: UIEdgeInsets {
        let w = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        var i = w?.safeAreaInsets ?? UIEdgeInsets(top: 47, left: 0, bottom: 34, right: 0)
        if i.top < 20 { i.top = 20 }
        return i
    }
}
