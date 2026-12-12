import AVKit
import LockedCameraCapture
import SwiftUI

@main
struct LahzaApp: App {
    @StateObject private var model: AppModel

    init() {
        _ = LaunchClock.swiftStart
        _model = StateObject(wrappedValue: AppModel())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.settings)
                .environmentObject(model.engine)
                .environmentObject(model.roll)
                .environmentObject(ThemeStore.shared)
                .environmentObject(model.stats)
                .preferredColorScheme(.light)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    @Environment(\.scenePhase) private var phase
    @State private var didLaunch = false
    @State private var recordNotice: String?

    var body: some View {
        ZStack {
            // build 15: the camera is not even mounted while the intro plays (full-screen, opaque, nothing heavy)
            if !model.showIntro { CameraScreen() } else { Color.black.ignoresSafeArea() }
            if model.showWelcome {
                WelcomeCard()
                    .transition(.opacity)
                    .zIndex(2)
            }
            if model.showIntro {
                IntroView()
                    .transition(.opacity)
                    .zIndex(3)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if LaunchArgs.uiTesting { FeelProbeView(); EngineProbeView(); LagProbeView() }
        }
        .overlay(alignment: .bottomLeading) {
            if LaunchArgs.uiTesting { LaunchProbeView() }
        }
        .overlay(alignment: .topLeading) {
            if LaunchArgs.uiTesting && LaunchArgs.value("-scene") == "export-bench" { ExportBenchProbeView() }
        }
        .overlay(alignment: .top) {
            if let msg = recordNotice {
                Text(verbatim: msg)
                    .font(Clay.font(15, .heavy)).foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20).padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.black.opacity(0.85)))
                    .padding(.horizontal, 30).padding(.top, 70)
                    .transition(.opacity)
                    .onTapGesture { recordNotice = nil }
                    .accessibilityIdentifier("rec.notice")
            }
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
            withAnimation { recordNotice = msg }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { withAnimation { recordNotice = nil } }
        }
        .statusBarHidden(true)
        .onAppear(perform: launch)
        // launch build: the Lock Screen camera's "open Lahza" and the capture control land on a ready camera
        .onContinueUserActivity(NSUserActivityTypeLockedCameraCapture) { _ in model.openToCamera() }
        .onChange(of: phase) { _, p in
            guard didLaunch, settings.onboarded else { return }
            if p == .active {
                model.feel.wake()
                model.stats.markToday()
                // not while the album / Customize / Settings still covers the camera (heat)
                if !model.engine.pausedForCover { model.engine.start() }
            }
            if p == .background {
                // build 54: a recording in progress is finished and kept (not left open across the background)
                if model.engine.isRecording { model.engine.toggleRecording() }
                model.engine.stop()
                model.feel.sleep()
            }
        }
    }

    private func launch() {
        guard !didLaunch else { return }
        didLaunch = true
        // build 15: CI renders the intro videos offline (simulator), nothing else runs
        if LaunchArgs.has("--render-intros") {
            DispatchQueue.global(qos: .userInitiated).async { IntroRenderer.renderAll() }
            return
        }
        model.feel.prepare()
        // launch build: Lahza Pro product + entitlement, off the launch path
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { Pro.shared.start() }
        // build 17: not while an intro plays at launch (introFinished starts it)
        if settings.onboarded && !LaunchArgs.has("--intro-demo") && !model.showIntro && !model.startedEarly { model.engine.start() }
        applyScene()
    }

    /// Launch arguments used by UI tests and screenshot runs.
    private func applyScene() {
        if let look = LaunchArgs.value("-look") {
            model.selectLook(LookLibrary.shared.index(of: look), animated: false, sound: false)
        } else if LaunchArgs.value("-theme") != nil, let own = ThemeStore.shared.theme.mood?.occasionLook {
            // build 21: a camera set by launch argument (screenshots) shows its own look like a picked one
            model.selectLook(id: own, animated: false, sound: false)
        }
        if let f = LaunchArgs.value("-flash") {
            model.engine.flash = f == "on" ? .on : (f == "auto" ? .auto : .off)
        }
        guard let scene = LaunchArgs.value("-scene") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            switch scene {
            case "manual":
                model.setManualMode(true, sound: false)
                model.rotor(.shutter).step(2)
                model.rotor(.iso).step(3)
                model.setDrawer(true)
            case "drawer":
                settings.grid = true
                model.setDrawer(true)
            case "aids":
                settings.zebra = true
                settings.peaking = true
                settings.grid = true
            case "rec":
                model.setMode(.video)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { model.fireShutter() }
            case "print":
                model.demoPrint()
            case "settings": model.showSettings = true
            case "customize": model.showCustomize = true
            case "chooser":
                // build 54: Settings > Change camera with the PRO drawer left open (screenshots)
                model.setDrawer(true)
                model.openChooser()
            case "styles":
                model.hubRoute = .styles
                model.showSettings = true
            case "stats":
                model.hubRoute = .stats
                model.showSettings = true
            case "toast":
                model.lookRotor.step(1)
            case "roll":
                model.seedDemoRoll { model.showRoll = true }
            case "decorate":
                model.seedDemoRoll {
                    model.albumRoute = "decorate"
                    model.showRoll = true
                }
            case "ink":
                // ink bar v2 screenshots: the first demo print open in Write on the print
                model.seedDemoRoll {
                    model.albumRoute = "write"
                    model.showRoll = true
                }
            case "print-pair":
                // build 54 screenshots: photo prints + a clip from the recorder (square) + an older tall clip
                model.seedDemoRoll {
                    ExportBench.recordedClip(seconds: 3) { rec in
                        DemoVideo.make { tall in
                            for u in [tall, rec].compactMap({ $0 }) {
                                let m = CapturedMedia(kind: .video, data: nil, fileURL: u, rawURL: nil, fileExtension: "mov",
                                                      lookID: "natural", thumbnail: Recorder.thumbnail(for: u))
                                model.roll.add(m, frame: PrintFrame.current)
                            }
                            if let d = LaunchArgs.value("-detail") { model.albumRoute = "detail-" + d }
                            model.showRoll = true
                        }
                    }
                }
            case "export-bench":
                // build 54 (QA): full-size export runs with peak memory
                ExportBench.start()
            case "decorate-video":
                // build 41: a demo clip (stored on its side, as phones store turned clips) opened in the video editor
                // build 54: --demo-long uses a full-size 10 s 1080p 60 fps clip (what a phone records) instead
                // build 58: --demo-4k uses a 4K 30 fps 6 s clip (what build 57 records) for the framed-save crash test
                let make: (@escaping (URL?) -> Void) -> Void = LaunchArgs.has("--demo-4k") ? { done in
                    DispatchQueue.global(qos: .userInitiated).async {
                        let u = ExportBench.makeClip(w: 3840, h: 2160, fps: 30, seconds: 6, audio: true)
                        DispatchQueue.main.async { done(u) }
                    }
                } : LaunchArgs.has("--demo-full-short") ? { done in
                    // build 60 (QA): full-size 1080p clip, 3 s at 30 fps (a full-size framed save the CI simulator finishes)
                    DispatchQueue.global(qos: .userInitiated).async {
                        let u = ExportBench.makeClip(w: 1920, h: 1080, fps: 30, seconds: 3, audio: true)
                        DispatchQueue.main.async { done(u) }
                    }
                } : LaunchArgs.has("--demo-long") ? { done in
                    DispatchQueue.global(qos: .userInitiated).async {
                        let u = ExportBench.makeClip(w: 1920, h: 1080, fps: 60, seconds: 10, audio: true)
                        DispatchQueue.main.async { done(u) }
                    }
                } : DemoVideo.make
                make { url in
                    if let url {
                        let m = CapturedMedia(kind: .video, data: nil, fileURL: url, rawURL: nil, fileExtension: "mov",
                                              lookID: "natural", thumbnail: Recorder.thumbnail(for: url))
                        model.roll.add(m, frame: PrintFrame.current)
                    }
                    model.albumRoute = "decorate"
                    model.showRoll = true
                }
            case "front":
                model.flipCamera()
            case "video": model.setMode(.video)
            default: break
            }
        }
    }
}


