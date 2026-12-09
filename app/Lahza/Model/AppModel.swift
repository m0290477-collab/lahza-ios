import AVFoundation
import Combine
import SwiftUI
import UIKit

/// Glue between the camera engine, the 3D controls, feel, settings and the roll.
final class AppModel: ObservableObject {
    let engine = CameraEngine()
    let settings = AppSettings()
    let roll = RollStore()
    let feel = Feedback.shared

    @Published var lookIndex: Int
    @Published var param: ManualParam = .shutter
    @Published var showSettings = false
    @Published var showLooks = false
    @Published var showRoll = false
    @Published var showOnboarding = false
    @Published var blink = false
    @Published var focusPoint: CGPoint?
    @Published var ringValues: [Double] = []

    // 3D parts and their physical rotors
    let dialPart: FilmDialPart
    let ringPart: RingPart
    let shutterPart: ShutterPart
    let turretPart: TurretPart
    let leverPart: LeverPart
    let dialRotor: DetentRotor
    let ringRotor = DetentRotor(count: 19, index: 9)
    let turretRotor = DetentRotor(count: 5, index: 1, wraps: true)

    private var bag = Set<AnyCancellable>()
    let looks = LookLibrary.shared.looks

    init() {
        let s = settings
        let li = LookLibrary.shared.index(of: s.lookID)
        lookIndex = li
        dialPart = FilmDialPart(theme: s.theme, count: LookLibrary.shared.looks.count)
        ringPart = RingPart(theme: s.theme)
        shutterPart = ShutterPart(theme: s.theme)
        turretPart = TurretPart(theme: s.theme, count: 5)
        leverPart = LeverPart(theme: s.theme)
        dialRotor = DetentRotor(count: LookLibrary.shared.looks.count, index: li)
        dialPart.setPosition(Double(li))
        showOnboarding = !s.onboarded
        wire()
        applySettings()
        refreshRing()
    }

    var currentParam: ManualParam { engine.manual ? param : .ev }
    var look: Look { LookLibrary.shared.look(at: lookIndex) }

    // MARK: wiring

