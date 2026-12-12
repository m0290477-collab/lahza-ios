import AVFoundation
import Combine
import CoreLocation
import ImageIO
import SwiftUI
import UIKit

/// A print that came out of the camera: it slides out of the slot, develops, then flies into the album.
struct PrintOut: Identifiable, Equatable {
    let id = UUID()
    var image: UIImage?
    var isVideo: Bool
    /// Build 18: the selected camera's frame.
    var frame: PrintFrame = PrintFrame.current
    /// Photo fun: a photo-booth strip (tall, four shots).
    var strip = false
    static func == (a: PrintOut, b: PrintOut) -> Bool { a.id == b.id && a.image === b.image }
}

/// A back lens and its index in the engine's lens list.
struct LensSlot: Identifiable {
    let index: Int
    let lens: LensOption
    var id: String { lens.id }
}

/// Glue between the camera engine, the instant-camera controls, feel, settings and the album.
final class AppModel: ObservableObject {
    let engine = CameraEngine()
    let settings = AppSettings()
    let roll = RollStore()
    let feel = Feedback.shared
    let stats = StatsStore()
    let location = LocationService.shared

    @Published var lookIndex: Int
    @Published var showSettings = false
    @Published var showRoll = false
    @Published var showIntro = false
    /// Build 27: a launch with the intro off shows only the camera chooser.
    var introPickerOnly = false
    /// Build 17: the intro is playing at a normal launch (already set up): no picker afterwards, the saved camera stays.
    var introReturning = false
    @Published var showWelcome = false
    @Published var drawerOpen = false
    @Published var showCustomize = false
    /// Opens the settings hub on a page (screenshots / deep links).
    @Published var hubRoute: HubRoute?
    /// Which value a drag on the viewfinder is changing (exposure up/down, focus left/right).
    @Published var scrub: ManualParam?
    /// The look's name, shown briefly on the glass when the dial turns.
    @Published var lookToast: String?
    /// Looks on the dial (Styles can hide some; imported looks are added at the end).
    @Published private(set) var visibleLooks: [Look] = []
    @Published var focusPoint: CGPoint?
    /// Prints shot this session (the album button's accessibility value).
    @Published var frameCount = 0
    @Published var shutterDown = false
    /// White flash over the viewfinder when the shutter fires.
    @Published var flashBurst = 0
    /// The print currently out of the slot (nil when the slot is empty).
    @Published var printOut: PrintOut?
    /// Self-timer countdown (seconds left), nil when not counting.
    @Published var countdown: Int?
    /// Values each manual knob steps through (depend on the active camera).
    @Published var knobValues: [ManualParam: [Double]] = [:]
    /// The screen stays portrait (like the system Camera); icons, labels and lens numbers turn by this
    /// angle so they face the user when the phone is held sideways.
    @Published var iconAngle: Double = 0
    /// Album deep link for screenshots ("decorate" opens the first print in the sticker editor).
    var albumRoute: String?

    // MARK: photo fun state
    /// What one press of the shutter makes (single print, photo booth, double exposure). Starts as single each launch.
    @Published var shotMode: ShotMode = ShotMode.initial {
        didSet { if oldValue != shotMode { resetFun(); dualModeChanged(from: oldValue) } }
    }
    /// Dual shot: back + selfie cameras at once (multi-cam phones only); owns the cameras while Dual is on.
    lazy var dual = DualCamera()
    private var dualBusy = false
    /// Shots taken so far in the current booth / double-exposure sequence.
    @Published var funStep = 0
    /// Double exposure: the first shot, faint over the viewfinder while you line up the second.
    @Published var doubleGhost: UIImage?
    private var funShots: [Data] = []
    /// Film pack: prints left in the pack (only used with Settings > Prints > Film packs on).
    @Published var packLeft = FilmPack.left
    /// Bumps to play the "new pack" animation.
    @Published var newPackTick = 0
    private var loadingPack = false
    /// Sound prints: the sound recorded with the last shot and the print it belongs to (whichever comes first waits).
    private var pendingSound: URL?
    private var pendingSoundItem: UUID?
    private var boothRunning = false

    let looks = LookLibrary.shared.looks
    let lookRotor: DetentRotor
    let rotors: [ManualParam: DetentRotor] = [
        .shutter: DetentRotor(count: 12, index: 7),
        .iso: DetentRotor(count: 12, index: 2),
        .wb: DetentRotor(count: 33, index: 13),
        .focus: DetentRotor(count: 21, index: 12),
        .ev: DetentRotor(count: 19, index: 9),
    ]

    private var bag = Set<AnyCancellable>()
    /// Launch build: subscriptions for Siri / Camera Control hooks (AppModel+Intents.swift).
    var intentBag = Set<AnyCancellable>()
    private var countdownTimer: Timer?

