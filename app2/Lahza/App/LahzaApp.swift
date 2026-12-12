import AVKit
import LockedCameraCapture
import SwiftUI

@main
struct LahzaApp: App {
    @StateObject private var model: CameraControls

    init() {
        _ = LaunchClock.swiftStart
        _model = StateObject(wrappedValue: CameraControls())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .lahzaEnvironment(model)
                .preferredColorScheme(.light)
        }
    }
}

extension View {
    /// Every screen (and every full-screen cover) gets the same models.
    func lahzaEnvironment(_ model: CameraControls) -> some View {
        environmentObject(model)
            .environmentObject(model.router)
            .environmentObject(model.settings)
            .environmentObject(model.engine)
            .environmentObject(model.roll)
            .environmentObject(model.stats)
            .environmentObject(WorldStore.shared)
    }
}

struct RootView: View {
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var router: Router
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: WorldStore
    @Environment(\.scenePhase) private var phase
    @State private var didLaunch = false
    @State private var notice: String?

    var body: some View {
        ZStack {
            // the camera is not even built while the intro film plays (nothing heavy behind a full-screen film)
            if !router.showIntro { CameraScreen() } else { Color.black.ignoresSafeArea() }
            if router.showIntro {
                IntroFlow().transition(.opacity).zIndex(3)
            }
            if !router.showIntro { PermissionLayer() }
        }
        .overlay(alignment: .top) {
            if let msg = notice {
                Toast(text: msg).padding(.top, 60).onTapGesture { notice = nil }.accessibilityIdentifier("rec.notice")
            }
        }
        .qaProbe()
        .fullScreenCover(isPresented: $router.showRoll) {
            AlbumScreen().lahzaEnvironment(model).qaProbe().statusBarHidden(true)
        }
        .fullScreenCover(isPresented: $router.showSettings) {
            SettingsScreen().lahzaEnvironment(model).qaProbe().statusBarHidden(true)
        }
        .fullScreenCover(isPresented: $router.showCustomize) {
            CustomizeScreen().lahzaEnvironment(model).qaProbe().statusBarHidden(true)
        }
        .onReceive(NotificationCenter.default.publisher(for: Recorder.autoStopped)) { n in
            let r = (n.userInfo?["reason"] as? String).flatMap(Recorder.StopReason.init(rawValue:))
            let kept = n.userInfo?["kept"] as? Bool ?? false
            let msg: String
            switch (r == .lowDisk, kept) {
            case (true, true): msg = "Storage is almost full, so recording stopped. Your video so far is saved."
            case (true, false): msg = "Storage is almost full. Free up some space to record a video."
            case (false, true): msg = "Recording stopped because the video couldn't be written. Your video so far is saved."
            case (false, false): msg = "The video couldn't be recorded. Please try again."
            }
            Feedback.shared.play(.error)
            withAnimation(W.spring) { notice = msg }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { withAnimation { notice = nil } }
        }
        .statusBarHidden(true)
        .onAppear(perform: launch)
        .onContinueUserActivity(NSUserActivityTypeLockedCameraCapture) { _ in model.openToCamera() }
        .onChange(of: phase) { _, p in
            guard didLaunch, settings.onboarded else { return }
            if p == .active {
                model.feel.wake()
                model.stats.markToday()
                if !model.engine.pausedForCover { model.engine.start() }
            }
            if p == .background {
                if model.engine.isRecording { model.engine.toggleRecording() }
                model.engine.stop()
                model.feel.sleep()
            }
        }
    }

    private func launch() {
        guard !didLaunch else { return }
        didLaunch = true
        model.feel.prepare()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { Pro.shared.start() }
        if settings.onboarded && !router.showIntro && !model.startedEarly { model.engine.start() }
        applyScene()
    }

    /// Launch arguments used by UI tests (QA scenes).
    private func applyScene() {
        if let look = LaunchArgs.value("-look") {
            model.selectLook(LookLibrary.shared.index(of: look), animated: false, sound: false)
        } else if LaunchArgs.value("-theme") != nil, let own = WorldCatalog.ownLook(store.world.id) {
            model.selectLook(id: own, animated: false, sound: false)
        }
        guard let scene = LaunchArgs.value("-scene") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            switch scene {
            case "drawer": settings.grid = true; model.setDrawer(true)
            case "manual":
                model.setManualMode(true, sound: false)
                model.rotor(.shutter).step(2)
                model.setDrawer(true)
            case "rec":
                model.setMode(.video)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { model.fireShutter() }
            case "print": model.demoPrint()
            case "settings": router.showSettings = true
            case "customize": router.showCustomize = true
            case "chooser": model.openChooser()
            case "stats": router.settingsRoute = "stats"; router.showSettings = true
            case "toast": model.lookRotor.step(1)
            case "roll": model.seedDemoRoll { router.showRoll = true }
            case "decorate": model.seedDemoRoll { router.albumRoute = "decorate"; router.showRoll = true }
            case "write": model.seedDemoRoll { router.albumRoute = "write"; router.showRoll = true }
            case "decorate-video":
                DemoVideo.make { url in
                    if let url {
                        let m = CapturedMedia(kind: .video, data: nil, fileURL: url, rawURL: nil, fileExtension: "mov",
                                              lookID: "natural", thumbnail: Recorder.thumbnail(for: url))
                        model.roll.add(m, frame: PrintFrame.current)
                    }
                    router.albumRoute = "decorate"
                    router.showRoll = true
                }
            case "front": model.flipCamera()
            case "video": model.setMode(.video)
            default: break
            }
        }
    }
}

/// A themed toast (SPEC §6.12): the world's tape strip / plate sliding in with the label face.
struct Toast: View {
    let text: String
    var body: some View {
        Text(verbatim: text)
            .font(W.font(15, .semibold)).foregroundStyle(W.ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20).padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(W.panel).shadow(color: .black.opacity(0.3), radius: 10, y: 6))
            .padding(.horizontal, 30)
            .transition(.move(edge: .top).combined(with: .opacity))
    }
}

// MARK: - QA probes (UI tests only; never shown or active outside --ui-testing)

struct FeelProbeView: View {
    @ObservedObject var probe = FeelProbe.shared
    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .accessibilityElement().accessibilityIdentifier("qa.feel").accessibilityLabel("feel")
            .accessibilityValue("\(probe.count) \(probe.last) adds=\(probe.photoAdds) \(probe.packInfo)")
            .allowsHitTesting(false)
    }
}

struct EngineProbeView: View {
    @ObservedObject var probe = EngineProbe.shared
    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .accessibilityElement().accessibilityIdentifier("qa.engine").accessibilityLabel("engine")
            .accessibilityValue(probe.text).allowsHitTesting(false)
    }
}

struct LagProbeView: View {
    @ObservedObject var probe = LagProbe.shared
    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .accessibilityElement().accessibilityIdentifier("qa.lag").accessibilityLabel("lag")
            .accessibilityValue(probe.text).allowsHitTesting(false)
    }
}

/// UI tests: the current world id on every screen.
struct WorldProbeView: View {
    @ObservedObject var store = WorldStore.shared
    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .accessibilityElement().accessibilityIdentifier("qa.world").accessibilityLabel("world")
            .accessibilityValue("\(store.world.id) \(store.world.variant.rawValue) rev=\(store.revision)").allowsHitTesting(false)
    }
}

extension View {
    func qaProbe() -> some View {
        overlay(alignment: .bottomTrailing) {
            if LaunchArgs.uiTesting {
                ZStack { FeelProbeView(); EngineProbeView(); LagProbeView(); WorldProbeView(); LaunchProbeView() }
            }
        }
    }
}
