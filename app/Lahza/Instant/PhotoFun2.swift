import AVFoundation
import SwiftUI
import UIKit
import UserNotifications

// Photo fun, part 2: sound prints, time capsules and the memory wall. On-device only.

// MARK: - sound prints

/// Records ~3 s of sound with a shot (Settings > Prints > Sound prints, off by default) and plays it back when
/// the print is tapped in the album. The microphone is asked for only when Sound prints is turned on.
final class SoundPrints: NSObject, ObservableObject, AVAudioRecorderDelegate, AVAudioPlayerDelegate {
    static let shared = SoundPrints()
    static let seconds: TimeInterval = 3

    @Published private(set) var recording = false
    @Published private(set) var playingID: UUID?

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var done: ((URL?) -> Void)?

    static var micAllowed: Bool { AVAudioApplication.shared.recordPermission == .granted }

    static func requestMic(_ result: @escaping (Bool) -> Void) {
        AVAudioApplication.requestRecordPermission { ok in DispatchQueue.main.async { result(ok) } }
    }

    /// Starts a short recording; `done` gets the file (in the temporary folder) or nil.
    func record(_ done: @escaping (URL?) -> Void) {
        // audit M5: never in video mode (the video session owns the mic and the .videoRecording category)
        guard !recording, Self.micAllowed, !LaunchArgs.demo, !Feedback.recordingAudio else { done(nil); return }
        stopPlayback()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lahza-sound-\(UUID().uuidString).m4a")
        let s = AVAudioSession.sharedInstance()
        do {
            try s.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker])
            try s.setActive(true)
            let r = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            ])
            r.delegate = self
            guard r.record(forDuration: Self.seconds) else { restore(); done(nil); return }
            recorder = r
            self.done = done
            recording = true
        } catch {
            restore()
            done(nil)
        }
    }

    /// Audit M5: stop a sound print that is still recording (the photo -> video switch); the delegate delivers the
    /// part recorded so far and restores the session for the new mode.
    func finishEarly() {
        guard recording, let r = recorder, r.isRecording else { return }
        r.stop()
    }

    func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        let url = recorder.url
        DispatchQueue.main.async {
            self.recording = false
            self.recorder = nil
            self.restore()
            let d = self.done
            self.done = nil
            d?(flag ? url : nil)
        }
    }

    func play(_ url: URL, id: UUID) {
        if playingID == id { stopPlayback(); return }
        stopPlayback()
        let s = AVAudioSession.sharedInstance()
        // a sound print is played like a video: on purpose, so it plays with the silent switch on too
        try? s.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? s.setActive(true)
        guard let p = try? AVAudioPlayer(contentsOf: url) else { restore(); return }
        p.delegate = self
        p.play()
        player = p
        playingID = id
    }

    func stopPlayback() {
        player?.stop()
        player = nil
        if playingID != nil { playingID = nil; restore() }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async {
            self.player = nil
            self.playingID = nil
            self.restore()
        }
    }

    /// Back to the app's own sound setup (UI sounds follow the silent switch).
    private func restore() {
        Feedback.restoreAudioSession()
    }
}

/// The small "sound" chip on a print that has its sound.
struct SoundChip: View {
    let playing: Bool
    var size: CGFloat = 1

    var body: some View {
        Image(systemName: playing ? "speaker.wave.3.fill" : "waveform")
            .font(.system(size: 11 * size, weight: .bold))
            .foregroundStyle(Color.white)
            .frame(width: 24 * size, height: 24 * size)
            .background(Circle().fill(Color.black.opacity(0.55)))
            .overlay(Circle().strokeBorder(Color.white.opacity(0.4), lineWidth: 0.8))
            .symbolEffect(.variableColor.iterative, isActive: playing)
    }
}

/// On the glass while the sound of a print is being recorded.
struct SoundRecBadge: View {
    let u: CGFloat
    @ObservedObject var sp = SoundPrints.shared
    @State private var blink = false

