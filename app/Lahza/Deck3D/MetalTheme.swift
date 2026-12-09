import SceneKit
import SwiftUI
import UIKit

/// Material finishes for the whole instrument. Free, switchable any time.
enum MetalTheme: String, CaseIterable, Identifiable {
    case titanium, brass, black
    var id: String { rawValue }

    var name: String { L("theme.\(rawValue)") }

    var body: UIColor {
        switch self {
        case .titanium: return UIColor(red: 0.74, green: 0.75, blue: 0.76, alpha: 1)
        case .brass: return UIColor(red: 0.86, green: 0.70, blue: 0.40, alpha: 1)
        case .black: return UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1)
        }
    }

    var roughness: CGFloat {
        switch self {
        case .titanium: return 0.32
        case .brass: return 0.26
        case .black: return 0.55
        }
    }

    var metalness: CGFloat {
        switch self {
        case .black: return 0.55
        default: return 1.0
        }
    }

    /// Accent ring (inlays, pointers).
    var accent: UIColor {
        switch self {
        case .titanium: return UIColor(red: 0.85, green: 0.68, blue: 0.38, alpha: 1)
        case .brass: return UIColor(red: 0.20, green: 0.19, blue: 0.18, alpha: 1)
        case .black: return UIColor(red: 0.85, green: 0.68, blue: 0.38, alpha: 1)
        }
    }

    // SwiftUI side
    var plate: String { "plate_\(rawValue).jpg" }
    var lathe: String { "lathe_\(rawValue).jpg" }

    /// Engraving / text on the plate.
    var ink: Color {
        switch self {
        case .titanium: return Color(red: 0.13, green: 0.14, blue: 0.15)
        case .brass: return Color(red: 0.22, green: 0.15, blue: 0.06)
        case .black: return Color(red: 0.86, green: 0.86, blue: 0.84)
        }
    }

    var inkSoft: Color { ink.opacity(0.62) }

    var highlight: Color {
        switch self {
        case .black: return Color.white.opacity(0.10)
        default: return Color.white.opacity(0.55)
        }
    }

    var shade: Color {
        switch self {
        case .black: return Color.black.opacity(0.7)
        default: return Color.black.opacity(0.28)
        }
    }

    var accentColor: Color { Color(uiColor: accent) }

    var swatch: [Color] {
        switch self {
        case .titanium: return [Color(white: 0.86), Color(white: 0.62)]
        case .brass: return [Color(red: 0.95, green: 0.82, blue: 0.52), Color(red: 0.70, green: 0.53, blue: 0.25)]
        case .black: return [Color(white: 0.24), Color(white: 0.06)]
        }
    }
}

enum TextureStore {
    private static var cache: [String: UIImage] = [:]
    static func image(_ name: String) -> UIImage? {
        if let i = cache[name] { return i }
        let parts = name.split(separator: ".")
        guard parts.count == 2, let url = Bundle.main.url(forResource: String(parts[0]), withExtension: String(parts[1])),
              let img = UIImage(contentsOfFile: url.path) else { return nil }
        cache[name] = img
        return img
    }
}

enum MetalMaterials {
    static func body(_ t: MetalTheme) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = t.body
        m.metalness.contents = t.metalness
        m.roughness.contents = t.roughness
        return m
    }

    static func knurl(_ t: MetalTheme) -> SCNMaterial {
        let m = body(t)
        m.roughness.contents = min(1, t.roughness + 0.12)
        return m
    }

    static func lathe(_ t: MetalTheme) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = TextureStore.image(t.lathe) ?? t.body
        m.metalness.contents = t.metalness
        m.roughness.contents = max(0.12, t.roughness - 0.06)
        return m
    }

    static func accent(_ t: MetalTheme) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = t.accent
        m.metalness.contents = 1.0
        m.roughness.contents = 0.22
        return m
    }

    static func engraved() -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor(white: 0.04, alpha: 1)
        m.metalness.contents = 0.2
        m.roughness.contents = 0.8
        return m
    }

    static func anodized() -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor(white: 0.07, alpha: 1)
        m.metalness.contents = 0.6
        m.roughness.contents = 0.5
        return m
    }

    static func glow(_ color: UIColor) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color
        m.emission.contents = color
        m.metalness.contents = 0.0
        m.roughness.contents = 0.3
        return m
    }

    static func glass() -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = UIColor(red: 0.02, green: 0.02, blue: 0.04, alpha: 1)
        m.metalness.contents = 0.9
        m.roughness.contents = 0.05
        return m
    }
}
