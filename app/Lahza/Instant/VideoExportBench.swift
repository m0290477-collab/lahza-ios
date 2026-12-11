import AVFoundation
import CoreImage
import Darwin
import SwiftUI
import UIKit

// Build 54 (QA only, `-scene export-bench`): full-size video export runs with peak memory, on clips the size a phone
// records (1080p and 4K, 30 / 60 fps, stored on their side like a turned clip). Never part of the app's own flow.
// Arguments: `-bench owner,matrix,4k,legacy` picks the runs; results go to Documents/vexp_bench.txt and the
// `qa.bench` probe ("running …" / "done …").

enum MemProbe {
    /// The app's memory footprint in MB (what the system judges it by).
    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }
}

final class ExportBenchState: ObservableObject {
    static let shared = ExportBenchState()
    @Published var status = "idle"
}

struct ExportBenchProbeView: View {
    @ObservedObject var state = ExportBenchState.shared
    var body: some View {
        Color.clear.frame(width: 1, height: 1)
            .accessibilityElement()
            .accessibilityIdentifier("qa.bench")
            .accessibilityLabel("bench")
            .accessibilityValue(state.status)
            .allowsHitTesting(false)
    }
}

enum ExportBench {
    struct Case {
        let name: String
        let clip: URL
        let recipe: EditRecipe
        let withFrame: Bool
        let legacy: Bool
    }

    private static var lines: [String] = []
    private static let outURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("vexp_bench.txt")

    private static func log(_ s: String) {
        print("VEXP_ \(s)")
        lines.append(s)
        try? lines.joined(separator: "\n").appending("\n").write(to: outURL, atomically: true, encoding: .utf8)
    }

    private static func status(_ s: String) { DispatchQueue.main.async { ExportBenchState.shared.status = s } }

    /// The owner's crash recipe (build 53): Mono, Slow-mo, Snow, Developing, a framed template with stickers, Video only.
    static func ownerRecipe() -> EditRecipe {
        var r = EditRecipe()
        r.frame = PrintFrame.classic
        r.filter = "mono"
        r.speed = VideoSpeed.slow.rawValue
        r.motion = MotionKind.snow.rawValue
        r.develop = true
        r.stickers = [PlacedSticker(kind: .emoji("🔥"), pos: CGPoint(x: 0.2, y: 0.9)),
                      PlacedSticker(kind: .emoji("⚡️"), pos: CGPoint(x: 0.8, y: 0.9)),
                      PlacedSticker(kind: .emoji("❄️"), pos: CGPoint(x: 0.5, y: 0.4))]
        return r
    }

    static func start() {
        let args = (LaunchArgs.value("-bench") ?? "owner").split(separator: ",").map(String.init)
        try? FileManager.default.removeItem(at: outURL)
        status("running making clips")
        DispatchQueue.global(qos: .userInitiated).async {
            var cases: [Case] = []
            let compare = args.contains("legacy")
            log("start mem \(Int(MemProbe.footprintMB())) MB args \(args.joined(separator: ","))")
            if args.contains("owner") {
                let t = Date()
                guard let c1080 = makeClip(w: 1920, h: 1080, fps: 60, seconds: 10, audio: true) else { log("clip 1080p60 FAILED"); finishAll(); return }
                log(String(format: "clip 1080x1920 60fps 10s made in %.1fs", Date().timeIntervalSince(t)))
                for legacy in compare ? [true, false] : [false] {
                    cases.append(Case(name: "owner_slow_snow_dev_mono_videoonly_1080p60_10s", clip: c1080, recipe: ownerRecipe(), withFrame: false, legacy: legacy))
                }
                cases.append(Case(name: "owner_withframe_1080p60_10s", clip: c1080, recipe: ownerRecipe(), withFrame: true, legacy: false))
                var n = ownerRecipe(); n.speed = nil
                cases.append(Case(name: "owner_normal_sound_1080p60_10s", clip: c1080, recipe: n, withFrame: false, legacy: false))
            }
            if args.contains("4k") {
                let t = Date()
                if let c4k = makeClip(w: 3840, h: 2160, fps: 30, seconds: 6, audio: true) {
                    log(String(format: "clip 2160x3840 30fps 6s made in %.1fs", Date().timeIntervalSince(t)))
                    cases.append(Case(name: "owner_4k30_6s", clip: c4k, recipe: ownerRecipe(), withFrame: false, legacy: false))
                } else { log("clip 4k FAILED") }
            }
            if args.contains("matrix") {
                guard let short = makeClip(w: 1920, h: 1080, fps: 30, seconds: 2.5, audio: true) else { log("clip short FAILED"); finishAll(); return }
                let motions: [MotionKind?] = [nil] + MotionKind.allCases.map { $0 }
                for sp in VideoSpeed.allCases {
                    for mo in motions {
                        for mm in [false, true] {
                            var r = EditRecipe()
                            r.frame = PrintFrame.classic
                            r.speed = sp == .normal ? nil : sp.rawValue
                            r.motion = mo?.rawValue
                            r.develop = true
                            if mm { r.filter = "8mm"; r.projector = true }
                            cases.append(Case(name: "m_\(sp.rawValue)_\(mo?.rawValue ?? "none")_\(mm ? "8mm" : "plain")", clip: short, recipe: r, withFrame: false, legacy: false))
                        }
                    }
                }
                var r = EditRecipe(); r.frame = PrintFrame.classic; r.speed = "boomerang"; r.motion = "fireworks"; r.filter = "8mm"; r.projector = true
                cases.append(Case(name: "m_boomerang_fireworks_8mm_withframe", clip: short, recipe: r, withFrame: true, legacy: false))
            }
            var pass = 0, fail = 0
            var peakAll = 0.0
            for (i, c) in cases.enumerated() {
                status("running \(i + 1)/\(cases.count) \(c.name)")
                let res = runCase(c)
                if res.ok { pass += 1 } else { fail += 1 }
                if !c.legacy { peakAll = max(peakAll, res.peak) }
            }
            log("SUMMARY pass \(pass) fail \(fail) peak_new_max \(Int(peakAll)) MB")
            finishAll(summary: "pass \(pass) fail \(fail) peak \(Int(peakAll))")
        }
    }

