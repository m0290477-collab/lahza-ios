import AVFoundation
import SwiftUI
import UIKit

// Build 42 (owner): video prints come alive in the album (they play silently in a loop as the card), and a clip can
// be flipped through as a stack of prints (a flipbook), which also saves as a short looping video.

// MARK: - live prints

/// At most a few clips play at once on the board (the rest show their still), none in Low Power Mode.
final class LiveLoopPool {
    static let shared = LiveLoopPool()
    static let maxActive = 4
    private var active: Set<UUID> = []

    func acquire(_ id: UUID) -> Bool {
        if active.contains(id) { return true }
        guard !ProcessInfo.processInfo.isLowPowerModeEnabled, active.count < Self.maxActive else { return false }
        active.insert(id)
        return true
    }

    func release(_ id: UUID) { active.remove(id) }
}

final class LiveLoopPlayer: ObservableObject {
    let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    @Published var ready = false
    private var obs: NSKeyValueObservation?

    func start(_ url: URL) {
        guard looper == nil else { player.play(); return }
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        let item = AVPlayerItem(url: url)
        // a small decode is plenty for a thumbnail-sized card
        item.preferredMaximumResolution = CGSize(width: 480, height: 480)
        item.preferredForwardBufferDuration = 1
        looper = AVPlayerLooper(player: player, templateItem: item)
        obs = player.observe(\.timeControlStatus, options: [.new]) { [weak self] p, _ in
            // build 60: shown a moment after it starts playing (the layer may not have its first frame yet;
            // the card with its poster stays underneath, so no white or blank tile)
            if p.timeControlStatus == .playing { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { if self?.looper != nil { self?.ready = true } } }
        }
        player.play()
    }

    func stop() {
        player.pause()
        looper?.disableLooping()
        looper = nil
        player.removeAllItems()
        obs = nil
        ready = false
    }
}

/// The moving picture of a video print: the whole card for a clip saved with its frame, else the picture window.
struct LivePrintLayer: View {
    let item: RollItem
    let width: CGFloat
    @EnvironmentObject var roll: RollStore
    @StateObject private var live = LiveLoopPlayer()
    @State private var playing = false

    var body: some View {
        let whole = item.framed == true
        let rect = whole ? CGRect(x: 0, y: 0, width: width, height: width * PrintGeo.heightK) : PrintGeo.window(width)
        ZStack {
            if playing {
                VideoLayerView(player: live.player)
                    .frame(width: rect.width, height: rect.height)
                    .clipShape(RoundedRectangle(cornerRadius: whole ? width * 0.025 : 0, style: .continuous))
                    .position(x: rect.midX, y: rect.midY)
                    .opacity(live.ready ? 1 : 0)
                    .animation(.easeOut(duration: 0.3), value: live.ready)
            }
        }
        .frame(width: width, height: width * PrintGeo.heightK)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard !LaunchArgs.uiTesting || LaunchArgs.has("--live-prints") else { return }
            if LiveLoopPool.shared.acquire(item.id) {
                playing = true
                live.start(roll.url(item))
            }
        }
        .onDisappear {
            live.stop()
            playing = false
            LiveLoopPool.shared.release(item.id)
        }
        .onChange(of: item.file) { _, _ in
            guard playing else { return }
            live.stop()
            live.start(roll.url(item))
        }
    }
}

// MARK: - flipbook

/// A clip as a stack of prints: drag across to flip through its frames; Save makes a short looping video of it.
struct FlipbookView: View {
    let item: RollItem
    let close: () -> Void
    @EnvironmentObject var roll: RollStore
    @State private var frames: [UIImage] = []
    @State private var index: Double = 0
    @State private var dragBase: Double?
    @State private var saving = false
    @State private var saved = false
    @State private var progress: Double = 0
    static let count = 14

