import AVFoundation
import Combine
import CoreImage
import SwiftUI
import UIKit

enum CaptureMode: String { case photo, video }

enum ManualParam: String, CaseIterable, Identifiable {
    case shutter, iso, wb, focus, ev
    var id: String { rawValue }
}

struct LensOption: Identifiable, Equatable {
    let id: String
    let label: String
    let deviceType: AVCaptureDevice.DeviceType
    let position: AVCaptureDevice.Position
    let zoom: CGFloat
}

struct ExposureReadout: Equatable {
    var shutter: Double = 1.0 / 120.0
    var iso: Float = 100
    var kelvin: Float = 5200
    var lensPosition: Float = 0.6
    var bias: Float = 0
}

/// The camera: AVFoundation session, live look pipeline, manual controls, stills and video.
final class CameraEngine: NSObject, ObservableObject {
    // Published state (main thread)
    @Published var authorized: Bool?
    @Published var running = false
    @Published var lenses: [LensOption] = []
    @Published var lensIndex = 0
    @Published var mode: CaptureMode = .photo
    @Published var manual = false
    @Published var readout = ExposureReadout()
    @Published var histogram = [Float](repeating: 0, count: 64)
    /// Exposure error in stops for the light-meter needle (0 = correct, + = over).
    @Published var meterEV: Float = 0
    @Published var isRecording = false
    @Published var recordSeconds = 0
    @Published var flash: AVCaptureDevice.FlashMode = .off
    @Published var flashAvailable = false
    @Published var rawSupported = false
    @Published var rawEnabled = false
    @Published var macroSupported = false
    @Published var macroOn = false
    @Published var capturing = false
    @Published var micDenied = false
    /// The phone is hot (thermal state serious or critical): preview at 24 fps, no zebra / peaking, no glass sheen.
    @Published var hot = false
    /// Build 55 (idle power): the session is stopped after a while with nothing touched; any touch wakes it.
    @Published private(set) var asleep = false
    /// Main: the PRO drawer is open (exposure readouts poll faster).
    var readoutFast = false { didSet { if readoutFast != oldValue, readoutTimer != nil { startReadoutTimer() } } }
    /// Build 55: the live picture is AVCaptureVideoPreviewLayer (device). The demo (simulator) source draws its raw
    /// frames the same way, so both show the look as the light overlay.
    let nativePreview: Bool = !LaunchArgs.demo && !LaunchArgs.has("--ci-preview")
    /// Main mirror of the pro aids: with zebra or peaking on, the full Core Image preview is drawn instead.
    @Published private(set) var aidsPreview = false
    /// Main: idle (no touch for a while) drops the preview to 24 fps.
    private(set) var idleFps = false
    private var powerObserver: NSObjectProtocol?
    private var nativeViews: [WeakNative] = []
    private struct WeakNative { weak var v: NativePreviewUIView? }
    /// A lens / camera switch (or a restart) is under way: the viewfinder shows the last good frame, blurred.
    @Published var switching = false
    /// The switch goes between the back and the front camera: the viewfinder flips over.
    @Published var flipping = false
    /// Live frames are on the glass (false before the first frame after a start): the viewfinder shows a
    /// neutral placeholder until then, never a dark tinted frame.
    @Published var hasFrame = false
    /// Build 61 (owner, build 60 recording: selfie sideways, black viewfinder on switches; "do it like VISTAMP"):
    /// VISTAMP's camera system. Both cameras show on Apple's preview layer (build 60's software selfie path is
    /// gone), every live picture is delivered at its camera's own portrait angle (VISTAMP's device-verified
    /// table: selfie 0, back 90; Lahza used 90 for both and the selfie lay sideways) and the preview is mirrored
    /// for the selfie camera only. The angle + mirroring are written inside the camera's one configuration and
    /// re-asserted if the layer's connection drifts. Any thread (lock).
    private let deliveryLock = NSLock()
    private var deliveryState: (angle: CGFloat, mirrored: Bool) = (90, false)
    var delivery: (angle: CGFloat, mirrored: Bool) {
        deliveryLock.lock(); defer { deliveryLock.unlock() }
        return deliveryState
    }
    /// Session queue: native preview layers to turn inside a configuration (weak, any thread under the lock).
    private let layerLock = NSLock()
    private var layersQ: [WeakLayer] = []
    private struct WeakLayer { weak var l: AVCaptureVideoPreviewLayer? }
    /// Session queue (VISTAMP build 142): device inputs are made once per camera and reused on every switch.
    private var inputCache: [String: AVCaptureDeviceInput] = [:]
    private var deviceCache: [String: AVCaptureDevice] = [:]
    /// Build 60 (owner: black viewfinder for 1-2 s on every front/back switch): a small copy of the last live
    /// frame, drawn blurred over the viewfinder until the new camera's first frame is on the glass.
    @Published private(set) var switchStill: UIImage?
    private let stillLock = NSLock()
    private var lastStill: CGImage?
    private var frameFlowing = false

    // Settings pushed in from the UI
    var useHEIF = true
    var soundsOn = true
    /// Rotation of the preview / video frames for the current interface orientation (90 = portrait).
    var previewAngle: CGFloat = 90
    /// Save selfies mirrored (like the preview). Off by default, as the system camera does.
    var mirrorFrontPhotos = false
    /// Full sensor resolution (on) or about 12 MP (off).
    var maxResolution = true
    /// Best-quality processing (Smart HDR, deep fusion) or faster captures.
    var smartHDR = true
    var lookID = "natural" { didSet { let id = lookID; dataQueue.async { self.processor.lookID = id } } }
    var onCaptured: ((CapturedMedia) -> Void)?
    var onShutterFired: (() -> Void)?
    var onLookFromControl: ((Int) -> Void)?
    /// Launch build: Camera Control "Camera" picker (the app fills in the cameras the person can use).
    var cameraControlTitles: [String] = []
    var cameraControlIndex = 0
    var onCameraFromControl: ((Int) -> Void)?

