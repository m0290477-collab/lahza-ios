import AVFoundation
import SwiftUI

/// First run: "loading film". The leader is pulled across the gate onto the take-up spool, the back
/// closes, the lever winds to frame 1, and the camera opens.
struct OnboardingView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    @State private var appear = false
    @State private var loaded: CGFloat = 0.18
    @State private var closing = false

    var body: some View {
        ZStack {
            LeatherBody(theme: settings.theme)
            VStack(spacing: 16) {
                Spacer(minLength: 8)
                LensMark()
                    .frame(width: 168, height: 168)
                    .scaleEffect(appear ? 1 : 0.86)
                    .opacity(appear ? 1 : 0)
                OnboardingTitle()
                FilmGate(loaded: loaded)
                    .frame(height: 92)
                    .padding(.horizontal, 18)
                OnboardingRows()
                    .padding(.horizontal, 24)
                Spacer(minLength: 6)
                OnboardingBegin(begin: begin)
                Text(verbatim: L("onb.privacy"))
                    .font(.system(size: 12))
                    .multilineTextAlignment(.center)
                    .opacity(0.6)
                    .padding(.horizontal, 30)
                    .padding(.bottom, 10)
            }
            .foregroundStyle(.white)
            if closing { Color.black.opacity(0.92).ignoresSafeArea().transition(.opacity) }
        }
        .onAppear {
            Feedback.shared.prepare()
            withAnimation(.spring(response: 0.9, dampingFraction: 0.8)) { appear = true }
            withAnimation(.easeInOut(duration: 1.4).delay(0.4)) { loaded = 0.42 }
        }
    }

    private func begin() {
        Feedback.shared.play(.leverWind)
        withAnimation(.easeIn(duration: 0.45)) { loaded = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            Feedback.shared.play(.shutterFire)
            withAnimation(.easeIn(duration: 0.18)) { closing = true }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.72) {
            settings.onboarded = true
            model.showOnboarding = false
            model.engine.start()
        }
    }
}

/// The app's chrome lens mark in a polished bezel.
struct LensMark: View {
    var body: some View {
        ZStack {
            RoundShadow().scaleEffect(1.15).offset(y: 8)
            Image("LahzaMark").resizable().scaledToFill().clipShape(Circle())
            Circle().strokeBorder(LinearGradient(stops: ChromeGradient.stops, startPoint: .top, endPoint: .bottom), lineWidth: 6)
            ChromeSheen(strength: 0.5)
        }
        .accessibilityHidden(true)
    }
}

struct OnboardingTitle: View {
    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Text(verbatim: "LAHZA").font(Engrave.font(40, .bold)).tracking(6)
                    .foregroundStyle(LinearGradient(stops: ChromeGradient.stops, startPoint: .top, endPoint: .bottom))
                Text(verbatim: "·").font(.system(size: 30, weight: .light)).opacity(0.5)
                Text(verbatim: "لحظة").font(.system(size: 36, weight: .bold))
            }
            .environment(\.layoutDirection, .leftToRight)
            .shadow(color: .black.opacity(0.8), radius: 1, y: 1)
            Text(verbatim: L("onb.tagline"))
                .font(.system(size: 16, weight: .medium))
                .opacity(0.8)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
    }
}

/// Film canister on the left, the gate in the middle, the take-up spool on the right. `loaded` (0...1)
/// is how far the leader has been pulled across.
struct FilmGate: View {
    let loaded: CGFloat

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let canW = w * 0.2
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.55))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(LinearGradient(stops: ChromeGradient.stops, startPoint: .top, endPoint: .bottom), lineWidth: 1.5))
                FilmStripShape(frames: 3)
                    .frame(width: max(0, (w - canW) * loaded), height: h * 0.56)
                    .offset(x: canW * 0.85)
                    .overlay(alignment: .leading) {
                        Text(verbatim: "LAHZA 400  ▸ 1")
                            .font(Engrave.font(9, .semibold))
                            .foregroundStyle(Color(red: 1.0, green: 0.62, blue: 0.22).opacity(0.8))
                            .offset(x: canW * 0.85 + 14, y: -h * 0.17)
                            .opacity(loaded > 0.3 ? 1 : 0)
                    }
                Canister()
                    .frame(width: canW, height: h * 0.86)
                    .offset(x: 8)
                Spool()
                    .frame(width: h * 0.62, height: h * 0.62)
                    .rotationEffect(.degrees(Double(loaded) * 720))
                    .offset(x: w - h * 0.62 - 10)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .accessibilityHidden(true)
    }
}

/// An original film canister: olive with a cream label band and chrome caps.
struct Canister: View {
    var body: some View {
        VStack(spacing: 0) {
            cap
            ZStack {
                LinearGradient(colors: [Color(red: 0.16, green: 0.20, blue: 0.12), Color(red: 0.34, green: 0.40, blue: 0.24),
                                        Color(red: 0.12, green: 0.15, blue: 0.09)], startPoint: .leading, endPoint: .trailing)
                VStack(spacing: 1) {
                    Text(verbatim: "LAHZA").font(Engrave.font(10, .bold)).foregroundStyle(Color(red: 0.2, green: 0.16, blue: 0.1))
                    Text(verbatim: "400").font(Engrave.font(13, .bold)).foregroundStyle(Color(red: 0.75, green: 0.18, blue: 0.1))
                }
                .padding(.vertical, 3)
                .frame(maxWidth: .infinity)
                .background(RetroColor.cream.opacity(0.92))
            }
            cap
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .shadow(color: .black.opacity(0.6), radius: 3, x: 2, y: 2)
    }

    private var cap: some View {
        LinearGradient(stops: ChromeGradient.stops, startPoint: .leading, endPoint: .trailing).frame(height: 8)
    }
}

struct Spool: View {
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(stops: ChromeGradient.stops, startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().fill(Color.black.opacity(0.8)).padding(9)
            ForEach(0..<6, id: \.self) { k in
                Capsule().fill(Color(white: 0.7)).frame(width: 3, height: 14)
                    .offset(y: -9).rotationEffect(.degrees(Double(k) * 60))
            }
        }
    }
}

struct OnboardingRows: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            OnboardingRow(icon: "camera.aperture", title: L("onb.camera.t"), text: L("onb.camera.s"))
            OnboardingRow(icon: "mic", title: L("onb.mic.t"), text: L("onb.mic.s"))
            OnboardingRow(icon: "photo.badge.plus", title: L("onb.photos.t"), text: L("onb.photos.s"))
        }
    }
}

struct OnboardingRow: View {
    let icon: String
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                Art.view("button_small.png").resizable()
                Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color(white: 0.15))
            }
            .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.system(size: 15, weight: .semibold))
                Text(verbatim: text).font(.system(size: 13)).opacity(0.7)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}

struct OnboardingBegin: View {
    let begin: () -> Void
    @State private var down = false

    var body: some View {
        Button(action: begin) {
            Text(verbatim: L("onb.begin"))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Color(white: 0.1))
                .frame(maxWidth: 300)
                .frame(height: 56)
                .background(Capsule().fill(LinearGradient(stops: ChromeGradient.stops, startPoint: .top, endPoint: .bottom)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.6), lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 8, y: 4)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 30)
        .accessibilityIdentifier("onb.begin")
    }
}
