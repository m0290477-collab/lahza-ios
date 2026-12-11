import SwiftUI
import UIKit

// Health audit: the real-time SceneKit intro (IntroView3D / IntroDirector, build 15-28) was no longer reachable
// (the films in VideoIntro play instead, IntroViewLive is the fallback); it and its scene were removed. The two
// pieces other screens share stay here.

struct ThemeCard: View {
    let theme: CameraTheme
    let selected: Bool
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [theme.light(.body), theme.color(.body), theme.deep(.body)], startPoint: .topLeading, endPoint: .bottomTrailing))
            if let img = RealSkin.thumb(theme) {
                // build 24+: the rendered camera itself instead of a drawn colour stripe
                Image(uiImage: img).resizable().interpolation(.high).scaledToFit()
                    .frame(width: 44, height: 72)
                    .shadow(color: Color.black.opacity(0.35), radius: 3, y: 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .padding(.trailing, 5)
            } else {
                // a stripe of the trim + bezel colours
                HStack(spacing: 0) {
                    theme.color(.bezel).frame(width: 18)
                    theme.color(.trim).frame(width: 10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            if let m = theme.mood {
                MoodGlyph(mood: m, d: 22)
                    .padding(8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: theme.number).font(Clay.font(22, .heavy)).monospacedDigit()
                Text(verbatim: theme.name).font(Clay.font(11, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: RealSkin.thumb(theme) == nil ? nil : 56, alignment: .leading)
            .foregroundStyle(theme.ink(on: .body))
            .padding(10)
        }
        .frame(width: 104, height: 78)
        // launch build: locked cameras (Lahza Pro) carry a small lock
        .overlay(alignment: .bottomTrailing) { ProLockBadge(id: theme.id, size: 22).padding(5) }
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(selected ? Clay.ink : Color.white.opacity(0.5), lineWidth: selected ? 3.5 : 1.5))
        .overlay(alignment: .topTrailing) {
            if selected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Color.white, Clay.ink)
                    .offset(x: 7, y: -7)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .shadow(color: Clay.shadow.opacity(selected ? 0.4 : 0.18), radius: selected ? 9 : 4, y: selected ? 6 : 3)
        .rotationEffect(.degrees(selected ? -3 : 0))
        .scaleEffect(selected ? 1.1 : 0.94)
        .offset(y: selected ? -6 : 0)
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: selected)
    }
}

/// Comic impact lines + a star where a part snaps on.
struct ImpactBurst: View {
    let seed: Int
    @State private var t: CGFloat = 0
    var body: some View {
        ZStack {
            PopLines(color: Clay.ink.opacity(0.75), count: 5, spread: 300, length: 16)
                .scaleEffect(0.6 + 0.6 * t)
                .rotationEffect(.degrees(Double(seed % 7) * 11))
            Image(systemName: "sparkle")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Color.white)
                .shadow(color: Color(red: 1, green: 0.85, blue: 0.5), radius: 6)
                .scaleEffect(0.4 + t)
                .offset(x: 30, y: -26)
        }
        .opacity(Double(1 - t))
        .onAppear { withAnimation(.easeOut(duration: 0.5)) { t = 1 } }
    }
}
