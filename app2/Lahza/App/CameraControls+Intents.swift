import Combine
import ImageIO
import SwiftUI
import UIKit

/// Launch build: Siri & Shortcuts ("Take a photo with Lahza", "Open Luxury in Lahza").
extension CameraControls {
    func installIntentHandling() {
        NotificationCenter.default.addObserver(forName: IntentInbox.note, object: nil, queue: .main) { [weak self] _ in
            self?.drainIntents()
        }
        // UI tests: pretend Siri asked (the intent itself runs in the system, out of a test's reach)
        if LaunchArgs.uiTesting {
            if LaunchArgs.has("--intent-shoot") { IntentInbox.send(.shoot(0)) }
            if let id = LaunchArgs.value("-intent-open") { IntentInbox.send(.open(id)) }
        }
        DispatchQueue.main.async { [weak self] in self?.drainIntents() }
    }

    func drainIntents() {
        guard let r = IntentInbox.take() else { return }
        switch r {
        case .open(let id):
            openToCamera()
            if let id, id != WorldStore.shared.world.id, WorldCatalog.world(id) != nil {
                // a Lahza Pro camera opens the unlock sheet instead (WorldStore.commit)
                feel.play(.theme, intensity: 0.8)
                WorldStore.shared.commit(id)
            }
        case .shoot(let seconds):
            openToCamera()
            whenLive(timeout: 6) { [weak self] in
                guard let self else { return }
                if seconds > 0 { self.startCountdown(seconds) } else { self.engine.capturePhoto() }
            }
        }
    }

    /// Runs `go` once the viewfinder shows live frames (or after `timeout` seconds).
    private func whenLive(timeout: Double, _ go: @escaping () -> Void) {
        let start = CACurrentMediaTime()
        func poll() {
            if engine.hasFrame || CACurrentMediaTime() - start > timeout { go(); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { poll() }
        }
        poll()
    }
}

extension CameraControls {
    /// Camera Control: the "Camera" picker lists the cameras the person can use (free ones, or all with Pro).
    func installCameraControlPicker() {
        let refresh: () -> Void = { [weak self] in
            guard let self else { return }
            let usable = WorldCatalog.all.filter { !Pro.shared.isLocked($0.id) }
            self.engine.cameraControlTitles = usable.map { $0.name }
            self.engine.cameraControlIndex = usable.firstIndex(where: { $0.id == WorldStore.shared.world.id }) ?? 0
            self.engine.onCameraFromControl = { [weak self] i in
                guard usable.indices.contains(i), usable[i].id != WorldStore.shared.world.id else { return }
                self?.feel.play(.theme, intensity: 0.8)
                WorldStore.shared.commit(usable[i].id)
            }
        }
        refresh()
        // after unlocking Pro the list grows; it applies the next time the session configures (lens / resume)
        Pro.shared.$unlocked.dropFirst().receive(on: DispatchQueue.main).sink { _ in refresh() }.store(in: &intentBag)
        WorldStore.shared.$world.map(\.id).removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] id in
            guard let self else { return }
            let usable = WorldCatalog.all.filter { !Pro.shared.isLocked($0.id) }
            self.engine.cameraControlIndex = usable.firstIndex(where: { $0.id == id }) ?? 0
        }.store(in: &intentBag)
    }
}


/// Which screen covers the camera (album, Settings, Customize, intro / chooser) and deep links for UI tests.
final class Router: ObservableObject {
    @Published var showSettings = false
    @Published var showRoll = false
    @Published var showIntro = false
    @Published var showWelcome = false
    @Published var showCustomize = false
    /// Opens Settings on a page (UI tests / deep links).
    @Published var settingsRoute: String?
    /// Album deep link for UI tests ("decorate", "write", "detail-video", "detail-photo").
    var albumRoute: String?
    /// A launch with the intro off shows only the camera chooser.
    var introPickerOnly = false
    /// The chooser opened from Settings (no film): the saved camera stays preselected.
    var introReturning = false
    /// Settings is closing only to open the chooser: keep the camera paused in between.
    var coverHold = false
}

enum ImageTools {
    /// A decoded thumbnail of encoded image data, at most `maxPixel` on its long side, upright.
    static func downsample(_ data: Data, maxPixel: Int) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: maxPixel]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}