    let isDemo: Bool
    let processor = FrameProcessor()
    let renderer = PreviewRenderer()
    let session = AVCaptureSession()

    let sessionQueue = DispatchQueue(label: "lahza.session")
    let dataQueue = DispatchQueue(label: "lahza.data", qos: .userInteractive)
    let photoOutput = AVCapturePhotoOutput()
    let videoOutput = AVCaptureVideoDataOutput()
    let audioOutput = AVCaptureAudioDataOutput()
    var videoInput: AVCaptureDeviceInput?
    var audioInput: AVCaptureDeviceInput?
    var device: AVCaptureDevice?
    var rotation: AVCaptureDevice.RotationCoordinator?
    var inFlight: [Int64: PhotoCaptureDelegate] = [:]
    var recorder: Recorder?
    var demo: DemoSource?
    var readoutTimer: Timer?
    var readoutPending = false
    var recordTimer: Timer?
    var configured = false
    var manualValues: [ManualParam: Double] = [:]
    /// Preview / capture frame-rate cap (session queue). 30 normally, 24 when the phone is hot.
    var fpsCap: Int32 = 30
    /// Paused because a full-screen view (album, Customize, Settings) covers the camera.
    var pausedForCover = false
    private var thermalObserver: NSObjectProtocol?
    /// Data queue: the front camera's connection could not mirror, so the frames are flipped in software.
    var frontNeedsSoftMirror = false
    /// Data queue: degrees (clockwise) the frames still need to stand upright on the portrait screen.
    var softRotation = 0
    /// Data queue: frames are dropped while the session is being reconfigured, then `skipFrames` more, so no
    /// frame of the new camera is shown before its rotation and mirroring are set.
    private var gateFrames = false
    private var skipFrames = 0
    private var awaitingFirstFrame = false
    private var wrongShapeRun = 0
    private var switchToken = 0
    private var frameCount = 0

    // MARK: health state (owner 2026-12-11: photo -> video froze the viewfinder and the sounds went)
    /// Data queue: when the last frame reached the viewfinder.
    private var lastFrameAt: CFTimeInterval = 0
    /// Data queue: frames shown on the viewfinder.
    private var shownCount = 0
    /// Data queue: zebra or peaking on.
    private var aidsOn = false
    /// Main: when the session was last started / reconfigured / recovered (the stall clock starts here).
    private var lastKick: CFTimeInterval = 0
    private var watchdog: Timer?
    private var recoveries: [CFTimeInterval] = []
    /// Main, UI tests: how many times the watchdog had to restart the session.
    private(set) var recoveryCount = 0
    /// Session queue: the session should be running (started and not stopped).
    private var wantRunning = false
    /// Session queue: the system interrupted the session (call, another app, Split View); it resumes by itself.
    private var interrupted = false
    /// Session queue: the mic broke the session once; video records without sound until the next launch so the
    /// viewfinder stays live.
    private var micBlocked = false
    /// Session queue: the audio session is in its recording setup.
    private var recordingAudioOn = false
    private var sessionObservers: [NSObjectProtocol] = []