    var body: some View {
        if sp.recording {
            HStack(spacing: 5 * u) {
                Circle().fill(Color(red: 1, green: 0.3, blue: 0.3)).frame(width: 7 * u, height: 7 * u).opacity(blink ? 0.3 : 1)
                Text(verbatim: "SOUND").font(Clay.font(10.5 * u, .heavy))
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, 9 * u).frame(height: 22 * u)
            .background(Capsule().fill(Color.black.opacity(0.45)))
            .onAppear { withAnimation(.easeInOut(duration: 0.45).repeatForever()) { blink = true } }
            .accessibilityIdentifier("vf.soundRec")
        }
    }
}

// MARK: - time capsule

enum TimeCapsule {
    static func sealed(_ item: RollItem, now: Date = Date()) -> Bool {
        guard let d = item.unlockAt else { return false }
        return d > now
    }

    /// Health audit: one formatter (a new DateFormatter was made for every sealed card on every redraw).
    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "MMM d, yyyy"
        return f
    }()

    static func dateText(_ d: Date) -> String { dayFormat.string(from: d) }

    /// Opening time for a day: 9 am that day.
    static func opening(on day: Date) -> Date {
        let cal = Calendar.current
        return cal.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
    }

    static func schedule(_ id: UUID, at date: Date) {
        let c = UNUserNotificationCenter.current()
        c.requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
            guard ok else { return }
            let content = UNMutableNotificationContent()
            content.title = "A time capsule just opened"
            content.body = "A print you sealed is ready to see in your album."
            content.sound = .default
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            let trig = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            c.add(UNNotificationRequest(identifier: "capsule-\(id.uuidString)", content: content, trigger: trig))
        }
    }

    static func cancel(_ id: UUID) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["capsule-\(id.uuidString)"])
    }
}

/// Ticks when the next time capsule opens (and when the app comes back to the foreground), so sealed prints and
/// the album re-draw on their own instead of staying envelopes until something else changes.
final class CapsuleClock: ObservableObject {
    static let shared = CapsuleClock()
    @Published private(set) var tick = 0
    private var work: DispatchWorkItem?

    private init() {
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.tick &+= 1
        }
    }

    /// Watches the opening times of the roll's capsules (main thread).
    func watch(_ dates: [Date]) {
        work?.cancel()
        work = nil
        guard let next = dates.filter({ $0 > Date() }).min() else { return }
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.tick &+= 1
            self.watch(dates)
        }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.2, next.timeIntervalSinceNow + 0.25), execute: w)
    }
}

/// A sealed print: a kraft envelope with a wax seal and the day it opens.
struct SealedCard: View {
    let date: Date
    let width: CGFloat

