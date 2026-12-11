import ImageIO
import SwiftUI
import UIKit

/// The instant camera's palette: coral-pink body, sky-blue parts, warm cream prints and backgrounds.
enum Clay {
    /// Body and button colours follow the chosen colourway (Customize); the rest of the UI stays cream.
    /// Build 23 (owner: "a kids' app"): UI fills take muted, grown-up versions of the camera's colours.
    static var coral: Color { ThemeStore.shared.theme.rgb(.body).muted.color }
    static var coralLight: Color { ThemeStore.shared.theme.rgb(.body).muted.tone(0.12).color }
    static var coralDeep: Color { ThemeStore.shared.theme.rgb(.body).muted.tone(-0.18).color }
    static var sky: Color { ThemeStore.shared.theme.rgb(.buttons).muted.color }
    static var skyLight: Color { ThemeStore.shared.theme.rgb(.buttons).muted.tone(0.12).color }
    static var skyDeep: Color { ThemeStore.shared.theme.rgb(.buttons).muted.tone(-0.18).color }
    /// Build 14: the app's surfaces and accents follow the selected camera (owner 23:53: "the app's colour must
    /// change"). Sheets stay light tints of the mood so dark text keeps its contrast; the full-screen backdrops
    /// (camera, album, print viewer, intro) take the mood's own colours, dark ones included.
    static var pal: AppPalette { AppPalette.for(ThemeStore.shared.theme.mood) }
    static var accent: Color { pal.accent }
    static var accentSky: Color { pal.accentSky }
    static var creamUI: Color { pal.surface }
    static let cream = Color(red: 0.973, green: 0.933, blue: 0.863)
    static var creamLight: Color { pal.surfaceLight }
    static var creamDeep: Color { pal.surfaceDeep }
    /// Build 15 (owner 01:00): the app chrome is dark (near-black, charcoal cards, white titles, grey subtitles);
    /// the selected camera only tints the accent. Text on the chrome:
    static let ink = Color.white
    static let inkSoft = Color(red: 0.63, green: 0.63, blue: 0.66)
    /// The camera body and its drawer keep their own light, moulded-plastic palette.
    static let bodyInk = Color(red: 0.31, green: 0.24, blue: 0.22)
    static let bodyInkSoft = Color(red: 0.31, green: 0.24, blue: 0.22).opacity(0.62)
    static let bodyCreamUI = Color(red: 0.973, green: 0.945, blue: 0.895)
    static let bodyCreamLight = Color(red: 0.995, green: 0.978, blue: 0.945)
    static let bodyCreamDeep = Color(red: 0.890, green: 0.820, blue: 0.710)
    /// Text / icons on an accent fill (dark on the bright accents such as lime, gold, yellow).
    static var onAccent: Color { pal.accentLuma > 0.62 ? Color.black : Color.white }
    static let glass = Color(red: 0.13, green: 0.15, blue: 0.20)
    static let rec = Color(red: 0.93, green: 0.22, blue: 0.20)
    static let shadow = Color(red: 0.0, green: 0.0, blue: 0.0)

    /// Soft studio backdrop: warm cream at the top melting into pale sky blue (or the mood's own backdrop).
    static var backdrop: LinearGradient {
        // near-black with a faint tint of the camera's accent at the bottom
        LinearGradient(stops: [
            .init(color: Color(white: 0.05), location: 0),
            .init(color: Color(white: 0.02), location: 0.6),
            .init(color: pal.accent.opacity(0.16), location: 1),
        ], startPoint: .top, endPoint: .bottom)
    }
    static var onBackdrop: Color { Color.white.opacity(0.8) }

    static func font(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        // build 23: one refined grotesk everywhere, a step lighter and a touch smaller (owner: "kids' app")
        let w: Font.Weight = (weight == .heavy || weight == .black) ? .semibold : (weight == .bold ? .medium : weight)
        return .system(size: size * 0.92, weight: w, design: .default)
    }
}

/// Build 17 (owner: the PRO panel and Settings looked flat grey and their labels were unreadable): warm light
/// surfaces tinted to the selected camera (like its body), dark ink, accent text darkened until it reads at
/// WCAG 4.5:1 or better on both the surface and the cards. Checked for every preset (b17/contrast.py).
enum Warm {
    // Build 23 (owner: the app looked like a kids' app next to the reference): the PRO panel, Settings, album and
    // Customize use a dark graphite surface, hairline edges, warm off-white type and a muted accent. The names stay
    // ("Warm") so every screen follows; accent text is lifted until it reads at 4.5:1 on the surface and cards.
    static let creamRGB = RGB(0.085, 0.085, 0.092)
    static let whiteRGB = RGB(0.125, 0.125, 0.135)
    static let inkRGB = RGB(0.925, 0.910, 0.885)
    static let softRGB = RGB(0.620, 0.605, 0.585)
    static let ink = Color(red: 0.925, green: 0.910, blue: 0.885)
    static let inkSoft = Color(red: 0.620, green: 0.605, blue: 0.585)