    override init() {
        isDemo = LaunchArgs.demo
        super.init()
        processor.onHistogram = { [weak self] h in
            DispatchQueue.main.async { self?.histogram = h }
        }
        processor.onMeter = { [weak self] mean in
            // the histogram is measured in linear light: mean vs. 18% grey, in stops. Only big moves are
            // published (each publish re-renders every view that watches the engine).
            let ev = max(-3, min(3, log2(max(0.005, mean) / 0.18)))
            DispatchQueue.main.async {
                guard let self, ev.isFinite, abs(ev - self.meterEV) > 0.2 else { return }
                self.meterEV = ev
            }
        }
        thermalObserver = NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification,
                                                                 object: nil, queue: .main) { [weak self] _ in
            self?.thermalChanged()
        }
        thermalChanged()
        powerObserver = NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.thermalChanged()
        }
        if !isDemo {
            // Lahza owns the app's audio session (Feedback.setRecordingAudio). Left to itself the capture session
            // switches it to an earpiece-routed, non-mixable .playAndRecord when the mic is added for video and
            // never switches it back: the UI sounds went quiet and the session could be interrupted.
            session.automaticallyConfiguresApplicationAudioSession = false
            observeSession()
        }
    }

    deinit {
        if let o = thermalObserver { NotificationCenter.default.removeObserver(o) }
        if let o = powerObserver { NotificationCenter.default.removeObserver(o) }
        sessionObservers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    /// Thermal state: at .serious or worse drop to 24 fps and switch the live extras off until it cools.
    func thermalChanged() {
        let s: ProcessInfo.ThermalState = LaunchArgs.has("--force-hot") ? .serious : ProcessInfo.processInfo.thermalState
        let isHot = s == .serious || s == .critical
        if hot != isHot { hot = isHot }
        let lpm = ProcessInfo.processInfo.isLowPowerModeEnabled
        dataQueue.async { self.processor.lowPower = isHot || lpm }
        applyFrameRate()
    }

    /// Preview / capture frame rate: 30, 24 when idle, in Low Power Mode or when hot, 15 when critical.
    func applyFrameRate() {
        let s: ProcessInfo.ThermalState = LaunchArgs.has("--force-hot") ? .serious : ProcessInfo.processInfo.thermalState
        let lpm = ProcessInfo.processInfo.isLowPowerModeEnabled
        var fps: Int32 = 30
        if s == .serious || lpm || (idleFps && !isRecording) { fps = 24 }
        if s == .critical { fps = 15 }
        guard !isDemo else { return }
        sessionQueue.async {
            guard self.fpsCap != fps else { return }
            self.fpsCap = fps
            if let d = self.device, (try? d.lockForConfiguration()) != nil {
                Self.capFrameRate(d, fps: self.fpsCap)
                d.unlockForConfiguration()
            }
        }
    }

    func setIdleFps(_ on: Bool) {
        guard on != idleFps else { return }
        idleFps = on
        applyFrameRate()
    }

    /// Idle sleep: stop the session (the last picture stays under a "Tap to wake" cover).
    func sleepNow() {
        guard !asleep, running || isDemo, !isRecording, !pausedForCover else { return }
        withAnimation(.easeInOut(duration: 0.35)) { asleep = true }
        stop()
    }

    func wakeUp() {
        guard asleep else { return }
        start()
    }

    /// Main: a native preview view was made, moved or removed (the probe checks one is on screen).
    func nativeLayerMoved(_ v: NativePreviewUIView) {
        nativeViews.removeAll { $0.v == nil || $0.v === v }
        if v.window != nil, v.previewLayer.session != nil { nativeViews.append(WeakNative(v: v)) }
        let layers = nativeViews.compactMap { $0.v?.previewLayer }
        layerLock.lock(); layersQ = layers.map { WeakLayer(l: $0) }; layerLock.unlock()
        v.applyRotation()
    }

    var nativeOnScreen: Bool { nativeViews.contains { $0.v?.window != nil } }

    /// Main: the session changed cameras or rotation: turn the native preview to match.
    func refreshNativeRotation(force: Bool = false) { nativeViews.forEach { $0.v?.applyRotation(force: force) } }

    /// Main, after a camera / mode change: turn the native preview now and again while the new connection settles
    /// (build 58: the selfie viewfinder stayed sideways when the layer's new connection formed after the one turn).
    func settleNativeRotation() {
        refreshNativeRotation(force: true)
        for d in [0.15, 0.4, 1.0, 2.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + d) { [weak self] in self?.refreshNativeRotation(force: true) }
        }
    }

    /// Caps the frame rate (min frame duration) to `fps` when the active format allows it. Longer frames for
    /// low light stay possible (the max duration is left alone). Call with the device locked.
    static func capFrameRate(_ dev: AVCaptureDevice, fps: Int32) {
        let want = CMTime(value: 1, timescale: fps)
        for r in dev.activeFormat.videoSupportedFrameRateRanges where
            CMTimeCompare(want, r.minFrameDuration) >= 0 && CMTimeCompare(want, r.maxFrameDuration) <= 0 {
            dev.activeVideoMinFrameDuration = want
            return
        }
    }

    /// A lighter 4:3 video format (about 1920 x 1440, 420 YUV) that still takes photos as big as the current
    /// one. The .photo preset streams full-sensor frames to the preview, which is most of the heat.
    static func lightFormat(for dev: AVCaptureDevice) -> AVCaptureDevice.Format? {
        func px(_ f: AVCaptureDevice.Format) -> Int {
            f.supportedMaxPhotoDimensions.map { Int($0.width) * Int($0.height) }.max() ?? 0
        }
        let cur = dev.activeFormat
        let cd = CMVideoFormatDescriptionGetDimensions(cur.formatDescription)
        guard max(cd.width, cd.height) > 2100 else { return nil } // already light
        let curPx = px(cur)
        let ok = dev.formats.filter { f in
            let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            let w = max(d.width, d.height), h = min(d.width, d.height)
            return w >= 1280 && w <= 2016 && h > 0 && abs(Double(w) / Double(h) - 4.0 / 3.0) < 0.02
                && CMFormatDescriptionGetMediaSubType(f.formatDescription) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
                && f.videoSupportedFrameRateRanges.contains { $0.maxFrameRate >= 30 }
                && f.isHighestPhotoQualitySupported
                && px(f) >= curPx
        }
        return ok.max { a, b in
            let da = CMVideoFormatDescriptionGetDimensions(a.formatDescription), db = CMVideoFormatDescriptionGetDimensions(b.formatDescription)
            return (px(a), Int(da.width)) < (px(b), Int(db.width))
        }
    }

    /// A full-screen view covers the camera: stop the session (and its frames) until it closes.
    func pauseForCover() {
        guard !pausedForCover, running || isDemo else { return }
        pausedForCover = true
        stop()
    }

    func resumeAfterCover() {
        guard pausedForCover else { return }
        pausedForCover = false
        start()
    }

    var currentLens: LensOption? {
        lenses.indices.contains(lensIndex) ? lenses[lensIndex] : nil
    }

    // MARK: start / stop

    func start() {
        if asleep { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { withAnimation(.easeInOut(duration: 0.3)) { self.asleep = false } } }
        if isDemo { startDemo(); return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            authorized = true
            startSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in
                DispatchQueue.main.async {
                    self.authorized = ok
                    if ok { self.startSession() }
                }
            }
        default:
            authorized = false
        }
    }

    func stop() {
        stopWatchdog()
        if isDemo { demo?.stop(); demo = nil; return }
        renderer.setFrozen(true) // keep the last frame on the glass (no black flash on the way back)
        dataQueue.async { self.frameFlowing = false }
        hasFrame = false
        sessionQueue.async {
            self.wantRunning = false
            if self.session.isRunning { self.session.stopRunning() }
            DispatchQueue.main.async { self.running = false }
        }
        readoutTimer?.invalidate()
    }

    private func startSession() {
        // build 15 (speed): the lens list is found once; returning from the background or a cover reuses it,
        // so the main thread does not rebuild a discovery session on every resume.
        if lenses.isEmpty {
            lenses = discoverLenses()
            macroSupported = Self.detectMacro()
        }
        let options = lenses
        if lensIndex >= options.count { lensIndex = options.firstIndex(where: { $0.id == "w" }) ?? 0 }
        if let first = options.firstIndex(where: { $0.id == "w" }), !configured { lensIndex = first }
        let lens = currentLens
        let opts = configOptions()
        beginSwitch(flip: false)
        lastKick = CACurrentMediaTime()
        sessionQueue.async {
            self.wantRunning = true
            if let l = lens { self.configure(lens: l, opts: opts) }
            self.configured = true
            if !self.session.isRunning { self.session.startRunning() }
            DispatchQueue.main.async { self.running = self.session.isRunning }
        }
        startReadoutTimer()
        startWatchdog()
    }

    private func startDemo() {
        authorized = true
        lenses = [
            LensOption(id: "uw", label: "0.5", deviceType: .builtInUltraWideCamera, position: .back, zoom: 1),
            LensOption(id: "w", label: "1", deviceType: .builtInWideAngleCamera, position: .back, zoom: 1),
            LensOption(id: "w2", label: "2", deviceType: .builtInWideAngleCamera, position: .back, zoom: 2),
            LensOption(id: "tele", label: "5", deviceType: .builtInTelephotoCamera, position: .back, zoom: 1),
            LensOption(id: "front", label: "F", deviceType: .builtInWideAngleCamera, position: .front, zoom: 1),
        ]
        lensIndex = 1
        rawSupported = true
        macroSupported = true
        flashAvailable = true
        guard demo == nil, let d = DemoSource() else { running = true; return }
        demo = d
        d.portraitVideo = (mode == .video)
        d.start(on: dataQueue) { [weak self] img, time in
            self?.handleFrame(img, time: time)
        }
        running = true
        startWatchdog()
    }

    // MARK: lenses

    func discoverLenses() -> [LensOption] {
        let back = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInUltraWideCamera, .builtInWideAngleCamera, .builtInTelephotoCamera],
            mediaType: .video, position: .back).devices
        let front = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        var out: [LensOption] = []
        if back.contains(where: { $0.deviceType == .builtInUltraWideCamera }) {
            out.append(LensOption(id: "uw", label: "0.5", deviceType: .builtInUltraWideCamera, position: .back, zoom: 1))
        }
        let tele = Self.teleFactor()
        if back.contains(where: { $0.deviceType == .builtInWideAngleCamera }) {
            out.append(LensOption(id: "w", label: "1", deviceType: .builtInWideAngleCamera, position: .back, zoom: 1))
            if tele == nil || (tele ?? 0) > 2.5 {
                out.append(LensOption(id: "w2", label: "2", deviceType: .builtInWideAngleCamera, position: .back, zoom: 2))
            }
        }
        if back.contains(where: { $0.deviceType == .builtInTelephotoCamera }), let f = tele {
            let label = f == f.rounded() ? String(Int(f)) : String(format: "%.1f", Double(f))
            out.append(LensOption(id: "tele", label: label, deviceType: .builtInTelephotoCamera, position: .back, zoom: 1))
        }
        if front != nil {
            out.append(LensOption(id: "front", label: "F", deviceType: .builtInWideAngleCamera, position: .front, zoom: 1))
        }
        return out
    }

    static func teleFactor() -> CGFloat? {
        if let tri = AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: .back) {
            let s = tri.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat(truncating: $0) }
            if s.count >= 2, s[0] > 0 { return (s[1] / s[0]).rounded() }
        }
        if let dual = AVCaptureDevice.default(.builtInDualCamera, for: .video, position: .back),
           let f = dual.virtualDeviceSwitchOverVideoZoomFactors.first {
            return CGFloat(truncating: f)
        }
        if AVCaptureDevice.default(.builtInTelephotoCamera, for: .video, position: .back) != nil { return 2 }
        return nil
    }

    static func detectMacro() -> Bool {
        guard let uw = AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back) else { return false }
        return uw.minimumFocusDistance > 0 && uw.minimumFocusDistance <= 40
    }

    func selectLens(_ index: Int) {
        guard lenses.indices.contains(index), !isRecording else { return }
        if !isDemo { beginSwitch(flip: lenses[index].position != (currentLens?.position ?? lenses[index].position)) }
        lensIndex = index
        if macroOn { macroOn = false }
        reconfigure()
    }

    func setMacro(_ on: Bool) {
        guard macroSupported, !isRecording else { return }
        macroOn = on
        reconfigure()
    }

    /// Main, never blocks: the switch is covered (blurred last frame) while the session reconfigures on its own
    /// queue; the first upright frame of the new mode uncovers it (1.6 s at most, then the watchdog takes over).
    func setMode(_ m: CaptureMode) {
        guard m != mode, !isRecording else { return }
        mode = m
        beginSwitch(flip: false)
        if isDemo {
            demo?.portraitVideo = (m == .video)
            let tok = switchToken
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self, self.switchToken == tok else { return }
                self.renderer.setFrozen(false)
                self.endSwitch()
            }
            return
        }
        if m == .video { requestMicIfNeeded() }
        lastKick = CACurrentMediaTime()
        reconfigure()
    }

    func setRaw(_ on: Bool) {
        rawEnabled = on && rawSupported
        if !isDemo { reconfigure() }
    }

    /// Main thread: freeze the viewfinder on its last frame and cover the switch until the first upright frame
    /// of the new camera arrives (or 1.6 s at most).
    func beginSwitch(flip: Bool) {
        renderer.setFrozen(true)
        stillLock.lock(); let still = lastStill; stillLock.unlock()
        if let still { switchStill = UIImage(cgImage: still) }
        switchToken &+= 1
        let tok = switchToken
        withAnimation(.easeIn(duration: 0.16)) {
            flipping = flip
            switching = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            guard let self, self.switchToken == tok, self.switching else { return }
            self.renderer.setFrozen(false)
            self.endSwitch()
        }
    }

    func endSwitch() {
        refreshNativeRotation(force: true) // the new camera's first upright frame: its preview connection is live
        guard switching else { switchStill = nil; return }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
            switching = false
            flipping = false
            switchStill = nil
        }
    }

    func reconfigure() {
        guard !isDemo, let lens = currentLens else { return }
        let opts = configOptions()
        sessionQueue.async { self.configure(lens: lens, opts: opts) }
    }

    struct ConfigOptions {
        let video: Bool
        let macro: Bool
        let raw: Bool
        let manual: Bool
    }

    func configOptions() -> ConfigOptions {
        ConfigOptions(video: mode == .video, macro: macroOn, raw: rawEnabled, manual: manual)
    }

    private func requestMicIfNeeded() {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { ok in
                DispatchQueue.main.async {
                    self.micDenied = !ok
                    self.reconfigure()
                }
            }
        case .authorized: micDenied = false
        default: micDenied = true
        }
    }

    // MARK: session configuration (session queue)

    func configure(lens: LensOption, opts: ConfigOptions) {
        let macro = opts.macro
        let wantRaw = opts.raw
        let video = opts.video
        let type: AVCaptureDevice.DeviceType = macro ? .builtInUltraWideCamera : lens.deviceType
        let pos: AVCaptureDevice.Position = macro ? .back : lens.position
        let key = "\(type.rawValue)|\(pos.rawValue)"
        guard let dev = deviceCache[key] ?? AVCaptureDevice.default(type, for: .video, position: pos) else { return }
        deviceCache[key] = dev
        guard let input = inputCache[dev.uniqueID] ?? (try? AVCaptureDeviceInput(device: dev)) else { return }
        inputCache[dev.uniqueID] = input
        // no frame of the new camera reaches the screen until its rotation + mirroring are set (below)
        dataQueue.sync { self.gateFrames = true }
        renderer.setFrozen(true)

        // the audio session is set up for the mic before the mic joins the capture session (and back after)
        let wantMic = video && !micBlocked && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        if wantMic != recordingAudioOn {
            recordingAudioOn = wantMic
            Feedback.setRecordingAudio(wantMic)
        }

        session.beginConfiguration()
        let preset: AVCaptureSession.Preset = video ? Self.videoPreset(for: dev) : .photo
        let old = videoInput
        if let old { session.removeInput(old); videoInput = nil }
        if session.canSetSessionPreset(preset) { session.sessionPreset = preset }
        if session.canAddInput(input) {
            session.addInput(input); videoInput = input; device = dev
            // photo mode: stream a light format to the preview (stills stay full size); RAW keeps the preset
            if !video, !wantRaw, let lf = Self.lightFormat(for: dev), (try? dev.lockForConfiguration()) != nil {
                dev.activeFormat = lf
                dev.unlockForConfiguration()
            }
        } else if let old, session.canAddInput(old) {
            session.addInput(old); videoInput = old // this lens can't be used right now; keep the previous one
        }
        if !session.outputs.contains(photoOutput), session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
        }
        if !session.outputs.contains(videoOutput), session.canAddOutput(videoOutput) {
            // YUV straight from the sensor pipeline: no BGRA conversion per frame (Core Image reads it directly)
            videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.setSampleBufferDelegate(self, queue: dataQueue)
            session.addOutput(videoOutput)
        }
        configureAudio(video: wantMic)
        if device === dev { configureControls(device: dev) }

        // rotation + mirroring for the new camera, inside the same configuration, before frames flow
        // (build 61, VISTAMP): the camera's own portrait angle (selfie 0, back 90) for the frame feed AND the
        // preview layer, mirrored for the selfie camera only
        let front = (videoInput?.device.position ?? pos) == .front // the camera actually in the session
        let want = CaptureAngle.delivery(front: front)
        deliveryLock.lock(); deliveryState = (want, front); deliveryLock.unlock()
        if let c = videoOutput.connection(with: .video) {
            var mirrored = false
            if c.isVideoMirroringSupported {
                c.automaticallyAdjustsVideoMirroring = false
                c.isVideoMirrored = front
                mirrored = c.isVideoMirrored
            }
            if c.isVideoRotationAngleSupported(want) { c.videoRotationAngle = want }
            if video, c.isVideoStabilizationSupported { c.preferredVideoStabilizationMode = Self.stabilization(for: dev) }
            // whatever rotation the connection did not take is done in software (normally none)
            let missing = ((Int((want - c.videoRotationAngle).rounded()) % 360) + 360) % 360
            dataQueue.sync {
                self.frontNeedsSoftMirror = front && !mirrored
                self.softRotation = missing
            }
        }
        layerLock.lock(); let layers = layersQ.compactMap { $0.l }; layerLock.unlock()
        for l in layers { NativePreviewUIView.turn(l.connection, angle: want, mirrored: front) }
        session.commitConfiguration()
        dataQueue.sync {
            self.gateFrames = false
            self.skipFrames = 2 // the first frames after a switch can be dark / still settling
            self.awaitingFirstFrame = true
            self.wrongShapeRun = 0
        }
        photoOutput.maxPhotoQualityPrioritization = .quality
        guard device === dev else { return } // input could not be added; keep the old state
        if session.outputs.contains(photoOutput), let dims = Self.photoDimensions(dev, max: maxResolution) {
            photoOutput.maxPhotoDimensions = dims
        }
        if photoOutput.isAppleProRAWSupported {
            photoOutput.isAppleProRAWEnabled = wantRaw
        } else if photoOutput.isAppleProRAWEnabled {
            photoOutput.isAppleProRAWEnabled = false
        }
        let rawOK = !video && (photoOutput.isAppleProRAWSupported || !photoOutput.availableRawPhotoPixelFormatTypes.isEmpty)

        let zoom: CGFloat = macro ? 2 : lens.zoom
        if (try? dev.lockForConfiguration()) != nil {
            dev.videoZoomFactor = max(1, min(zoom, dev.maxAvailableVideoZoomFactor))
            if dev.isFocusModeSupported(.continuousAutoFocus) { dev.focusMode = .continuousAutoFocus }
            if dev.isExposureModeSupported(.continuousAutoExposure) { dev.exposureMode = .continuousAutoExposure }
            if dev.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { dev.whiteBalanceMode = .continuousAutoWhiteBalance }
            if dev.isSmoothAutoFocusSupported { dev.isSmoothAutoFocusEnabled = video }
            // 30 fps is plenty for a viewfinder and for video; 24 when the phone is hot
            Self.capFrameRate(dev, fps: fpsCap)
            dev.unlockForConfiguration()
        }
        let flashOK = video ? dev.hasTorch : !photoOutput.supportedFlashModes.filter { $0 != .off }.isEmpty
        DispatchQueue.main.async {
            self.settleNativeRotation()
            self.rawSupported = rawOK
            if !rawOK { self.rawEnabled = false }
            self.flashAvailable = flashOK
            if !flashOK { self.flash = .off }
        }
        if opts.manual { reapplyManual() }
    }

    private func configureAudio(video: Bool) {
        if video {
            if audioInput == nil, let mic = AVCaptureDevice.default(for: .audio),
               let ain = try? AVCaptureDeviceInput(device: mic), session.canAddInput(ain) {
                session.addInput(ain)
                audioInput = ain
            }
            if !session.outputs.contains(audioOutput), session.canAddOutput(audioOutput) {
                audioOutput.setSampleBufferDelegate(self, queue: dataQueue)
                session.addOutput(audioOutput)
            }
        } else {
            if let ain = audioInput { session.removeInput(ain); audioInput = nil }
            if session.outputs.contains(audioOutput) { session.removeOutput(audioOutput) }
        }
    }

    /// Build 55 (owner: quality like Apple's Camera): video records at 4K (3840x2160) on phones with the headroom
    /// for it (6 GB memory or more: iPhone 13 Pro and later), the camera supports it, Low Power Mode is off and the
    /// phone is not hot; otherwise 1080p as before. Checked each time the session is configured (mode, lens).
    static func videoPreset(for dev: AVCaptureDevice) -> AVCaptureSession.Preset {
        let fourK = AVCaptureSession.Preset.hd4K3840x2160
        let info = ProcessInfo.processInfo
        let roomy = info.physicalMemory >= 5_500 * 1_048_576
        let calm = !info.isLowPowerModeEnabled && info.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue
        // build 60 (stability first after build 57's video-save crashes): 1080p by default; 4K only with the
        // "video.4k" flag set (QA / a later Settings switch)
        let wants4K = UserDefaults.standard.bool(forKey: "video.4k") || LaunchArgs.has("--video-4k")
        if wants4K, roomy, calm, dev.supportsSessionPreset(fourK) { return fourK }
        return .hd1920x1080
    }

    /// Build 55: the steadiest stabilization the format offers (cinematic extended, as Apple's Camera), else auto.
    static func stabilization(for dev: AVCaptureDevice) -> AVCaptureVideoStabilizationMode {
        let f = dev.activeFormat
        if f.isVideoStabilizationModeSupported(.cinematicExtended) { return .cinematicExtended }
        if f.isVideoStabilizationModeSupported(.cinematic) { return .cinematic }
        return .auto
    }

    /// Largest supported size, or the one closest to 12 MP.
    static func photoDimensions(_ dev: AVCaptureDevice, max full: Bool) -> CMVideoDimensions? {
        let all = dev.activeFormat.supportedMaxPhotoDimensions
        if full { return all.max(by: { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) }) }
        return all.min(by: { abs(Int($0.width) * Int($0.height) - 12_000_000) < abs(Int($1.width) * Int($1.height) - 12_000_000) })
    }

    /// The interface turned: rotate the preview frames so they stay upright in the rotated camera body.
    func setPreviewAngle(_ a: CGFloat) {
        guard a != previewAngle else { return }
        previewAngle = a
        // build 61: the UI is portrait-locked; the connections keep their camera's delivery angle (VISTAMP)
        refreshNativeRotation()
    }

    /// Re-apply the resolution choice (Settings → Capture).
    func applyResolution() {
        guard !isDemo else { return }
        let full = maxResolution
        sessionQueue.async {
            guard let dev = self.device, self.session.outputs.contains(self.photoOutput),
                  let dims = Self.photoDimensions(dev, max: full) else { return }
            self.photoOutput.maxPhotoDimensions = dims
        }
    }

    // MARK: frames

    /// Data queue, every 10th frame: a ~180 px copy of the upright frame for the switch cover.
    private func keepStill(_ image: CIImage) {
        let long = max(image.extent.width, image.extent.height)
        guard long.isFinite, long > 0 else { return }
        let k = 180 / long
        let small = image.transformed(by: CGAffineTransform(scaleX: k, y: k))
        guard let cg = SharedCI.context.createCGImage(small, from: small.extent.integral) else { return }
        stillLock.lock(); lastStill = cg; stillLock.unlock()
    }

    /// Data queue, every frame: GPU-only work (Core Image recipes rendered by the shared Metal context into the
    /// MTKView). No CGImage / UIImage per frame and no SwiftUI state per frame.
    func handleFrame(_ image: CIImage, time: CMTime) {
        frameCount &+= 1
        if let r = recorder { r.appendVideo(processor.applyLook(image), time: time) } // full size for the file
        if frameCount % 10 == 0, recorder == nil { keepStill(image) }
        let aids = processor.zebra || processor.peaking
        if aids != aidsOn {
            aidsOn = aids
            DispatchQueue.main.async { self.aidsPreview = aids }
        }
        if nativePreview && !aids {
            // the picture is on AVCaptureVideoPreviewLayer: no per-frame rendering here; the histogram / meter
            // read a small copy a few times a second
            shownCount &+= 1
            lastFrameAt = CACurrentMediaTime()
            if processor.histogramOn, frameCount % 6 == 0 {
                let k = 256 / max(image.extent.width, image.extent.height, 1)
                _ = processor.preview(from: image.transformed(by: CGAffineTransform(scaleX: k, y: k)))
            }
            return
        }
        // the preview: scale down to the viewfinder's pixels first, then the look runs on far fewer pixels
        let long = max(image.extent.width, image.extent.height)
        let target = renderer.targetLongSide
        var src = image
        if long > target * 1.1, long.isFinite, target > 0 {
            let k = target / long
            src = image.transformed(by: CGAffineTransform(scaleX: k, y: k))
            src = src.transformed(by: CGAffineTransform(translationX: -src.extent.minX, y: -src.extent.minY))
        }
        // the watchdog counts frames that reached the glass: a frozen viewfinder with frames still coming in
        // is a stall too
        // the demo (simulator) source shows raw frames like the native preview (the look is the light overlay),
        // unless the pro aids need the full Core Image picture
        let shown = (isDemo && !aids) ? src : processor.applyLook(src)
        if renderer.push(processor.preview(from: shown)) {
            shownCount &+= 1
            lastFrameAt = CACurrentMediaTime()
        }
    }
}

