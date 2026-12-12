import CoreGraphics
import Foundation

/// The camera's controls (the same functions in every world; a variant decides where each sits and what object it is).
enum Control: String, CaseIterable {
    case slot, capture, camera, shots, timer, album, look, shutter, plate, pro, flash, settings
    /// Controls you touch (the slot and the name plate are not buttons).
    var touchable: Bool { self != .slot && self != .plate }
}

/// Geometry on the 390 × 844 reference canvas (SPEC §3). Scaled uniformly by min(w/390, h/844) and centred, so SE,
/// Pro and Pro Max keep proportions. The viewfinder window is identical in every variant (B7, zero-zoom framing):
/// 294 × 392 pt, exactly 3:4 like the full-field 4:3 sensor format, so the preview is never cropped.
enum VariantGeometry {
    static let canvas = CGSize(width: 390, height: 844)
    static let body = CGRect(x: 24, y: 120, width: 342, height: 702)
    static let window = CGRect(x: 48, y: 158, width: 294, height: 392)
    static let bezelRing: CGFloat = 8
    static let badge = CGRect(x: 135, y: 124, width: 120, height: 22)
    static let deck = CGRect(x: 36, y: 562, width: 318, height: 250)
    static let flash = CGRect(x: 262, y: 68, width: 64, height: 54)
    /// Settings: a small screw-head puck at the body's top-left corner.
    static let settings = CGRect(x: 34, y: 124, width: 40, height: 26)
    /// Smallest touch target on the canvas (≥ 44 pt on Pro sizes; SE scales the whole camera to 0.79).
    static let minTarget: CGFloat = 51

    // bands inside the deck (fractions of its height)
    private static let A = (0.0, 0.10), B = (0.11, 0.22), C = (0.35, 0.40), D = (0.77, 0.23)

    private static func d(_ x: Double, _ band: (Double, Double), _ w: Double) -> CGRect {
        CGRect(x: deck.minX + CGFloat(x) * deck.width, y: deck.minY + CGFloat(band.0) * deck.height,
               width: CGFloat(w) * deck.width, height: CGFloat(band.1) * deck.height)
    }

