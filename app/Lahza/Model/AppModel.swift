import AVFoundation
import Combine
import SwiftUI
import UIKit

/// Glue between the camera engine, the film-camera controls, feel, settings and the roll.
final class AppModel: ObservableObject {
    let engine = CameraEngine()
    let settings = AppSettings()
    let roll = RollStore()
    let feel = Feedback.shared

    @Published var lookIndex: Int
    /// What the SET knob adjusts in Manual (ASA, TEMP or EV). In Auto it is always EV.
    @Published var setParam: ManualParam = .ev
    @Published var showSettings = false
    @Published var showLooks = false
    @Published var showRoll = false
    @Published var showOnboarding = false
    @Published var showAids = false
    @Published var blink = false
    @Published var focusPoint: CGPoint?
    @Published var setValues: [Double] = []
    /// Frames shot this session (the mechanical counter).
    @Published var frameCount = 0
    /// Manual advance: the next frame needs the lever before the shutter will fire.
    @Published var needsAdvance = false
    /// Bumped to make the lever swing on its own (auto advance).
    @Published var autoAdvance = 0
    /// Bumped to make the lever twitch when the shutter is blocked.
    @Published var leverNudge = 0
    @Published var shutterDown = false

    static let speedStops: [Double] = [1, 1.0 / 2, 1.0 / 4, 1.0 / 8, 1.0 / 15, 1.0 / 30, 1.0 / 60, 1.0 / 125, 1.0 / 250, 1.0 / 500, 1.0 / 1000]
    static let speedLabels = ["1", "2", "4", "8", "15", "30", "60", "125", "250", "500", "1000"]
    static let focusStops: [Double] = stride(from: 0.0, through: 1.0001, by: 0.05).map { min(1, $0) }

    let speedRotor = DetentRotor(count: AppModel.speedStops.count, index: 7)
    let focusRotor = DetentRotor(count: AppModel.focusStops.count, index: 12)
    let lookRotor: DetentRotor
    let setRotor = DetentRotor(count: 19, index: 9)
    let lensRotor = DetentRotor(count: 1, index: 0)

    private var bag = Set<AnyCancellable>()
    let looks = LookLibrary.shared.looks

    init() {
        let s = settings
        let li = LookLibrary.shared.index(of: s.lookID)
        lookIndex = li
        lookRotor = DetentRotor(count: LookLibrary.shared.looks.count, index: li, wraps: true)
        showOnboarding = !s.onboarded
        wire()
        applySettings()
        refreshSet()
    }

    var currentSetParam: ManualParam { engine.manual ? setParam : .ev }
    var look: Look { LookLibrary.shared.look(at: lookIndex) }

    // MARK: wiring