    init() {
        let s = settings
        let li = LookLibrary.shared.index(of: s.lookID)
        lookIndex = li
        let vis = LookLibrary.shared.looks.filter { !s.hiddenLooks.contains($0.id) || $0.id == "natural" }
        visibleLooks = vis
        lookRotor = DetentRotor(count: vis.count, index: vis.firstIndex(where: { $0.id == s.lookID }) ?? 0, wraps: true)
        if !s.onboarded {
            if LaunchArgs.has("--skip-intro") { showWelcome = true } else { showIntro = true }
        }
        // launch build (owner 2026-12-11): the intro film plays only on the first launch (and from Settings ›
        // Replay). Every later launch opens straight on the camera with the saved camera body, ready to shoot
        // (no film, no chooser in front of it). The "intro at every launch" toggle no longer gates launches.
        if LaunchArgs.has("--intro-demo") { showIntro = true }
        if LaunchArgs.has("--intro-demo") { showIntro = true }
        // build 40 (Settings > Start with): open on a chosen camera instead of the last one used
        if !s.launchCamera.isEmpty, s.onboarded, LaunchArgs.value("-theme") == nil,
           let t = CameraTheme.presets.first(where: { $0.id == s.launchCamera }), ThemeStore.shared.theme.id != t.id {
            ThemeStore.shared.commit(t)
        }
        wire()
        startIdleWatch()
        applySettings()
        refreshKnobs()
        watchOrientation()
        // launch speed: decode the saved camera body off the main thread before the first frame asks for it,
        // and start the capture session now (it configures on its own queue while SwiftUI builds the screen)
        if !showIntro { RealSkin.prepare(ThemeStore.shared.theme, urgent: true) }
        if s.onboarded && !showIntro && !showWelcome && !LaunchArgs.has("--render-intros") {
            engine.start()
            startedEarly = true
        }
        // build 63: location access is asked a moment after the camera is up (after the intro on first launch)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.askLocationIfNeeded() }
    }

