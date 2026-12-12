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
    /// Build 14: a mood camera body (its own decorations, shutter cap and backdrop). nil = a plain colourway.
    /// Kept when the colours are edited part by part in Customize.
    var mood: Mood? = nil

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

    /// Space kept above the flash block for a mood's topper (the Royal crown), in body widths.
    var topper: CGFloat { mood?.topper ?? 0 }

    static let cream = RGB(0.973, 0.933, 0.863)
    static let coral = make("coral", "13", .classic, body: RGB(0.937, 0.525, 0.463), trim: cream, bezel: RGB(0.553, 0.722, 0.902),
                            buttons: RGB(0.553, 0.722, 0.902), dial: cream, flash: RGB(0.553, 0.722, 0.902), shutter: cream,
                            lens: RGB(0.553, 0.722, 0.902))
    /// Build 14: the 12 mood camera bodies (owner approved the preview sheet), then the classic colourways.
    static let presets: [CameraTheme] = Mood.everyday.map { $0.theme } + classics + Mood.occasions.map { $0.theme }
    /// Build 19: the occasion cameras (shown in their own "Occasions" group in the pickers).
    var isOccasion: Bool { mood?.isOccasion ?? false }
    static let classics: [CameraTheme] = [
        coral,
        make("mint", "14", .pebble, body: RGB(0.55, 0.82, 0.71), trim: cream, bezel: RGB(0.975, 0.94, 0.87),
             buttons: RGB(0.94, 0.53, 0.46), dial: RGB(0.985, 0.96, 0.91), flash: RGB(0.975, 0.94, 0.87), shutter: RGB(0.99, 0.97, 0.93),
             lens: RGB(0.94, 0.53, 0.46)),
        make("lilac", "15", .pebble, body: RGB(0.73, 0.65, 0.90), trim: cream, bezel: RGB(0.99, 0.86, 0.47),
             buttons: RGB(0.99, 0.86, 0.47), dial: cream, flash: RGB(0.99, 0.86, 0.47), shutter: RGB(0.99, 0.97, 0.92),
             lens: RGB(0.99, 0.86, 0.47)),
        make("sunny", "16", .block, body: RGB(0.99, 0.79, 0.29), trim: cream, bezel: RGB(0.18, 0.64, 0.64),
             buttons: RGB(0.18, 0.64, 0.64), dial: cream, flash: RGB(0.18, 0.64, 0.64), shutter: RGB(0.99, 0.97, 0.92),
             lens: RGB(0.18, 0.64, 0.64)),
        make("night", "17", .block, body: RGB(0.21, 0.22, 0.25), trim: RGB(0.36, 0.37, 0.41), bezel: RGB(0.98, 0.52, 0.20),
             buttons: RGB(0.98, 0.52, 0.20), dial: RGB(0.92, 0.90, 0.86), flash: RGB(0.98, 0.52, 0.20), shutter: RGB(0.95, 0.93, 0.88),
             lens: RGB(0.98, 0.52, 0.20)),
        make("allcream", "18", .classic, body: RGB(0.95, 0.90, 0.81), trim: RGB(0.995, 0.98, 0.95), bezel: RGB(0.86, 0.78, 0.66),
             buttons: RGB(0.94, 0.53, 0.46), dial: RGB(0.995, 0.98, 0.95), flash: RGB(0.86, 0.78, 0.66), shutter: RGB(0.995, 0.98, 0.95),
             lens: RGB(0.86, 0.78, 0.66)),
        make("berry", "19", .pebble, body: RGB(0.85, 0.33, 0.48), trim: RGB(0.99, 0.93, 0.92), bezel: RGB(0.99, 0.76, 0.81),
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
    static let occasionLook = Notification.Name("lahza.occasionLook")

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
        // build 14 renumbered the colourways (the 12 moods come first): keep a saved preset's number current
        if let p = CameraTheme.presets.first(where: { $0.id == t.id }) { t.number = p.number }
        // launch build: a saved camera that is now part of Lahza Pro opens as the free Coral until unlocked
        if Pro.shared.isLocked(t.id) { t = CameraTheme.coral }
        theme = t
        saved = t
        Self.applyPack(t)
    }

    /// Build 15: the camera theme picks its sound pack. Build 65: every one of the 29 cameras has its own pack of
    /// sounds + haptics (tools/make_feel_packs.py); a customised camera keeps its preset's pack.
    static let soundPacks: Set<String> = Set(Mood.allCases.map(\.rawValue) + ["coral", "mint", "lilac", "sunny", "night", "allcream", "berry"])
    static func applyPack(_ t: CameraTheme) {
        let id = soundPacks.contains(t.id) ? t.id : (t.mood?.rawValue).flatMap { soundPacks.contains($0) ? $0 : nil }
        Feedback.shared.setPack(id ?? "coral")
    }

    /// Build 30: the camera the person picked (nil before any pick), for the intro that matches it.
    var savedThemeID: String? { UserDefaults.standard.data(forKey: key) == nil ? nil : saved.id }

    /// Live change (not saved yet).
    func preview(_ t: CameraTheme) {
        guard t != theme else { return }
        // build 65: browsing cameras already sounds and feels like each one (the pack loads off main, newest wins)
        if self === ThemeStore.shared { Self.applyPack(t) }
        // build 14: the app's colours follow the camera, cross-fading
        withAnimation(.easeInOut(duration: 0.45)) {
            theme = t
            revision &+= 1
        }
    }

    func commit(_ t: CameraTheme? = nil) {
        // launch build: a camera locked behind Lahza Pro is never saved; the unlock sheet opens instead and the
        // camera is applied right after a purchase / restore
        if self === ThemeStore.shared, Pro.shared.isLocked((t ?? theme).id) {
            let want = t ?? theme
            preview(saved)
            UnlockPresenter.shared.show(camera: want.id) { [weak self] ok in if ok { self?.commit(want) } }
            return
        }
        let before = saved.mood
        if let t { preview(t) }
        // always redraw the camera on commit (the intro's pick must show on the camera screen)
        withAnimation(.easeInOut(duration: 0.45)) { revision &+= 1 }
        saved = theme
        if let d = try? JSONEncoder().encode(theme) { UserDefaults.standard.set(d, forKey: key) }
        if self === ThemeStore.shared {
            Self.applyPack(theme)
            // build 19: switching to an occasion camera also picks its own photo look
            if let look = theme.mood?.occasionLook, before != theme.mood {
                NotificationCenter.default.post(name: ThemeStore.occasionLook, object: look)
            } else if theme.mood?.occasionLook == nil, let old = before?.occasionLook {
                // build 21: leaving an occasion camera drops its look (only if it is still on that look)
                NotificationCenter.default.post(name: ThemeStore.occasionLook, object: "leave:" + old)
            }
        }
    }

    func revert() { preview(saved) }

    /// Build 14: a stand-alone store for the intro's camera, so its previews never touch the saved camera.
    init(local t: CameraTheme) {
        theme = t
        saved = t
    }
}