extension CameraEngine: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === audioOutput {
            recorder?.appendAudio(sampleBuffer)
            return
        }
        if gateFrames { return }
        if skipFrames > 0 { skipFrames -= 1; return }
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        var img = CIImage(cvPixelBuffer: pb)
        // The screen is always portrait. Rotation still missing is read from this frame's own connection (no
        // stale flag from the previous camera). If a connection ignored the rotation (seen with the selfie
        // camera), the buffer is still landscape: turn it upright here.
        // build 61: the connection delivers at the camera's own upright angle (VISTAMP table); only what it could
        // not take is turned here (normally nothing). No shape guessing, no dropped frames.
        let turn = softRotation
        if turn != 0 {
            img = img.oriented(turn == 90 ? .right : (turn == 180 ? .down : .left))
            img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
        }
        if frontNeedsSoftMirror {
            img = img.oriented(.upMirrored)
            img = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
        }
        if awaitingFirstFrame {
            // the first upright frame of the new camera: show it and uncover the viewfinder
            awaitingFirstFrame = false
            renderer.setFrozen(false)
            // the native layer shows the new camera a moment after the first data frame: keep the still over it
            let lag = nativePreview ? 0.12 : 0
            DispatchQueue.main.asyncAfter(deadline: .now() + lag) { [weak self] in self?.endSwitch() }
        }
        handleFrame(img, time: time)
        if !frameFlowing {
            frameFlowing = true
            DispatchQueue.main.async { [weak self] in self?.hasFrame = true }
        }
    }
}

