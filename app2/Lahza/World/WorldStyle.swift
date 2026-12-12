import CoreMotion
import SwiftUI
import UIKit

/// Style read from the current world. Every themed screen gets its colours, fonts, springs and surfaces here
/// (or from `@EnvironmentObject WorldStore`), so the whole app follows the selected camera (C4).
enum W {
    static var world: ThemeWorld { WorldStore.shared.world }
    static var store: WorldStore { WorldStore.shared }

    // palette
    static var bodyRGB: RGB { store.color(.body) }
    static var accentRGB: RGB { store.color(.lens) }
    static var creamRGB: RGB { RGB(hex: world.palette.cream) }
    static var glowRGB: RGB { RGB(hex: world.palette.glow) }
    static var body: Color { bodyRGB.color }
    static var accent: Color { accentRGB.color }
    static var accent2: Color { store.color(.trim).color }
    static var glow: Color { glowRGB.color }
    static var cream: Color { creamRGB.color }

    /// The panel surface (sheets, Settings cards, editor chrome) and readable ink on it (≥ 4.5:1, ContrastTests).
    static var panelRGB: RGB { world.materials["panel"]?.rgb ?? creamRGB }
    static var panel: Color { panelRGB.color }
    static var panelLight: Color { panelRGB.tone(0.12).color }
    static var panelDeep: Color { panelRGB.tone(-0.14).color }
    static var card: Color { panelRGB.mixed(panelRGB.luma > 0.5 ? RGB(1, 1, 1) : RGB(0, 0, 0), 0.08).color }
    static var inkRGB: RGB { readable(on: panelRGB, prefer: RGB(hex: world.palette.ink)) }
    static var ink: Color { inkRGB.color }
    static var inkSoft: Color { softInk(on: panelRGB).color }
    /// The accent as text on the panel (lifted towards the ink until it reads at 4.5:1).
    static var accentText: Color { readableAccent(on: panelRGB).color }
    static var onAccent: Color { readable(on: accentRGB, prefer: creamRGB).color }
    static let shadow = Color.black
    static let rec = Color(red: 0.93, green: 0.22, blue: 0.20)

    /// Full-screen backdrop: the world's vertical gradient.
    static var backdrop: LinearGradient {
        LinearGradient(colors: [RGB(hex: world.palette.bgTop).color, RGB(hex: world.palette.bgBottom).color], startPoint: .top, endPoint: .bottom)
    }
    static var backdropRGB: RGB { RGB(hex: world.palette.bgTop).mixed(RGB(hex: world.palette.bgBottom), 0.5) }
    /// Ink on the full-screen backdrop.
    static var onBackdrop: Color { readable(on: backdropRGB, prefer: RGB(hex: world.palette.ink)).color }

    // fonts
    static func font(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { WorldFonts.font(world.fontFiles.label, size, weight: weight) }
    static func display(_ size: CGFloat) -> Font { WorldFonts.font(world.fontFiles.display, size, weight: .bold) }

    // motion
    static var spring: Animation {
        let s = world.parts.spring
        return .spring(response: s.response, dampingFraction: s.damping)
    }

    // MARK: contrast helpers

    static func readable(on bg: RGB, prefer: RGB) -> RGB {
        if prefer.contrast(bg) >= 4.5 { return prefer }
        let dark = RGB(0.10, 0.09, 0.09), light = RGB(0.98, 0.97, 0.95)
        var c = prefer
        let target = bg.contrast(dark) >= bg.contrast(light) ? dark : light
        for _ in 0..<20 where c.contrast(bg) < 4.5 { c = c.mixed(target, 0.15) }
        return c.contrast(bg) >= 4.5 ? c : target
    }

    static func softInk(on bg: RGB) -> RGB {
        var c = readable(on: bg, prefer: RGB(hex: world.palette.ink)).mixed(bg, 0.28)
        let target = readable(on: bg, prefer: RGB(hex: world.palette.ink))
        for _ in 0..<20 where c.contrast(bg) < 4.5 { c = c.mixed(target, 0.15) }
        return c
    }

    static func readableAccent(on bg: RGB) -> RGB {
        var a = accentRGB
        let ink = readable(on: bg, prefer: RGB(hex: world.palette.ink))
        for _ in 0..<30 where a.contrast(bg) < 4.5 { a = a.mixed(ink, 0.1) }
        return a
    }
}

// MARK: - gyro sheen (one shared, slow source; paused when still or hot)

/// The light angle for specular sheens. Updates at most 12 times a second and only when the phone really tilts
/// (≥ 1.5°); stops after 3 s still, in Low Power Mode and when the phone is thermally serious (SPEC §5, §9).
final class Sheen: ObservableObject {
    static let shared = Sheen()
    @Published private(set) var tilt: CGSize = .zero
    private let motion = CMMotionManager()
    private var lastMove = Date()
    private var suspended = false

