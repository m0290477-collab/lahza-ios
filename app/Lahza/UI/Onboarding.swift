import AVFoundation
import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    @State private var mark = LensMarkPart(theme: .titanium)
    @State private var appear = false

    var body: some View {
        ZStack {
            PlateBackground(theme: .black)
            VStack(spacing: 18) {
                Spacer(minLength: 10)
                SceneHost(part: mark)
                    .frame(width: 250, height: 250)
                    .scaleEffect(appear ? 1 : 0.86)
                    .opacity(appear ? 1 : 0)
                OnboardingTitle()
                OnboardingRows()
                    .padding(.horizontal, 22)
                Spacer(minLength: 6)
                OnboardingBegin(begin: begin)
                Text(verbatim: L("onb.privacy"))
                    .font(.system(size: 12, design: .rounded))
                    .multilineTextAlignment(.center)
                    .opacity(0.6)
                    .padding(.horizontal, 30)
                    .padding(.bottom, 10)
            }
            .foregroundStyle(.white)
        }
        .onAppear {
            Feedback.shared.prepare()
            withAnimation(.spring(response: 0.9, dampingFraction: 0.8)) { appear = true }
        }
        .accessibilityIdentifier("onboarding")
    }

    private func begin() {
        Feedback.shared.play(.shutterFire)
        settings.onboarded = true
        model.showOnboarding = false
        model.engine.start()
    }
}

struct OnboardingTitle: View {
    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Text(verbatim: "Lahza").font(.system(size: 40, weight: .bold, design: .serif))
                Text(verbatim: "·").font(.system(size: 34, weight: .light)).opacity(0.5)
                Text(verbatim: "لحظة").font(.system(size: 38, weight: .bold))
            }
            .environment(\.layoutDirection, .leftToRight)
            Text(verbatim: L("onb.tagline"))
                .font(.system(size: 16, weight: .medium, design: .rounded))
                .opacity(0.78)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
    }
}

struct OnboardingRows: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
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
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color(red: 0.95, green: 0.78, blue: 0.42))
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.white.opacity(0.08)))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.system(size: 15, weight: .semibold, design: .rounded))
                Text(verbatim: text).font(.system(size: 13, design: .rounded)).opacity(0.65)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}

struct OnboardingBegin: View {
    let begin: () -> Void

    var body: some View {
        Button(action: begin) {
            Text(verbatim: L("onb.begin"))
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(Color(red: 0.14, green: 0.11, blue: 0.06))
                .frame(maxWidth: 300)
                .frame(height: 56)
                .background(
                    Capsule().fill(LinearGradient(colors: [Color(red: 0.97, green: 0.85, blue: 0.56), Color(red: 0.74, green: 0.56, blue: 0.26)],
                                                  startPoint: .top, endPoint: .bottom))
                )
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
                .shadow(color: .black.opacity(0.4), radius: 8, y: 4)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 30)
        .accessibilityIdentifier("onb.begin")
    }
}
