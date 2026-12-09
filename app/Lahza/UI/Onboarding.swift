import AVFoundation
import SwiftUI

/// After the intro on first launch: a cream card over the camera that says what Lahza will ask for,
/// then starts the camera (the system permission prompts follow).
struct WelcomeCard: View {
    @EnvironmentObject var model: AppModel
    @State private var appear = false

    var body: some View {
        ZStack {
            Color.black.opacity(appear ? 0.28 : 0).ignoresSafeArea()
            VStack(spacing: 14) {
                Image("LahzaMark").resizable().scaledToFill()
                    .frame(width: 86, height: 86)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: Clay.shadow.opacity(0.3), radius: 6, y: 4)
                    .rotationEffect(.degrees(appear ? -4 : -18))
                VStack(spacing: 4) {
                    Text(verbatim: L("onb.title")).font(Clay.font(28, .heavy)).foregroundStyle(Clay.ink)
                    Text(verbatim: L("onb.tagline")).font(Clay.font(15, .semibold)).foregroundStyle(Clay.inkSoft)
                        .multilineTextAlignment(.center)
                }
                VStack(alignment: .leading, spacing: 10) {
                    row("camera.fill", Clay.coral, "onb.camera.t", "onb.camera.s")
                    row("mic.fill", Clay.sky, "onb.mic.t", "onb.mic.s")
                    row("photo.on.rectangle.angled", Clay.coralDeep, "onb.photos.t", "onb.photos.s")
                }
                .padding(.vertical, 4)
                Button { model.finishWelcome() } label: {
                    Text(verbatim: L("onb.begin"))
                        .font(Clay.font(17, .heavy))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(ClayFill.coral(Capsule()))
                        .shadow(color: Clay.shadow.opacity(0.35), radius: 4, y: 4)
                }
                .buttonStyle(SquishStyle())
                .accessibilityIdentifier("onb.begin")
                Text(verbatim: L("onb.privacy")).font(.system(size: 12)).foregroundStyle(Clay.inkSoft)
                    .multilineTextAlignment(.center)
            }
            .padding(22)
            .background(
                RoundedRectangle(cornerRadius: 34, style: .continuous)
                    .fill(Clay.cream)
                    .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous).strokeBorder(Color.white.opacity(0.8), lineWidth: 2))
                    .shadow(color: Clay.shadow.opacity(0.35), radius: 24, y: 12)
            )
            .padding(.horizontal, 20)
            .scaleEffect(appear ? 1 : 0.85)
            .opacity(appear ? 1 : 0)
        }
        .environment(\.colorScheme, .light)
        .onAppear {
            Feedback.shared.prepare()
            Feedback.shared.play(.pop)
            withAnimation(.spring(response: 0.5, dampingFraction: 0.72)) { appear = true }
        }
    }

    private func row(_ icon: String, _ c: Color, _ t: String, _ s: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                .frame(width: 34, height: 34).background(Circle().fill(c))
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: L(t)).font(Clay.font(15, .heavy)).foregroundStyle(Clay.ink)
                Text(verbatim: L(s)).font(.system(size: 13)).foregroundStyle(Clay.inkSoft).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}