    private func wire() {
        let f = feel
        engine.lookID = settings.lookID
        engine.onCaptured = { [weak self] m in self?.captured(m) }
        engine.onShutterFired = { [weak self] in
            f.play(.shutterFire)
            self?.blinkOnce()
            self?.frameExposed()
        }
        engine.onLookFromControl = { [weak self] i in self?.selectLook(i, animated: true, sound: false) }

        speedRotor.onStep = { [weak self] i, k in
            f.play(.speedClick, intensity: k)
            self?.applySpeed(i)
        }
        speedRotor.onLimit = { f.play(.endStop) }

        focusRotor.onStep = { [weak self] i, k in
            f.play(.focusTick, intensity: k)
            self?.applyFocus(i)
        }
        focusRotor.onLimit = { f.play(.endStop) }

        lookRotor.onStep = { [weak self] i, k in
            f.play(.filterClick, intensity: k)
            self?.applyLook(i)
        }

        setRotor.onStep = { [weak self] i, k in
            f.play(.setClick, intensity: k)
            self?.applySet(i)
        }
        setRotor.onLimit = { f.play(.endStop) }

        lensRotor.onStep = { _, k in f.play(.lensClunk, intensity: k) }
        lensRotor.onLimit = { f.play(.endStop) }
        lensRotor.onSettle = { [weak self] i in
            guard let self, i != self.engine.lensIndex else { return }
            self.engine.selectLens(i)
        }

        engine.$lenses.receive(on: DispatchQueue.main).sink { [weak self] lenses in
            guard let self, !lenses.isEmpty else { return }
            self.lensRotor.setCount(lenses.count, index: self.engine.lensIndex)
        }.store(in: &bag)
        engine.$lensIndex.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] i in
            guard let self, self.lensRotor.index != i else { return }
            self.lensRotor.setIndex(i, animated: true)
        }.store(in: &bag)
        engine.$readout.receive(on: DispatchQueue.main).sink { [weak self] r in
            self?.followMeter(r)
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
        if !s.manualAdvance && needsAdvance { needsAdvance = false }
    }

    /// In Auto the shutter dial and focus knob show what the camera chose.
    private func followMeter(_ r: ExposureReadout) {
        guard !engine.manual else { return }
        let si = CameraEngine.nearestIndex(Self.speedStops, r.shutter, log: true)
        if !speedRotor.isActive { speedRotor.follow(si) }
        let fi = CameraEngine.nearestIndex(Self.focusStops, Double(r.lensPosition), log: false)
        if !focusRotor.isActive { focusRotor.follow(fi) }
    }

    // MARK: shutter-speed dial / focus knob (turning either one switches to Manual)

    private func ensureManual() {
        guard !engine.manual else { return }
        setManualMode(true, sound: true)
    }

    private func applySpeed(_ i: Int) {
        guard Self.speedStops.indices.contains(i) else { return }
        ensureManual()
        engine.setManual(.shutter, value: Self.speedStops[i])
    }

    private func applyFocus(_ i: Int) {
        guard Self.focusStops.indices.contains(i) else { return }
        ensureManual()
        engine.setManual(.focus, value: Self.focusStops[i])
    }

    var speedLabel: String {
        let i = speedRotor.index
        return Self.speedLabels.indices.contains(i) ? Self.speedLabels[i] : "125"
    }

    // MARK: looks (FILTER / FILM ring)

    private func applyLook(_ i: Int) {
        guard i != lookIndex else { return }
        lookIndex = i
        let id = LookLibrary.shared.look(at: i).id
        settings.lookID = id
        engine.lookID = id
        updateCaptureContext()
    }

    func selectLook(_ i: Int, animated: Bool, sound: Bool = true) {
        if sound { feel.play(.filterClick) }
        lookRotor.setIndex(i, animated: animated)
        applyLook(i)
    }

    private func updateCaptureContext() {
        let ctx = LahzaCaptureContext(lookID: settings.lookID, front: engine.currentLens?.position == .front)
        Task { try? await LahzaCaptureIntent.updateAppContext(ctx) }
    }

    // MARK: SET knob (ASA / TEMP / EV)

    func refreshSet() {
        let p = currentSetParam
        let values = engine.ringValues(for: p)
        setValues = values
        let idx = CameraEngine.nearestIndex(values, engine.manualValue(p), log: p == .iso)
        setRotor.setCount(values.count, index: idx)
    }

    private func applySet(_ i: Int) {
        guard setValues.indices.contains(i) else { return }
        engine.setManual(currentSetParam, value: setValues[i])
    }

    func selectSetParam(_ p: ManualParam) {
        guard p == .iso || p == .wb || p == .ev else { return }
        if !engine.manual && p != .ev { setManualMode(true, sound: true) }
        guard p != setParam else { refreshSet(); return }
        feel.play(.button, intensity: 0.7)
        setParam = p
        refreshSet()
    }

    // MARK: AUTO / MAN

    func toggleManual() { setManualMode(!engine.manual, sound: true) }

    func setManualMode(_ on: Bool, sound: Bool) {
        guard on != engine.manual else { return }
        if sound { feel.play(.toggle) }
        engine.setManualMode(on)
        if on {
            if !speedRotor.isActive {
                speedRotor.setIndex(CameraEngine.nearestIndex(Self.speedStops, engine.manualValue(.shutter), log: true), animated: true)
            }
            engine.setManual(.shutter, value: Self.speedStops[max(0, min(Self.speedStops.count - 1, speedRotor.index))])
        } else {
            setParam = .ev
        }
        refreshSet()
    }

    // MARK: lens / mode / aids

    func nextLens() {
        guard engine.lenses.count > 1 else { feel.play(.endStop); return }
        let next = (lensRotor.index + 1) % engine.lenses.count
        if next == 0 { lensRotor.setIndex(0, animated: true); feel.play(.lensClunk); engine.selectLens(0) } else { lensRotor.step(1) }
    }

    func setMode(_ m: CaptureMode) {
        guard m != engine.mode, !engine.isRecording else { return }
        // leaving CINE with the torch on: switch the torch off first (it used to stay lit in PHOTO)
        if engine.mode == .video && engine.flash == .on { engine.cycleFlash() }
        feel.play(.slide)
        engine.setMode(m)
        if m == .video { engine.flash = .off }
    }

    /// The AIDS push button plays its own click on press (ChromeButtonStyle), so no second sound here.
    func toggleAids() {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) { showAids.toggle() }
    }

    // MARK: shutter + film advance

    func pressShutter() {
        guard !shutterDown else { return }
        shutterDown = true
        feel.play(.shutterDown)
    }

    func releaseShutter(fire: Bool) {
        shutterDown = false
        guard fire else { return }
        fireShutter()
    }

    func fireShutter() {
        if engine.mode == .video {
            let starting = !engine.isRecording
            feel.play(starting ? .recStart : .recStop)
            engine.toggleRecording()
            feel.muted = engine.isRecording
            if !starting { frameExposed() }
            return
        }
        if needsAdvance {
            feel.play(.shutterLocked)
            leverNudge &+= 1
            return
        }
        engine.capturePhoto()
    }

    /// After every exposure: count it, then advance the film (by itself, or by the lever).
    private func frameExposed() {
        if settings.manualAdvance && engine.mode == .photo {
            needsAdvance = true
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                self.feel.play(.leverWind)
                self.autoAdvance &+= 1
                self.bumpCounter(after: 0.16)
            }
        }
    }

    /// The lever finished a full stroke by hand.
    func leverStrokeCompleted() {
        feel.play(.leverReturn)
        if needsAdvance {
            needsAdvance = false
            bumpCounter(after: 0.02)
        }
    }

    private func bumpCounter(after: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + after) {
            self.feel.play(.counterTick)
            withAnimation(.spring(response: 0.3, dampingFraction: 0.62)) {
                self.frameCount = (self.frameCount + 1) % 100
            }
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

    func setTheme(_ t: LeatherTheme) {
        guard t != settings.theme else { return }
        feel.play(.theme)
        withAnimation(.easeInOut(duration: 0.35)) { settings.theme = t }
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
