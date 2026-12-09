import SwiftUI
import UIKit

/// Brushed metal plate behind the whole instrument.
struct PlateBackground: View {
    let theme: MetalTheme

    var body: some View {
        ZStack {
            Color(uiColor: theme.body)
                .overlay {
                    if let img = TextureStore.image(theme.plate) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                    }
                }
                .clipped()
            LinearGradient(colors: [Color.white.opacity(theme == .black ? 0.06 : 0.22), .clear, Color.black.opacity(0.28)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [.clear, Color.black.opacity(0.35)], center: .center, startRadius: 200, endRadius: 700)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Letter-spacing breaks Arabic joining, so tracking is only used for Latin scripts.
let isArabicUI: Bool = (Bundle.main.preferredLocalizations.first ?? "en").hasPrefix("ar")

extension View {
    func latinTracking(_ t: CGFloat) -> some View { tracking(isArabicUI ? 0 : t) }

    /// Text cut into the metal: ink with a one-pixel highlight below.
    func engraved(_ theme: MetalTheme, soft: Bool = false) -> some View {
        foregroundStyle(soft ? theme.inkSoft : theme.ink)
            .shadow(color: theme.highlight, radius: 0, x: 0, y: 0.8)
    }
}

/// A turned metal button cap.
struct MachinedButtonStyle: ButtonStyle {
    let theme: MetalTheme
    var size: CGFloat = 44
    var lit = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size * 0.38, weight: .semibold))
            .foregroundStyle(lit ? theme.accentColor : theme.ink)
            .frame(width: size, height: size)
            .background(MachinedCap(theme: theme, pressed: configuration.isPressed))
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, down in
                if down { Feedback.shared.play(.shutterDown, intensity: 0.5) }
            }
    }
}

struct MachinedCap: View {
    let theme: MetalTheme
    var pressed = false

    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: theme.swatch, startPoint: .topLeading, endPoint: .bottomTrailing))
            if let img = TextureStore.image(theme.lathe) {
                Image(uiImage: img).resizable().scaledToFill().clipShape(Circle()).opacity(0.55).blendMode(.overlay)
            }
            Circle().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.7), Color.black.opacity(0.45)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
        }
        .shadow(color: .black.opacity(pressed ? 0.15 : 0.35), radius: pressed ? 1 : 3, x: 0, y: pressed ? 1 : 2.5)
    }
}

/// Engraved panel used in sheets.
struct EngravedPanel<Content: View>: View {
    let theme: MetalTheme
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.black.opacity(theme == .black ? 0.35 : 0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Color.black.opacity(0.35), Color.white.opacity(0.35)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1)
            )
    }
}