// MARK: - health: interruptions, runtime errors and a frame watchdog
// Owner (2026-12-11, build 52/53): "when I switched from photo to video the app froze, the picture stopped and
// the sound went". Nothing restarted the session after a runtime error or an interruption, and a mode switch
// froze the viewfinder until a new frame arrived, so a session that stopped during the switch left the picture
// frozen for good. Now the session is restarted, the mic is dropped if it is what breaks the session, and the
// viewfinder is never left frozen while the camera should be live.
extension CameraEngine {
    func observeSession() {
        let nc = NotificationCenter.default
        // build 58: the preview connection is (re)formed when the session starts: turn it upright again
        sessionObservers.append(nc.addObserver(forName: AVCaptureSession.didStartRunningNotification, object: session, queue: .main) { [weak self] _ in
            self?.settleNativeRotation()
        })
        sessionObservers.append(nc.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { [weak self] n in
            let err = n.userInfo?[AVCaptureSessionErrorKey] as? AVError
            self?.sessionQueue.async { self?.sessionFailed(err) }
        })
        sessionObservers.append(nc.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil) { [weak self] n in
            let raw = (n.userInfo?[AVCaptureSessionInterruptionReasonKey] as? NSNumber)?.intValue
            let reason = raw.flatMap { AVCaptureSession.InterruptionReason(rawValue: $0) }
            self?.sessionQueue.async { self?.sessionInterrupted(reason) }
        })
        sessionObservers.append(nc.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: nil) { [weak self] _ in
            self?.sessionQueue.async { self?.sessionResumed() }
        })
    }

    /// Session queue.
    private func sessionFailed(_ err: AVError?) {
        guard wantRunning else { return }
        // the mic is the usual culprit when a video session dies: keep the picture, record without sound
        if audioInput != nil, err?.code != .mediaServicesWereReset { micBlocked = true }
        rebuildSession()
    }

    /// Session queue.
    private func sessionInterrupted(_ reason: AVCaptureSession.InterruptionReason?) {
        interrupted = true
        if reason == .audioDeviceInUseByAnotherClient, audioInput != nil {
            // another app (or a call) holds the mic: drop it so the viewfinder keeps running
            micBlocked = true
            interrupted = false
            rebuildSession()
        }
    }

    /// Session queue.
    private func sessionResumed() {
        interrupted = false
        dataQueue.sync { self.awaitingFirstFrame = true }
        if wantRunning, !session.isRunning { session.startRunning() }
        let r = session.isRunning
        DispatchQueue.main.async { self.running = r; self.lastKick = CACurrentMediaTime() }
    }

    /// Session queue: configure again for the current lens and mode, and run.
    private func rebuildSession() {
        guard wantRunning else { return }
        DispatchQueue.main.async {
            guard let lens = self.currentLens else { return }
            let opts = self.configOptions()
            let recording = self.isRecording
            self.lastKick = CACurrentMediaTime()
            self.sessionQueue.async {
                guard self.wantRunning else { return }
                if !recording { self.configure(lens: lens, opts: opts) }
                if !self.session.isRunning { self.session.startRunning() }
                let r = self.session.isRunning
                DispatchQueue.main.async { self.running = r }
            }
        }
    }

    // MARK: watchdog (main)

    func startWatchdog() {
        guard watchdog == nil else { return }
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.watchdogTick() }
        RunLoop.main.add(t, forMode: .common)
        watchdog = t
    }

    func stopWatchdog() {
        watchdog?.invalidate()
        watchdog = nil
    }

    private func watchdogTick() {
        dataQueue.async {
            let last = self.lastFrameAt, frames = self.shownCount
            DispatchQueue.main.async { self.checkHealth(lastFrame: last, frames: frames) }
        }
    }

    private func checkHealth(lastFrame: CFTimeInterval, frames: Int) {
        if LaunchArgs.uiTesting {
            EngineProbe.shared.update(frames: frames, switching: switching, video: mode == .video,
                                      recoveries: recoveryCount, mic: Feedback.recordingAudio, asleep: asleep, fps: Int(idleFps ? 24 : 30),
                                      surfaces: renderer.surfaceCount,
                                      onScreen: nativePreview && !aidsPreview ? nativeOnScreen : renderer.target()?.window != nil)
        }
        guard watchdog != nil, !isDemo, authorized == true, !pausedForCover else { return }
        let now = CACurrentMediaTime()
        // a stall: no frame for 2.5 s since the last frame or the last (re)start
        guard now - max(lastFrame, lastKick) > 2.5 else { return }
        // never leave the picture frozen or covered while the camera should be live
        renderer.setFrozen(false)
        if switching { endSwitch() }
        recoveries = recoveries.filter { now - $0 < 30 }
        guard recoveries.count < 3 else { return } // the session keeps failing: stop retrying (no loop)
        recoveries.append(now)
        recoveryCount += 1
        lastKick = now
        let second = recoveries.count >= 2
        sessionQueue.async {
            guard self.wantRunning, !self.interrupted else { return }
            if second, self.audioInput != nil { self.micBlocked = true } // still stuck with the mic: drop it
            self.dataQueue.sync { self.awaitingFirstFrame = true }
            self.rebuildSession()
        }
    }
}