// MARK: - mood camera bodies (build 14)

/// Hex sRGB helper for the mood palettes.
func hexRGB(_ h: UInt32) -> RGB { RGB(Double((h >> 16) & 0xFF) / 255, Double((h >> 8) & 0xFF) / 255, Double(h & 0xFF) / 255) }

/// The 12 mood camera bodies: each is its own colourway, silhouette, decorations, shutter cap and backdrop.
/// Every decoration is a static vector layer (no per-frame work).
enum Mood: String, CaseIterable, Codable, Identifiable {
    case funny, love, rage, luxury, royal, horror, party, nostalgia, chill, mystery, sad, energy
    /// Build 19: occasion cameras (after the classic colourways in the pickers, numbered from 20).
    case christmas, halloween
    /// Build 20: more occasions.
    case ramadan, birthday
    /// Build 21: more occasions.
    case eid, wedding, newyear
    /// Build 22: more occasions.
    case kids, graduation, engagement
    var id: String { rawValue }

    static let occasions: [Mood] = [.christmas, .halloween, .ramadan, .birthday, .eid, .wedding, .newyear, .kids, .graduation, .engagement]
    static let everyday: [Mood] = allCases.filter { !$0.isOccasion }
    var isOccasion: Bool { Mood.occasions.contains(self) }