    var body: some View {
        ZStack {
            Clay.backdrop.ignoresSafeArea()
            VStack(spacing: 18) {
                HStack {
                    Button {
                        Feedback.shared.play(.pop)
                        close()
                    } label: { Image(systemName: "xmark") }
                        .buttonStyle(ClayButtonStyle(size: 46, tone: .cream, feel: nil))
                        .accessibilityIdentifier("flip.close")
                        .accessibilityLabel(L("a11y.close"))
                    Spacer()
                    Text(verbatim: "Flipbook").font(Clay.font(18, .heavy)).foregroundStyle(Clay.ink)
                    Spacer()
                    Button { save() } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.down.fill")
                            Text(verbatim: saving ? "\(Int(progress * 100))%" : "Save")
                        }
                        .font(Clay.font(15, .heavy)).foregroundStyle(Clay.onAccent)
                        .padding(.horizontal, 14).frame(height: 44)
                        .background(Capsule().fill(Clay.accent))
                    }
                    .buttonStyle(PressStyle(depth: 2))
                    .disabled(saving || frames.isEmpty)
                    .accessibilityIdentifier("flip.save")
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                GeometryReader { g in
                    let w = min(g.size.width - 70, (g.size.height - 30) / PrintGeo.heightK)
                    stack(width: w)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 1)
                            .onChanged { v in
                                if dragBase == nil { dragBase = index }
                                let n = Double(max(1, frames.count - 1))
                                let next = max(0, min(n, (dragBase ?? 0) - Double(v.translation.width) / 26))
                                if Int(next) != Int(index) { Feedback.shared.play(.knob, intensity: 0.35) }
                                index = next
                            }
                            .onEnded { _ in
                                dragBase = nil
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { index = index.rounded() }
                            })
                }
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("flip.stack")
                .accessibilityValue("\(Int(index)) of \(frames.count)")
                .accessibilityAdjustableAction { dir in
                    let n = Double(max(0, frames.count - 1))
                    index = dir == .increment ? min(n, index + 1) : max(0, index - 1)
                }
                Text(verbatim: "Drag across the prints to flip through your clip")
                    .font(Clay.font(13, .heavy)).foregroundStyle(Clay.ink.opacity(0.7))
                    .padding(.bottom, 20)
            }
            if saved {
                Label(L("deco.saved"), systemImage: "checkmark.circle.fill")
                    .font(Clay.font(17, .heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 18).frame(height: 48)
                    .background(Capsule().fill(Color.black.opacity(0.85)))
                    .accessibilityIdentifier("flip.saved")
            }
        }
        .environment(\.colorScheme, .dark)
        .environment(\.layoutDirection, .leftToRight)
        .onAppear(perform: load)
    }

    /// The stack: prints still to come lie under the current one, the flipped ones turn away to the left.
    private func stack(width w: CGFloat) -> some View {
        let cur = Int(index)
        let f = index - Double(cur)
        return ZStack {
            if frames.isEmpty {
                ProgressView().tint(Clay.ink)
            }
            ForEach(Array(frames.enumerated()).reversed(), id: \.offset) { i, img in
                if i >= cur && i <= cur + 4 {
                    let depth = Double(i - cur) - (i == cur ? 0 : f)
                    card(img, width: w)
                        .rotationEffect(.degrees(Double((i * 37) % 7) - 3))
                        .offset(x: CGFloat(depth) * 5, y: CGFloat(depth) * -5)
                        .rotation3DEffect(.degrees(i == cur ? -f * 100 : 0), axis: (x: 0, y: 1, z: 0), anchor: .leading, perspective: 0.5)
                        .opacity(i == cur ? 1 - max(0, f - 0.7) / 0.3 : 1)
                        .shadow(color: Clay.shadow.opacity(0.25), radius: 6, y: 4)
                }
            }
        }
    }

    @ViewBuilder private func card(_ img: UIImage, width w: CGFloat) -> some View {
        if item.framed == true {
            Image(uiImage: img).resizable()
                .frame(width: w, height: w * PrintGeo.heightK)
                .clipShape(RoundedRectangle(cornerRadius: w * 0.025, style: .continuous))
        } else {
            PrintCard(image: img, develop: 1, width: w, frame: item.frameSpec ?? .classic)
        }
    }

    private func load() {
        let url = roll.url(item)
        DispatchQueue.global(qos: .userInitiated).async {
            let list = Self.sample(url, count: Self.count)
            DispatchQueue.main.async { frames = list }
        }
    }

    static func sample(_ url: URL, count: Int, maxPx: CGFloat = 900) -> [UIImage] {
        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: maxPx, height: maxPx)
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.05, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.05, preferredTimescale: 600)
        let sem = DispatchSemaphore(value: 0)
        var dur = 0.0
        Task {
            dur = (try? await asset.load(.duration))?.seconds ?? 0
            sem.signal()
        }
        sem.wait()
        guard dur > 0 else { return [] }
        var out: [UIImage] = []
        for i in 0..<count {
            let t = dur * (Double(i) + 0.5) / Double(count)
            if let cg = try? gen.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil) {
                out.append(UIImage(cgImage: cg))
            }
        }
        return out
    }

    /// The flipbook as a video: every frame a print (8 a second), three times round, then into the album's
    /// Photos copy.
    private func save() {
        guard !saving, !frames.isEmpty else { return }
        saving = true
        progress = 0
        let framed = item.framed == true
        let spec = item.frameSpec ?? .classic
        let src = roll.url(item)
        DispatchQueue.global(qos: .userInitiated).async {
            let big = Self.sample(src, count: Self.count, maxPx: 1400)
            let prints: [UIImage] = big.map { framed ? $0 : PrintExport.framed($0, frame: spec, maxWidth: 1080) }
            let url = Self.write(prints, loops: 3, fps: 8) { p in DispatchQueue.main.async { progress = p } }
            DispatchQueue.main.async {
                guard let url else { saving = false; return }
                let media = CapturedMedia(kind: .video, data: nil, fileURL: url, rawURL: nil, fileExtension: "mp4", lookID: item.lookID,
                                          thumbnail: prints.first)
                PhotoSaver.save(media) { _ in DispatchQueue.main.async { try? FileManager.default.removeItem(at: url) } }
                Feedback.shared.play(.chime)
                saved = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    saving = false
                    saved = false
                }
            }
        }
    }

    static func write(_ prints: [UIImage], loops: Int, fps: Int32, progress: @escaping (Double) -> Void) -> URL? {
        guard let first = prints.first?.cgImage else { return nil }
        let w = 1080, h = Int((1080 * CGFloat(first.height) / CGFloat(max(1, first.width)) / 2).rounded()) * 2
        let size = CGSize(width: w, height: h)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lahza-flip-\(UUID().uuidString).mp4")
        guard let wr = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return nil }
        let vin = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
        ])
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vin, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
        ])
        wr.add(vin)
        guard wr.startWriting() else { return nil }
        wr.startSession(atSourceTime: .zero)
        let ctx = SharedCI.context
        let cs = CGColorSpace(name: CGColorSpace.sRGB)
        let bg = CIImage(color: CIColor(red: 0.12, green: 0.11, blue: 0.12)).cropped(to: CGRect(origin: .zero, size: size))
        let imgs: [CIImage] = prints.compactMap { p in
            guard let cg = p.cgImage else { return nil }
            let c = CIImage(cgImage: cg)
            let k = min(size.width / c.extent.width, size.height / c.extent.height)
            let s = c.transformed(by: CGAffineTransform(scaleX: k, y: k))
            return s.transformed(by: CGAffineTransform(translationX: (size.width - s.extent.width) / 2, y: (size.height - s.extent.height) / 2)).composited(over: bg)
        }
        let total = imgs.count * loops
        var n = 0
        for _ in 0..<loops {
            for img in imgs {
                while !vin.isReadyForMoreMediaData { usleep(2000) }
                var pb: CVPixelBuffer?
                if let pool = ad.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) }
                if let pb {
                    ctx.render(img, to: pb, bounds: CGRect(origin: .zero, size: size), colorSpace: cs)
                    ad.append(pb, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: fps))
                }
                n += 1
                progress(Double(n) / Double(max(1, total)))
            }
        }
        vin.markAsFinished()
        let sem = DispatchSemaphore(value: 0)
        wr.finishWriting { sem.signal() }
        sem.wait()
        return wr.status == .completed ? url : nil
    }
}

