import AVKit
import SwiftUI

@main
struct LahzaApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.settings)
                .environmentObject(model.engine)
                .environmentObject(model.roll)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    @Environment(\.scenePhase) private var phase
    @State private var didLaunch = false

    var body: some View {
        CameraScreen()
            .statusBarHidden(true)
            .fullScreenCover(isPresented: $model.showOnboarding) {
                OnboardingView()
                    .statusBarHidden(true)
                    .environmentObject(model)
                    .environmentObject(settings)
            }
            .onAppear(perform: launch)
            .onChange(of: phase) { _, p in
                guard didLaunch, settings.onboarded else { return }
                if p == .active { model.engine.start() }
                if p == .background { model.engine.stop() }
            }
    }

    private func launch() {
        guard !didLaunch else { return }
        didLaunch = true
        model.feel.prepare()
        if settings.onboarded { model.engine.start() }
        applyScene()
    }

    /// Launch arguments used by UI tests and screenshot runs.
    private func applyScene() {
        if let look = LaunchArgs.value("-look") {
            model.selectLook(LookLibrary.shared.index(of: look), animated: false, sound: false)
        }
        guard let scene = LaunchArgs.value("-scene") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            switch scene {
            case "manual":
                model.toggleManual()
                model.selectParam(.iso)
                settings.zebra = true
            case "aids":
                settings.zebra = true
                settings.peaking = true
                settings.grid = true
            case "settings": model.showSettings = true
            case "looks": model.showLooks = true
            case "roll":
                model.seedDemoRoll()
                model.showRoll = true
            case "video": model.setMode(.video)
            default: break
            }
        }
    }
}