    private func wire() {
        let f = feel
        engine.lookID = settings.lookID
        engine.onCaptured = { [weak self] m in self?.captured(m) }
        engine.onShutterFired = { [weak self] in
            f.play(.shutterFire)
            self?.blinkOnce()
        }
        engine.onLookFromControl = { [weak self] i in self?.selectLook(i, animated: true, sound: false) }

        dialRotor.onPosition = { [weak self] p in self?.dialPart.setPosition(p) }
        dialRotor.onStep = { [weak self] i, k in
            f.play(.dialTick, intensity: k)
            self?.applyLook(i)
        }
        dialRotor.onLimit = { f.play(.endStop) }

        ringRotor.onPosition = { [weak self] p in self?.ringPart.setPosition(p) }
        ringRotor.onStep = { [weak self] i, k in
            f.play(.ringTick, intensity: k)
            self?.applyRing(i)
        }
        ringRotor.onLimit = { f.play(.endStop) }

        turretRotor.onPosition = { [weak self] p in self?.turretPart.setPosition(p) }
        turretRotor.onStep = { _, k in f.play(.turret, intensity: k) }
        turretRotor.onSettle = { [weak self] i in
            guard let self, i != self.engine.lensIndex else { return }
            self.engine.selectLens(i)
        }

        engine.$lenses.receive(on: DispatchQueue.main).sink { [weak self] lenses in
            guard let self, !lenses.isEmpty else { return }
            self.turretPart.setCount(lenses.count)
            self.turretRotor.setCount(lenses.count, index: self.engine.lensIndex)
            self.turretPart.setPosition(Double(self.engine.lensIndex))
        }.store(in: &bag)
        engine.$lensIndex.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] i in
            guard let self, self.turretRotor.index != i else { return }
            self.turretRotor.setIndex(i, animated: true)
        }.store(in: &bag)
        engine.$isRecording.receive(on: DispatchQueue.main).sink { [weak self] rec in
            guard let self else { return }
            self.shutterPart.setVideo(self.engine.mode == .video, recording: rec)
        }.store(in: &bag)
        engine.$mode.receive(on: DispatchQueue.main).sink { [weak self] m in
            guard let self else { return }
            self.shutterPart.setVideo(m == .video, recording: self.engine.isRecording)
        }.store(in: &bag)

        settings.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in
            DispatchQueue.main.async { self?.applySettings() }
        }.store(in: &bag)
    }

    func applySettings() {
        let s = settings
        feel.soundsOn = s.sounds
        feel.hapticsOn = s.haptics
        engine.soundsOn = s.sounds
        engine.useHEIF = s.heif
        let p = engine.processor
        let z = s.zebra, pk = s.peaking, h = s.histogram
        engine.dataQueue.async {
            p.zebra = z
            p.peaking = pk
            p.histogramOn = h
        }
        if s.raw != engine.rawEnabled, engine.rawSupported { engine.setRaw(s.raw) }
    }

    // MARK: looks

    private func applyLook(_ i: Int) {
        guard i != lookIndex else { return }
        lookIndex = i
        let id = LookLibrary.shared.look(at: i).id
        settings.lookID = id
        engine.lookID = id
        updateCaptureContext()
    }

    func selectLook(_ i: Int, animated: Bool, sound: Bool = true) {
        if sound { feel.play(.dialTick) }
        dialRotor.setIndex(i, animated: animated)
        applyLook(i)
    }

    private func updateCaptureContext() {
        let ctx = LahzaCaptureContext(lookID: settings.lookID, front: engine.currentLens?.position == .front)
        Task { try? await LahzaCaptureIntent.updateAppContext(ctx) }
    }

    // MARK: exposure ring

    func refreshRing() {
        let p = currentParam
        let values = engine.ringValues(for: p)
        ringValues = values
        let idx = CameraEngine.nearestIndex(values, engine.manualValue(p), log: p == .shutter || p == .iso)
        ringRotor.setCount(values.count, index: idx)
        ringPart.setTicks(values.indices.map { Self.isMajor(p, values, $0) })
        ringPart.setPosition(Double(idx))
    }

    static func isMajor(_ p: ManualParam, _ v: [Double], _ i: Int) -> Bool {
        let x = v[i]
        switch p {
        case .shutter: return true
        case .iso: return [25.0, 50, 100, 200, 400, 800, 1600, 3200, 6400, 12800].contains(x) || i == 0
        case .wb: return Int(x) % 1000 == 0
        case .focus: return i % 2 == 0
        case .ev: return abs(x - x.rounded()) < 0.01
        }
    }

    private func applyRing(_ i: Int) {
        guard ringValues.indices.contains(i) else { return }
        engine.setManual(currentParam, value: ringValues[i])
    }

    func selectParam(_ p: ManualParam) {
        guard p != param else { return }
        feel.play(.slide, intensity: 0.6)
        param = p
        refreshRing()
    }

    func toggleManual() {
        let on = !engine.manual
        feel.play(.lever)
        leverPart.setManual(on)
        engine.setManualMode(on)
        refreshRing()
    }

    // MARK: lens / mode / capture

    func nextLens() {
        guard !engine.lenses.isEmpty else { return }
        turretRotor.step(1)
    }

    func setMode(_ m: CaptureMode) {
        guard m != engine.mode, !engine.isRecording else { return }
        feel.play(.slide)
        engine.setMode(m)
        if m == .video { engine.flash = .off }
    }

    func shutterDown() {
        shutterPart.setPressed(true)
        feel.play(.shutterDown)
    }

    func shutterUp(fire: Bool) {
        shutterPart.setPressed(false)
        guard fire else { return }
        fireShutter()
    }

    func fireShutter() {
        if engine.mode == .video {
            let starting = !engine.isRecording
            feel.play(starting ? .recStart : .recStop)
            engine.toggleRecording()
            feel.muted = engine.isRecording
        } else {
            engine.capturePhoto()
        }
    }

    private func blinkOnce() {
        blink = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { self.blink = false }
    }

    private func captured(_ m: CapturedMedia) {
        guard let item = roll.add(m) else { return }
        guard !engine.isDemo else { return }
        PhotoSaver.save(m) { [weak self] asset in
            DispatchQueue.main.async {
                self?.roll.setAsset(item.id, asset)
                if let raw = m.rawURL { try? FileManager.default.removeItem(at: raw) }
                if let v = m.fileURL { try? FileManager.default.removeItem(at: v) }
            }
        }
    }

    // MARK: theme

    func setTheme(_ t: MetalTheme) {
        guard t != settings.theme else { return }
        feel.play(.theme)
        settings.theme = t
        for p in [dialPart, ringPart, shutterPart, turretPart, leverPart] as [DeckPart] { p.applyTheme(t) }
        refreshRing()
        dialPart.setPosition(dialRotor.position)
        turretPart.setPosition(turretRotor.position)
        leverPart.setManual(engine.manual, animated: false)
        shutterPart.setVideo(engine.mode == .video, recording: engine.isRecording)
    }

    // MARK: demo content for screenshots

    func seedDemoRoll(then done: @escaping () -> Void) {
        guard engine.isDemo, roll.items.isEmpty else { done(); return }
        let proc = engine.processor
        DispatchQueue.global(qos: .userInitiated).async {
            var list: [CapturedMedia] = []
            if let src = DemoSource(), let jpeg = src.stillJPEG(context: proc.stillContext) {
                for id in ["souq_brass", "natural", "tigris_night", "baghdad_dusk", "desert_gold", "silver60"] {
                    let data = proc.renderStill(data: jpeg, lookID: id, heif: false) ?? jpeg
                    list.append(CapturedMedia(kind: .photo, data: data, fileURL: nil, rawURL: nil, fileExtension: "jpg",
                                              lookID: id, thumbnail: FrameProcessor.thumbnail(from: data)))
                }
            }
            DispatchQueue.main.async {
                for m in list { self.roll.add(m) }
                if let first = self.roll.items.first { self.roll.toggleFavorite(first.id) }
                done()
            }
        }
    }
}