/// UI tests only: exposes the sound/haptic counter as an accessibility value ("count last").
struct FeelProbeView: View {
    @ObservedObject var probe = FeelProbe.shared
    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityIdentifier("qa.feel")
            .accessibilityLabel("feel")
            .accessibilityValue("\(probe.count) \(probe.last) adds=\(probe.photoAdds) \(probe.packInfo)")
            .allowsHitTesting(false)
    }
}

/// UI tests only: the viewfinder's live frame count and switch state ("frames=N switching=0 mode=video ...").
struct EngineProbeView: View {
    @ObservedObject var probe = EngineProbe.shared
    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityIdentifier("qa.engine")
            .accessibilityLabel("engine")
            .accessibilityValue(probe.text)
            .allowsHitTesting(false)
    }
}

/// UI tests (build 63): main-thread stalls per marked action, readable on every screen.
struct LagProbeView: View {
    @ObservedObject var probe = LagProbe.shared
    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityIdentifier("qa.lag")
            .accessibilityLabel("lag")
            .accessibilityValue(probe.text)
            .allowsHitTesting(false)
    }
}

extension View {
    /// UI tests: the sound/haptic counter on full-screen covers and sheets too.
    func qaProbe() -> some View {
        overlay(alignment: .bottomTrailing) {
            if LaunchArgs.uiTesting {
                ZStack { FeelProbeView(); EngineProbeView(); LagProbeView() }
            }
        }
    }
}
