import SwiftUI
import UIKit

/// The print: slides out of the slot with the motor, hops up in front of the camera, develops from
/// cream to colour, then flies into the album button. Tap it to open the album.
struct PrintStage: View {
    let lay: BodyLayout
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack {
            if let p = model.printOut {
                PrintFlight(lay: lay, print: p)
                    .id(p.id)
            }
        }
        .frame(width: lay.size.width, height: lay.size.height)
        .allowsHitTesting(model.printOut != nil)
    }
}

struct PrintFlight: View {
    let lay: BodyLayout
    let print: PrintOut
    @EnvironmentObject var model: AppModel

    /// inside → ejecting (slides out of the slot, the part still inside is hidden) → released (clears the slot)
    /// → presented (lifts up and grows into full view, whole card on screen on every size) → flying (into the album)
    enum Phase { case inside, ejecting, released, presented, flying }
    @State private var phase: Phase = .inside
    @State private var developStarted = false
    @State private var wiggle = false
    @State private var flown = false
    /// Photo fun: develops from white; shaking the phone speeds it up.
    @StateObject private var dev = ShakeDeveloper()
    private var develop: Double { dev.develop }

    private var hold: Bool { LaunchArgs.has("--hold-print") }

    var body: some View {
        let u = lay.u
        let w: CGFloat = min(lay.slot.width * 0.64, 230 * u)
        let h: CGFloat = PrintCard.height(for: w)
        let slotY: CGFloat = lay.slot.midY + lay.slot.height * 0.06
        // sliding out: as far as the screen lets it (the rest of the card is still in the slot)
        let room: CGFloat = max(0, lay.size.height - slotY - 6 * u)
        let ejectOut: CGFloat = min(h * 0.62, max(h * 0.3, room))
        let ejectCenter = CGPoint(x: lay.slot.midX + 4 * u, y: slotY - h / 2 + ejectOut)
        // released: the top edge just clears the slot
        let releasedCenter = CGPoint(x: lay.slot.midX + 6 * u, y: slotY + h / 2 + 2 * u)
        // presented: the whole print, a bit bigger, fully on screen (inside the safe area) on SE, Pro and Pro Max
        let top0: CGFloat = Insets.current.top + 12 * u
        let bottom0: CGFloat = lay.size.height - max(Insets.current.bottom, 8) - 12 * u
        let fitK: CGFloat = min(1.25, (bottom0 - top0) / h, (lay.size.width - 32 * u) / w)
        let sH: CGFloat = h * fitK
        let wantY: CGFloat = lay.landscape ? lay.body.midY : lay.window.midY + 0.12 * lay.window.height
        let presY: CGFloat = min(max(wantY, top0 + sH / 2), bottom0 - sH / 2)
        let presCenter = CGPoint(x: lay.landscape ? lay.body.midX : lay.size.width / 2, y: presY)
        let center: CGPoint = {
            switch phase {
            case .inside: return CGPoint(x: lay.slot.midX, y: slotY - h / 2)
            case .ejecting: return ejectCenter
            case .released: return releasedCenter
            case .presented: return presCenter
            case .flying: return lay.albumCenter
            }
        }()
        let top: CGFloat = center.y - h / 2
        let masked = phase == .inside || phase == .ejecting
        let hidden: CGFloat = masked ? max(0, min(h, slotY - top)) : 0
        let angle: Double = {
            switch phase {
            case .presented: return -2.5
            case .flying: return lay.deck != nil ? -3 : 14
            case .ejecting, .released: return 1.5
            case .inside: return 0
            }
        }()
        // build 66: the print lands in the deck's photo well (bigger target, same tilt as the print under the glass)
        let flyScale: CGFloat = lay.deck != nil ? min(1, lay.albumD * 0.72 / w) : 0.14
        let scale: CGFloat = phase == .flying ? flyScale : (phase == .presented ? fitK : 1)
        Group {
            if print.strip {
                StripCard(image: print.image, develop: develop, width: w)
            } else {
                PrintCard(image: print.image, develop: develop, width: w, isVideo: print.isVideo, frame: print.frame)
            }
        }
        .overlay {
            // photo fun: a small hint on the white print while it develops (shake to bring it up faster)
            if phase == .presented && develop < 0.85 && model.settings.shakeDevelop && !hold {
                Label { Text(verbatim: dev.shaking ? "Developing…" : "Shake it") } icon: { Image(systemName: "iphone.radiowaves.left.and.right") }
                    .font(Clay.font(12, .heavy))
                    .foregroundStyle(Color.black.opacity(0.45 * (1 - develop)))
                    .offset(y: print.strip ? 0 : -h * 0.06)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("print.shakeHint")
            }
        }
            .mask(alignment: .top) {
                Rectangle().padding(.top, hidden)
            }
            // only the part that shows out of the slot takes taps (the hidden part covered the drawer handle)
            .contentShape(TopTrimmedRect(trim: hidden))
            .onTapGesture { openAlbum() }
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("print.out")
            .accessibilityLabel(L("a11y.print"))
            .accessibilityValue(develop > 0.98 ? L("print.ready") : L("print.developing"))
            .accessibilityAddTraits(.isButton)
            .offset(x: wiggle ? 0.7 : -0.7)
            .rotationEffect(.degrees(angle), anchor: phase == .presented ? .center : .top)
            .scaleEffect(scale)
            .shadow(color: Clay.shadow.opacity(phase == .presented ? 0.35 : 0.15), radius: (phase == .presented ? 14 : 8) * u, y: (phase == .presented ? 12 : 6) * u)
            .opacity(phase == .flying ? 0 : 1)
            .frame(width: w, height: h)
            .position(center)
            .onAppear { start() }
            // health audit: a print that leaves the screen early (album opened, new shot) stops its develop
            // timer and the shake motion updates at once instead of at deinit
            .onDisappear { dev.stop() }
            .onChange(of: print.image != nil) { _, has in if has && phase == .presented { startDevelop() } }
    }

