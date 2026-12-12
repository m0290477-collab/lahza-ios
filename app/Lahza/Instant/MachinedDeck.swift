import SwiftUI
import UIKit

// Build 64 (owner 2026-12-12, picked style 1 "Machined Deck" for the PRO drawer): a dark brushed / machined
// aluminium deck with real depth, knurled silver dials with an accent pointer, engraved cream labels, metal
// toggle switches with a small accent lamp and ON / OFF engraved beside them, lens buttons as machined pucks (the
// selected one in the accent), and the timer on one line. Colours come from each camera (its body tints the
// deck, its strongest part colour is the accent, cream is the engraving), so it follows all 29 bodies.
// Speed: the brushed grain is one small bitmap made once and tiled; every static part (deck, knob collars,
// knurled caps, pucks) is flattened into its own Metal layer, so turning a dial only rotates a cached layer.

enum Deck {
    /// The camera's strongest colour (bezel, buttons, body, shutter, dial: the most saturated one that is not
    /// too dark), muted to the app's grown-up level. Night: its copper bezel; Coral: its coral body.
    static var accentRGB: RGB {
        let t = ThemeStore.shared.theme
        let parts: [CamPart] = [.bezel, .buttons, .body, .shutter, .dial, .trim]
        func sat(_ c: RGB) -> Double { max(c.r, c.g, c.b) - min(c.r, c.g, c.b) }
        let best = parts.map { t.rgb($0) }
            .filter { $0.luma > 0.18 && $0.luma < 0.9 }
            .max { sat($0) < sat($1) }
        guard let b = best, sat(b) > 0.12 else { return Clay.pal.accentRGB }
        return b.muted
    }
    static var accent: Color { accentRGB.color }
    static var accentDeep: Color { accentRGB.tone(-0.28).color }
    static var accentLight: Color { accentRGB.tone(0.18).color }
    /// Ink on the accent (dark on light accents such as gold or lime).
    static var onAccent: Color { accentRGB.luma > 0.6 ? Color(white: 0.1) : Color.white }

    /// Engraved cream (labels) and its dim twin (captions).
    static let cream = Color(red: 0.93, green: 0.89, blue: 0.80)
    static let creamDim = Color(red: 0.93, green: 0.89, blue: 0.80).opacity(0.62)

    /// The deck metal: dark graphite with a breath of the body colour.
    static var metalRGB: RGB { RGB(0.165, 0.165, 0.172).mixed(ThemeStore.shared.theme.rgb(.body), 0.06) }
    static var metal: Color { metalRGB.color }
    static var metalLight: Color { metalRGB.tone(0.10).color }
    static var metalDeep: Color { RGB(0.08, 0.08, 0.085).mixed(metalRGB, 0.3).color }

    /// Silver for dials, pucks and toggles.
    static let silverHi = Color(white: 0.93)
    static let silver = Color(white: 0.76)
    static let silverLo = Color(white: 0.48)

    /// A small brushed-metal grain (horizontal streaks), made once and tiled.
    static let grain: UIImage = {
        let w = 192, h = 96
        let r = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: {
            let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false; return f
        }())
        var seed: UInt64 = 0x9E3779B97F4A7C15
        func rnd() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 33) / Double(1 << 31) }
        return r.image { ctx in
            let g = ctx.cgContext
            for y in 0..<h {
                // streaks: every row a little lighter or darker, broken into long runs
                var x = 0
                while x < w {
                    let run = 12 + Int(rnd() * 70)
                    let v = rnd()
                    let a = v > 0.5 ? (v - 0.5) * 0.10 : (0.5 - v) * 0.12
                    g.setFillColor((v > 0.5 ? UIColor.white : UIColor.black).withAlphaComponent(a).cgColor)
                    g.fill(CGRect(x: x, y: y, width: min(run, w - x), height: 1))
                    x += run
                }
            }
        }
    }()
}

/// Engraved text: cream with a dark cut above and a faint light lip below, letter-spaced.
struct Engraved: View {
    let text: String
    let size: CGFloat
    var weight: Font.Weight = .semibold
    var color: Color = Deck.creamDim
    var tracking: CGFloat = 1.2

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: size, weight: weight))
            .tracking(tracking)
            .foregroundStyle(color)
            .shadow(color: Color.black.opacity(0.85), radius: 0, x: 0, y: -0.6)
            .shadow(color: Color.white.opacity(0.10), radius: 0, x: 0, y: 0.7)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