    private static func finishAll(summary: String = "error") { status("done \(summary)") }

    struct Result { let ok: Bool; let peak: Double }

    private static func runCase(_ c: Case) -> Result {
        // settle, then the baseline
        Thread.sleep(forTimeInterval: 1.0)
        let base = MemProbe.footprintMB()
        var peak = base
        let lock = NSLock()
        let sampler = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "bench.mem"))
        sampler.schedule(deadline: .now(), repeating: .milliseconds(20))
        sampler.setEventHandler {
            let m = MemProbe.footprintMB()
            lock.lock(); if m > peak { peak = m }; lock.unlock()
        }
        sampler.resume()
        let asset = AVURLAsset(url: c.clip)
        let sem0 = DispatchSemaphore(value: 0)
        var geom: VideoGeom?
        Task {
            if let tr = try? await asset.loadTracks(withMediaType: .video).first, let nt = try? await tr.load(.naturalSize, .preferredTransform) {
                geom = VideoGeom(natural: nt.0, transform: nt.1)
            }
            sem0.signal()
        }
        sem0.wait()
        guard let g = geom else { sampler.cancel(); log("\(c.name) FAIL no geometry"); return Result(ok: false, peak: 0) }
        let job = VideoEditExporter.Job(source: c.clip, recipe: c.recipe, withFrame: c.withFrame)
        let layers = DispatchQueue.main.sync { MainActor.assumeIsolated { VideoEditExporter.layers(job, video: g.size) } }
        let ex = VideoEditExporter()
        VideoEditExporter.useLegacy = c.legacy
        let t = Date()
        let sem = DispatchSemaphore(value: 0)
        var out: URL?
        ex.run(job, layers: layers, geom: g, progress: { _ in }) { u in out = u; sem.signal() }
        // `done` arrives on main: wait off main
        let waited = sem.wait(timeout: .now() + 1200)
        let secs = Date().timeIntervalSince(t)
        VideoEditExporter.useLegacy = false
        sampler.cancel()
        lock.lock(); let pk = peak; lock.unlock()
        var detail = ""
        var ok = waited == .success && out != nil
        if let u = out {
            let a = AVURLAsset(url: u)
            let s2 = DispatchSemaphore(value: 0)
            Task {
                let d = (try? await a.load(.duration))?.seconds ?? 0
                let vt = try? await a.loadTracks(withMediaType: .video).first
                let n = (try? await vt?.load(.naturalSize)) ?? .zero
                let fr = (try? await vt?.load(.nominalFrameRate)) ?? 0
                let au = ((try? await a.loadTracks(withMediaType: .audio)) ?? []).count
                detail = String(format: "out %dx%d %.2fs %.0ffps audio %d", Int(n.width), Int(n.height), d, fr, au)
                if d < 0.3 || n.width < 2 { ok = false }
                s2.signal()
            }
            s2.wait()
            try? FileManager.default.removeItem(at: u)
        } else {
            detail = "no file (\(ex.failure?.rawValue ?? (waited == .success ? "nil" : "timeout")))"
        }
        log(String(format: "%@ %@ %@ %.1fs base %ld MB peak %ld MB (+%ld) %@", c.name as NSString, (c.legacy ? "LEGACY" : "NEW") as NSString, (ok ? "OK" : "FAIL") as NSString,
                   secs, Int(base), Int(pk), Int(pk - base), detail as NSString))
        return Result(ok: ok, peak: pk)
    }

    /// A clip stored on its side (landscape pixels, 90° transform) like a phone's turned clip, HEVC (H.264 when the
    /// simulator has no HEVC encoder), with moving content and a tone so normal speed carries sound.
    static func makeClip(w: Int, h: Int, fps: Int32, seconds: Double, audio: Bool) -> URL? {
        for codec in [AVVideoCodecType.hevc, .h264] {
            if let u = writeClip(w: w, h: h, fps: fps, seconds: seconds, audio: audio, codec: codec) { return u }
        }
        return nil
    }

    private static func writeClip(w: Int, h: Int, fps: Int32, seconds: Double, audio: Bool, codec: AVVideoCodecType) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bench-\(w)x\(h)-\(fps)-\(UUID().uuidString.prefix(6)).mov")
        guard let wr = try? AVAssetWriter(outputURL: url, fileType: .mov) else { return nil }
        let vin = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: codec, AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: w * h * 4],
        ])
        vin.expectsMediaDataInRealTime = false
        vin.transform = CGAffineTransform(rotationAngle: .pi / 2)
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vin, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
        ])
        guard wr.canAdd(vin) else { return nil }
        wr.add(vin)
        var ain: AVAssetWriterInput?
        if audio {
            let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 1, AVSampleRateKey: 44_100, AVEncoderBitRateKey: 96_000,
            ])
            a.expectsMediaDataInRealTime = false
            if wr.canAdd(a) { wr.add(a); ain = a }
        }
        guard wr.startWriting() else { return nil }
        // like the camera's recorder, the clip's times start at a host-clock time, not at zero
        let t0 = CMTime(value: 1_234_567, timescale: 1000)
        wr.startSession(atSourceTime: t0)
        let frames = Int(seconds * Double(fps))
        let ctx = SharedCI.context
        let cs = CGColorSpace(name: CGColorSpace.sRGB)
        let W = CGFloat(w), H = CGFloat(h)
        // a dark scene (like the owner's clip) with a bright moving ball and a slow gradient
        let bg = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: 0), "inputPoint1": CIVector(x: W, y: H),
            "inputColor0": CIColor(red: 0.02, green: 0.02, blue: 0.03), "inputColor1": CIColor(red: 0.18, green: 0.12, blue: 0.1),
        ])?.outputImage?.cropped(to: CGRect(x: 0, y: 0, width: W, height: H)) ?? CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: W, height: H))
        var ok = true
        // a quiet 440 Hz tone the length of the clip, written alongside the frames (the writer interleaves)
        let nAudio = Int(seconds * 44_100)
        var f = 0
        func audioUpTo(_ end: Int) {
            guard let ain else { return }
            while ok, f < min(end, nAudio) {
                var spins = 0
                while !ain.isReadyForMoreMediaData { usleep(1000); spins += 1; if spins > 20_000 { ok = false; return } }
                let k = min(4096, min(end, nAudio) - f)
                var chunk = [Int16](repeating: 0, count: k)
                for j in 0..<k { chunk[j] = Int16(sin(Double(f + j) / 44_100 * 2 * .pi * 440) * 3000) }
                if let sb = ProjectorSound.buffer(chunk, rate: 44_100, at: CMTimeAdd(t0, CMTime(value: CMTimeValue(f), timescale: 44_100))) {
                    if !ain.append(sb) { ok = false }
                }
                f += k
            }
        }
        for i in 0..<frames {
            audioUpTo(Int(Double(i + 1) / Double(fps) * 44_100))
            var spins = 0
            while ok, !vin.isReadyForMoreMediaData { usleep(1000); spins += 1; if spins > 20_000 { ok = false } }
            guard ok, wr.status == .writing else { ok = false; break }
            autoreleasepool {
                let x = W * (0.1 + 0.8 * CGFloat(i) / CGFloat(max(1, frames - 1)))
                let y = H * (0.5 + 0.3 * sin(CGFloat(i) * 0.05))
                var img = bg
                if let dot = CIFilter(name: "CIRadialGradient", parameters: [
                    "inputCenter": CIVector(x: x, y: y), "inputRadius0": H * 0.05, "inputRadius1": H * 0.08,
                    "inputColor0": CIColor(red: 1, green: 0.95, blue: 0.85), "inputColor1": CIColor(red: 1, green: 1, blue: 1, alpha: 0),
                ])?.outputImage?.cropped(to: bg.extent) { img = dot.composited(over: img) }
                var pb: CVPixelBuffer?
                if let pool = ad.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) }
                guard let pb else { ok = false; return }
                ctx.render(img, to: pb, bounds: CGRect(x: 0, y: 0, width: W, height: H), colorSpace: cs)
                if !ad.append(pb, withPresentationTime: CMTimeAdd(t0, CMTime(value: CMTimeValue(i), timescale: fps))) { ok = false }
            }
            if !ok { break }
        }
        audioUpTo(nAudio)
        if wr.status == .writing { vin.markAsFinished(); ain?.markAsFinished() }
        guard ok else { wr.cancelWriting(); return nil }
        let sem = DispatchSemaphore(value: 0)
        wr.finishWriting { sem.signal() }
        sem.wait()
        return wr.status == .completed ? url : nil
    }
}
