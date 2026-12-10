import SwiftUI
import UIKit

/// The parts of the camera that take their own colour (Customize tabs, 3D materials, 2D faceplate).
enum CamPart: String, CaseIterable, Codable, Identifiable {
    case body, trim, bezel, buttons, dial, flash, shutter, lens
    var id: String { rawValue }
    var title: String { L("part.\(rawValue)") }
}

/// Body silhouette: how round the shell is and how tall the flash block stands.
enum CamShape: String, CaseIterable, Codable, Identifiable {
    case classic, pebble, block
    var id: String { rawValue }
    var title: String { L("shape.\(rawValue)") }
    /// Corner radius as a fraction of the body width.
    var corner: CGFloat {
        switch self {
        case .classic: return 0.13
        case .pebble: return 0.21
        case .block: return 0.075
        }
    }
    /// 3D chamfer of the shell.
    var chamfer: CGFloat {
        switch self {
        case .classic: return 0.42
        case .pebble: return 0.68
        case .block: return 0.2
        }
    }
    var flashLift: CGFloat {
        switch self {
        case .classic: return 1
        case .pebble: return 0.8
        case .block: return 1.25
        }
    }
}

/// A plain sRGB colour that can be saved.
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

/// One colourway: a colour per part plus a body shape.
struct CameraTheme: Codable, Equatable, Identifiable {
    var id: String
    var number: String
    var shape: CamShape
    var colors: [String: RGB]

    func rgb(_ p: CamPart) -> RGB { colors[p.rawValue] ?? CameraTheme.coral.colors[p.rawValue] ?? RGB(0.9, 0.5, 0.45) }
    func color(_ p: CamPart) -> Color { rgb(p).color }
    func light(_ p: CamPart) -> Color { rgb(p).tone(0.32).color }
    func deep(_ p: CamPart) -> Color { rgb(p).tone(-0.16).color }
    func darker(_ p: CamPart) -> Color { rgb(p).tone(-0.32).color }
    /// Ink that reads on this part.
    func ink(on p: CamPart) -> Color { rgb(p).luma > 0.55 ? Color(red: 0.31, green: 0.24, blue: 0.22) : Color.white }

    var name: String { L("theme.\(id)") }
    var isPreset: Bool { CameraTheme.presets.contains(where: { $0.id == id }) }

    mutating func set(_ p: CamPart, _ c: RGB) { colors[p.rawValue] = c }

    static func make(_ id: String, _ n: String, _ shape: CamShape, body: RGB, trim: RGB, bezel: RGB, buttons: RGB,
                     dial: RGB, flash: RGB, shutter: RGB, lens: RGB) -> CameraTheme {
        CameraTheme(id: id, number: n, shape: shape, colors: [
            "body": body, "trim": trim, "bezel": bezel, "buttons": buttons,
            "dial": dial, "flash": flash, "shutter": shutter, "lens": lens,
        ])
    }