/// The deck plate itself: brushed graphite, bevelled edge, inner shadow and four screws.
struct DeckPlate: View {
    let u: CGFloat
    @ObservedObject private var theme = ThemeStore.shared

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18 * u, style: .continuous)
        let _ = theme.theme.id // redraw when the camera changes
        ZStack {
            shape.fill(LinearGradient(colors: [Deck.metalLight, Deck.metal, Deck.metalDeep], startPoint: .top, endPoint: .bottom))
            Image(uiImage: Deck.grain).resizable(resizingMode: .tile).clipShape(shape).blendMode(.overlay).opacity(0.9)
            // a soft sheen across the top third
            shape.fill(LinearGradient(stops: [.init(color: Color.white.opacity(0.07), location: 0),
                                              .init(color: Color.white.opacity(0.0), location: 0.35)],
                                      startPoint: .top, endPoint: .bottom))
            // bevel: light top edge, dark bottom edge
            shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.28), Color.white.opacity(0.04), Color.black.opacity(0.6)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 1.6 * u)
            shape.inset(by: 3 * u).strokeBorder(Color.black.opacity(0.35), lineWidth: 1 * u)
            // screws in the corners
            GeometryReader { g in
                let p: CGFloat = 9 * u
                ForEach(0..<4, id: \.self) { i in
                    DeckScrew(d: 7 * u, angle: Double(i) * 37 + 20)
                        .position(x: i % 2 == 0 ? p : g.size.width - p, y: i < 2 ? p : g.size.height - p)
                }
            }
        }
        .shadow(color: Color.black.opacity(0.6), radius: 12 * u, y: -3 * u)
        .flattened(pad: 18 * u)
        .accessibilityHidden(true)
    }
}

struct DeckScrew: View {
    let d: CGFloat
    let angle: Double
    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [Color(white: 0.85), Color(white: 0.45)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: d * 0.7))
            Circle().strokeBorder(Color.black.opacity(0.5), lineWidth: 0.5)
            Rectangle().fill(Color.black.opacity(0.55)).frame(width: d * 0.7, height: max(0.6, d * 0.12)).rotationEffect(.degrees(angle))
        }
        .frame(width: d, height: d)
    }
}

/// A recessed dark well (mode segment, film strip, timer track).
struct DeckWell<S: InsettableShape>: View {
    let shape: S
    let u: CGFloat
    var body: some View {
        ZStack {
            shape.fill(Color.black.opacity(0.55))
            shape.strokeBorder(LinearGradient(colors: [Color.black.opacity(0.75), Color.white.opacity(0.12)], startPoint: .top, endPoint: .bottom), lineWidth: 1.2 * u)
        }
    }
}

/// The knurled silver dial cap (static: flattened; the pointer and rotation are applied outside).
struct DeckDialCap: View {
    let d: CGFloat
    let u: CGFloat
    var body: some View {
        ZStack {
            // dark collar the dial sits in
            Circle().fill(Color.black.opacity(0.7)).frame(width: d + 5 * u, height: d + 5 * u)
            Circle().fill(Color.black.opacity(0.55)).frame(width: d, height: d).offset(y: 2.4 * u).blur(radius: 2.2 * u)
            // knurled rim
            Circle().fill(AngularGradient(colors: [Deck.silverHi, Deck.silverLo, Deck.silverHi, Deck.silverLo, Deck.silverHi], center: .center))
                .frame(width: d, height: d)
            ForEach(0..<48, id: \.self) { k in
                Rectangle().fill(Color.black.opacity(0.32)).frame(width: 0.7 * u, height: d * 0.11)
                    .offset(y: -d / 2 + d * 0.055)
                    .rotationEffect(.degrees(Double(k) * 7.5))
            }
            // spun face
            Circle().fill(AngularGradient(colors: [Color(white: 0.92), Color(white: 0.70), Color(white: 0.95), Color(white: 0.66),
                                                   Color(white: 0.90), Color(white: 0.72), Color(white: 0.92)], center: .center))
                .frame(width: d * 0.76, height: d * 0.76)
            ForEach(1..<5, id: \.self) { k in
                Circle().strokeBorder(Color.black.opacity(0.05), lineWidth: 0.5)
                    .frame(width: d * 0.76 * CGFloat(k) / 4.4, height: d * 0.76 * CGFloat(k) / 4.4)
            }
            Circle().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.8), Color.black.opacity(0.35)], startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
                .frame(width: d * 0.76, height: d * 0.76)
        }
        .frame(width: d + 6 * u, height: d + 6 * u)
        .flattened(pad: 4 * u)
    }
}

/// Cream tick scale around a dial (static per stop count).
struct DeckTicks: View {
    let count: Int
    let d: CGFloat
    let u: CGFloat
    var body: some View {
        let n = max(2, min(count, 15))
        ZStack {
            ForEach(0..<n, id: \.self) { k in
                let frac = Double(k) / Double(n - 1)
                let major = k == 0 || k == n - 1 || k == n / 2
                Capsule().fill(Deck.cream.opacity(major ? 0.85 : 0.5))
                    .frame(width: (major ? 1.6 : 1.1) * u, height: (major ? 5 : 3.4) * u)
                    .offset(y: -d / 2 - 6.5 * u)
                    .rotationEffect(.degrees(-135 + 270 * frac))
            }
        }
        // the ticks sit outside the dial: give the layer the whole ring, or the flattened layer clips them away
        .frame(width: d + 18 * u, height: d + 18 * u)
        .flattened(pad: 2 * u)
    }
}

