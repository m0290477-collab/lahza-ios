import Combine
import SwiftUI

/// Launch build: Siri & Shortcuts ("Take a photo with Lahza", "Open Luxury in Lahza").
extension AppModel {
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
            if let id, id != ThemeStore.shared.theme.id, let t = CameraTheme.presets.first(where: { $0.id == id }) {
                // a Lahza Pro camera opens the unlock sheet instead (ThemeStore.commit)
                feel.play(.theme, intensity: 0.8)
                ThemeStore.shared.commit(t)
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

extension AppModel {
    /// Camera Control: the "Camera" picker lists the cameras the person can use (free ones, or all with Pro).
    func installCameraControlPicker() {
        let refresh: () -> Void = { [weak self] in
            guard let self else { return }
            let usable = CameraTheme.presets.filter { !Pro.shared.isLocked($0.id) }
            self.engine.cameraControlTitles = usable.map { $0.name }
            self.engine.cameraControlIndex = usable.firstIndex(where: { $0.id == ThemeStore.shared.theme.id }) ?? 0
            self.engine.onCameraFromControl = { [weak self] i in
                guard usable.indices.contains(i), usable[i].id != ThemeStore.shared.theme.id else { return }
                self?.feel.play(.theme, intensity: 0.8)
                ThemeStore.shared.commit(usable[i])
            }
        }
        refresh()
        // after unlocking Pro the list grows; it applies the next time the session configures (lens / resume)
        Pro.shared.$unlocked.dropFirst().receive(on: DispatchQueue.main).sink { _ in refresh() }.store(in: &intentBag)
        ThemeStore.shared.$theme.map(\.id).removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] id in
            guard let self else { return }
            let usable = CameraTheme.presets.filter { !Pro.shared.isLocked($0.id) }
            self.engine.cameraControlIndex = usable.firstIndex(where: { $0.id == id }) ?? 0
        }.store(in: &intentBag)
    }
}
