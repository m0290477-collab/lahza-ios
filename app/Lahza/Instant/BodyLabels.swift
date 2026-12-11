import SwiftUI
import UIKit

// Build 40 (owner 05:13: the "lahza" on the nameplate and the "N°21 HALLOWEEN" model label were far too small and
// faint). Both are drawn here as crisp vector overlays above the rendered plate, so they stay sharp on every phone
// and survive any re-render of the body art: a new anodised nameplate covers the baked one (bigger, brighter
// engraved "lahza"), and a shallow moulded label panel in the body's own colour covers the baked model label and
// carries a bigger, bolder one. The body images themselves are untouched.

/// Face colour of a real body, sampled once per camera from the rendered plate around the model label.
enum RealFace {
    private static var cache: [String: RGB] = [:]
    private static let lock = NSLock()

    static func color(_ t: CameraTheme) -> RGB {
        lock.lock(); if let c = cache[t.id] { lock.unlock(); return c }; lock.unlock()
        let c = sample(t) ?? t.rgb(.body)
        lock.lock(); cache[t.id] = c; lock.unlock()
        return c
    }

    /// Median of small patches around (not on) the baked label, on the bottom band of the plate.
    private static func sample(_ t: CameraTheme) -> RGB? {
        guard let band = RealSkin.band(t, 1.66, RealSkin.plateBottom), let cg = band.cgImage else { return nil }
        let ppw = CGFloat(cg.width) / 1.04
        let pts: [(CGFloat, CGFloat)] = [(0.045, 1.672), (0.16, 1.668), (0.285, 1.672), (0.045, 1.735), (0.215, 1.738), (0.30, 1.70), (0.035, 1.70)]
        var rs: [Double] = [], gs: [Double] = [], bs: [Double] = []
        let side = max(2, Int(0.008 * ppw))
        for (x, y) in pts {
            let px = Int((x + 0.02) * ppw), py = Int((y - 1.66) * ppw)
            guard px >= 0, py >= 0, px + side < cg.width, py + side < cg.height,
                  let c = cg.cropping(to: CGRect(x: px, y: py, width: side, height: side)) else { continue }
            var buf = [UInt8](repeating: 0, count: 4)
            guard let ctx = CGContext(data: &buf, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            ctx.interpolationQuality = .medium
            ctx.draw(c, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            guard buf[3] > 200 else { continue }
            rs.append(Double(buf[0]) / 255); gs.append(Double(buf[1]) / 255); bs.append(Double(buf[2]) / 255)
        }
        guard rs.count >= 3 else { return nil }
        func med(_ a: [Double]) -> Double { let s = a.sorted(); return s[s.count / 2] }
        return RGB(med(rs), med(gs), med(bs))
    }
}

/// The overlay drawn above RealPlate / RealSheen (under the live LED, controls and decorations).
struct RealBodyLabels: View {
    let t: CameraTheme
    let lay: BodyLayout

    var body: some View {
        let W = lay.body.width
        ZStack(alignment: .topLeading) {
            BigNameplate(w: 0.368 * W, h: 0.062 * W, ledX: (0.355 - 0.5 + 0.184) * W)
                .position(x: lay.body.minX + 0.5 * W, y: RealSkin.y(0.055, lay))
            ModelLabel(t: t, face: RealFace.color(t), w: 0.30 * W, h: 0.078 * W)
                .position(x: lay.body.minX + 0.175 * W, y: RealSkin.y(1.7025, lay))
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("body.modelLabel")
                .accessibilityLabel("N°\(t.number) \(t.name)")
        }
        .frame(width: lay.size.width, height: lay.size.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

/// Black anodised nameplate with a chrome LED bezel and a big, bright engraved "lahza".
private struct BigNameplate: View {
    let w: CGFloat
    let h: CGFloat
    /// LED centre from the plate's left edge
    let ledX: CGFloat

    var body: some View {
        let r = h * 0.24
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.215), Color(white: 0.145), Color(white: 0.11)], startPoint: .top, endPoint: .bottom))
                .shadow(color: Color.black.opacity(0.45), radius: h * 0.08, y: h * 0.06)
            // brushed grain + lit top edge
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.32), Color.white.opacity(0.04), Color.black.opacity(0.5)], startPoint: .top, endPoint: .bottom), lineWidth: max(0.8, h * 0.035))
            // chrome LED bezel (the live LED glows inside it)
            Circle()
                .fill(LinearGradient(colors: [Color(white: 0.92), Color(white: 0.55), Color(white: 0.85)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: h * 0.56, height: h * 0.56)
                .overlay(Circle().fill(Color(white: 0.08)).frame(width: h * 0.38, height: h * 0.38))
                .position(x: ledX, y: h / 2)
            // engraved name: bright satin letters, a dark cut along their top edge, a faint lit lip under them
            let x0 = ledX + h * 0.45
            Text(verbatim: "lahza")
                .font(.system(size: h * 0.74, weight: .bold, design: .default))
                .tracking(h * 0.05)
                .foregroundStyle(LinearGradient(colors: [Color.white, Color(red: 0.86, green: 0.86, blue: 0.84)], startPoint: .top, endPoint: .bottom))
                .shadow(color: Color.black.opacity(0.85), radius: 0, x: 0, y: -0.7)
                .shadow(color: Color.white.opacity(0.18), radius: 0.6, x: 0, y: 0.8)
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(width: w - x0 - h * 0.45, height: h)
                .offset(x: x0, y: -h * 0.04)
        }
        .frame(width: w, height: h)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

/// A shallow label panel moulded into the body (its own colour, a touch deeper), with the model number above the
/// name in bold printed type. Ink is picked for contrast on that colour (gold on the gold-trim cameras when it reads).
struct ModelLabel: View {
    let t: CameraTheme
    let face: RGB
    let w: CGFloat
    let h: CGFloat

    static func ink(_ t: CameraTheme, on face: RGB) -> RGB {
        let dark = RGB(0.10, 0.09, 0.08), light = RGB(0.97, 0.96, 0.93)
        let gold = RGB(0.93, 0.78, 0.45)
        if ["luxury", "royal", "ramadan", "eid", "graduation"].contains(t.id), gold.contrast(face) >= 4.5 { return gold }
        return face.contrast(dark) >= face.contrast(light) ? dark : light
    }

    var body: some View {
        let panel = face.tone(-0.05)
        let ink = Self.ink(t, on: panel)
        let r = h * 0.28
        VStack(alignment: .leading, spacing: h * 0.02) {
            Text(verbatim: "N°\(t.number)")
                .font(.system(size: h * 0.28, weight: .bold, design: .default).monospacedDigit())
                .tracking(h * 0.03)
                .foregroundStyle(ink.color.opacity(0.78))
            Text(verbatim: t.name.uppercased())
                .font(.system(size: h * 0.42, weight: .heavy, design: .default))
                .tracking(h * 0.035)
                .foregroundStyle(ink.color)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        // printed / pad-printed: a hairline catch-light under the letters, opposite to the ink
        .shadow(color: (ink.luma > 0.5 ? Color.black : Color.white).opacity(0.28), radius: 0, x: 0, y: 0.7)
        .padding(.horizontal, h * 0.24)
        .frame(width: w, height: h, alignment: .leading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: r, style: .continuous).fill(panel.color)
                // recessed: shadow along the top inner edge, light along the bottom
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Color.black.opacity(0.32), Color.black.opacity(0.0), Color.white.opacity(0.22)], startPoint: .top, endPoint: .bottom), lineWidth: max(1, h * 0.04))
            }
        )
        .environment(\.layoutDirection, .leftToRight)
    }
}