/// UI tests only: live frame count and switch state of the viewfinder, read by the qa.engine probe.
final class EngineProbe: ObservableObject {
    static let shared = EngineProbe()
    @Published private(set) var text = "frames=0 switching=0 mode=photo recoveries=0 mic=0 surfaces=0 onscreen=0 mem=0 cpu=0"
    func update(frames: Int, switching: Bool, video: Bool, recoveries: Int, mic: Bool, asleep: Bool, fps: Int, surfaces: Int, onScreen: Bool) {
        MainLag.shared.start()
        let t = "frames=\(frames) switching=\(switching ? 1 : 0) mode=\(video ? "video" : "photo") recoveries=\(recoveries) mic=\(mic ? 1 : 0) surfaces=\(surfaces) onscreen=\(onScreen ? 1 : 0) asleep=\(asleep ? 1 : 0) idlefps=\(fps) mem=\(Self.footprintMB()) cpu=\(Self.cpuMs()) \(MainLag.shared.summary())"
        if t != text { text = t }
    }
}

extension EngineProbe {
    /// Physical footprint in MB (what Xcode's memory gauge shows).
    static func footprintMB() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return kr == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : -1
    }

    /// CPU time used by the process so far (user + system), ms.
    static func cpuMs() -> Int {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        let us = Int(u.ru_utime.tv_sec + u.ru_stime.tv_sec) * 1_000_000 + Int(u.ru_utime.tv_usec + u.ru_stime.tv_usec)
        return us / 1000
    }
}
