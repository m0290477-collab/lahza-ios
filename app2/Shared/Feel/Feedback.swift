import AVFoundation
import Combine
import CoreHaptics
import QuartzCore
import UIKit

/// Every control of the instant camera has its own haptic pattern and its own synthesized sound
/// (the 20 mechanical ones from the film-camera builds plus the playful plastic set).
enum Feel: String, CaseIterable {
    case speedClick, focusTick, filterClick, setClick, lensClunk, toggle, leverRatchet, leverWind, leverReturn,
         counterTick, shutterDown, shutterFire, shutterLocked, recStart, recStop, slide, dof, button, theme, endStop
    // instant camera
    case pop, snap, knob, clack, whirr, printSlide, drawerOpen, drawerClose, sparkle, flashPop, timerTick,
         whoosh, chime, paint, lensPop
    // build 65: their own sounds (were borrowed from toggle / printSlide / pop / endStop)
    case flip, albumOpen, like, share, error, develop, pin

    var soundFile: String {
        switch self {
        case .speedClick: return "speed_click"
        case .focusTick: return "focus_tick"
        case .filterClick: return "filter_click"
        case .setClick: return "set_click"
        case .lensClunk: return "lens_clunk"
        case .toggle: return "toggle_flip"
        case .leverRatchet: return "lever_ratchet"
        case .leverWind: return "lever_wind"
        case .leverReturn: return "lever_return"
        case .counterTick: return "counter_tick"
        case .shutterDown: return "shutter_down"
        case .shutterFire: return "shutter_fire"
        case .shutterLocked: return "shutter_locked"
        case .recStart: return "rec_start"
        case .recStop: return "rec_stop"
        case .slide: return "switch_slide"
        case .dof: return "dof_lever"
        case .button: return "button_click"
        case .theme: return "theme_swap"
        case .endStop: return "end_stop"
        case .pop: return "pop"
        case .snap: return "snap"
        case .knob: return "knob_click"
        case .clack: return "shutter_clack"
        case .whirr: return "motor_whirr"
        case .printSlide: return "print_slide"
        case .drawerOpen: return "drawer_open"
        case .drawerClose: return "drawer_close"
        case .sparkle: return "sparkle"
        case .flashPop: return "flash_pop"
        case .timerTick: return "timer_tick"
        case .whoosh: return "whoosh"
        case .chime: return "chime"
        case .paint: return "paint_sweep"
        case .lensPop: return "lens_pop"
        case .flip: return "camera_flip"
        case .albumOpen: return "album_open"
        case .like: return "like"
        case .share: return "share"
        case .error: return "error"
        case .develop: return "develop"
        case .pin: return "pin"
        }
    }