/// A metal bat-handle toggle on a hex nut, an accent lamp to its left, ON / OFF engraved to its right.
struct DeckToggle: View {
    let on: Bool
    let u: CGFloat
    var body: some View {
        HStack(spacing: 5 * u) {
            // the lamp
            Circle()
                .fill(on ? Deck.accentLight : Color(white: 0.12))
                .frame(width: 5.5 * u, height: 5.5 * u)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.6), lineWidth: 0.6))
                .shadow(color: on ? Deck.accent.opacity(0.95) : .clear, radius: 4 * u)
            ZStack {
                // nut
                Circle().fill(RadialGradient(colors: [Deck.silverHi, Deck.silverLo], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 9 * u))
                    .frame(width: 13 * u, height: 13 * u)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.55), lineWidth: 0.7))
                // lever (up = ON), its ball tip lit from above
                VStack(spacing: 0) {
                    Circle().fill(RadialGradient(colors: [Color.white, Deck.silver], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 4 * u))
                        .frame(width: 6.5 * u, height: 6.5 * u)
                    Capsule().fill(LinearGradient(colors: [Deck.silverLo, Deck.silverHi, Deck.silverLo], startPoint: .leading, endPoint: .trailing))
                        .frame(width: 3.2 * u, height: 9 * u)
                }
                .shadow(color: Color.black.opacity(0.6), radius: 1.2 * u, y: 1.5 * u)
                // flip first, then move: OFF points down (ball at the bottom), ON points up
                .scaleEffect(y: on ? 1 : -1)
                .offset(y: on ? -6 * u : 6 * u)
            }
            .frame(width: 14 * u, height: 30 * u)
            VStack(alignment: .leading, spacing: 9 * u) {
                Engraved(text: "ON", size: 6.5 * u, weight: .bold, color: on ? Deck.cream : Deck.creamDim, tracking: 0.6)
                Engraved(text: "OFF", size: 6.5 * u, weight: .bold, color: on ? Deck.creamDim : Deck.cream, tracking: 0.6)
            }
        }
        .animation(.spring(response: 0.22, dampingFraction: 0.6), value: on)
    }
}

/// A machined puck (lens buttons, macro, shot mode): spun silver, or the accent when selected.
struct DeckPuck<Label: View>: View {
    let on: Bool
    let d: CGFloat
    let u: CGFloat
    @ViewBuilder var label: Label

    var body: some View {
        ZStack {
            Circle().fill(Color.black.opacity(0.75)).frame(width: d + 4 * u, height: d + 4 * u)
            Group {
                if on {
                    Circle().fill(RadialGradient(colors: [Deck.accentLight, Deck.accent, Deck.accentDeep], center: UnitPoint(x: 0.4, y: 0.3), startRadius: 0, endRadius: d * 0.7))
                } else {
                    Circle().fill(AngularGradient(colors: [Color(white: 0.9), Color(white: 0.6), Color(white: 0.93), Color(white: 0.56), Color(white: 0.9)], center: .center))
                }
            }
            .frame(width: d, height: d)
            .overlay(Circle().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.75), Color.black.opacity(0.45)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.5), radius: 1.5 * u, y: 1.5 * u)
            label
                .foregroundStyle(on ? Deck.onAccent : Color(white: 0.18))
                .shadow(color: on ? .clear : Color.white.opacity(0.6), radius: 0, y: 0.6)
        }
        .frame(width: d + 4 * u, height: d + 4 * u)
    }
}

/// A machined capsule button (timer, customize / settings pucks use DeckPuck).
struct DeckCapsule<Label: View>: View {
    let on: Bool
    let h: CGFloat
    let u: CGFloat
    @ViewBuilder var label: Label

    var body: some View {
        label
            .foregroundStyle(on ? Deck.onAccent : Color(white: 0.18))
            .padding(.horizontal, 11 * u)
            .frame(height: h)
            .background(
                ZStack {
                    Capsule().fill(Color.black.opacity(0.75)).padding(-2 * u)
                    if on {
                        Capsule().fill(LinearGradient(colors: [Deck.accentLight, Deck.accent, Deck.accentDeep], startPoint: .top, endPoint: .bottom))
                    } else {
                        Capsule().fill(LinearGradient(colors: [Color(white: 0.9), Color(white: 0.7), Color(white: 0.6)], startPoint: .top, endPoint: .bottom))
                    }
                    Capsule().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.75), Color.black.opacity(0.45)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                }
                .shadow(color: Color.black.opacity(0.5), radius: 1.5 * u, y: 1.5 * u)
            )
    }
}