    var body: some View {
        let h = PrintCard.height(for: width)
        ZStack {
            RoundedRectangle(cornerRadius: width * 0.03, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.80, green: 0.66, blue: 0.47), Color(red: 0.70, green: 0.55, blue: 0.37)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            // the envelope flap
            EnvelopeFlap()
                .fill(Color(red: 0.74, green: 0.60, blue: 0.42))
                .overlay(EnvelopeFlap().stroke(Color.black.opacity(0.12), lineWidth: max(0.5, width * 0.004)))
                .frame(width: width, height: h * 0.55)
                .frame(maxHeight: .infinity, alignment: .top)
            // wax seal
            ZStack {
                Circle().fill(RadialGradient(colors: [Color(red: 0.78, green: 0.16, blue: 0.18), Color(red: 0.52, green: 0.06, blue: 0.09)],
                                             center: UnitPoint(x: 0.4, y: 0.35), startRadius: 1, endRadius: width * 0.14))
                    .frame(width: width * 0.24, height: width * 0.24)
                    .shadow(color: .black.opacity(0.3), radius: width * 0.015, y: width * 0.01)
                Image(systemName: "hourglass").font(.system(size: width * 0.1, weight: .heavy))
                    .foregroundStyle(Color(red: 0.95, green: 0.75, blue: 0.70).opacity(0.85))
            }
            .offset(y: -h * 0.06)
            VStack(spacing: width * 0.01) {
                Text(verbatim: "OPENS").font(.system(size: max(6, width * 0.05), weight: .heavy, design: .rounded)).kerning(width * 0.006)
                Text(verbatim: TimeCapsule.dateText(date)).font(.system(size: max(7, width * 0.075), weight: .heavy, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
            .foregroundStyle(Color(red: 0.30, green: 0.20, blue: 0.10))
            .padding(.horizontal, width * 0.06)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, h * 0.08)
        }
        .frame(width: width, height: h)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("print.sealed")
        .accessibilityLabel("Time capsule")
        .accessibilityValue(TimeCapsule.dateText(date))
    }
}

struct EnvelopeFlap: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// Seal a print until a day you choose.
struct CapsuleSheet: View {
    let item: RollItem
    let done: () -> Void
    @EnvironmentObject var roll: RollStore
    @State private var day = Calendar.current.date(byAdding: .month, value: 1, to: Date()) ?? Date()

    private var tomorrow: Date { Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date())) ?? Date() }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text(verbatim: "Time capsule").font(Clay.font(20, .heavy)).foregroundStyle(Warm.ink)
                Spacer()
                Button { Feedback.shared.play(.pop); done() } label: { Image(systemName: "xmark") }
                    .buttonStyle(ClayButtonStyle(size: 38, tone: .cream, feel: nil))
                    .accessibilityIdentifier("capsule.cancel")
                    .accessibilityLabel("Cancel")
            }
            Text(verbatim: "Seal this print until a day you choose. It stays hidden in your album and opens on that day, with a notification.")
                .font(.footnote).foregroundStyle(Warm.inkSoft).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                quick("1 week", .day, 7, "capsule.week")
                quick("1 month", .month, 1, "capsule.month")
                quick("1 year", .year, 1, "capsule.year")
            }
            DatePicker("Opens on", selection: $day, in: tomorrow..., displayedComponents: .date)
                .datePickerStyle(.graphical)
                .tint(Clay.coral)
                .accessibilityIdentifier("capsule.date")
            Button { seal() } label: {
                Label { Text(verbatim: "Seal until \(TimeCapsule.dateText(day))") } icon: { Image(systemName: "hourglass") }
                    .font(Clay.font(16, .heavy)).foregroundStyle(Clay.onAccent)
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(Capsule().fill(Clay.accent))
            }
            .buttonStyle(PressStyle(depth: 2))
            .accessibilityIdentifier("capsule.seal")
        }
        .padding(20)
    }

    private func quick(_ t: String, _ c: Calendar.Component, _ n: Int, _ id: String) -> some View {
        Button {
            Feedback.shared.play(.pop, intensity: 0.6)
            day = Calendar.current.date(byAdding: c, value: n, to: Date()) ?? day
        } label: {
            Text(verbatim: t).font(Clay.font(13, .heavy)).foregroundStyle(Warm.ink)
                .padding(.horizontal, 12).frame(height: 32)
                .background(Capsule().fill(Warm.card))
                .overlay(Capsule().strokeBorder(Warm.deep, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func seal() {
        let at = LaunchArgs.has("--capsule-quick") ? Date().addingTimeInterval(8) : TimeCapsule.opening(on: day)
        Feedback.shared.play(.snap)
        roll.setUnlock(item.id, at)
        if !LaunchArgs.uiTesting { TimeCapsule.schedule(item.id, at: at) }
        done()
    }
}

// MARK: - memory wall

/// Where each print hangs on the wall (fractions of the wall) and which is on top.
enum WallStore {
    private static let key = "memoryWall.v1"
    static func load() -> [String: [Double]] {
        (UserDefaults.standard.dictionary(forKey: key) as? [String: [Double]]) ?? [:]
    }
    static func save(_ d: [String: [Double]]) { UserDefaults.standard.set(d, forKey: key) }
    static var fridge: Bool {
        get { UserDefaults.standard.bool(forKey: "memoryWall.fridge") }
        set { UserDefaults.standard.set(newValue, forKey: "memoryWall.fridge") }
    }
}

/// The album as a wall: prints hang on a corkboard with pins (or a fridge with magnets). Drag a print to move it;
/// where it hangs is remembered. Tap one to open it.
struct MemoryWall: View {
    let items: [RollItem]
    let open: (RollItem) -> Void
    @EnvironmentObject var roll: RollStore
    @State private var spots: [String: [Double]] = WallStore.load()
    @State private var fridge = WallStore.fridge
    @State private var drag: (id: UUID, off: CGSize)?

    static let maxPrints = 16

    var body: some View {
        GeometryReader { g in
            let W = g.size.width, H = g.size.height
            let w = min(W * 0.28, 150)
            let shown = Array(items.prefix(Self.maxPrints))
            ZStack(alignment: .topLeading) {
                WallSurface(fridge: fridge)
                    .drawingGroup()
                    .accessibilityHidden(true)
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, it in
                    let s = spot(it, index: i)
                    let dragging = drag?.id == it.id
                    let off: CGSize = dragging ? (drag?.off ?? .zero) : .zero
                    WallPrint(item: it, width: w, fridge: fridge, tilt: s[2], index: i)
                        .scaleEffect(dragging ? 1.06 : 1)
                        .shadow(color: .black.opacity(dragging ? 0.35 : 0), radius: 12, y: 10)
                        .position(x: CGFloat(s[0]) * W + off.width, y: CGFloat(s[1]) * H + off.height)
                        .zIndex(dragging ? 10_000.0 : s[3])
                        .onTapGesture { open(it) }
                        .gesture(DragGesture(minimumDistance: 6)
                            .onChanged { v in
                                if drag?.id != it.id { Feedback.shared.play(.pop, intensity: 0.5) }
                                drag = (it.id, v.translation)
                            }
                            .onEnded { v in
                                let half = Double(w / 2 / W), halfH = Double(PrintCard.height(for: w) / 2 / H)
                                let nx: Double = min(1 - half, max(half, s[0] + Double(v.translation.width / W)))
                                let ny: Double = min(1 - halfH, max(halfH, s[1] + Double(v.translation.height / H)))
                                let top: Double = (spots.values.map { $0.count > 3 ? $0[3] : 0 }.max() ?? 0) + 1
                                spots[it.id.uuidString] = [nx, ny, s[2], top]
                                // health audit: forget the spots of deleted prints (the saved map only ever grew)
                                let live = Set(roll.items.map { $0.id.uuidString })
                                spots = spots.filter { live.contains($0.key) }
                                WallStore.save(spots)
                                drag = nil
                                Feedback.shared.play(fridge ? .snap : .knob, intensity: 0.7)
                            })
                        .accessibilityElement(children: .ignore)
                        .accessibilityIdentifier("wall.item.\(i)")
                        .accessibilityValue(PinnedPrint.probe(it, roll))
                        .accessibilityLabel(L("a11y.frame") + " \(i + 1)")
                        .accessibilityAddTraits(.isButton)
                }
                // cork / fridge switch, bottom right
                Button {
                    fridge.toggle()
                    WallStore.fridge = fridge
                    Feedback.shared.play(.toggle, intensity: 0.7)
                } label: {
                    Label { Text(verbatim: fridge ? "Corkboard" : "Fridge") } icon: { Image(systemName: fridge ? "pin.fill" : "refrigerator.fill") }
                        .font(Clay.font(13, .heavy)).foregroundStyle(Color.white)
                        .padding(.horizontal, 12).frame(height: 34)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                }
                .buttonStyle(.plain)
                .position(x: W - 70, y: H - 30)
                .accessibilityIdentifier("wall.surface")
                .accessibilityValue(fridge ? "fridge" : "cork")
                if items.count > Self.maxPrints {
                    Text(verbatim: "Your \(Self.maxPrints) newest prints")
                        .font(Clay.font(12, .heavy)).foregroundStyle(Color.white)
                        .padding(.horizontal, 10).frame(height: 26)
                        .background(Capsule().fill(Color.black.opacity(0.45)))
                        .position(x: 100, y: H - 30)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: W, height: H)
            .clipped()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("roll.wall")
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    /// [x, y, tilt, z] for a print: where it was hung, or a loose grid with a little scatter for new ones.
    private func spot(_ it: RollItem, index i: Int) -> [Double] {
        if let s = spots[it.id.uuidString], s.count >= 4 { return s }
        let u = it.id.uuid
        var rng = SeededRNG(seed: (UInt64(u.0) << 16 | UInt64(u.1) << 8 | UInt64(u.2)) &+ 17)
        let col = i % 3, row = i / 3
        let x = 0.19 + Double(col) * 0.31 + (rng.next01() - 0.5) * 0.06
        let rows = Double(max(1, (min(items.count, Self.maxPrints) + 2) / 3))
        let y = 0.15 + (Double(row) + 0.5) / max(rows, 3.4) * 0.72 + (rng.next01() - 0.5) * 0.04
        let tilt = (rng.next01() - 0.5) * 10
        return [min(0.85, max(0.15, x)), min(0.88, max(0.12, y)), tilt, Double(Self.maxPrints - i)]
    }
}

struct WallPrint: View {
    let item: RollItem
    let width: CGFloat
    let fridge: Bool
    let tilt: Double
    let index: Int
    @EnvironmentObject var roll: RollStore

    var body: some View {
        ZStack(alignment: .top) {
            RollPrint(item: item, image: roll.thumbnail(item), width: width)
                .compositingGroup()
                .shadow(color: Color.black.opacity(0.4), radius: 1, x: 0, y: 1)
                .shadow(color: Color.black.opacity(0.3), radius: 6, x: 2, y: 5)
            if fridge {
                let c = [Color(red: 0.95, green: 0.35, blue: 0.35), Color(red: 1, green: 0.75, blue: 0.2), Color(red: 0.3, green: 0.6, blue: 0.95),
                         Color(red: 0.35, green: 0.75, blue: 0.45)][index % 4]
                ZStack {
                    Circle().fill(Color.black.opacity(0.25)).frame(width: 24, height: 24).offset(x: 1.5, y: 3).blur(radius: 2)
                    Circle().fill(RadialGradient(colors: [c.opacity(0.75), c], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 1, endRadius: 13))
                        .frame(width: 24, height: 24)
                    Ellipse().fill(Color.white.opacity(0.6)).frame(width: 8, height: 5).offset(x: -4, y: -5)
                }
                .offset(y: -8)
            } else {
                let pin = index % 3 == 1 ? Clay.sky : Clay.coral
                ZStack {
                    Circle().fill(Color.black.opacity(0.2)).frame(width: 12, height: 12).offset(x: 1.5, y: 3).blur(radius: 1.5)
                    Circle().fill(RadialGradient(colors: [pin.opacity(0.7), pin], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 1, endRadius: 8))
                        .frame(width: 14, height: 14)
                    Circle().fill(Color.white.opacity(0.7)).frame(width: 4, height: 4).offset(x: -2, y: -2)
                }
                .offset(y: -5)
            }
        }
        .rotationEffect(.degrees(tilt))
    }
}

/// Cork (warm brown with flecks) or a fridge door (cream enamel with a soft sheen and the handle).
struct WallSurface: View {
    let fridge: Bool
    var body: some View {
        Canvas { ctx, size in
            let r = CGRect(origin: .zero, size: size)
            let shape = Path(roundedRect: r, cornerRadius: 18)
            if fridge {
                ctx.fill(shape, with: .linearGradient(Gradient(colors: [Color(red: 0.96, green: 0.95, blue: 0.92), Color(red: 0.88, green: 0.87, blue: 0.84)]),
                                                     startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
                ctx.fill(Path(CGRect(x: size.width * 0.18, y: 0, width: size.width * 0.12, height: size.height)), with: .color(Color.white.opacity(0.35)))
                ctx.fill(Path(roundedRect: CGRect(x: size.width - 16, y: size.height * 0.08, width: 7, height: size.height * 0.3), cornerRadius: 3.5),
                         with: .color(Color(white: 0.7)))
            } else {
                ctx.fill(shape, with: .linearGradient(Gradient(colors: [Color(red: 0.70, green: 0.52, blue: 0.34), Color(red: 0.58, green: 0.41, blue: 0.25)]),
                                                     startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
                var rng = SeededRNG(seed: 23)
                let n = Int(size.width * size.height / 140)
                for _ in 0..<n {
                    let x = CGFloat(rng.next01()) * size.width, y = CGFloat(rng.next01()) * size.height
                    let d = CGFloat(0.8 + 2.2 * rng.next01())
                    let dark = rng.next01() > 0.45
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d * 0.8)),
                             with: .color((dark ? Color(red: 0.32, green: 0.2, blue: 0.1) : Color(red: 0.9, green: 0.75, blue: 0.55)).opacity(0.35)))
                }
                // a wooden frame
                ctx.stroke(shape, with: .color(Color(red: 0.42, green: 0.28, blue: 0.16)), lineWidth: 10)
            }
        }
    }
}