    /// (time, intensity, sharpness, continuous duration or 0 for a transient)
    var events: [(Double, Float, Float, Double)] {
        switch self {
        case .speedClick: return [(0, 0.85, 0.95, 0)]
        case .focusTick: return [(0, 0.35, 0.25, 0), (0.002, 0.15, 0.05, 0.02)]
        case .filterClick: return [(0, 0.75, 0.7, 0), (0.01, 0.2, 0.3, 0.03)]
        case .setClick: return [(0, 0.6, 0.8, 0)]
        case .lensClunk: return [(0, 0.5, 0.45, 0), (0.03, 1.0, 0.55, 0), (0.032, 0.35, 0.1, 0.05)]
        case .toggle: return [(0, 0.2, 0.2, 0.016), (0.018, 1.0, 0.9, 0), (0.022, 0.3, 0.3, 0.05)]
        case .leverRatchet: return [(0, 0.5, 1.0, 0)]
        case .leverWind:
            var e: [(Double, Float, Float, Double)] = []
            var t = 0.0
            for k in 0..<11 { e.append((t, 0.35 + 0.04 * Float(k), 1.0, 0)); t += 0.0125 + 0.0012 * Double(k) }
            e.append((t + 0.004, 1.0, 0.5, 0))
            e.append((t + 0.10, 0.6, 0.6, 0))
            return e
        case .leverReturn: return [(0, 0.2, 0.2, 0.04), (0.045, 0.8, 0.6, 0)]
        case .counterTick: return [(0, 0.3, 1.0, 0)]
        case .shutterDown: return [(0, 0.45, 0.3, 0)]
        case .shutterFire: return [(0, 1.0, 0.8, 0), (0.004, 0.6, 0.1, 0.03), (0.042, 0.7, 0.75, 0), (0.075, 0.85, 0.35, 0), (0.08, 0.3, 0.1, 0.05)]
        case .shutterLocked: return [(0, 0.9, 0.05, 0), (0.01, 0.4, 0.0, 0.03)]
        case .recStart: return [(0, 0.9, 0.6, 0), (0.02, 0.3, 0.2, 0.08)]
        case .recStop: return [(0, 0.3, 0.2, 0.06), (0.05, 0.9, 0.6, 0)]
        case .slide: return [(0, 0.2, 0.15, 0.07), (0.07, 0.8, 0.8, 0)]
        case .dof: return [(0, 0.7, 0.8, 0), (0.01, 0.25, 0.6, 0.06), (0.07, 0.5, 0.7, 0)]
        case .button: return [(0, 0.55, 0.75, 0)]
        case .theme: return [(0, 0.2, 0.1, 0.12), (0.12, 1.0, 0.5, 0), (0.13, 0.4, 0.1, 0.06)]
        case .endStop: return [(0, 1.0, 0.05, 0), (0.01, 0.5, 0.0, 0.03)]
        case .pop: return [(0, 0.7, 0.55, 0), (0.008, 0.25, 0.3, 0.03)]
        case .snap: return [(0, 1.0, 0.75, 0), (0.006, 0.35, 0.3, 0.04), (0.05, 0.3, 0.6, 0)]
        case .knob: return [(0, 0.55, 0.65, 0)]
        case .clack: return [(0, 1.0, 0.7, 0), (0.004, 0.5, 0.15, 0.04), (0.05, 0.8, 0.5, 0), (0.07, 0.25, 0.2, 0.12)]
        case .whirr:
            var e: [(Double, Float, Float, Double)] = [(0, 0.25, 0.9, 1.0)]
            for k in 0..<16 { e.append((0.05 + Double(k) * 0.06, 0.35, 1.0, 0)) }
            e.append((1.0, 0.7, 0.5, 0))
            return e
        case .printSlide: return [(0, 0.2, 0.4, 0.4), (0.4, 0.5, 0.3, 0)]
        case .drawerOpen: return [(0, 0.25, 0.3, 0.22), (0.24, 0.9, 0.7, 0)]
        case .drawerClose: return [(0, 0.2, 0.3, 0.18), (0.2, 1.0, 0.3, 0), (0.21, 0.4, 0.1, 0.05)]
        case .sparkle:
            var e: [(Double, Float, Float, Double)] = []
            for k in 0..<8 {
                let t: Double = Double(k) * 0.05
                let i: Float = 0.3 + 0.05 * Float(k % 3)
                e.append((t, i, 1.0, 0))
            }
            return e
        case .flashPop: return [(0, 0.15, 0.9, 0.3), (0.32, 1.0, 0.6, 0), (0.33, 0.4, 0.2, 0.08)]
        case .timerTick: return [(0, 0.45, 0.8, 0)]
        case .whoosh: return [(0, 0.15, 0.2, 0.3)]
        case .chime: return [(0, 0.6, 0.9, 0), (0.14, 0.7, 1.0, 0)]
        case .paint: return [(0, 0.12, 0.6, 0.8)]
        case .lensPop: return [(0, 0.6, 0.6, 0)]
        case .flip: return [(0, 0.5, 0.7, 0), (0.02, 0.2, 0.4, 0.14), (0.17, 1.0, 0.5, 0)]
        case .albumOpen: return [(0, 0.15, 0.3, 0.06), (0.06, 0.9, 0.2, 0), (0.09, 0.2, 0.8, 0.15)]
        case .like: return [(0, 0.5, 0.6, 0), (0.09, 0.7, 0.9, 0)]
        case .share: return [(0, 0.6, 0.6, 0), (0.01, 0.2, 0.6, 0.18), (0.2, 0.5, 0.9, 0)]
        case .error: return [(0, 0.9, 0.2, 0), (0.11, 0.8, 0.15, 0)]
        case .develop: return [(0, 0.4, 0.6, 0), (0.02, 0.12, 0.8, 0.5), (0.25, 0.3, 0.9, 0)]
        case .pin: return [(0, 0.6, 0.8, 0), (0.012, 0.8, 0.3, 0)]
        }
    }
}