    /// The tint: the body colour, or the camera's accent when the body is dark (Rage, Luxury, Night...).
    private static var tintRGB: RGB {
        let b = ThemeStore.shared.theme.rgb(.body)
        return b.luma > 0.35 ? b : Clay.pal.accentRGB
    }
    static var surfaceRGB: RGB { creamRGB.mixed(tintRGB, 0.035) }
    static var cardRGB: RGB { whiteRGB.mixed(tintRGB, 0.03) }
    static var deepRGB: RGB { RGB(0.21, 0.21, 0.225).mixed(tintRGB, 0.05) }
    static var surface: Color { surfaceRGB.color }
    static var card: Color { cardRGB.color }
    static var deep: Color { deepRGB.color }
    /// The camera's accent as text: darkened towards the ink until it reads on the surface and the cards.
    static var accentText: Color {
        var a = Clay.pal.accentRGB.muted
        let s = surfaceRGB, c = cardRGB
        for _ in 0..<40 {
            if min(a.contrast(s), a.contrast(c)) >= 4.5 { break }
            a = a.mixed(inkRGB, 0.08)
        }
        return a.color
    }
    /// Ink on a filled accent / body pill.
    static func ink(on fill: RGB) -> Color {
        let dark = RGB(0.10, 0.10, 0.11)
        return fill.contrast(dark) >= fill.contrast(RGB(1, 1, 1)) ? dark.color : Color.white
    }

    static func fill<S: InsettableShape>(_ s: S) -> ClayFill<S> {
        ClayFill(shape: s, light: card, base: surface, deep: deep, highlight: 0.7)
    }
}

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

/// A chunky plastic fill: a vertical gradient with a soft top highlight and a darker lower edge.
struct ClayFill<S: InsettableShape>: View {
    let shape: S
    let light: Color
    let base: Color
    let deep: Color
    var highlight: Double = 0.55

    var body: some View {
        ZStack {
            // build 23: a satin fill (a gentle top-to-bottom falloff) with a hairline lit edge, no candy gloss
            shape.fill(LinearGradient(colors: [base.mixedWith(light, 0.35), base, base.mixedWith(deep, 0.35)], startPoint: .top, endPoint: .bottom))
            shape.inset(by: 0.5)
                .stroke(LinearGradient(colors: [Color.white.opacity(0.10 + 0.1 * highlight), Color.white.opacity(0.02)],
                                       startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
        }
    }
}

extension ClayFill {
    static func coral(_ s: S) -> ClayFill { ClayFill(shape: s, light: Clay.coralLight, base: Clay.coral, deep: Clay.coralDeep) }
    static func sky(_ s: S) -> ClayFill { ClayFill(shape: s, light: Clay.skyLight, base: Clay.sky, deep: Clay.skyDeep) }
    static func cream(_ s: S) -> ClayFill { ClayFill(shape: s, light: Color(white: 0.24), base: Color(white: 0.17), deep: Color(white: 0.11), highlight: 0.3) }
}

/// Round plastic push button (sky by default) that sinks when pressed, with its own sound + haptic.
struct ClayButtonStyle: ButtonStyle {
    var size: CGFloat
    var tone: Tone = .sky
    var lit = false
    var feel: Feel? = .pop

    enum Tone { case sky, coral, cream }

    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        ZStack {
            Circle().fill(Color.black.opacity(0.35)).offset(y: down ? 0.5 : 2).blur(radius: 2)
            fill
            configuration.label
                .font(.system(size: size * 0.34, weight: .medium))
                .foregroundStyle(tone == .cream ? Clay.ink : Color.white.opacity(0.92))
            if lit {
                Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 2).padding(2)
            }
        }
        .frame(width: size, height: size)
        // health audit: small clay buttons (30-40 pt) take touches in at least 44 x 44 pt; the look and the
        // layout stay exactly the same
        .padding(max(0, (44 - size) / 2))
        .contentShape(Rectangle())
        .padding(-max(0, (44 - size) / 2))
        .scaleEffect(down ? 0.92 : 1)
        .offset(y: down ? 1.5 : 0)
        .animation(.spring(response: 0.18, dampingFraction: 0.55), value: down)
        .onChange(of: down) { _, d in if d, let f = feel { Feedback.shared.play(f) } }
    }

