import AVFoundation
import CoreHaptics
import QuartzCore
import UIKit

/// Every control has its own haptic pattern and its own synthesized mechanical sound.
enum Feel: String, CaseIterable {
    case dialTick, ringTick, turret, lever, shutterDown, shutterFire, recStart, recStop, slide, theme, endStop

    var soundFile: String {
        switch self {
        case .dialTick: return "dial_tick"
        case .ringTick: return "ring_tick"
        case .turret: return "turret_clunk"
        case .lever: return "lever_snap"
        case .shutterDown: return "shutter_down"
        case .shutterFire: return "shutter_fire"
        case .recStart: return "rec_start"
        case .recStop: return "rec_stop"
        case .slide: return "switch_slide"
        case .theme: return "theme_swap"
        case .endStop: return "end_stop"
        }
    }

    /// (time, intensity, sharpness, continuous duration or 0 for a transient)
    var events: [(Double, Float, Float, Double)] {
        switch self {
        case .dialTick: return [(0, 0.8, 0.9, 0)]
        case .ringTick: return [(0, 0.55, 0.55, 0)]
        case .turret: return [(0, 0.55, 0.45, 0), (0.034, 1.0, 0.7, 0), (0.036, 0.35, 0.1, 0.05)]
        case .lever: return [(0, 1.0, 0.95, 0), (0.004, 0.35, 0.25, 0.07)]
        case .shutterDown: return [(0, 0.45, 0.3, 0)]
        case .shutterFire: return [(0, 1.0, 0.85, 0), (0.008, 0.45, 0.1, 0.035), (0.048, 0.75, 0.55, 0)]
        case .recStart: return [(0, 0.9, 0.6, 0), (0.02, 0.3, 0.2, 0.08)]
        case .recStop: return [(0, 0.3, 0.2, 0.06), (0.05, 0.9, 0.6, 0)]
        case .slide: return [(0, 0.2, 0.15, 0.07), (0.07, 0.8, 0.8, 0)]
        case .theme: return [(0, 0.2, 0.1, 0.12), (0.12, 1.0, 0.5, 0), (0.13, 0.4, 0.1, 0.06)]
        case .endStop: return [(0, 1.0, 0.05, 0), (0.01, 0.5, 0.0, 0.03)]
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

    func prepare() {
        guard !prepared else { return }
        prepared = true
        setupHaptics()
        setupAudio()
    }

    func play(_ f: Feel, intensity: Float = 1) {
        let now = CACurrentMediaTime()
        if let last = lastPlay[f], now - last < 0.018 { return }
        lastPlay[f] = now
        if hapticsOn { haptic(f, intensity: intensity) }
        if soundsOn && !muted { sound(f, volume: 0.35 + 0.65 * intensity) }
    }

    // MARK: haptics

    private func setupHaptics() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            let e = try CHHapticEngine()
            e.playsHapticsOnly = true
            e.isAutoShutdownEnabled = false
            e.resetHandler = { [weak self] in
                try? self?.engine?.start()
                self?.buildPlayers()
            }
            e.stoppedHandler = { _ in }
            try e.start()
            engine = e
            buildPlayers()
        } catch {
            engine = nil
        }
    }

    private func buildPlayers() {
        guard let e = engine else { return }
        var out: [Feel: CHHapticPatternPlayer] = [:]
        for f in Feel.allCases {
            let events: [CHHapticEvent] = f.events.map { ev in
                let params = [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: ev.1),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: ev.2),
                ]
                if ev.3 > 0 {
                    return CHHapticEvent(eventType: .hapticContinuous, parameters: params, relativeTime: ev.0, duration: ev.3)
                }
                return CHHapticEvent(eventType: .hapticTransient, parameters: params, relativeTime: ev.0)
            }
            if let pattern = try? CHHapticPattern(events: events, parameters: []),
               let p = try? e.makePlayer(with: pattern) {
                out[f] = p
            }
        }
        players = out
    }

    private func haptic(_ f: Feel, intensity: Float) {
        guard let p = players[f] else {
            if engine == nil { fallback(f) }
            return
        }
        if intensity < 0.999 {
            try? p.sendParameters([CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: intensity, relativeTime: 0)], atTime: CHHapticTimeImmediate)
        }
        try? p.start(atTime: CHHapticTimeImmediate)
    }

    private func fallback(_ f: Feel) {
        switch f {
        case .shutterFire, .lever, .turret, .endStop: UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        default: UISelectionFeedbackGenerator().selectionChanged()
        }
    }

    // MARK: sounds

    private func setupAudio() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.ambient, options: [.mixWithOthers])
        try? s.setPreferredIOBufferDuration(0.005)
        try? s.setActive(true)
        var format: AVAudioFormat?
        for f in Feel.allCases {
            guard let url = Bundle.main.url(forResource: f.soundFile, withExtension: "wav"),
                  let file = try? AVAudioFile(forReading: url),
                  let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else { continue }
            // Every node is connected with the first file's format; a buffer in any other format would
            // trip AVAudioPlayerNode's format assertion (a hard crash), so leave it out.
            if (try? file.read(into: buf)) != nil, format == nil || file.processingFormat == format {
                buffers[f] = buf
                format = format ?? file.processingFormat
            }
        }
        guard let fmt = format else { return }
        for _ in 0..<6 {
            let n = AVAudioPlayerNode()
            audio.attach(n)
            audio.connect(n, to: audio.mainMixerNode, format: fmt)
            nodes.append(n)
        }
        try? audio.start()
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: audio, queue: .main) { [weak self] _ in
            try? self?.audio.start()
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] _ in
            try? self?.audio.start()
        }
    }

    private func sound(_ f: Feel, volume: Float) {
        guard let buf = buffers[f], !nodes.isEmpty else { return }
        if !audio.isRunning { try? audio.start() }
        guard audio.isRunning else { return }
        let n = nodes[nextNode % nodes.count]
        nextNode &+= 1
        // A node detached by an engine reset / audio-route change has no engine; play() on it raises.
        guard n.engine != nil, audio.isRunning else { return }
        n.stop()
        n.volume = volume
        n.scheduleBuffer(buf, at: nil, options: [], completionHandler: nil)
        n.play()
    }
}