final class Feedback {
    static let shared = Feedback()

    var soundsOn = true
    var hapticsOn = true
    /// Mutes UI sounds while recording video so they are not in the clip.
    var muted = false

    private var engine: CHHapticEngine?
    private var players: [Feel: CHHapticPatternPlayer] = [:]
    private let audio = AVAudioEngine()
    private var nodes: [AVAudioPlayerNode] = []
    private var buffers: [Feel: AVAudioPCMBuffer] = [:]
    private var nextNode = 0
    private var lastPlay: [Feel: CFTimeInterval] = [:]
    private var prepared = false
    private var hapticsStopped = false
    /// Build 63 (owner, b62: taps in Settings and quick taps on the camera froze the app): starting the sound
    /// engine, activating the audio session and starting the haptic engine are synchronous calls that can wait
    /// for the media server for a second or more (longest while the camera session starts or stops). They now
    /// run here, never on the main thread; a tap that lands while they warm up gets the system tap feel.
    private let warmQueue = DispatchQueue(label: "lahza.feel.warm", qos: .userInitiated)
    private var audioWarming = false
    private var hapticWarming = false
    /// Observer for every sound/haptic played (the intro logs its events for the demo recording).
    var onPlay: ((Feel) -> Void)?

    /// Set up sounds first (so the audio session is settled), then the haptic engine.
    func prepare() {
        guard !prepared else { wake(); return }
        prepared = true
        // launch speed: the audio session and ~40 sound files are read off the main thread; the engine and the
        // haptic players are wired on main once they are in memory (a tap before that just has no sound yet)
        let want = pack
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            Self.configureSession()
            let loaded = Self.loadBuffers(pack: want)
            DispatchQueue.main.async {
                guard let self else { return }
                self.setupAudio(loaded)
                self.setupHaptics()
                if self.pack != want { let p = self.pack; self.pack = want; self.setPack(p) }
            }
        }
    }

    /// Back in the foreground (or after an interruption): reactivate the audio session and restart both engines.
    func wake() {
        warmAudio(activate: true)
        if hapticsStopped { warmHaptics() }
    }

    /// Main: start the sound engine (and the audio session) on the warm queue; `then` runs on main once running.
    private func warmAudio(activate: Bool = false, then: (() -> Void)? = nil) {
        guard !nodes.isEmpty, !audioWarming else { return }
        if audio.isRunning && !activate { then?(); return }
        audioWarming = true
        idleWork?.cancel(); idleWork = nil
        let a = audio
        warmQueue.async { [weak self] in
            Self.sessionLock.lock()
            try? AVAudioSession.sharedInstance().setActive(true)
            Self.sessionLock.unlock()
            if !a.isRunning { try? a.start() }
            DispatchQueue.main.async {
                guard let self else { return }
                self.audioWarming = false
                if self.audio.isRunning { self.scheduleIdlePause(); then?() }
            }
        }
    }

    /// Main: restart the haptic engine on the warm queue.
    private func warmHaptics() {
        guard let e = engine, !hapticWarming else { return }
        hapticWarming = true
        warmQueue.async { [weak self] in
            let ok = (try? e.start()) != nil
            DispatchQueue.main.async {
                guard let self else { return }
                self.hapticWarming = false
                if ok { self.hapticsStopped = false }
            }
        }
    }

    /// Background (audit M1, battery): stop the sound engine and the haptic engine; wake() / the next play restarts them.
    func sleep() {
        idleWork?.cancel(); idleWork = nil
        if audio.isRunning { audio.pause() }
        if let e = engine, !hapticsStopped { e.stop(completionHandler: nil); hapticsStopped = true }
    }

    /// Audit M1: the AVAudioEngine used to run the whole time the app was open (a live IO cycle on the audio
    /// thread even in silence). It now pauses ~2.5 s after the last UI sound and restarts on the next one
    /// (start() from paused is a few ms; the session stays active so the route is kept).
    private var idleWork: DispatchWorkItem?
    private func scheduleIdlePause() {
        idleWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.audio.isRunning, !self.audioWarming else { return }
            if self.nodes.contains(where: { $0.isPlaying && $0.engine != nil && self.isBusy($0) }) {
                self.scheduleIdlePause(); return
            }
            self.audio.pause()
        }
        idleWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: w)
    }
    /// A node still has queued audio (long sounds such as the projector loop).
    private func isBusy(_ n: AVAudioPlayerNode) -> Bool {
        guard let rt = n.lastRenderTime, let pt = n.playerTime(forNodeTime: rt) else { return false }
        return busyUntil[ObjectIdentifier(n)].map { Double(pt.sampleTime) / pt.sampleRate < $0 } ?? false
    }
    private var busyUntil: [ObjectIdentifier: Double] = [:]

    /// For the intro log and Settings → Controls → Test: what is actually working on this device.
    var status: [String: Any] {
        ["hapticsHardware": CHHapticEngine.capabilitiesForHardware().supportsHaptics, "hapticEngine": engine != nil,
         "hapticsStopped": hapticsStopped, "players": players.count, "sounds": buffers.count, "audioRunning": audio.isRunning,
         "category": AVAudioSession.sharedInstance().category.rawValue, "soundsOn": soundsOn, "hapticsOn": hapticsOn]
    }

    func play(_ f: Feel, intensity: Float = 1) {
        let now = CACurrentMediaTime()
        if let last = lastPlay[f], now - last < (f == .leverRatchet || f == .counterTick ? 0.012 : 0.018) { return }
        lastPlay[f] = now
        onPlay?(f)
        if LaunchArgs.uiTesting { FeelProbe.shared.note("\(f)") }
        if hapticsOn { haptic(f, intensity: intensity) }
        if soundsOn && !muted { sound(f, volume: 0.35 + 0.65 * intensity) }
    }

    /// Build 15: haptic only (the intro video carries its own sounds).
    func hapticOnly(_ f: Feel, intensity: Float = 1) {
        onPlay?(f)
        if hapticsOn { haptic(f, intensity: intensity) }
    }

    // MARK: haptics

    private func setupHaptics() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            let e = try CHHapticEngine()
            e.playsHapticsOnly = true
            // battery (audit M1): let the system power the Taptic engine down when idle; haptic() restarts it on the
            // next play (stoppedHandler marks it stopped)
            e.isAutoShutdownEnabled = true
            e.resetHandler = { [weak self] in
                guard let self else { return }
                self.hapticsStopped = (try? self.engine?.start()) == nil
                DispatchQueue.main.async { self.rebuildPlayers() }
            }
            // the system stops the engine (audio interruption, background, idle); restart on the next play
            e.stoppedHandler = { [weak self] _ in self?.hapticsStopped = true }
            engine = e
            // build 65: engine start + the pack's players are made off the main thread (build 63 rule)
            hapticsStopped = true
            hapticWarming = true
            let want = pack
            warmQueue.async { [weak self] in
                let ok = (try? e.start()) != nil
                let made = Self.makePlayers(e, pack: want)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.hapticWarming = false
                    self.hapticsStopped = !ok
                    self.players = made
                    self.playersPack = .some(want)
                    self.reportPack()
                    if self.pack != want { self.rebuildPlayers() }
                }
            }
        } catch {
            engine = nil
        }
    }

    /// Build 65: every camera's pack has its own haptic patterns, written by tools/make_feel_packs.py next to the
    /// sounds (Sounds/haptics.json: pack -> feel -> [t, intensity, sharpness, duration, attack, decay]), each shaped
    /// by the sound it goes with. Read once off the main thread; Feel.events is the fallback.
    private static var hapticBook: [String: [String: [[Double]]]] = [:]
    private static let bookLock = NSLock()
    private static func loadHapticBook() {
        bookLock.lock(); defer { bookLock.unlock() }
        guard hapticBook.isEmpty, let u = Bundle.main.url(forResource: "haptics", withExtension: "json"),
              let d = try? Data(contentsOf: u),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: [String: [[Double]]]] else { return }
        hapticBook = j
    }
    private static func bookEvents(_ pack: String, _ f: Feel) -> [[Double]]? {
        bookLock.lock(); defer { bookLock.unlock() }
        return hapticBook[pack]?[f.soundFile]
    }

    static func hapticEvents(_ f: Feel, pack: String?) -> [CHHapticEvent] {
        if let rows = bookEvents(pack ?? "coral", f), !rows.isEmpty {
            return rows.compactMap { r in
                guard r.count >= 4 else { return nil }
                var params = [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(r[1])),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(r[2])),
                ]
                if r[3] > 0 {
                    if r.count > 4, r[4] > 0 { params.append(CHHapticEventParameter(parameterID: .attackTime, value: Float(min(r[4], 1)))) }
                    if r.count > 5, r[5] > 0 { params.append(CHHapticEventParameter(parameterID: .decayTime, value: Float(min(r[5], 1)))) }
                    return CHHapticEvent(eventType: .hapticContinuous, parameters: params, relativeTime: r[0], duration: r[3])
                }
                return CHHapticEvent(eventType: .hapticTransient, parameters: params, relativeTime: r[0])
            }
        }
        return f.events.map { ev in
            let params = [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: ev.1),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: ev.2),
            ]
            if ev.3 > 0 {
                return CHHapticEvent(eventType: .hapticContinuous, parameters: params, relativeTime: ev.0, duration: ev.3)
            }
            return CHHapticEvent(eventType: .hapticTransient, parameters: params, relativeTime: ev.0)
        }
    }

    /// Pattern players for one pack, made on the calling (background) thread.
    private static func makePlayers(_ e: CHHapticEngine, pack: String?) -> [Feel: CHHapticPatternPlayer] {
        loadHapticBook()
        var out: [Feel: CHHapticPatternPlayer] = [:]
        for f in Feel.allCases {
            if let pattern = try? CHHapticPattern(events: hapticEvents(f, pack: pack), parameters: []),
               let p = try? e.makePlayer(with: pattern) {
                out[f] = p
            }
        }
        return out
    }

    /// Build 65: (re)make the players for the current pack off the main thread; the newest pack wins.
    private var playersPack: String??
    private func rebuildPlayers() {
        guard let e = engine else { return }
        let want = pack
        warmQueue.async { [weak self] in
            let made = Self.makePlayers(e, pack: want)
            DispatchQueue.main.async {
                guard let self, self.pack == want, self.engine === e else { return }
                self.players = made
                self.playersPack = .some(want)
                self.reportPack()
            }
        }
    }

    private func haptic(_ f: Feel, intensity: Float) {
        // build 63: a stopped haptic engine restarts off the main thread; this tap uses the system feel
        if hapticsStopped { warmHaptics() }
        guard let p = players[f], !hapticsStopped else {
            fallback(f)
            return
        }
        if intensity < 0.999 {
            try? p.sendParameters([CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: intensity, relativeTime: 0)], atTime: CHHapticTimeImmediate)
        }
        do {
            try p.start(atTime: CHHapticTimeImmediate)
        } catch {
            // engine went away under us: the simple generator now, a restart off the main thread for the next tap
            hapticsStopped = true
            fallback(f)
            warmHaptics()
        }
    }

    private func fallback(_ f: Feel) {
        switch f {
        case .shutterFire, .toggle, .lensClunk, .leverWind, .endStop, .shutterLocked, .clack, .snap, .drawerClose, .flashPop, .flip, .pin:
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        case .pop, .drawerOpen, .printSlide, .whirr, .albumOpen, .develop, .like, .share: UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        case .error: UINotificationFeedbackGenerator().notificationOccurred(.error)
        default: UISelectionFeedbackGenerator().selectionChanged()
        }
    }

    // MARK: sounds

    private static func configureSession() {
        sessionLock.lock(); defer { sessionLock.unlock() }
        let s = AVAudioSession.sharedInstance()
        try? s.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try? s.setPreferredIOBufferDuration(0.005)
        applyCategory()
    }

    // MARK: audio session (one owner)

    // Owner (2026-12-11): "switched from photo to video, the app froze, the picture stopped and the sound went".
    // The capture session used to rewrite the app's audio session by itself when the mic was added for video
    // (.playAndRecord, earpiece route, not mixable) and never put it back, while the launch path set .ambient on a
    // background thread at the same time. Now the capture session never touches it
    // (automaticallyConfiguresApplicationAudioSession = false) and every change goes through here, serialised.
    private static let sessionLock = NSLock()
    private static var wantRecording = false

    /// Video with the mic: .playAndRecord (videoRecording mode) on the loudspeaker, mixable, so the clip gets
    /// sound and the UI sounds keep playing out loud. Otherwise .ambient: UI sounds follow the silent switch
    /// (build 15, owner). Safe from any thread.
    static func setRecordingAudio(_ on: Bool) {
        flagLock.lock(); wantRecordingFlag = on; flagLock.unlock()
        sessionLock.lock()
        wantRecording = on
        applyCategory()
        sessionLock.unlock()
        DispatchQueue.main.async { Feedback.shared.wake() }
    }

    /// Back to the category the camera needs right now (after a sound print recorded or played).
    static func restoreAudioSession() {
        // build 63: the audio-session calls run off the main thread
        DispatchQueue.global(qos: .userInitiated).async {
            sessionLock.lock()
            applyCategory()
            sessionLock.unlock()
            DispatchQueue.main.async { Feedback.shared.wake() }
        }
    }

    /// Build 63: read under its own small lock (sessionLock is held across slow audio-session calls; the main
    /// thread never waits for it).
    private static let flagLock = NSLock()
    private static var wantRecordingFlag = false
    static var recordingAudio: Bool {
        flagLock.lock(); defer { flagLock.unlock() }
        return wantRecordingFlag
    }

    /// Caller holds sessionLock.
    private static func applyCategory() {
        let s = AVAudioSession.sharedInstance()
        if wantRecording {
            try? s.setCategory(.playAndRecord, mode: .videoRecording,
                               options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
            // clip sound at 48 kHz, as Apple's Camera (a preference: the route decides; free when it already is)
            try? s.setPreferredSampleRate(48_000)
        } else {
            try? s.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        }
        try? s.setActive(true)
    }

    /// Build 65: the packs ship as small AAC files (29 cameras x 42 sounds).
    static let ext = "m4a"

    /// Reads a whole sound into memory in its processing format (float, 48 kHz mono) and drops the encoder's
    /// leading silence (AAC priming), so a click still lands on the tap. Background threads only.
    static func readBuffer(_ url: URL, format want: AVAudioFormat?) -> AVAudioPCMBuffer? {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0,
              want == nil || file.processingFormat == want,
              let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buf)) != nil, buf.frameLength > 0, let ch = buf.floatChannelData else { return nil }
        let n = Int(buf.frameLength)
        var peak: Float = 0
        for i in 0..<n { peak = max(peak, abs(ch[0][i])) }
        guard peak > 0 else { return buf }
        let gate = peak * 0.001   // -60 dB of this sound's own peak
        var lead = 0
        while lead < min(n, 4800), abs(ch[0][lead]) < gate { lead += 1 }
        lead = max(0, lead - 8)
        guard lead > 0 else { return buf }
        let channels = Int(buf.format.channelCount)
        guard let out = AVAudioPCMBuffer(pcmFormat: buf.format, frameCapacity: AVAudioFrameCount(n - lead)),
              let oc = out.floatChannelData else { return buf }
        for c in 0..<channels { (oc[c]).update(from: ch[c] + lead, count: n - lead) }
        out.frameLength = AVAudioFrameCount(n - lead)
        return out
    }

    private static func loadBuffers(pack: String?) -> (AVAudioFormat?, [Feel: AVAudioPCMBuffer]) {
        var format: AVAudioFormat?
        var out: [Feel: AVAudioPCMBuffer] = [:]
        for f in Feel.allCases {
            let url = pack.flatMap { Bundle.main.url(forResource: "\($0)__\(f.soundFile)", withExtension: Self.ext) }
                ?? Bundle.main.url(forResource: f.soundFile, withExtension: Self.ext)
            guard let url, let buf = readBuffer(url, format: format) else { continue }
            // Every node is connected with the first file's format; a buffer in any other format would
            // trip AVAudioPlayerNode's format assertion (a hard crash), so leave it out.
            out[f] = buf
            format = format ?? buf.format
        }
        return (format, out)
    }

    /// UI tests: what is loaded right now (main thread).
    private func reportPack() {
        guard LaunchArgs.uiTesting else { return }
        FeelProbe.shared.packInfo = "snd=\(buffers.count) pack=\(pack ?? "-") hap=\(players.count) hpack=\((playersPack ?? nil) ?? "-")"
    }

    private func setupAudio(_ loaded: (AVAudioFormat?, [Feel: AVAudioPCMBuffer])) {
        buffers = loaded.1
        defer { reportPack() }
        let format = loaded.0
        guard let fmt = format else { return }
        for _ in 0..<12 {
            let n = AVAudioPlayerNode()
            audio.attach(n)
            audio.connect(n, to: audio.mainMixerNode, format: fmt)
            nodes.append(n)
        }
        warmAudio()
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: audio, queue: .main) { [weak self] _ in
            self?.warmAudio()
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] _ in
            self?.wake()
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            self?.wake()
        }
    }

    /// Build 15: each camera theme with a pack has its own sound set. Build 65: all 29 cameras, Sounds/<pack>__<name>.m4a.
    private(set) var pack: String? = "coral"
    private func soundURL(_ f: Feel) -> URL? {
        if let p = pack, let u = Bundle.main.url(forResource: "\(p)__\(f.soundFile)", withExtension: Self.ext) { return u }
        return Bundle.main.url(forResource: f.soundFile, withExtension: Self.ext)
    }

    /// Switch the sound pack (nil = Lahza's default sounds). Buffers are reloaded in the engine's format.
    func setPack(_ p: String?) {
        guard p != pack else { return }
        pack = p
        // build 65: the camera's own haptics follow its sounds
        if engine != nil, playersPack != nil { rebuildPlayers() }
        guard prepared, let fmt = nodes.first?.outputFormat(forBus: 0) else { return }
        // heat (owner 2026-12-11): ~40 sound files were read on the main thread on every camera change; now
        // they load in the background and swap in when ready (the newest pick wins)
        let urls = Dictionary(uniqueKeysWithValues: Feel.allCases.map { ($0, soundURL($0)) })
        let old = buffers
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var out: [Feel: AVAudioPCMBuffer] = [:]
            for f in Feel.allCases {
                guard let url = urls[f] ?? nil, let buf = Self.readBuffer(url, format: fmt) else { if let o = old[f] { out[f] = o }; continue }
                out[f] = buf
            }
            DispatchQueue.main.async {
                guard let self, self.pack == p else { return }
                self.buffers = out
                self.reportPack()
            }
        }
    }

    private func sound(_ f: Feel, volume: Float) {
        guard let buf = buffers[f], !nodes.isEmpty else { return }
        if !audio.isRunning {
            // build 63: the engine (paused after 2.5 s of quiet) restarts off the main thread; the sound follows
            // as soon as it runs (a few ms normally), and is dropped if it would come late
            let asked = CACurrentMediaTime()
            warmAudio { [weak self] in
                guard CACurrentMediaTime() - asked < 0.25 else { return }
                self?.sound(f, volume: volume)
            }
            return
        }
        let n = nodes[nextNode % nodes.count]
        nextNode &+= 1
        // A node detached by an engine reset / audio-route change has no engine; play() on it raises.
        guard n.engine != nil, audio.isRunning else { return }
        n.stop()
        n.volume = volume
        n.scheduleBuffer(buf, at: nil, options: [], completionHandler: nil)
        n.play()
        // player time restarts at 0 on play(): the node is busy until it has rendered the whole buffer
        busyUntil[ObjectIdentifier(n)] = Double(buf.frameLength) / buf.format.sampleRate
        scheduleIdlePause()
    }
}


/// UI tests only: counts every sound/haptic played, so a test can check that a control has its feel hook.
final class FeelProbe: ObservableObject {
    static let shared = FeelProbe()
    @Published private(set) var count = 0
    @Published private(set) var last = ""
    @Published private(set) var photoAdds = 0
    /// Build 65: "snd=<sounds loaded> pack=<pack> hap=<haptic players>" for the sound-pack test.
    @Published var packInfo = ""
    func notePhotoAdd() {
        if Thread.isMainThread { photoAdds += 1 } else { DispatchQueue.main.async { self.photoAdds += 1 } }
    }
    func note(_ name: String) {
        let apply = { self.count += 1; self.last = name }
        if Thread.isMainThread { apply() } else { DispatchQueue.main.async(execute: apply) }
    }
}