    func start() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive, !suspended else { return }
        guard !ProcessInfo.processInfo.isLowPowerModeEnabled, ProcessInfo.processInfo.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 12.0
        motion.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let self, let m else { return }
            let t = CGSize(width: max(-1, min(1, m.attitude.roll / 0.6)), height: max(-1, min(1, (m.attitude.pitch - 0.8) / 0.6)))
            if abs(t.width - self.tilt.width) > 0.05 || abs(t.height - self.tilt.height) > 0.05 {
                self.tilt = t
                self.lastMove = Date()
            } else if Date().timeIntervalSince(self.lastMove) > 3 {
                self.motion.stopDeviceMotionUpdates()
            }
        }
    }

    /// A touch or a camera change wakes it again.
    func nudge() { if !motion.isDeviceMotionActive { lastMove = Date(); start() } }

    func setSuspended(_ s: Bool) {
        suspended = s
        if s { motion.stopDeviceMotionUpdates() } else { start() }
    }
}

// MARK: - material surface (SPEC §5)

/// A real-looking surface: the theme's texture tile clipped to the shape, a bevel (lit top edge, shaded lower
/// edge), a specular sheen that follows the gyro (sharp on metal / gloss, a soft grazing rim on velvet, paper,
/// concrete) and a contact shadow. A Customize colour tints the tile.
struct MaterialSurface<S: InsettableShape>: View {
    let slot: String
    let shape: S
    var tint: RGB? = nil
    var bevel: CGFloat = 3
    var shadow: CGFloat = 1
    @EnvironmentObject private var store: WorldStore

    var body: some View {
        let w = store.world
        let m = w.materials[slot] ?? w.materials["body"]!
        let base = tint ?? m.rgb
        ZStack {
            shape.fill(base.color)
            if let name = w.textures[slot], let img = TextureCache.image(name) {
                Image(uiImage: img).resizable(resizingMode: .tile)
                    .opacity(tint == nil ? 1 : 0.55)
                    .blendMode(tint == nil ? .normal : .multiply)
                    .clipShape(shape)
            }
            // bevel: a lit inner top edge and a shaded inner bottom edge
            shape.inset(by: bevel / 2)
                .stroke(LinearGradient(colors: [Color.white.opacity(m.sheen == .soft ? 0.18 : 0.38), Color.white.opacity(0)],
                                       startPoint: .top, endPoint: .center), lineWidth: bevel)
            shape.inset(by: bevel / 2)
                .stroke(LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(0.30)],
                                       startPoint: .center, endPoint: .bottom), lineWidth: bevel)
            SheenLayer(shape: shape, kind: m.sheen)
            shape.strokeBorder(Color.black.opacity(0.22), lineWidth: 0.6)
        }
        .compositingGroup()
        .shadow(color: Color.black.opacity(0.42 * shadow), radius: 1.2 * shadow, y: 1 * shadow)
        .shadow(color: Color.black.opacity(0.28 * shadow), radius: 10 * shadow, y: 7 * shadow)
    }
}

/// The moving highlight, in its own small view so a tilt redraws only this layer.
struct SheenLayer<S: InsettableShape>: View {
    let shape: S
    let kind: SheenKind
    @ObservedObject private var sheen = Sheen.shared