    private func start() {
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.12).repeatCount(8, autoreverses: true)) { wiggle.toggle() }
            withAnimation(.timingCurve(0.3, 0.1, 0.4, 1.0, duration: 0.9)) { phase = .ejecting }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.92) {
            model.feel.play(.printSlide)
            withAnimation(.easeOut(duration: 0.22)) { phase = .released }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.16) {
            model.feel.play(.develop, intensity: 0.7)
            withAnimation(.spring(response: 0.55, dampingFraction: 0.74)) { phase = .presented }
            if print.image != nil || model.printOut?.image != nil { startDevelop() }
            guard !hold else { return }
            // the print flies to the album a moment after it has developed (sooner when shaken); a print whose
            // picture never arrives still leaves after 8 s
            DispatchQueue.main.asyncAfter(deadline: .now() + 8.0) { fly() }
        }
    }

    private func startDevelop() {
        guard !developStarted else { return }
        developStarted = true
        if hold {
            dev.start(duration: 1.6, target: 0.38, shake: false)
            return
        }
        dev.onDone = {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { fly() }
        }
        dev.start(duration: 3.6, shake: model.settings.shakeDevelop)
    }

    private func fly() {
        guard !flown, !hold else { return }
        flown = true
        dev.stop()
        model.feel.play(.pin)
        withAnimation(.easeIn(duration: 0.45)) { phase = .flying }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.47) { model.printDone(print.id) }
    }

    private func openAlbum() {
        flown = true
        dev.stop()
        model.feel.play(.albumOpen)
        model.printDone(print.id)
        model.showRoll = true
    }
}

/// An instant print: cream card, picture window, thick bottom margin. `develop` 0 = blank cream, 1 = done.
struct PrintCard: View {
    let image: UIImage?
    let develop: Double
    let width: CGFloat
    var isVideo = false
    var frame: PrintFrame = .classic

    static func height(for w: CGFloat) -> CGFloat {
        let photo: CGFloat = w * 0.88
        let margins: CGFloat = w * 0.27
        return photo + margins
    }

    var body: some View {
        let pw = width * 0.88
        VStack(spacing: 0) {
            ZStack {
                Color(red: 0.36, green: 0.33, blue: 0.36)
                if let img = image {
                    Image(uiImage: img).resizable().scaledToFill()
                        .saturation(0.15 + 0.85 * develop)
                        .contrast(0.7 + 0.3 * develop)
                }
                // undeveloped chemistry: milky white with a faint blue cast, fading away (photo fun: from white)
                LinearGradient(colors: [Color(red: 0.97, green: 0.97, blue: 0.95), Color(red: 0.90, green: 0.93, blue: 0.94)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .opacity(1 - develop)
                if isVideo {
                    Image(systemName: "play.circle.fill").font(.system(size: pw * 0.2)).foregroundStyle(Color.white.opacity(0.85))
                }
            }
            .frame(width: pw, height: pw)
            .clipped()
            .padding(.top, width * 0.06)
            Spacer(minLength: 0)
        }
        .frame(width: width, height: Self.height(for: width))
        // build 18: the camera's own frame (paper, pattern, mark), drawn by the same code as the saved file
        .background(Image(uiImage: PrintFrameArt.card(frame, width: max(20, width))).resizable())
    }
}

/// A rectangle with its top `trim` points cut off (the part of the print still inside the slot).
struct TopTrimmedRect: Shape {
    var trim: CGFloat
    func path(in rect: CGRect) -> Path {
        let t = min(max(0, trim), rect.height)
        return Path(CGRect(x: rect.minX, y: rect.minY + t, width: rect.width, height: rect.height - t))
    }
}
