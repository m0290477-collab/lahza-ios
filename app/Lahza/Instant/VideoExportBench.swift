import AVFoundation
import CoreImage
import Darwin
import VideoToolbox
import SwiftUI
import UIKit

// Build 54 (QA only, `-scene export-bench`): full-size video export runs with peak memory, on clips the size a phone
// records (1080p and 4K, 30 / 60 fps, stored on their side like a turned clip). Never part of the app's own flow.
// Arguments: `-bench owner,matrix,4k` picks the runs (build 54 also ran the old loop for before / after); results go to Documents/vexp_bench_<set>.txt and the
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
    /// One log per bench set (vexp_bench_owner-4k-hdr-matrix-rec.txt, vexp_bench_long.txt) so a later set never wipes an earlier one.
    private static let outURL: URL = {
        let set = (LaunchArgs.value("-bench") ?? "owner").replacingOccurrences(of: ",", with: "-")
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("vexp_bench_\(set).txt")
    }()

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
            log("start mem \(Int(MemProbe.footprintMB())) MB args \(args.joined(separator: ","))")
            func clip(_ label: String, w: Int, h: Int, fps: Double, seconds: Double, hdr: Bool = false) -> URL? {
                let t = Date()
                let u = makeClip(w: w, h: h, fps: fps, seconds: seconds, audio: true, hdr: hdr)
                log(String(format: "clip %@ %@ in %.1fs", label as NSString, (u == nil ? "FAILED" : "made") as NSString, Date().timeIntervalSince(t)))
                return u
            }
            if args.contains("owner"), let c = clip("1080x1920 60fps 10s", w: 1920, h: 1080, fps: 60, seconds: 10) {
                for legacy in [true, false] {
                    cases.append(Case(name: "owner_slow_snow_dev_mono_videoonly_1080p60_10s", clip: c, recipe: ownerRecipe(), withFrame: false, legacy: legacy))
                }
                cases.append(Case(name: "owner_withframe_1080p60_10s", clip: c, recipe: ownerRecipe(), withFrame: true, legacy: false))
            }
            if args.contains("4k"), let c = clip("2160x3840 30fps 6s", w: 3840, h: 2160, fps: 30, seconds: 6) {
                cases.append(Case(name: "owner_4k30_6s", clip: c, recipe: ownerRecipe(), withFrame: false, legacy: false))
                var n = EditRecipe(); n.frame = PrintFrame.classic
                cases.append(Case(name: "natural_normal_4k30_6s_withframe", clip: c, recipe: n, withFrame: true, legacy: false))
            }
            if args.contains("hdr") {
                if let c = clip("HLG 10-bit 1920x1080 30fps 3s", w: 1920, h: 1080, fps: 30, seconds: 3, hdr: true) {
                    cases.append(Case(name: "hdr_hlg_owner_3s", clip: c, recipe: ownerRecipe(), withFrame: false, legacy: false))
                }
            }
            if args.contains("matrix"), let short = clip("1080x1920 30fps 1.2s", w: 1920, h: 1080, fps: 30, seconds: 1.2) {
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
            if args.contains("long") {
                // the same number of frames (900): 30 s at 30 fps against 30 min at 0.5 fps (length is what grows)
                let s30 = clip("1080x1920 30fps 30s", w: 1920, h: 1080, fps: 30, seconds: 30)
                let m30 = clip("1080x1920 0.5fps 30min", w: 1920, h: 1080, fps: 0.5, seconds: 1800)
                var fx = EditRecipe(); fx.frame = PrintFrame.classic; fx.motion = "fireworks"; fx.filter = "8mm"; fx.projector = true; fx.develop = true
                var plain = EditRecipe(); plain.frame = PrintFrame.classic
                for (label, c) in [("30s", s30), ("30min", m30)] {
                    guard let c else { continue }
                    cases.append(Case(name: "long_\(label)_owner_slow_snow_dev_mono", clip: c, recipe: ownerRecipe(), withFrame: false, legacy: false))
                    cases.append(Case(name: "long_\(label)_normal_fireworks_8mm_projector_withframe", clip: c, recipe: fx, withFrame: true, legacy: false))
                    cases.append(Case(name: "long_\(label)_natural_sound_copied", clip: c, recipe: plain, withFrame: false, legacy: false))
                }
            }
            var pass = 0, fail = 0
            var peakAll = 0.0
            if args.contains("rec") {
                status("running recorder")
                let ok = recordBench(seconds: Double(LaunchArgs.value("-rec-seconds") ?? "") ?? 90)
                if ok { pass += 1 } else { fail += 1 }
            }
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

    /// The camera's recorder fed in real time with full-size sensor-shaped frames (1920 x 1080, turned like a
    /// portrait clip): memory early vs at the end, and the file must come out square.
    /// A clip made by the camera's own recorder (synthetic frames, fed in real time); nil on failure.
    static func recordedClip(seconds: Double, done: @escaping (URL?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var url: URL?
            _ = recordRun(seconds: seconds, keep: { url = $0 })
            DispatchQueue.main.async { done(url) }
        }
    }

    static func recordBench(seconds: Double) -> Bool { recordRun(seconds: seconds, keep: nil) }

    private static func recordRun(seconds: Double, keep: ((URL) -> Void)?) -> Bool {
        let rec = Recorder(context: SharedCI.context, transform: CGAffineTransform(rotationAngle: .pi / 2), audioSettings: nil)
        let W: CGFloat = 1920, H: CGFloat = 1080
        let base = CIImage(color: CIColor(red: 0.1, green: 0.12, blue: 0.2)).cropped(to: CGRect(x: 0, y: 0, width: W, height: H))
        let q = DispatchQueue(label: "bench.rec")
        let start = Date()
        var early = 0.0, peak = 0.0
        var n = 0
        while Date().timeIntervalSince(start) < seconds {
            let t = Date().timeIntervalSince(start)
            autoreleasepool {
                let dot = CIImage(color: CIColor(red: 1, green: 0.9, blue: 0.7)).cropped(to: CGRect(x: W * CGFloat(t / seconds) * 0.9, y: H * 0.4, width: 120, height: 120))
                let img = dot.composited(over: base)
                q.sync { rec.appendVideo(img, time: CMTime(seconds: 1000 + t, preferredTimescale: 600)) }
            }
            n += 1
            let m = MemProbe.footprintMB()
            peak = max(peak, m)
            if t < 10 { early = max(early, m) }
            Thread.sleep(forTimeInterval: 1.0 / 30)
        }
        let sem = DispatchSemaphore(value: 0)
        var out: URL?
        q.sync { rec.finish { u in out = u; sem.signal() } }
        sem.wait()
        var detail = "no file"
        if let u = out {
            let s2 = DispatchSemaphore(value: 0)
            Task {
                let a = AVURLAsset(url: u)
                let vt = try? await a.loadTracks(withMediaType: .video).first
                let sz = (try? await vt?.load(.naturalSize)) ?? .zero
                let d = (try? await a.load(.duration))?.seconds ?? 0
                let mb = Double((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) / 1_048_576
                detail = String(format: "file %dx%d %.1fs %.1f MB", Int(sz.width), Int(sz.height), d, mb)
                s2.signal()
            }
            s2.wait()
            if let keep { keep(u) } else { try? FileManager.default.removeItem(at: u) }
        }
        let square = detail.contains("1080x1080")
        log(String(format: "recorder_%.0fs %@ frames %d first10s_peak %ld MB end_peak %ld MB (+%ld over the run) %@", seconds,
                   (square ? "OK" : "FAIL") as NSString, n, Int(early), Int(peak), Int(peak - early), detail as NSString))
        return square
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
        let t = Date()
        let sem = DispatchSemaphore(value: 0)
        var out: URL?
        ex.run(job, layers: layers, geom: g, progress: { _ in }) { u in out = u; sem.signal() }
        // `done` arrives on main: wait off main
        let waited = sem.wait(timeout: .now() + 1200)
        let secs = Date().timeIntervalSince(t)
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
                let fd = (try? await vt?.load(.formatDescriptions))?.first
                let sub = fd.map { CMFormatDescriptionGetMediaSubType($0) } ?? 0
                let codec = String(bytes: [24, 16, 8, 0].map { UInt8((sub >> $0) & 0xFF) }, encoding: .ascii) ?? "?"
                let tf = fd.flatMap { CMFormatDescriptionGetExtension($0, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String } ?? "-"
                let mbps = Double((try? await vt?.load(.estimatedDataRate)) ?? 0) / 1_000_000
                detail = String(format: "out %dx%d %.2fs %.0ffps %@ %.1fMbps tf %@ audio %d", Int(n.width), Int(n.height), d, fr,
                                codec as NSString, mbps, tf as NSString, au)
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
    /// simulator has no HEVC encoder), with moving content and a tone so normal speed carries sound. A dozen frames
    /// are drawn once and repeated, so even a 30-minute clip is quick to make. `hdr`: 10-bit HLG.
    static func makeClip(w: Int, h: Int, fps: Double, seconds: Double, audio: Bool, hdr: Bool = false) -> URL? {
        for codec in hdr ? [AVVideoCodecType.hevc] : [AVVideoCodecType.hevc, .h264] {
            if let u = writeClip(w: w, h: h, fps: fps, seconds: seconds, audio: audio, codec: codec, hdr: hdr) { return u }
        }
        return nil
    }

    private static func writeClip(w: Int, h: Int, fps: Double, seconds: Double, audio: Bool, codec: AVVideoCodecType, hdr: Bool) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bench-\(w)x\(h)-\(UUID().uuidString.prefix(6)).mov")
        guard let wr = try? AVAssetWriter(outputURL: url, fileType: .mov) else { log("clip: no writer"); return nil }
        var compression: [String: Any] = [AVVideoAverageBitRateKey: max(2_000_000, Int(Double(w * h) * min(30, fps) * 0.1))]
        var settings: [String: Any] = [AVVideoCodecKey: codec, AVVideoWidthKey: w, AVVideoHeightKey: h]
        if hdr {
            compression[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main10_AutoLevel as String
            settings[AVVideoColorPropertiesKey] = [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                                                   AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_2100_HLG,
                                                   AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020]
        }
        settings[AVVideoCompressionPropertiesKey] = compression
        guard wr.canApply(outputSettings: settings, forMediaType: .video) else { log("clip: \(codec.rawValue) settings refused"); return nil }
        let vin = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        vin.expectsMediaDataInRealTime = false
        vin.transform = CGAffineTransform(rotationAngle: .pi / 2)
        let pix = hdr ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_32BGRA
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vin, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: pix, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
        ])
        guard wr.canAdd(vin) else { log("clip: cannot add video"); return nil }
        wr.add(vin)
        var ain: AVAssetWriterInput?
        if audio {
            let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 1, AVSampleRateKey: 44_100, AVEncoderBitRateKey: 96_000,
            ])
            a.expectsMediaDataInRealTime = false
            if wr.canAdd(a) { wr.add(a); ain = a }
        }
        guard wr.startWriting() else { log("clip: startWriting \(wr.error.map { "\($0)" } ?? "?")"); return nil }
        // like the camera's recorder, the clip's times start at a host-clock time, not at zero
        let t0 = CMTime(value: 1_234_567, timescale: 1000)
        wr.startSession(atSourceTime: t0)
        let ctx = SharedCI.context
        let cs = CGColorSpace(name: hdr ? CGColorSpace.itur_2100_HLG : CGColorSpace.sRGB)
        let W = CGFloat(w), H = CGFloat(h)
        // a dark scene (like the owner's clip) with a bright ball in 12 places, drawn once
        let bg = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: 0), "inputPoint1": CIVector(x: W, y: H),
            "inputColor0": CIColor(red: 0.02, green: 0.02, blue: 0.03), "inputColor1": CIColor(red: 0.18, green: 0.12, blue: 0.1),
        ])?.outputImage?.cropped(to: CGRect(x: 0, y: 0, width: W, height: H)) ?? CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: W, height: H))
        var frames: [CVPixelBuffer] = []
        for k in 0..<12 {
            var pb: CVPixelBuffer?
            CVPixelBufferCreate(nil, w, h, pix, [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary, &pb)
            guard let pb else { log("clip: no pixel buffer"); return nil }
            if hdr {
                CVBufferSetAttachment(pb, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_2020, .shouldPropagate)
                CVBufferSetAttachment(pb, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_2100_HLG, .shouldPropagate)
                CVBufferSetAttachment(pb, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_2020, .shouldPropagate)
            }
            autoreleasepool {
                let x = W * (0.1 + 0.8 * CGFloat(k) / 11), y = H * (0.5 + 0.3 * sin(CGFloat(k)))
                var img = bg
                if let dot = CIFilter(name: "CIRadialGradient", parameters: [
                    "inputCenter": CIVector(x: x, y: y), "inputRadius0": H * 0.05, "inputRadius1": H * 0.08,
                    "inputColor0": CIColor(red: 1, green: 0.95, blue: 0.85), "inputColor1": CIColor(red: 1, green: 1, blue: 1, alpha: 0),
                ])?.outputImage?.cropped(to: bg.extent) { img = dot.composited(over: img) }
                ctx.render(img, to: pb, bounds: CGRect(x: 0, y: 0, width: W, height: H), colorSpace: cs)
            }
            frames.append(pb)
        }
        let nFrames = max(1, Int(seconds * fps))
        let nAudio = ain == nil ? 0 : Int(seconds * 44_100)
        var vi = 0, f = 0
        var vDone = false, aDone = ain == nil
        var idle = 0
        // feed whichever input is ready, the one further behind first (the writer interleaves the two)
        while !(vDone && aDone) {
            guard wr.status == .writing else { log("clip: writer \(wr.status.rawValue) \(wr.error.map { "\($0)" } ?? "")"); return nil }
            let vt = Double(vi) / fps, at = Double(f) / 44_100
            var did = false
            let audioReady = !aDone && (ain?.isReadyForMoreMediaData ?? false)
            if !vDone, vin.isReadyForMoreMediaData, (aDone || vt <= at || !audioReady) {
                let pts = CMTimeAdd(t0, CMTime(seconds: vt, preferredTimescale: 6000))
                if !ad.append(frames[vi % frames.count], withPresentationTime: pts) { log("clip: video append \(wr.error.map { "\($0)" } ?? "")"); return nil }
                vi += 1
                did = true
            } else if audioReady, let ain {
                autoreleasepool {
                    let k = min(4096, nAudio - f)
                    var chunk = [Int16](repeating: 0, count: k)
                    for j in 0..<k { chunk[j] = Int16(sin(Double(f + j) / 44_100 * 2 * .pi * 440) * 3000) }
                    if let sb = ProjectorSound.buffer(chunk, rate: 44_100, at: CMTimeAdd(t0, CMTime(value: CMTimeValue(f), timescale: 44_100))) { _ = ain.append(sb) }
                    f += k
                }
                did = true
            }
            if !vDone && vi >= nFrames { vin.markAsFinished(); vDone = true }
            if !aDone && f >= nAudio { ain?.markAsFinished(); aDone = true }
            if did { idle = 0 } else { idle += 1; usleep(1000); if idle > 30_000 { log("clip: stalled v\(vi) a\(f)"); return nil } }
        }
        let sem = DispatchSemaphore(value: 0)
        wr.finishWriting { sem.signal() }
        sem.wait()
        if wr.status != .completed { log("clip: finish \(wr.error.map { "\($0)" } ?? "")") }
        return wr.status == .completed ? url : nil
    }
}