    @ViewBuilder private var fill: some View {
        switch tone {
        case .sky: ClayFill.sky(Circle())
        case .coral: ClayFill.coral(Circle())
        case .cream: ClayFill.cream(Circle())
        }
    }
}

/// Sky-blue pill switch with a cream knob that slides (as on the camera body and in the drawer).
struct PillSwitch: View {
    let on: Bool
    var width: CGFloat
    var height: CGFloat
    var onTone: Color = Clay.sky
    var offTone: Color = Color(red: 0.24, green: 0.24, blue: 0.25)

    var body: some View {
        ZStack(alignment: on ? .trailing : .leading) {
            Capsule().fill(LinearGradient(colors: [on ? onTone.opacity(0.85) : offTone.opacity(0.85), on ? onTone : offTone],
                                          startPoint: .top, endPoint: .bottom))
                .overlay(Capsule().strokeBorder(Color.black.opacity(0.08), lineWidth: 1))
                .overlay(Capsule().inset(by: 2).stroke(Color.black.opacity(0.10), lineWidth: 2).blur(radius: 1.5).offset(y: 1).clipShape(Capsule()))
            ZStack {
                // build 23: a brushed-metal knob
                Circle().fill(LinearGradient(colors: [Color(white: 0.96), Color(white: 0.80)], startPoint: .top, endPoint: .bottom))
                Circle().strokeBorder(Color.black.opacity(0.25), lineWidth: 0.5)
            }
            .frame(width: height - 6, height: height - 6)
            .padding(3)
            .shadow(color: Clay.shadow.opacity(0.3), radius: 2, y: 1.5)
        }
        .frame(width: width, height: height)
        .animation(.spring(response: 0.28, dampingFraction: 0.62), value: on)
    }
}

/// A little starburst of strokes that pops around a lit part (like the sketch lines in the mockups).
struct PopLines: View {
    var color: Color = Color(red: 1.0, green: 0.80, blue: 0.40)
    var count = 3
    var spread: Double = 70
    var length: CGFloat = 9

    var body: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let r: CGFloat = min(size.width, size.height) / 2
            let inner: CGFloat = r - length
            let n: Double = Double(max(1, count - 1))
            for k in 0..<count {
                let deg: Double = -90 - spread / 2 + spread * Double(k) / n
                let a: CGFloat = CGFloat(deg * Double.pi / 180)
                let ca: CGFloat = cos(a), sa: CGFloat = sin(a)
                var p = Path()
                p.move(to: CGPoint(x: c.x + ca * inner, y: c.y + sa * inner))
                p.addLine(to: CGPoint(x: c.x + ca * r, y: c.y + sa * r))
                ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Bundled art loaded at @3x and cached (look swatches, real-body renders).
/// Owner (2026-12-11): switching cameras in the chooser lagged, skipped a camera, and once went blank. The real-body
/// renders (1500 px per body width since the HQ re-render) were decoded lazily on the main thread at first draw,
/// at full size, and kept forever in a plain dictionary. Now every image is decoded off the main thread when it can
/// be (RealSkin.prepare), downsampled with ImageIO to what the screen can show, decoded up front, and kept in an
/// NSCache that gives memory back under pressure.
enum Art {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        let mem = Int(min(Double(ProcessInfo.processInfo.physicalMemory) / 16, 320 * 1_048_576))
        c.totalCostLimit = max(96 * 1_048_576, mem)
        return c
    }()

    /// Real-body renders are 1500 px per body width. Customize zooms the body to ~1.6x the screen width, so they
    /// are decoded at 1.8x the screen's pixel width: full size on every current phone (look unchanged), smaller only
    /// on small screens. Never upscaled.
    static let rbFactor: CGFloat = {
        let px = min(UIScreen.main.nativeBounds.width, UIScreen.main.nativeBounds.height)
        return min(1, max(0.35, px * 1.8 / 1500))
    }()

    static func image(_ name: String) -> UIImage? {
        if let i = cache.object(forKey: name as NSString) { return i }
        guard let img = decode(name) else { return nil }
        store(img, name)
        return img
    }

    /// Already decoded and cached (no work).
    static func cached(_ name: String) -> UIImage? { cache.object(forKey: name as NSString) }
    /// Build 40 (Settings > Clear cache): drop every decoded image (they decode again when next drawn).
    static func purge() { cache.removeAllObjects() }

    static func store(_ img: UIImage, _ name: String) {
        cache.setObject(img, forKey: name as NSString, cost: cost(img))
    }

    static func cost(_ img: UIImage) -> Int {
        guard let cg = img.cgImage else { return 1 }
        return max(1, cg.bytesPerRow * cg.height)
    }

    static func url(_ name: String) -> URL? {
        let parts = name.split(separator: ".")
        guard parts.count == 2 else { return nil }
        return Bundle.main.url(forResource: String(parts[0]), withExtension: String(parts[1]))
    }

    /// Decode now (any thread): ImageIO thumbnail at the needed size, decoded immediately, no cache.
    static func decode(_ name: String) -> UIImage? {
        guard let url = Art.url(name),
              let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let h = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue, w > 0, h > 0 else { return nil }
        let f: CGFloat = name.hasPrefix("rb_") ? rbFactor : 1
        let maxPx = max(1, Int((CGFloat(max(w, h)) * f).rounded()))
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPx,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        // same size in points as before: scale 3 at the render's full size
        let actual = CGFloat(cg.width) / CGFloat(w)
        return UIImage(cgImage: cg, scale: 3 * actual, orientation: .up)
    }

    static func view(_ name: String) -> Image {
        if let i = image(name) { return Image(uiImage: i) }
        return Image(systemName: "circle.fill")
    }
}

extension View {
    /// Letter-spacing breaks Arabic joining, so tracking is only used for Latin scripts.
    func latinTracking(_ t: CGFloat) -> some View { tracking(isArabicUI ? 0 : t) }
}

let isArabicUI: Bool = (Bundle.main.preferredLocalizations.first ?? "en").hasPrefix("ar")

enum Insets {
    static var current: UIEdgeInsets {
        let w = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        var i = w?.safeAreaInsets ?? UIEdgeInsets(top: 47, left: 0, bottom: 34, right: 0)
        if i.top < 20 { i.top = 20 }
        return i
    }
}


/// The app's palette for a camera (build 15: dark chrome, the camera's colour as the accent only).
struct AppPalette {
    let surface: Color
    let surfaceLight: Color
    let surfaceDeep: Color
    let accent: Color
    let accentSky: Color
    let accentLuma: Double
    let accentRGB: RGB