    var body: some View {
        let t = sheen.tilt
        let a = UnitPoint(x: 0.2 + 0.3 * t.width, y: 0.0 + 0.25 * t.height)
        let b = UnitPoint(x: 0.8 + 0.3 * t.width, y: 1.0 + 0.25 * t.height)
        switch kind {
        case .sharp:
            shape.fill(LinearGradient(stops: [.init(color: .white.opacity(0), location: 0.25), .init(color: .white.opacity(0.22), location: 0.42),
                                              .init(color: .white.opacity(0), location: 0.55)], startPoint: a, endPoint: b))
                .blendMode(.screen).allowsHitTesting(false)
        case .satin:
            shape.fill(LinearGradient(colors: [.white.opacity(0.12), .white.opacity(0), .black.opacity(0.10)], startPoint: a, endPoint: b))
                .allowsHitTesting(false)
        case .soft:
            shape.inset(by: 1).stroke(LinearGradient(colors: [.white.opacity(0.20), .white.opacity(0)], startPoint: a, endPoint: .center), lineWidth: 2)
                .allowsHitTesting(false)
        }
    }
}

// MARK: - buttons

/// A round push button made of the theme's control material. Sinks when pressed, plays the pack's sound.
struct WorldButtonStyle: ButtonStyle {
    var size: CGFloat
    var tone: Tone = .accent
    var lit = false
    var feel: Feel? = .pop

    enum Tone { case accent, body, panel }

    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        let fill: RGB = {
            switch tone {
            case .accent: return W.accentRGB
            case .body: return W.bodyRGB
            case .panel: return W.panelRGB.tone(W.panelRGB.luma > 0.5 ? -0.06 : 0.1)
            }
        }()
        let ink = W.readable(on: fill, prefer: tone == .panel ? W.inkRGB : W.creamRGB)
        return ZStack {
            Circle().fill(Color.black.opacity(0.32)).offset(y: down ? 0.5 : 2).blur(radius: 2)
            Circle().fill(LinearGradient(colors: [fill.tone(0.14).color, fill.color, fill.tone(-0.16).color], startPoint: .top, endPoint: .bottom))
            Circle().inset(by: 0.75).stroke(LinearGradient(colors: [Color.white.opacity(0.45), Color.white.opacity(0)], startPoint: .top, endPoint: .center), lineWidth: 1.5)
            configuration.label
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(ink.color)
            if lit { Circle().strokeBorder(W.accent, lineWidth: 2.5).padding(1.5) }
        }
        .frame(width: size, height: size)
        .padding(max(0, (44 - size) / 2))
        .contentShape(Rectangle())
        .padding(-max(0, (44 - size) / 2))
        .scaleEffect(down ? 0.93 : 1)
        .offset(y: down ? 1.5 : 0)
        .animation(.spring(response: 0.18, dampingFraction: 0.6), value: down)
        .onChange(of: down) { _, d in if d, let f = feel { Feedback.shared.play(f) } }
    }
}

/// Presses in a little (used for cards, chips and part views).
struct PressStyle: ButtonStyle {
    var depth: CGFloat = 1.5
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .offset(y: configuration.isPressed ? depth : 0)
            .animation(.spring(response: 0.2, dampingFraction: 0.65), value: configuration.isPressed)
    }
}

/// Squishes (chips, small toggles).
struct SquishStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.18, dampingFraction: 0.5), value: configuration.isPressed)
    }
}

/// A pill button in the theme's style (the primary action on sheets: `settings.cta`).
struct WorldPill: View {
    let title: String
    var icon: String? = nil
    var filled = true
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon).font(.system(size: 15, weight: .semibold)) }
                Text(verbatim: title).font(W.font(16, .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(filled ? W.onAccent : W.accentText)
            .padding(.horizontal, 20).frame(minHeight: 48)
            .background(Capsule().fill(filled ? W.accent : Color.clear))
            .overlay(Capsule().strokeBorder(W.accentText.opacity(filled ? 0 : 0.8), lineWidth: 1.5))
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }
}