    /// Where each control sits for a layout variant (canvas points).
    static func places(_ v: ThemeWorld.Variant) -> [Control: CGRect] {
        var p: [Control: CGRect] = [.flash: flash, .settings: settings]
        switch v {
        case .deck:     // 3b photo well (owner, 12-12 02:00)
            p[.slot] = d(0.03, A, 0.94)
            p[.capture] = d(0.02, B, 0.23); p[.camera] = d(0.27, B, 0.23); p[.shots] = d(0.53, B, 0.20); p[.timer] = d(0.76, B, 0.22)
            p[.album] = d(0.02, C, 0.30); p[.look] = d(0.36, C, 0.26); p[.shutter] = d(0.65, C, 0.33)
            p[.plate] = d(0.02, D, 0.30); p[.pro] = d(0.36, D, 0.62)
        case .instant:  // print leaves from the body's bottom edge; roller under the window
            p[.slot] = CGRect(x: body.minX + 30, y: body.maxY - 9, width: body.width - 60, height: 7)
            p[.plate] = d(0.30, A, 0.40)
            p[.look] = d(0.04, B, 0.64); p[.shots] = d(0.72, B, 0.26)
            p[.album] = d(0.02, C, 0.32); p[.shutter] = d(0.37, C, 0.30); p[.timer] = d(0.71, C, 0.27)
            p[.capture] = d(0.02, D, 0.31); p[.camera] = d(0.35, D, 0.31); p[.pro] = d(0.70, D, 0.28)
        case .toy:      // giant dome in the middle, gear half outside the right edge
            p[.slot] = d(0.06, A, 0.88)
            p[.capture] = d(0.02, B, 0.30); p[.camera] = d(0.35, B, 0.30); p[.shots] = d(0.68, B, 0.30)
            p[.album] = d(0.02, C, 0.27); p[.shutter] = d(0.31, C, 0.40); p[.look] = d(0.74, C, 0.30)
            p[.plate] = d(0.02, D, 0.36); p[.timer] = d(0.42, D, 0.24); p[.pro] = d(0.70, D, 0.28)
        case .console:  // jewellery console: medallion centred, pearls either side
            p[.slot] = d(0.10, A, 0.80)
            p[.capture] = d(0.02, B, 0.24); p[.shots] = d(0.28, B, 0.21); p[.timer] = d(0.51, B, 0.21); p[.camera] = d(0.74, B, 0.24)
            p[.album] = d(0.02, C, 0.28); p[.shutter] = d(0.35, C, 0.30); p[.look] = d(0.70, C, 0.28)
            p[.plate] = d(0.02, D, 0.42); p[.pro] = d(0.48, D, 0.50)
        case .arcade:   // cabinet: marquee plate on top of the body, coin flap, coin-return print exit
            p[.plate] = CGRect(x: body.minX + 70, y: body.minY + 3, width: body.width - 140, height: 20)
            p[.capture] = d(0.02, B, 0.22); p[.camera] = d(0.26, B, 0.22); p[.shots] = d(0.52, B, 0.22); p[.timer] = d(0.78, B, 0.20)
            p[.album] = d(0.02, C, 0.30); p[.look] = d(0.36, C, 0.26); p[.shutter] = d(0.65, C, 0.33)
            p[.pro] = d(0.02, D, 0.32); p[.slot] = CGRect(x: deck.minX + 0.40 * deck.width, y: deck.minY + 0.84 * deck.height, width: 0.56 * deck.width, height: 18)
        case .radio:    // full-width tuning window, piano keys, knob in the grille
            p[.slot] = d(0.04, A, 0.92)
            p[.look] = d(0.02, B, 0.96)
            p[.album] = d(0.02, C, 0.27); p[.capture] = d(0.31, C, 0.17); p[.camera] = d(0.50, C, 0.17); p[.shutter] = d(0.70, C, 0.28)
            p[.shots] = d(0.02, D, 0.20); p[.timer] = d(0.25, D, 0.20); p[.plate] = d(0.48, D, 0.26); p[.pro] = d(0.77, D, 0.21)
        case .lever:    // the shutter is a lever on the body's right edge (pull down)
            p[.slot] = d(0.04, A, 0.92)
            p[.capture] = d(0.02, B, 0.22); p[.camera] = d(0.26, B, 0.22); p[.shots] = d(0.51, B, 0.20); p[.timer] = d(0.73, B, 0.20)
            p[.album] = d(0.02, C, 0.36); p[.look] = d(0.44, C, 0.32)
            p[.shutter] = CGRect(x: 352, y: 585, width: 22, height: 160)
            p[.plate] = d(0.02, D, 0.40); p[.pro] = d(0.72, D, 0.26)
        case .arch:     // lantern arch: arched letterbox, lantern shutter, star dial
            p[.slot] = d(0.20, A, 0.60)
            p[.capture] = d(0.02, B, 0.22); p[.camera] = d(0.26, B, 0.22); p[.shots] = d(0.52, B, 0.22); p[.timer] = d(0.78, B, 0.20)
            p[.album] = d(0.02, C, 0.28); p[.shutter] = d(0.35, C, 0.30); p[.look] = d(0.70, C, 0.28)
            p[.plate] = d(0.02, D, 0.46); p[.pro] = d(0.55, D, 0.43)
        }
        return p
    }

    /// The touch rect: the visual rect grown to at least `minTarget` each way (Kids grows further, 72 pt).
    static func target(_ r: CGRect, kids: Bool = false) -> CGRect {
        let m = kids ? 72 / 0.95 : minTarget
        let w = max(r.width, m), h = max(r.height, m)
        return CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
    }

    /// A screen rect grown (about its centre) to at least `m` points each way.
    static func grow(_ r: CGRect, to m: CGFloat) -> CGRect {
        let w = max(r.width, m), h = max(r.height, m)
        return CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
    }

    /// Uniform scale and origin for a screen size.
    static func fit(_ size: CGSize) -> (k: CGFloat, origin: CGPoint) {
        let k = min(size.width / canvas.width, size.height / canvas.height)
        return (k, CGPoint(x: (size.width - canvas.width * k) / 2, y: (size.height - canvas.height * k) / 2))
    }
}