    var number: String {
        if let k = Mood.occasions.firstIndex(of: self) { return String(format: "%02d", 20 + k) }
        return String(format: "%02d", (Mood.everyday.firstIndex(of: self) ?? 0) + 1)
    }

    /// Build 19: an occasion camera brings its own photo look (selected with the camera).
    var occasionLook: String? {
        switch self {
        case .christmas: return "fireside"
        case .halloween: return "pumpkin_night"
        case .ramadan: return "lantern_glow"
        case .birthday: return "frosting"
        case .kids: return "crayon_pop"
        case .graduation: return "honor_roll"
        case .engagement: return "rose_glow"
        case .eid: return "eid_morning"
        case .wedding: return "veil"
        case .newyear: return "midnight_spark"
        default: return nil
        }
    }

    /// Room above the flash for a topper, in body widths.
    var topper: CGFloat { self == .royal ? 0.075 : 0 }

    /// Dark backdrop moods get light ink on the screen around the camera.
    var darkBackdrop: Bool { [.rage, .horror, .party, .mystery, .christmas, .halloween, .ramadan, .newyear, .graduation].contains(self) }

    var backdrop: (top: RGB, bottom: RGB) {
        switch self {
        case .funny: return (hexRGB(0xFFF8DD), hexRGB(0xFFE9A8))
        case .love: return (hexRGB(0xFFF3F7), hexRGB(0xFFD9E6))
        case .rage: return (hexRGB(0x3A1A1C), hexRGB(0x1A0D0E))
        case .luxury: return (hexRGB(0xF5EFE3), hexRGB(0xE3D6BC))
        case .royal: return (hexRGB(0xF4EDFA), hexRGB(0xDCCBEE))
        case .horror: return (hexRGB(0x2A3326), hexRGB(0x141A12))
        case .party: return (hexRGB(0x2A1850), hexRGB(0x120A26))
        case .nostalgia: return (hexRGB(0xF8F1E2), hexRGB(0xEBDCC0))
        case .chill: return (hexRGB(0xEFFCF8), hexRGB(0xCDEFE9))
        case .mystery: return (hexRGB(0x221C36), hexRGB(0x0E0C18))
        case .sad: return (hexRGB(0xEEF2F6), hexRGB(0xD3DCE6))
        case .energy: return (hexRGB(0xF7FFE2), hexRGB(0xE2F7A8))
        case .christmas: return (hexRGB(0x1B3A2B), hexRGB(0x0C1D15))
        case .halloween: return (hexRGB(0x2B1838), hexRGB(0x120A18))
        case .ramadan: return (hexRGB(0x17224A), hexRGB(0x0A1026))
        case .birthday: return (hexRGB(0xEAF6FF), hexRGB(0xCDE9FB))
        case .kids: return (hexRGB(0xFFF9E8), hexRGB(0xFFEBB8))
        case .graduation: return (hexRGB(0x16233F), hexRGB(0x080E1C))
        case .engagement: return (hexRGB(0xFFF1F3), hexRGB(0xF8D6DD))
        case .eid: return (hexRGB(0xEFFAF4), hexRGB(0xCFEDDD))
        case .wedding: return (hexRGB(0xFFF7F2), hexRGB(0xF3DED6))
        case .newyear: return (hexRGB(0x141A2E), hexRGB(0x05070F))
        }
    }

