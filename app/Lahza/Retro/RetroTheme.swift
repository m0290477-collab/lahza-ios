import CoreMotion
import CoreText
import SwiftUI
import UIKit

/// Leather colourways of the camera body. Chrome stays chrome. All free, switchable any time.
enum LeatherTheme: String, CaseIterable, Identifiable {
    case black, tan, olive
    var id: String { rawValue }

    var name: String { L("theme.\(rawValue)") }
    var texture: String { "leather_\(rawValue).jpg" }

    /// Base tone under the texture (shown while the tile loads, and in swatches).
    var base: Color {
        switch self {
        case .black: return Color(red: 0.07, green: 0.065, blue: 0.06)
        case .tan: return Color(red: 0.42, green: 0.25, blue: 0.13)
        case .olive: return Color(red: 0.22, green: 0.23, blue: 0.14)
        }
    }

    /// Engraved / printed text on the leather.
    var ink: Color {
        switch self {
        case .black: return Color(red: 0.84, green: 0.82, blue: 0.78)
        case .tan: return Color(red: 0.97, green: 0.90, blue: 0.78)
        case .olive: return Color(red: 0.92, green: 0.90, blue: 0.80)
        }
    }

    var inkSoft: Color { ink.opacity(0.62) }

    /// Old metal finish names from builds 1-3 map to Classic Black.
    static func from(_ raw: String?) -> LeatherTheme { LeatherTheme(rawValue: raw ?? "") ?? .black }
}

enum RetroColor {
    static let amber = Color(red: 1.0, green: 0.71, blue: 0.30)
    static let amberDeep = Color(red: 0.86, green: 0.50, blue: 0.14)
    static let recRed = Color(red: 0.93, green: 0.16, blue: 0.12)
    static let engraveRed = Color(red: 0.78, green: 0.13, blue: 0.10)
    static let cream = Color(red: 0.93, green: 0.90, blue: 0.82)
    static let gasket = Color(red: 0.025, green: 0.024, blue: 0.023)
}

/// Rendered art (tools/make_retro.py), loaded at @3x and cached.
enum Art {
    private static var cache: [String: UIImage] = [:]

    static func image(_ name: String) -> UIImage? {
        if let i = cache[name] { return i }
        let parts = name.split(separator: ".")
        guard parts.count == 2, let url = Bundle.main.url(forResource: String(parts[0]), withExtension: String(parts[1])),
              let raw = UIImage(contentsOfFile: url.path), let cg = raw.cgImage else { return nil }
        let img = UIImage(cgImage: cg, scale: 3, orientation: .up)
        cache[name] = img
        return img
    }

    static func view(_ name: String) -> Image {
        if let i = image(name) { return Image(uiImage: i) }
        return Image(systemName: "circle.fill")
    }
}

/// Engraving font (Barlow Condensed, SIL OFL, bundled). Used for camera hardware labels, which stay
/// English/numerals like a real camera body; UI text uses the system font so Arabic shapes correctly.
enum Engrave {
    static func registerFonts() {
        for name in ["BarlowCondensed-Medium", "BarlowCondensed-SemiBold", "BarlowCondensed-Bold"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }

    static func font(_ size: CGFloat, _ weight: Weight = .semibold) -> Font {
        .custom(weight.name, fixedSize: size)
    }

    enum Weight {
        case medium, semibold, bold
        var name: String {
            switch self {
            case .medium: return "BarlowCondensed-Medium"
            case .semibold: return "BarlowCondensed-SemiBold"
            case .bold: return "BarlowCondensed-Bold"
            }
        }
    }
}

/// Device tilt, smoothed, for moving chrome highlights and studio light. -1...1 on each axis.
final class TiltLight: ObservableObject {
    static let shared = TiltLight()
    @Published private(set) var tilt: CGSize = .zero
    private let motion = CMMotionManager()
    private var started = false

    func start() {
        guard !started, motion.isDeviceMotionAvailable, !LaunchArgs.uiTesting else { return }
        started = true
        motion.deviceMotionUpdateInterval = 1.0 / 30.0
        motion.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let self, let g = m?.gravity else { return }
            let tx = CGFloat(max(-1, min(1, g.x * 1.6)))
            let ty = CGFloat(max(-1, min(1, (g.z + 0.55) * 1.6)))
            let nx = self.tilt.width + (tx - self.tilt.width) * 0.18
            let ny = self.tilt.height + (ty - self.tilt.height) * 0.18
            if abs(nx - self.tilt.width) > 0.004 || abs(ny - self.tilt.height) > 0.004 {
                self.tilt = CGSize(width: nx, height: ny)
            }
        }
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
        started = false
    }
}

extension View {
    /// Letter-spacing breaks Arabic joining, so tracking is only used for Latin scripts.
    func latinTracking(_ t: CGFloat) -> some View { tracking(isArabicUI ? 0 : t) }
}

let isArabicUI: Bool = (Bundle.main.preferredLocalizations.first ?? "en").hasPrefix("ar")