// MARK: - video print in the viewer (build 54)

/// The viewer's player for one clip: loops, starts muted, full resolution.
final class DetailLoopPlayer: ObservableObject {
    let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    @Published var muted = true { didSet { player.isMuted = muted } }
    @Published var paused = false

    func start(_ url: URL) {
        stop()
        player.isMuted = muted
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        paused = false
        player.play()
    }

    func toggle() {
        paused.toggle()
        if paused { player.pause() } else { player.play() }
    }

    func stop() {
        player.pause()
        looper?.disableLooping()
        looper = nil
        player.removeAllItems()
    }
}

/// Build 54 (owner): a clip opens as a print, the same shape and size as a photo print: inside the print's frame
/// (with frame) or as the bare square (photo only). A clip recorded before build 54 (tall) fills the square window
/// (aspect fill, centred); a clip saved with its frame burned in is the whole print already.
struct DetailVideoPrint: View {
    let item: RollItem
    let width: CGFloat
    let showFrame: Bool
    @EnvironmentObject var roll: RollStore
    @StateObject private var live = DetailLoopPlayer()

    var body: some View {
        let whole = item.framed == true && item.noFrame != true
        let printed = showFrame || whole
        let h = printed ? width * PrintGeo.heightK : width
        let rect: CGRect = whole || !printed ? CGRect(x: 0, y: 0, width: width, height: h) : PrintGeo.window(width)
        ZStack(alignment: .topLeading) {
            if printed && !whole {
                RollPrint(item: item, image: roll.image(item), width: width)
            }
            VideoLayerView(player: live.player)
                .frame(width: rect.width, height: rect.height)
                .clipShape(RoundedRectangle(cornerRadius: whole ? width * 0.025 : (printed ? 0 : 6), style: .continuous))
                .offset(x: rect.minX, y: rect.minY)
                .accessibilityElement()
                .accessibilityIdentifier("roll.detail.video")
                .accessibilityValue("\(Int(rect.width))x\(Int(rect.height))")
        }
        .frame(width: width, height: h)
        .overlay(alignment: .topTrailing) {
            Button {
                live.muted.toggle()
            } label: {
                Image(systemName: live.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.black.opacity(0.45)))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .offset(x: -rect.minX * 0.5, y: rect.minY * 0.5)
            .accessibilityIdentifier("roll.detail.mute")
            .accessibilityLabel(live.muted ? "Sound on" : "Sound off")
        }
        .overlay {
            if live.paused {
                Image(systemName: "play.fill").font(.system(size: 34, weight: .bold)).foregroundStyle(.white.opacity(0.9))
                    .shadow(radius: 6).allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { live.toggle() }
        .onAppear { live.start(roll.url(item)) }
        .onDisappear { live.stop() }
        .onChange(of: item.file) { _, _ in live.start(roll.url(item)) }
    }
}
