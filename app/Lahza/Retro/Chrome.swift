import SwiftUI
import UIKit

// MARK: leather body

/// Black (or tan / olive) pebbled leatherette with warm studio light that slides with device tilt.
struct LeatherBody: View {
    let theme: LeatherTheme

    var body: some View {
        ZStack {
            theme.base
            if let tile = Art.image(theme.texture) {
                Image(uiImage: tile).resizable(resizingMode: .tile)
            }
            StudioLight()
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Warm key light from the upper left plus a vignette; follows tilt a little.
struct StudioLight: View {
    @ObservedObject private var light = TiltLight.shared

    var body: some View {
        GeometryReader { g in
            let t = light.tilt
            ZStack {
                RadialGradient(colors: [Color(red: 1, green: 0.86, blue: 0.66).opacity(0.20), .clear],
                               center: UnitPoint(x: 0.22 - t.width * 0.25, y: 0.18 - t.height * 0.12),
                               startRadius: 0, endRadius: max(g.size.width, g.size.height) * 0.75)
                    .blendMode(.screen)
                LinearGradient(colors: [Color.black.opacity(0.0), Color.black.opacity(0.32)], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [.clear, Color.black.opacity(0.45)], center: .center,
                               startRadius: g.size.width * 0.45, endRadius: g.size.height * 0.75)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: chrome

enum ChromeGradient {
    /// Polished chrome seen edge-on: bright, dark band, bright, soft fall-off.
    static let stops: [Gradient.Stop] = [
        .init(color: Color(white: 0.38), location: 0.0),
        .init(color: Color(white: 0.97), location: 0.16),
        .init(color: Color(white: 0.70), location: 0.34),
        .init(color: Color(white: 0.22), location: 0.52),
        .init(color: Color(white: 0.58), location: 0.70),
        .init(color: Color(white: 0.92), location: 0.86),
        .init(color: Color(white: 0.45), location: 1.0),
    ]

    static func linear(_ tilt: CGSize, vertical: Bool) -> LinearGradient {
        let s = 0.12 * (vertical ? tilt.width : tilt.height)
        return LinearGradient(stops: stops,
                              startPoint: vertical ? UnitPoint(x: -s, y: 0.5) : UnitPoint(x: 0.5, y: -s),
                              endPoint: vertical ? UnitPoint(x: 1 - s, y: 0.5) : UnitPoint(x: 0.5, y: 1 - s))
    }
}

/// A chrome trim bar (body edge, deck separators).
struct ChromeBar: View {
    var vertical = false
    @ObservedObject private var light = TiltLight.shared

    var body: some View {
        Rectangle()
            .fill(ChromeGradient.linear(light.tilt, vertical: vertical))
            .overlay(Rectangle().fill(LinearGradient(colors: [Color.white.opacity(0.0), Color.white.opacity(0.25), .clear],
                                                     startPoint: vertical ? .top : .leading,
                                                     endPoint: vertical ? .bottom : .trailing)))
            .shadow(color: .black.opacity(0.55), radius: 2, x: 0, y: 1.5)
            .allowsHitTesting(false)
    }
}

/// Live anisotropic highlight for a round lathe-turned chrome part: a bright "bow tie" that stays put
/// while the part turns underneath, and swings with device tilt.
struct ChromeSheen: View {
    var strength: Double = 1
    @ObservedObject private var light = TiltLight.shared

    var body: some View {
        let a = Double(light.tilt.width) * 26 - 38
        AngularGradient(stops: [
            .init(color: .clear, location: 0.0),
            .init(color: Color.white.opacity(0.55 * strength), location: 0.04),
            .init(color: .clear, location: 0.12),
            .init(color: Color.black.opacity(0.22 * strength), location: 0.27),
            .init(color: .clear, location: 0.40),
            .init(color: Color.white.opacity(0.35 * strength), location: 0.54),
            .init(color: .clear, location: 0.62),
            .init(color: Color.black.opacity(0.18 * strength), location: 0.78),
            .init(color: .clear, location: 0.92),
            .init(color: Color.white.opacity(0.0), location: 1.0),
        ], center: .center, angle: .degrees(a))
        .blendMode(.overlay)
        .clipShape(Circle())
        .allowsHitTesting(false)
    }
}

/// A moving soft specular glint for static chrome parts.
struct ChromeGlint: View {
    var strength: Double = 1
    @ObservedObject private var light = TiltLight.shared

    var body: some View {
        let t = light.tilt
        LinearGradient(stops: [
            .init(color: .clear, location: 0.0),
            .init(color: Color.white.opacity(0.32 * strength), location: 0.45),
            .init(color: .clear, location: 0.62),
        ], startPoint: UnitPoint(x: -0.2 + t.width * 0.5, y: -0.2 + t.height * 0.4),
           endPoint: UnitPoint(x: 1.0 + t.width * 0.5, y: 1.0 + t.height * 0.4))
        .blendMode(.screen)
        .allowsHitTesting(false)
    }
}

/// A rendered chrome part with its glint, masked to its own shape.
struct ChromeArt: View {
    let name: String
    var glint = true

    var body: some View {
        let img = Art.view(name).resizable().interpolation(.high)
        img.overlay {
            if glint { ChromeGlint().mask { img } }
        }
        .allowsHitTesting(false)
    }
}

/// Soft round contact shadow under a round part.
struct RoundShadow: View {
    var body: some View {
        Art.view("shadow_round.png").resizable().allowsHitTesting(false)
    }
}

// MARK: engraved labels

/// White-filled engraving on the leather (camera hardware labels).
struct EngravedLabel: View {
    let text: String
    var size: CGFloat = 11
    var weight: Engrave.Weight = .semibold
    var color: Color? = nil
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Text(verbatim: text)
            .font(Engrave.font(size, weight))
            .tracking(size * 0.08)
            .foregroundStyle(color ?? settings.theme.ink.opacity(0.88))
            .shadow(color: .black.opacity(0.8), radius: 0, x: 0, y: -0.6)
            .shadow(color: .white.opacity(0.12), radius: 0, x: 0, y: 0.6)
            .fixedSize()
            .allowsHitTesting(false)
    }
}

/// Localized caption under a control (system font, Arabic-safe: no tracking in Arabic).
struct ControlCaption: View {
    let text: String
    var size: CGFloat = 11
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: size, weight: .semibold, design: .default))
            .latinTracking(0.6)
            .foregroundStyle(settings.theme.ink.opacity(0.8))
            .shadow(color: .black.opacity(0.8), radius: 0, x: 0, y: -0.6)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

// MARK: small chrome push button

struct ChromeButtonStyle: ButtonStyle {
    var size: CGFloat = 34
    var lit = false
    var feel: Feel = .button

    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        ZStack {
            Art.view("button_small.png").resizable()
                .brightness(down ? -0.12 : 0)
            configuration.label
                .font(.system(size: size * 0.34, weight: .bold))
                .foregroundStyle(lit ? RetroColor.amberDeep : Color(white: 0.16))
                .shadow(color: .white.opacity(0.5), radius: 0, x: 0, y: 0.6)
        }
        .frame(width: size, height: size)
        .scaleEffect(down ? 0.93 : 1)
        .offset(y: down ? 1 : 0)
        .animation(.spring(response: 0.16, dampingFraction: 0.55), value: down)
        .onChange(of: down) { _, d in if d { Feedback.shared.play(feel) } }
    }
}