    private static func make(_ a: UInt32, _ k: UInt32) -> AppPalette {
        // build 23: muted accents (no candy brights)
        let c = hexRGB(a).muted, k2 = hexRGB(k).muted
        return AppPalette(surface: Color(red: 0.07, green: 0.07, blue: 0.075), surfaceLight: Color(red: 0.11, green: 0.11, blue: 0.118),
                          surfaceDeep: Color(red: 0.2, green: 0.2, blue: 0.215), accent: c.color, accentSky: k2.color, accentLuma: c.luma, accentRGB: c)
    }

    static func `for`(_ m: Mood?) -> AppPalette {
        guard let m else { return make(0xEF8676, 0x8DB8E6) }
        switch m {
        case .funny: return make(0xFFC21A, 0x3EC1F3)
        case .love: return make(0xFF6F9C, 0xFFC2D4)
        case .rage: return make(0xE5383B, 0x9A9396)
        case .luxury: return make(0xD4AF55, 0xE9D7A4)
        case .royal: return make(0xB57BE8, 0xE7C25A)
        case .horror: return make(0x8DBA3F, 0xE6E2CF)
        case .party: return make(0xFF2E9A, 0x22E1FF)
        case .nostalgia: return make(0xE8914A, 0x5BA56E)
        case .chill: return make(0x4FD1C0, 0xFFB45C)
        case .mystery: return make(0xA795FF, 0x6E5FA8)
        case .sad: return make(0x8FB3D9, 0xC7D3DF)
        case .energy: return make(0xC6F432, 0xFFFFFF)
        case .christmas: return make(0xE2B24E, 0xE0473F)
        case .halloween: return make(0xFF8A2A, 0x8FD14F)
        case .ramadan: return make(0xE3BE6A, 0x2FA3AE)
        case .birthday: return make(0xFF5C9A, 0xFFD23F)
        case .kids: return make(0xFF4B3E, 0x2F7DF6)
        case .graduation: return make(0xE8C35A, 0x5C7CC4)
        case .engagement: return make(0xF27A93, 0xE6B9A0)
        case .eid: return make(0x2FBF8F, 0xE0B54F)
        case .wedding: return make(0xE3B9A8, 0xD8B48A)
        case .newyear: return make(0xF2C14E, 0xC9CFE0)
        }
    }
}


extension View {
    /// Cuts `mask` out of this view (a spotlight hole).
    func reverseMask<M: View>(@ViewBuilder _ mask: () -> M) -> some View {
        self.mask {
            Rectangle().overlay { mask().blendMode(.destinationOut) }.compositingGroup()
        }
    }
}

extension Color {
    /// Linear mix of two colours (sRGB), for satin fills.
    func mixedWith(_ o: Color, _ k: Double) -> Color { RGB(self).mixed(RGB(o), k).color }
}