    var theme: CameraTheme {
        func t(_ shape: CamShape, body: UInt32, trim: UInt32, bezel: UInt32, buttons: UInt32, dial: UInt32, flash: UInt32,
               shutter: UInt32, lens: UInt32) -> CameraTheme {
            var c = CameraTheme.make(rawValue, number, shape, body: hexRGB(body), trim: hexRGB(trim), bezel: hexRGB(bezel),
                                     buttons: hexRGB(buttons), dial: hexRGB(dial), flash: hexRGB(flash), shutter: hexRGB(shutter),
                                     lens: hexRGB(lens))
            c.mood = self
            return c
        }
        switch self {
        case .funny: return t(.pebble, body: 0xFFD43B, trim: 0xFFFFFF, bezel: 0xFF7A1A, buttons: 0x3EC1F3, dial: 0x3EC1F3, flash: 0xFF5FA2, shutter: 0xFFFFFF, lens: 0x3EC1F3)
        case .love: return t(.pebble, body: 0xFF8FB1, trim: 0xFFE3EC, bezel: 0xE8436F, buttons: 0xFFC2D4, dial: 0xFFE3EC, flash: 0xFFFFFF, shutter: 0xE8436F, lens: 0xFFC2D4)
        case .rage: return t(.block, body: 0x2A2426, trim: 0xB01E23, bezel: 0x3A3436, buttons: 0xB01E23, dial: 0x5A555E, flash: 0x5A555E, shutter: 0xD7262B, lens: 0xB01E23)
        case .luxury: return t(.classic, body: 0x232120, trim: 0xC9A44C, bezel: 0xC9A44C, buttons: 0xC9A44C, dial: 0xC9A44C, flash: 0xC9A44C, shutter: 0xE9D7A4, lens: 0xC9A44C)
        case .royal: return t(.classic, body: 0x5B2A86, trim: 0xE7C25A, bezel: 0xE7C25A, buttons: 0xE7C25A, dial: 0xE7C25A, flash: 0xE7C25A, shutter: 0xC1364F, lens: 0xE7C25A)
        case .horror: return t(.block, body: 0x34402F, trim: 0xE6E2CF, bezel: 0x5E7A3A, buttons: 0x8DBA3F, dial: 0xE6E2CF, flash: 0xE6E2CF, shutter: 0xC9D9A5, lens: 0x8DBA3F)
        case .party: return t(.classic, body: 0x7B2FF7, trim: 0x22E1FF, bezel: 0xFF2E9A, buttons: 0x22E1FF, dial: 0x22E1FF, flash: 0xFFE14D, shutter: 0xFF2E9A, lens: 0x22E1FF)
        case .nostalgia: return t(.block, body: 0xEFE3C8, trim: 0xB9B4AA, bezel: 0x6B4A2E, buttons: 0xD9813B, dial: 0xB9B4AA, flash: 0xB9B4AA, shutter: 0xD9813B, lens: 0xD9813B)
        case .chill: return t(.pebble, body: 0x9EE3D2, trim: 0xFFFFFF, bezel: 0x2E8F9E, buttons: 0xFFB45C, dial: 0xFFB45C, flash: 0xFFFFFF, shutter: 0xFFFFFF, lens: 0xFFB45C)
        case .mystery: return t(.classic, body: 0x2E2646, trim: 0x6E5FA8, bezel: 0x1A1628, buttons: 0x6E5FA8, dial: 0x6E5FA8, flash: 0x6E5FA8, shutter: 0xB6A8F0, lens: 0x6E5FA8)
        case .sad: return t(.classic, body: 0x8FA3B8, trim: 0xE3EAF1, bezel: 0x4E6378, buttons: 0xC7D3DF, dial: 0xC7D3DF, flash: 0xE3EAF1, shutter: 0xE3EAF1, lens: 0xC7D3DF)
        case .energy: return t(.block, body: 0xC6F432, trim: 0x111111, bezel: 0x111111, buttons: 0x111111, dial: 0x111111, flash: 0x111111, shutter: 0xFF4D2E, lens: 0x111111)
        // build 19: cranberry body, snow-cream trim, pine bezel, warm gold controls
        case .christmas: return t(.pebble, body: 0xB3232F, trim: 0xF6F0E4, bezel: 0x1E5A3A, buttons: 0xE2B24E, dial: 0xF6F0E4, flash: 0x1E5A3A, shutter: 0xE2B24E, lens: 0xE2B24E)
        // build 20: midnight-blue body, lantern-gold trim, deep teal bezel
        case .ramadan: return t(.classic, body: 0x1F2B5E, trim: 0xD9B25F, bezel: 0x0F5B64, buttons: 0xD9B25F, dial: 0xD9B25F, flash: 0x0F5B64, shutter: 0xE9CF8A, lens: 0xD9B25F)
        // build 20: sky-blue body, candle-yellow bezel, frosting-pink buttons
        case .birthday: return t(.pebble, body: 0x5BB8EE, trim: 0xFFFFFF, bezel: 0xFFD23F, buttons: 0xFF5C9A, dial: 0xFFFFFF, flash: 0xFF5C9A, shutter: 0xFFFFFF, lens: 0xFFD23F)
        // build 22: crayon-red body, primary blue bezel, sunshine-yellow controls
        case .kids: return t(.block, body: 0xFF4B3E, trim: 0xFFFFFF, bezel: 0x2F7DF6, buttons: 0xFFD23A, dial: 0xFFD23A, flash: 0x3CC66B, shutter: 0xFFD23A, lens: 0x2F7DF6)
        // build 22: academic-navy body, gold trim, ivory dial
        case .graduation: return t(.classic, body: 0x14284B, trim: 0xE8C35A, bezel: 0x0B1A33, buttons: 0xE8C35A, dial: 0xF4EFE2, flash: 0xE8C35A, shutter: 0xE8C35A, lens: 0xE8C35A)
        // build 22: rose body, rose-gold bezel and controls, a diamond cap
        case .engagement: return t(.pebble, body: 0xF2A7B6, trim: 0xF7E3D5, bezel: 0xC9837A, buttons: 0xE6B9A0, dial: 0xFFF5EF, flash: 0xFFF5EF, shutter: 0xFFFFFF, lens: 0xC9837A)
        // build 21: emerald body, ivory trim and bezel, festive gold controls
        case .eid: return t(.pebble, body: 0x17866A, trim: 0xFBF5E6, bezel: 0xFBF5E6, buttons: 0xE0B54F, dial: 0xFBF5E6, flash: 0xE0B54F, shutter: 0xFBF5E6, lens: 0xE0B54F)
        // build 21: pearl-ivory body, champagne-gold trim, blush bezel
        case .wedding: return t(.classic, body: 0xF6EEE6, trim: 0xD8B48A, bezel: 0xE9C9C4, buttons: 0xD8B48A, dial: 0xFFFFFF, flash: 0xE9C9C4, shutter: 0xFFFFFF, lens: 0xD8B48A)
        // build 21: midnight body, silver trim, champagne-gold controls
        case .newyear: return t(.block, body: 0x1B1F33, trim: 0xD9DCE6, bezel: 0x2C3352, buttons: 0xF2C14E, dial: 0xD9DCE6, flash: 0xF2C14E, shutter: 0xF2C14E, lens: 0xD9DCE6)
        // build 19: pumpkin body, licorice trim, dusk-purple bezel, slime-green buttons
        case .halloween: return t(.block, body: 0xEE7A1E, trim: 0x1C1420, bezel: 0x4A2868, buttons: 0x8FD14F, dial: 0x1C1420, flash: 0x4A2868, shutter: 0xEE7A1E, lens: 0x4A2868)
        }
    }
}