    /// Build 63 (owner: Embed location on, or ask): once the camera is up and its own permission is answered,
    /// ask for When-In-Use location access (the system prompt; asynchronous, never blocks the main thread or the
    /// camera). Refused: the setting turns off (Settings › Capture can turn it on again via the Settings app).
    func askLocationIfNeeded(tries: Int = 0) {
        guard settings.embedLocation, !LaunchArgs.uiTesting, !engine.isDemo else { return }
        let loc = LocationService.shared
        if loc.denied { settings.embedLocation = false; return }
        guard loc.status == .notDetermined else { return }
        // wait for the camera's own permission prompt to be answered, and for no cover / intro on screen
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined || showIntro || showWelcome {
            if tries < 60 { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.askLocationIfNeeded(tries: tries + 1) } }
            return
        }
        loc.request { [weak self] ok in
            DispatchQueue.main.async {
                guard let self else { return }
                if ok {
                    if !(self.showRoll || self.showCustomize || self.showSettings || self.showIntro) { loc.start() }
                } else {
                    self.settings.embedLocation = false
                }
            }
        }
    }

    /// Build 63: Settings is closing only to open the intro / chooser: keep the camera paused in between.
    var coverHold = false

    /// The capture session was started from init (RootView does not start it a second time).
    var startedEarly = false

    // MARK: idle power (build 55, owner: "leaving the app open on the camera drains the battery, the phone gets hot")

    private var lastActivity = CACurrentMediaTime()
    private var idleTimer: Timer?
    private var lastTick = CACurrentMediaTime()
    /// Seconds with nothing touched before the camera rests (45 s in Low Power Mode). UI tests can shorten it.
    private var sleepAfter: Double {
        if let v = LaunchArgs.value("-idleSeconds").flatMap(Double.init) { return v }
        return ProcessInfo.processInfo.isLowPowerModeEnabled ? 45 : 75
    }

    /// Any touch, shutter press or Camera Control event: the camera is in use.
    func noteActivity() {
        lastActivity = CACurrentMediaTime()
        engine.setIdleFps(false)
        if engine.asleep { engine.wakeUp() }
        RealMotion.shared.setSuspended(ProcessInfo.processInfo.isLowPowerModeEnabled)
    }

    func startIdleWatch() {
        guard idleTimer == nil else { return }
        TouchWatch.install { [weak self] in self?.noteActivity() }
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.idleTick() }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        idleTimer = t
    }

    private func idleTick() {
        TouchWatch.install { [weak self] in self?.noteActivity() } // the window may not have existed at launch
        let now = CACurrentMediaTime()
        // a tick that comes late (launch, a main-thread stall, the app suspended) is not time the person left the
        // camera untouched: start counting again, so the camera never rests the moment it first shows
        let late = now - lastTick > 8
        lastTick = now
        let busy = engine.isRecording || countdown != nil || boothRunning || showIntro || showWelcome || late
        if busy { lastActivity = now; return }
        let idle = CACurrentMediaTime() - lastActivity
        if idle > min(20, sleepAfter / 2) { engine.setIdleFps(true) }
        if idle > sleepAfter, !engine.asleep, engine.running || engine.isDemo, !engine.pausedForCover {
            engine.sleepNow()
            RealMotion.shared.setSuspended(true)
        }
    }

    /// Lock Screen / Control Center / Action button / Siri: open on a ready camera, whatever was showing.
    func openToCamera() {
        guard settings.onboarded else { return }
        if showIntro { introReturning = false; introPickerOnly = false; withAnimation(.easeInOut(duration: 0.2)) { showIntro = false } }
        showSettings = false; showCustomize = false; showRoll = false
        if drawerOpen { setDrawer(false) }
        if !engine.running { engine.start() }
    }

    private func watchOrientation() {
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateIconAngle() }
            .store(in: &bag)
    }

    /// Device turned: rotate the icons (the interface itself is locked to portrait).
    func updateIconAngle() {
        let a: Double
        switch UIDevice.current.orientation {
        case .landscapeLeft: a = 90
        case .landscapeRight: a = -90
        case .portrait: a = 0
        default: return // face up / down / upside down: keep the last angle
        }
        guard a != iconAngle else { return }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.72)) { iconAngle = a }
    }

    var look: Look { LookLibrary.shared.look(at: lookIndex) }
    func rotor(_ p: ManualParam) -> DetentRotor { rotors[p]! }

    // MARK: wiring

    private func wire() {
        let f = feel
        engine.lookID = settings.lookID
        engine.onCaptured = { [weak self] m in self?.captured(m) }
        engine.onShutterFired = { [weak self] in self?.shutterFired() }
        engine.onLookFromControl = { [weak self] i in self?.selectLook(i, animated: true, sound: false) }
        // launch build: the picked camera's intro film downloads quietly (On-Demand Resources) so a replay from
        // Settings plays at once and offline; only films of cameras actually used take space
        ThemeStore.shared.$theme.map(\.id).removeDuplicates()
            .debounce(for: .seconds(3), scheduler: DispatchQueue.main)
            .sink { [weak self] id in
                guard let self, self.settings.onboarded, !self.showIntro else { return }
                FilmStore.shared.fetch(id, urgent: false)
            }.store(in: &bag)
        NotificationCenter.default.addObserver(forName: .lahzaOpenCamera, object: nil, queue: .main) { [weak self] _ in
            self?.openToCamera()
        }
        installIntentHandling()
        installCameraControlPicker()
        // build 19: an occasion camera brings its own look
        NotificationCenter.default.addObserver(forName: ThemeStore.occasionLook, object: nil, queue: .main) { [weak self] n in
            if let tag = n.object as? String, tag.hasPrefix("leave:") {
                if self?.look.id == String(tag.dropFirst(6)) { self?.selectLook(id: "natural", animated: true, sound: false) }
                return
            }
            guard let id = n.object as? String, LookLibrary.shared.looks.contains(where: { $0.id == id }) else { return }
            self?.selectLook(id: id, animated: true, sound: false)
        }

        lookRotor.onStep = { [weak self] i, k in
            f.play(.knob, intensity: k)
            guard let self, self.visibleLooks.indices.contains(i) else { return }
            let id = self.visibleLooks[i].id
            self.applyLook(LookLibrary.shared.index(of: id))
            self.showLookToast()
        }

        for (p, r) in rotors {
            r.onStep = { [weak self] i, k in
                f.play(p == .focus ? .focusTick : .knob, intensity: k)
                self?.applyKnob(p, i)
            }
            r.onLimit = { f.play(.endStop, intensity: 0.7) }
        }

        engine.$lenses.receive(on: DispatchQueue.main).sink { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self?.refreshKnobs() }
        }.store(in: &bag)
        engine.$lensIndex.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.refreshKnobs() }
        }.store(in: &bag)
        engine.$readout.receive(on: DispatchQueue.main).sink { [weak self] r in
            self?.followMeter(r)
        }.store(in: &bag)

        settings.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in
            DispatchQueue.main.async { self?.applySettings() }
        }.store(in: &bag)

        // Heat: when the album, Customize, Settings or the intro covers the camera, stop the session and its
        // frames; start again when the camera shows. (Backgrounding stops it in RootView.)
        Publishers.CombineLatest4($showRoll, $showCustomize, $showSettings, $showIntro)
            .map { $0 || $1 || $2 || $3 }
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] covered in
                guard let self else { return }
                // battery (audit M4): GPS only while the camera itself shows (Embed location on); the last fix is
                // kept, so a shot right after closing the album still gets a location
                if covered { self.location.stop() } else if self.settings.embedLocation { self.location.start() }
                if self.shotMode == .dual {
                    // photo fun: in Dual the multi-cam session owns the cameras (the main session stays paused)
                    if covered { self.dual.stop() } else { self.dual.start() }
                    return
                }
                if covered {
                    self.engine.pauseForCover()
                } else if self.coverHold {
                    // build 63: Settings closes only to open the intro / chooser 0.45 s later; the camera stays
                    // paused instead of starting and stopping again in between (that start + stop overlapped
                    // the taps and froze the app)
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        guard !(self.showRoll || self.showCustomize || self.showSettings || self.showIntro) else { return }
                        self.engine.resumeAfterCover()
                    }
                }
            }.store(in: &bag)
    }

    func applySettings() {
        let s = settings
        feel.soundsOn = s.sounds
        feel.hapticsOn = s.haptics
        engine.soundsOn = s.sounds
        engine.useHEIF = s.heif
        engine.mirrorFrontPhotos = s.mirrorSelfie
        engine.smartHDR = s.hdr
        if engine.maxResolution != s.maxResolution {
            engine.maxResolution = s.maxResolution
            engine.applyResolution()
        }
        if s.embedLocation, !(showRoll || showCustomize || showSettings || showIntro) { location.start() } else { location.stop() }
        let vis = LookLibrary.shared.looks.filter { !s.hiddenLooks.contains($0.id) || $0.id == "natural" }
        if vis.map(\.id) != visibleLooks.map(\.id) {
            visibleLooks = vis
            lookRotor.setCount(vis.count, index: vis.firstIndex(where: { $0.id == look.id }) ?? 0)
            if !vis.contains(where: { $0.id == look.id }) { applyLook(LookLibrary.shared.index(of: vis.first?.id ?? "natural")) }
        }
        let p = engine.processor
        let z = s.zebra, pk = s.peaking, h = s.histogram
        engine.dataQueue.async {
            p.zebra = z
            p.peaking = pk
            p.histogramOn = h
        }
        if s.raw != engine.rawEnabled, engine.rawSupported { engine.setRaw(s.raw) }
    }

    // MARK: manual knobs (shutter, ISO, WB, focus, EV). Turning one of the first four switches to manual.

    func refreshKnobs() {
        var out: [ManualParam: [Double]] = [:]
        for p in ManualParam.allCases {
            let v = engine.ringValues(for: p)
            out[p] = v
            let idx = CameraEngine.nearestIndex(v, engine.manualValue(p), log: p == .shutter || p == .iso)
            rotor(p).setCount(v.count, index: idx)
        }
        knobValues = out
    }

    private func applyKnob(_ p: ManualParam, _ i: Int) {
        guard let v = knobValues[p], v.indices.contains(i) else { return }
        if p != .ev && !engine.manual { setManualMode(true, sound: true) }
        engine.setManual(p, value: v[i])
    }

    func knobLabel(_ p: ManualParam) -> String {
        if !engine.manual && p == .wb { return "AWB" }
        let r = engine.readout
        let v: Double
        switch p {
        case .shutter: v = engine.manual ? engine.manualValue(.shutter) : r.shutter
        case .iso: v = engine.manual ? engine.manualValue(.iso) : Double(r.iso)
        case .wb: v = engine.manualValue(.wb)
        case .focus:
            if !engine.manual { return "AF" }
            v = engine.manualValue(.focus)
        case .ev: v = engine.manualValue(.ev)
        }
        return CameraEngine.label(p, v)
    }

    /// In Auto the shutter, ISO and focus knobs turn by themselves to what the camera chose.
    private func followMeter(_ r: ExposureReadout) {
        guard !engine.manual else { return }
        let pairs: [(ManualParam, Double, Bool)] = [(.shutter, r.shutter, true), (.iso, Double(r.iso), true), (.focus, Double(r.lensPosition), false)]
        for (p, value, lg) in pairs {
            guard let v = knobValues[p], !v.isEmpty else { continue }
            let ro = rotor(p)
            if !ro.isActive { ro.follow(CameraEngine.nearestIndex(v, value, log: lg)) }
        }
    }

    func toggleManual() { setManualMode(!engine.manual, sound: true) }

    func setManualMode(_ on: Bool, sound: Bool) {
        guard on != engine.manual else { return }
        if sound { feel.play(.toggle) }
        engine.setManualMode(on)
        if on {
            for p in [ManualParam.shutter, .iso] {
                if let v = knobValues[p], v.indices.contains(rotor(p).index) { engine.setManual(p, value: v[rotor(p).index]) }
            }
        }
        objectWillChange.send()
    }

    // MARK: looks (body dial + film strip in the drawer)

    private func applyLook(_ i: Int) {
        guard i != lookIndex else { return }
        lookIndex = i
        let id = LookLibrary.shared.look(at: i).id
        settings.lookID = id
        engine.lookID = id
        updateCaptureContext()
    }

    /// `i` is the look's index in the whole library.
    func selectLook(_ i: Int, animated: Bool, sound: Bool = true) {
        selectLook(id: LookLibrary.shared.look(at: i).id, animated: animated, sound: sound)
    }

    func selectLook(id: String, animated: Bool = true, sound: Bool = true) {
        if sound { feel.play(.knob) }
        if let k = visibleLooks.firstIndex(where: { $0.id == id }) { lookRotor.setIndex(k, animated: animated) }
        applyLook(LookLibrary.shared.index(of: id))
    }

    private func showLookToast() {
        let name = look.name
        lookToast = name
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            if self?.lookToast == name { self?.lookToast = nil }
        }
    }

    /// A .cube file was imported in Styles: it joins the dial right away.
    func lookLibraryChanged(select id: String?) {
        let s = settings
        let vis = LookLibrary.shared.looks.filter { !s.hiddenLooks.contains($0.id) || $0.id == "natural" }
        visibleLooks = vis
        lookRotor.setCount(vis.count, index: vis.firstIndex(where: { $0.id == look.id }) ?? 0)
        if let id { selectLook(id: id, animated: true, sound: true) }
        objectWillChange.send()
    }

    private func updateCaptureContext() {
        let ctx = LahzaCaptureContext(lookID: settings.lookID, front: engine.currentLens?.position == .front)
        Task { try? await LahzaCaptureIntent.updateAppContext(ctx) }
    }

    // MARK: lenses, macro, mode, flash, timer, drawer

    /// Back lenses the device really has (0.5 / 1 / 2 / tele), in order.
    var backLenses: [LensSlot] {
        engine.lenses.enumerated().filter { $0.element.position == .back }.map { LensSlot(index: $0.offset, lens: $0.element) }
    }

    var frontIndex: Int? { engine.lenses.firstIndex(where: { $0.position == .front }) }
    var isFront: Bool { engine.currentLens?.position == .front }

    func selectLens(_ i: Int) {
        if shotMode == .dual { feel.play(.endStop); return }
        guard i != engine.lensIndex || engine.macroOn else { feel.play(.lensPop, intensity: 0.5); return }
        feel.play(.lensPop)
        engine.selectLens(i)
        updateCaptureContext()
    }

    /// The pill toggle on the body: back camera <-> selfie camera.
    func flipCamera() {
        MainLag.shared.mark("flip")
        if shotMode == .dual { feel.play(.endStop); return }
        guard let f = frontIndex else { feel.play(.endStop); return }
        feel.play(.toggle)
        if isFront {
            let back = backLenses.first(where: { $0.lens.label == "1" })?.index ?? backLenses.first?.index ?? 0
            engine.selectLens(back)
        } else {
            engine.selectLens(f)
        }
        updateCaptureContext()
    }

    func toggleMacro() {
        guard engine.macroSupported else { feel.play(.endStop); return }
        feel.play(.lensPop)
        engine.setMacro(!engine.macroOn)
    }

    func setMode(_ m: CaptureMode) {
        guard m != engine.mode, !engine.isRecording else { return }
        if m == .video && shotMode != .single { shotMode = .single }
        // audit M5: a sound print still recording (3 s after a photo) owns the mic and the audio session; finish it
        // now (the print keeps what was heard) before video takes the session and adds the mic to the capture session
        if m == .video { SoundPrints.shared.finishEarly() }
        if engine.mode == .video && engine.flash == .on { engine.cycleFlash() }
        feel.play(.slide)
        engine.setMode(m)
        if m == .video { engine.flash = .off }
    }

    func tapFlash() {
        guard engine.flashAvailable else { feel.play(.endStop); return }
        feel.play(.pop)
        engine.cycleFlash()
    }

    func cycleTimer() {
        feel.play(.timerTick)
        settings.timer = settings.timer == 0 ? 3 : (settings.timer == 3 ? 10 : 0)
    }

    func setDrawer(_ open: Bool) {
        guard open != drawerOpen else { return }
        MainLag.shared.mark("drawer")
        engine.readoutFast = open
        feel.play(open ? .drawerOpen : .drawerClose)
        withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) { drawerOpen = open }
    }

    func toggleAid(_ on: Bool) { feel.play(on ? .pop : .button, intensity: 0.8) }

    // MARK: shutter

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
        noteActivity()
        if countdown != nil { cancelCountdown(); return }
        if boothRunning { cancelBooth(); return }
        if engine.mode == .video {
            let starting = !engine.isRecording
            feel.play(starting ? .recStart : .recStop)
            engine.toggleRecording()
            feel.muted = engine.isRecording
            if !starting { frameCount += 1 }
            return
        }
        if settings.filmPack && packLeft == 0 { loadNewPack(); return }
        if loadingPack { return }
        if shotMode == .booth { startBooth(); return }
        if settings.timer > 0 { startCountdown(settings.timer); return }
        shoot()
    }

    /// One exposure in the current mode (Dual takes both cameras; everything else the main camera).
    private func shoot() {
        if shotMode == .dual { captureDual() } else { engine.capturePhoto() }
    }

    private func dualModeChanged(from old: ShotMode) {
        if shotMode == .dual {
            engine.pauseForCover()
            dual.start()
        } else if old == .dual {
            // the main session starts only after the multi-cam session has let go of the cameras (Dual -> video
            // used to race the two sessions for the cameras)
            dual.stop { [weak self] in self?.engine.resumeAfterCover() }
        }
    }

    private func captureDual() {
        guard !dualBusy else { return }
        guard dual.running else {
            feel.play(.endStop)
            lookToast = "Dual shot is not available right now"
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in self?.lookToast = nil }
            return
        }
        dualBusy = true
        shutterFired()
        let look = settings.lookID
        let proc = engine.processor
        dual.capture { [weak self] back, front in
            guard let self else { return }
            guard let back else { self.dualBusy = false; self.printOut = nil; return }
            DispatchQueue.global(qos: .userInitiated).async {
                let composed = DualCamera.compose(back: back, front: front)
                let out = composed.flatMap { proc.renderStill(data: $0, lookID: look, heif: false) ?? $0 }
                DispatchQueue.main.async {
                    self.dualBusy = false
                    guard let out else { self.printOut = nil; return }
                    self.finishCapture(CapturedMedia(kind: .photo, data: out, fileURL: nil, rawURL: nil, fileExtension: "jpg",
                                                     lookID: look, thumbnail: FrameProcessor.thumbnail(from: out)))
                }
            }
        }
    }

    // MARK: photo fun: booth + double exposure

    /// An empty pack: the shutter loads a fresh one (a little animation), then shooting carries on.
    func loadNewPack() {
        guard !loadingPack else { return }
        loadingPack = true
        feel.play(.whirr)
        newPackTick &+= 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
            guard let self else { return }
            self.feel.play(.snap)
            self.packLeft = FilmPack.size
            FilmPack.left = FilmPack.size
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in self?.loadingPack = false }
    }

    func cycleShotMode() {
        guard !engine.isRecording else { feel.play(.endStop); return }
        if countdown != nil { cancelCountdown() }
        let next = shotMode.next
        feel.play(next == .single ? .toggle : .snap, intensity: 0.8)
        if next != .single && engine.mode == .video { setMode(.photo) }
        shotMode = next
        lookToast = next.title
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { [weak self] in
            if self?.lookToast == next.title { self?.lookToast = nil }
        }
    }

    private func resetFun() {
        boothRunning = false
        funShots = []
        funStep = 0
        doubleGhost = nil
    }

    private func startBooth() {
        guard !boothRunning, !engine.capturing else { return }
        resetFun()
        boothRunning = true
        startCountdown(3)
    }

    private func cancelBooth() {
        resetFun()
        feel.play(.endStop, intensity: 0.6)
    }

    /// True while this shot is one step of a sequence (no print of its own).
    private var interimShot: Bool {
        (shotMode == .booth && boothRunning && funShots.count < ShotMode.booth.shots - 1)
            || (shotMode == .double && funShots.isEmpty)
    }

    private func boothCaptured(_ m: CapturedMedia, _ d: Data) {
        if let r = m.rawURL { try? FileManager.default.removeItem(at: r) }
        funShots.append(d)
        funStep = funShots.count
        feel.play(.counterTick)
        if funShots.count < ShotMode.booth.shots {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                guard let self, self.boothRunning, self.countdown == nil else { return }
                self.startCountdown(2)
            }
            return
        }
        boothRunning = false
        let shots = funShots
        funShots = []
        let frame = PrintFrame.current
        let look = m.lookID
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let jpeg = FunCompose.strip(shots, frame: frame).flatMap { PrintExport.jpeg($0) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.funStep = 0
                guard let jpeg else { self.printOut = nil; return }
                let media = CapturedMedia(kind: .photo, data: jpeg, fileURL: nil, rawURL: nil, fileExtension: "jpg",
                                          lookID: look, thumbnail: FrameProcessor.thumbnail(from: jpeg))
                self.finishCapture(media, strip: true, frame: frame)
            }
        }
    }

    /// Returns after taking the shot over (the first exposure waits for the second).
    private func doubleCaptured(_ m: CapturedMedia, _ d: Data) {
        if let r = m.rawURL { try? FileManager.default.removeItem(at: r) }
        if funShots.isEmpty {
            funShots = [d]
            funStep = 1
            feel.play(.counterTick)
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let g = Self.downsample(d, maxPixel: 700)
                DispatchQueue.main.async { if self?.funShots.isEmpty == false { self?.doubleGhost = g } }
            }
            return
        }
        let first = funShots[0]
        resetFun()
        let look = m.lookID
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let out = FunCompose.double(first, d)
            DispatchQueue.main.async {
                guard let self else { return }
                if let out {
                    self.finishCapture(CapturedMedia(kind: .photo, data: out, fileURL: nil, rawURL: nil, fileExtension: "jpg",
                                                     lookID: look, thumbnail: FrameProcessor.thumbnail(from: out)))
                } else {
                    self.finishCapture(m)
                }
            }
        }
    }

    func startCountdown(_ s: Int) {
        countdown = s
        feel.play(.timerTick)
        countdownTimer?.invalidate()
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            guard let self, let c = self.countdown else { t.invalidate(); return }
            if c <= 1 {
                t.invalidate()
                self.countdown = nil
                self.shoot()
            } else {
                self.countdown = c - 1
                self.feel.play(.timerTick)
            }
        }
    }

    private func cancelCountdown() {
        countdownTimer?.invalidate()
        countdown = nil
        if boothRunning { resetFun() }
        feel.play(.endStop, intensity: 0.6)
    }

    private func shutterFired() {
        feel.play(.clack)
        if engine.flash != .off { feel.play(.pop, intensity: 0.7) }
        flashBurst &+= 1
        // photo fun: a booth / double-exposure step makes no print of its own
        if interimShot { return }
        frameCount += 1
        if settings.filmPack {
            packLeft = max(0, packLeft - 1)
            FilmPack.left = packLeft
        }
        // photo fun: sound prints record ~3 s from the moment the shutter fires
        if settings.soundPrints && engine.mode == .photo {
            pendingSound = nil
            pendingSoundItem = nil
            SoundPrints.shared.record { [weak self] url in
                guard let self, let url else { return }
                self.pendingSound = url
                self.attachSound()
            }
        }
        // the print starts to come out right away; its picture arrives a moment later
        var p = PrintOut(image: nil, isVideo: false)
        p.strip = shotMode == .booth && boothRunning
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            guard let self else { return }
            self.feel.play(.whirr)
            withAnimation(nil) { self.printOut = p }
        }
    }

    private func captured(_ m0: CapturedMedia) {
        if m0.kind == .photo, let d = m0.data {
            if shotMode == .booth && boothRunning { boothCaptured(m0, d); return }
            if shotMode == .double { doubleCaptured(m0, d); return }
        }
        finishCapture(m0)
    }

    private func finishCapture(_ m0: CapturedMedia, strip: Bool = false, frame frame0: PrintFrame? = nil) {
        var m = m0
        if m.kind == .photo, settings.embedLocation, let loc = location.last, let d = m.data, let tagged = GeoTag.add(loc, to: d) {
            m = CapturedMedia(kind: m.kind, data: tagged, fileURL: m.fileURL, rawURL: m.rawURL, fileExtension: m.fileExtension,
                              lookID: m.lookID, thumbnail: m.thumbnail)
        }
        stats.recordShot(look: m.lookID, video: m.kind == .video, front: isFront)
        let frame = frame0 ?? PrintFrame.current
        let item = roll.add(m, framed: strip, frame: frame)
        if strip, let item { roll.markStrip(item.id) }
        if settings.soundPrints, m.kind == .photo, let item {
            pendingSoundItem = item.id
            attachSound()
        }
        if m.kind == .photo, let d = m.data {
            DispatchQueue.global(qos: .userInitiated).async {
                let img = Self.downsample(d, maxPixel: strip ? 1800 : 1000) ?? m.thumbnail
                DispatchQueue.main.async { self.setPrintImage(img, strip: strip) }
            }
        } else if m.kind == .video {
            feel.play(.whirr)
            printOut = PrintOut(image: m.thumbnail, isVideo: true)
        }
        guard let item else { return }
        // build 40: Settings > Saving > Save to Photos off: the shot stays in the Lahza album only
        if !settings.autoSave {
            if let raw = m.rawURL { try? FileManager.default.removeItem(at: raw) }
            if let v = m.fileURL { try? FileManager.default.removeItem(at: v) }
            return
        }
        let stamp: Date? = settings.dateStamp && m.kind == .photo && m.rawURL == nil && !strip ? item.date : nil
        let keepOriginal = settings.saveOriginal
        // exactly one Photos add per shot (PhotoSaver skips the library itself in demo runs)
        // Photos gets the whole print with its white frame (Settings > Capture > Print frame, default on).
        // RAW shots keep the original so the RAW pair stays intact.
        if settings.printFrame, m.kind == .photo, m.rawURL == nil, !strip {
            let loc = settings.embedLocation ? location.last : nil
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                var out = PrintExport.framedMedia(m, frame: frame, stamp: stamp) ?? m
                if let loc, let d = out.data, let tagged = GeoTag.add(loc, to: d) {
                    out = CapturedMedia(kind: out.kind, data: tagged, fileURL: nil, rawURL: nil, fileExtension: out.fileExtension,
                                        lookID: out.lookID, thumbnail: out.thumbnail)
                }
                PhotoSaver.save(out) { asset in
                    DispatchQueue.main.async { self?.roll.setAsset(item.id, asset) }
                }
                // build 40: Settings > Saving > Keep the original too
                if keepOriginal { PhotoSaver.save(m) { _ in } }
            }
            return
        }
        let plainLoc = settings.embedLocation ? location.last : nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var plain = m
            // build 40: Settings > Prints > Date stamp, burned into the saved photo (off the main thread)
            if let stamp, var st = DateStamp.stampedMedia(m, date: stamp) {
                if let plainLoc, let d = st.data, let tagged = GeoTag.add(plainLoc, to: d) {
                    st = CapturedMedia(kind: .photo, data: tagged, fileURL: nil, rawURL: nil, fileExtension: st.fileExtension,
                                       lookID: st.lookID, thumbnail: st.thumbnail)
                }
                plain = st
            }
            PhotoSaver.save(plain) { asset in
                DispatchQueue.main.async {
                    self?.roll.setAsset(item.id, asset)
                    if let raw = m.rawURL { try? FileManager.default.removeItem(at: raw) }
                    if let v = m.fileURL { try? FileManager.default.removeItem(at: v) }
                }
            }
        }
    }

    private func setPrintImage(_ img: UIImage?, strip: Bool = false) {
        if var p = printOut, p.image == nil {
            p.image = img
            p.strip = strip
            printOut = p
        } else {
            var p = PrintOut(image: img, isVideo: false)
            p.strip = strip
            printOut = p
        }
    }

    private func attachSound() {
        guard let url = pendingSound, let id = pendingSoundItem else { return }
        pendingSound = nil
        pendingSoundItem = nil
        roll.setSound(id, from: url)
    }

    /// The print flew into the album (or was tapped away).
    func printDone(_ id: UUID) {
        if printOut?.id == id { printOut = nil }
    }

    static func downsample(_ data: Data, maxPixel: Int) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: maxPixel]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }

    // MARK: intro + welcome

    /// The intro chose the colourway; only now (after "Ready!") does the camera ask for access and start.
    /// Photos is asked at the first save, Location only when geotagging is turned on in Settings.
    /// Build 15: swipe the viewfinder left / right for the next / previous camera body. One step per swipe,
    /// debounced (no double skips), haptic tick, the name shows on the glass. The live preview is not rebuilt.
    private var lastCameraSwitch: CFTimeInterval = 0
    func switchCamera(_ delta: Int) {
        let now = CACurrentMediaTime()
        guard now - lastCameraSwitch > 0.28 else { return }
        lastCameraSwitch = now
        let list = CameraTheme.presets
        let cur = pendingCamera ?? ThemeStore.shared.theme
        let i = list.firstIndex(where: { $0.id == cur.id }) ?? list.firstIndex(where: { $0.mood != nil && $0.mood == cur.mood }) ?? 0
        // launch build: stepping through cameras skips the ones locked behind Lahza Pro
        let n = list.count
        let dir = delta < 0 ? -1 : 1
        var next: CameraTheme?
        for k in 1...n {
            let j: Int = ((i + k * dir) % n + n) % n
            if !Pro.shared.isLocked(list[j].id) { next = list[j]; break }
        }
        guard let next, next.id != cur.id else { return }
        feel.play(.theme, intensity: 0.8)
        // heat (owner 2026-12-11): the new body is decoded off the main thread before it is shown, the cameras
        // next to it are queued, and quick steps only show the last camera reached
        pendingCamera = next
        let go = { [weak self] in
            guard let self, self.pendingCamera?.id == next.id else { return }
            self.pendingCamera = nil
            ThemeStore.shared.commit(next)
            RealSkin.prefetch(around: next.id)
            let name = next.number + " " + next.name
            self.lookToast = name
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in
                if self?.lookToast == name { self?.lookToast = nil }
            }
        }
        if RealSkin.on(next), !RealSkin.isReady(next) { RealSkin.prepare(next, urgent: true, done: go) } else { go() }
    }
    private var pendingCamera: CameraTheme?

    func introFinished(theme: CameraTheme) {
        ThemeStore.shared.commit(theme)
        introReturning = false; introPickerOnly = false
        withAnimation(.easeInOut(duration: 0.45)) { showIntro = false }
        if !settings.onboarded { settings.onboarded = true }
        feel.play(.chime, intensity: 0.6)
        // build 15: start at once (the camera asks for access and configures while the intro fades)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if !self.engine.running { self.engine.start() }
            if self.settings.embedLocation { self.location.start() }
            // build 63: after the intro, with the camera's own permission: ask for location access
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.askLocationIfNeeded() }
        }
    }

    /// Build 40 (Settings > Change camera): the camera chooser on its own, as at launch.
    func openChooser() {
        introReturning = true; introPickerOnly = true
        coverHold = true
        showSettings = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { self.showIntro = true; self.coverHold = false }
    }

    func replayIntro() {
        introReturning = false; introPickerOnly = false
        coverHold = true
        showSettings = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { self.showIntro = true; self.coverHold = false }
    }

    func finishWelcome() {
        feel.play(.chime)
        settings.onboarded = true
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { showWelcome = false }
        engine.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.askLocationIfNeeded() }
    }

    // MARK: demo content for screenshots

    func seedDemoRoll(then done: @escaping () -> Void) {
        guard engine.isDemo, roll.items.isEmpty else { done(); return }
        let proc = engine.processor
        DispatchQueue.global(qos: .userInitiated).async {
            var list: [CapturedMedia] = []
            if let src = DemoSource(), let jpeg = src.stillJPEG(context: proc.stillContext) {
                for id in ["souq_brass", "natural", "tigris_night", "baghdad_dusk", "desert_gold", "silver60", "palm_grove", "basra_haze", "natural"] {
                    let data = proc.renderStill(data: jpeg, lookID: id, heif: false) ?? jpeg
                    list.append(CapturedMedia(kind: .photo, data: data, fileURL: nil, rawURL: nil, fileExtension: "jpg",
                                              lookID: id, thumbnail: FrameProcessor.thumbnail(from: data)))
                }
                // build 60 (QA): -demo-roll N fills the album with N prints (album open timing)
                let want = Int(LaunchArgs.value("-demo-roll") ?? "") ?? list.count
                let base = list
                while !base.isEmpty, list.count < min(want, 60) { list.append(base[list.count % base.count]) }
            }
            DispatchQueue.main.async {
                for m in list { self.roll.add(m, frame: PrintFrame.current) }
                if let first = self.roll.items.first { self.roll.toggleFavorite(first.id) }
                done()
            }
        }
    }

    /// Screenshot helper: a developing print without pressing the shutter.
    func demoPrint() {
        engine.capturePhoto()
    }
}