    static let cream = RGB(0.973, 0.933, 0.863)
    static let coral = make("coral", "01", .classic, body: RGB(0.937, 0.525, 0.463), trim: cream, bezel: RGB(0.553, 0.722, 0.902),
                            buttons: RGB(0.553, 0.722, 0.902), dial: cream, flash: RGB(0.553, 0.722, 0.902), shutter: cream,
                            lens: RGB(0.553, 0.722, 0.902))
    static let presets: [CameraTheme] = [
        coral,
        make("mint", "02", .pebble, body: RGB(0.55, 0.82, 0.71), trim: cream, bezel: RGB(0.975, 0.94, 0.87),
             buttons: RGB(0.94, 0.53, 0.46), dial: RGB(0.985, 0.96, 0.91), flash: RGB(0.975, 0.94, 0.87), shutter: RGB(0.99, 0.97, 0.93),
             lens: RGB(0.94, 0.53, 0.46)),
        make("lilac", "03", .pebble, body: RGB(0.73, 0.65, 0.90), trim: cream, bezel: RGB(0.99, 0.86, 0.47),
             buttons: RGB(0.99, 0.86, 0.47), dial: cream, flash: RGB(0.99, 0.86, 0.47), shutter: RGB(0.99, 0.97, 0.92),
             lens: RGB(0.99, 0.86, 0.47)),
        make("sunny", "04", .block, body: RGB(0.99, 0.79, 0.29), trim: cream, bezel: RGB(0.18, 0.64, 0.64),
             buttons: RGB(0.18, 0.64, 0.64), dial: cream, flash: RGB(0.18, 0.64, 0.64), shutter: RGB(0.99, 0.97, 0.92),
             lens: RGB(0.18, 0.64, 0.64)),
        make("night", "05", .block, body: RGB(0.21, 0.22, 0.25), trim: RGB(0.36, 0.37, 0.41), bezel: RGB(0.98, 0.52, 0.20),
             buttons: RGB(0.98, 0.52, 0.20), dial: RGB(0.92, 0.90, 0.86), flash: RGB(0.98, 0.52, 0.20), shutter: RGB(0.95, 0.93, 0.88),
             lens: RGB(0.98, 0.52, 0.20)),
        make("allcream", "06", .classic, body: RGB(0.95, 0.90, 0.81), trim: RGB(0.995, 0.98, 0.95), bezel: RGB(0.86, 0.78, 0.66),
             buttons: RGB(0.94, 0.53, 0.46), dial: RGB(0.995, 0.98, 0.95), flash: RGB(0.86, 0.78, 0.66), shutter: RGB(0.995, 0.98, 0.95),
             lens: RGB(0.86, 0.78, 0.66)),
        make("berry", "07", .pebble, body: RGB(0.85, 0.33, 0.48), trim: RGB(0.99, 0.93, 0.92), bezel: RGB(0.99, 0.76, 0.81),
             buttons: RGB(0.99, 0.76, 0.81), dial: RGB(0.99, 0.95, 0.93), flash: RGB(0.99, 0.76, 0.81), shutter: RGB(0.99, 0.95, 0.93),
             lens: RGB(0.99, 0.76, 0.81)),
    ]

    /// 18 swatches for the Customize palette.
    static let palette: [RGB] = [
        RGB(0.937, 0.525, 0.463), RGB(0.85, 0.33, 0.48), RGB(0.93, 0.25, 0.24), RGB(0.98, 0.52, 0.20), RGB(0.99, 0.79, 0.29), RGB(0.99, 0.86, 0.47),
        RGB(0.55, 0.82, 0.71), RGB(0.42, 0.65, 0.40), RGB(0.18, 0.64, 0.64), RGB(0.553, 0.722, 0.902), RGB(0.26, 0.42, 0.78), RGB(0.73, 0.65, 0.90),
        RGB(0.995, 0.98, 0.95), RGB(0.973, 0.933, 0.863), RGB(0.86, 0.78, 0.66), RGB(0.60, 0.44, 0.33), RGB(0.36, 0.37, 0.41), RGB(0.16, 0.16, 0.18),
    ]
}

/// The camera's current colourway. Changes apply live (Customize previews) and are saved on commit.
final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()

    @Published private(set) var theme: CameraTheme
    /// Bumped on every change so the camera faceplate redraws.
    @Published private(set) var revision = 0
    private var saved: CameraTheme
    private let key = "cameraTheme"

    private init() {
        var t = CameraTheme.coral
        if LaunchArgs.has("--reset") { UserDefaults.standard.removeObject(forKey: key) }
        if let d = UserDefaults.standard.data(forKey: key), let s = try? JSONDecoder().decode(CameraTheme.self, from: d) { t = s }
        // Build 8: a colourway mixed part by part (clashing colours) goes back to its preset once
        if !UserDefaults.standard.bool(forKey: "b8.themeReset") {
            UserDefaults.standard.set(true, forKey: "b8.themeReset")
            if !t.isPreset || CameraTheme.presets.first(where: { $0.id == t.id }) != t {
                let shape = t.shape
                t = CameraTheme.presets.first(where: { $0.id == t.id }) ?? CameraTheme.coral
                t.shape = shape
                if let d = try? JSONEncoder().encode(t) { UserDefaults.standard.set(d, forKey: key) }
            }
        }
        if let id = LaunchArgs.value("-theme"), let p = CameraTheme.presets.first(where: { $0.id == id }) { t = p }
        theme = t
        saved = t
    }

    /// Live change (not saved yet).
    func preview(_ t: CameraTheme) {
        guard t != theme else { return }
        theme = t
        revision &+= 1
    }

    func commit(_ t: CameraTheme? = nil) {
        if let t { preview(t) }
        // always redraw the camera on commit (the intro's pick must show on the camera screen)
        revision &+= 1
        saved = theme
        if let d = try? JSONEncoder().encode(theme) { UserDefaults.standard.set(d, forKey: key) }
    }

    func revert() { preview(saved) }
}
