import SwiftUI
import UIKit

/// Where the print travels, in screen points (from the camera's variant geometry).
struct PrintPath {
    var slot: CGRect
    var album: CGPoint
    var window: CGRect
    var screen: CGSize
    var k: CGFloat
}

/// The print: leaves the slot the world's way, develops in the world's style (always the whole print in view,
/// F1), then flies into the album. Tap it to open the album.
struct PrintStage: View {
    let path: PrintPath
    @EnvironmentObject var model: CameraControls

    var body: some View {
        ZStack {
            if let p = model.printOut {
                PrintFlight(path: path, print: p).id(p.id)
            }
        }
        .frame(width: path.screen.width, height: path.screen.height)
        .allowsHitTesting(model.printOut != nil)
    }
}

struct PrintFlight: View {
    let path: PrintPath
    let print: PrintOut
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var store: WorldStore

    enum Phase { case inside, ejecting, presented, flying }
    @State private var phase: Phase = .inside
    @State private var developStarted = false
    @State private var flown = false
    @State private var spin: Double = 0
    @State private var flick: CGFloat = 0
    @StateObject private var dev = ShakeDeveloper()
    private var develop: Double { dev.develop }
    private var hold: Bool { LaunchArgs.has("--hold-print") }

    var body: some View {
        let style = store.world.parts.develop
        let w: CGFloat = min(path.slot.width * 0.7, 230 * path.k, path.screen.width * 0.6)
        let h: CGFloat = PrintCard.height(for: w)
        let fromBelow = path.slot.midY > path.screen.height * 0.85
        let side = style == .sideTicket
        let inside = CGPoint(x: side ? path.slot.minX - w * 0.6 : path.slot.midX, y: fromBelow ? path.slot.midY + h / 2 : path.slot.midY)
        let eject = CGPoint(x: side ? path.slot.midX : path.slot.midX + 4, y: fromBelow ? path.slot.midY - h * 0.45 : path.slot.midY + h * 0.42)
        // presented: the whole print on screen, inside the safe area, on every size
        let top0 = Insets.current.top + 12, bottom0 = path.screen.height - max(Insets.current.bottom, 8) - 12
        let fitK = min(1.25, (bottom0 - top0) / h, (path.screen.width - 32) / w)
        let sH = h * fitK
        let presY = min(max(path.window.midY + 0.1 * path.window.height, top0 + sH / 2), bottom0 - sH / 2)
        let pres = CGPoint(x: path.screen.width / 2, y: presY)
        let center: CGPoint = {
            switch phase {
            case .inside: return inside
            case .ejecting: return eject
            case .presented: return pres
            case .flying: return path.album
            }
        }()
        let scale: CGFloat = phase == .flying ? 0.14 : (phase == .presented ? fitK : 1)
        let angle: Double = phase == .presented ? -2.5 : (phase == .flying ? 14 : 1.5)
        Group {
            if print.strip {
                StripCard(image: print.image, develop: develop, width: w)
            } else {
                PrintCard(image: print.image, develop: develop, width: w, isVideo: print.isVideo, frame: print.frame)
                    .overlay(alignment: .top) { DevelopTint(style: style, develop: develop, width: w) }
            }
        }
        .overlay { if phase == .presented { DevelopParticles(style: style, develop: develop).allowsHitTesting(false) } }
        .overlay {
            if phase == .presented && develop < 0.85 && model.settings.shakeDevelop && !hold {
                Label { Text(verbatim: dev.shaking ? "Developing…" : "Shake it") } icon: { Image(systemName: "iphone.radiowaves.left.and.right") }
                    .font(W.font(12, .bold))
                    .foregroundStyle(Color.black.opacity(0.45 * (1 - develop)))
                    .offset(y: print.strip ? 0 : -h * 0.06)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("print.shakeHint")
            }
        }
        .offset(y: flick)
        .onTapGesture { openAlbum() }
        // Coral (ejectDownFlickUp): flick the print up and it sails into the stack; a drag follows the finger
        .simultaneousGesture(DragGesture(minimumDistance: 10)
            .onChanged { v in if phase == .presented { flick = min(0, v.translation.height) } }
            .onEnded { v in
                guard phase == .presented else { return }
                if v.predictedEndTranslation.height < -140 || v.translation.height < -90 {
                    model.feel.play(.whoosh, intensity: 0.8)
                    flick = 0
                    fly()
                } else {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { flick = 0 }
                }
            })
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("print.out")
        .accessibilityLabel(L("a11y.print"))
        .accessibilityValue(develop > 0.98 ? L("print.ready") : L("print.developing"))
        .accessibilityAddTraits(.isButton)
        .rotation3DEffect(.degrees(spin), axis: (x: 0, y: 1, z: 0))
        .rotationEffect(.degrees(angle))
        .scaleEffect(scale)
        .shadow(color: W.shadow.opacity(phase == .presented ? 0.35 : 0.15), radius: phase == .presented ? 14 : 8, y: phase == .presented ? 12 : 6)
        .opacity(phase == .flying ? 0 : (phase == .inside ? 0 : 1))
        .frame(width: w, height: h)
        .position(center)
        .onAppear { start(style) }
        .onDisappear { dev.stop() }
        .onChange(of: print.image != nil) { _, has in if has && phase == .presented { startDevelop(style) } }
    }

    private func start(_ style: DevelopStyle) {
        let fast = style == .punch || style == .whoosh
        DispatchQueue.main.async {
            withAnimation(fast ? .easeOut(duration: 0.25) : .timingCurve(0.3, 0.1, 0.4, 1.0, duration: 0.8)) { phase = .ejecting }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (fast ? 0.3 : 0.85)) {
            model.feel.play(.printSlide)
            model.feel.play(.develop, intensity: 0.7)
            let anim: Animation = style == .springPop ? .spring(response: 0.45, dampingFraction: 0.5) : W.spring
            withAnimation(anim) { phase = .presented }
            if style == .springPop || style == .recordDrop { withAnimation(.easeOut(duration: 0.6)) { spin = 360 } }
            if print.image != nil || model.printOut?.image != nil { startDevelop(style) }
            guard !hold else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 8.0) { fly() }
        }
    }

    private func startDevelop(_ style: DevelopStyle) {
        guard !developStarted else { return }
        developStarted = true
        if hold { dev.start(duration: 1.6, target: 0.38, shake: false); return }
        dev.onDone = { DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { fly() } }
        dev.start(duration: style.duration, shake: model.settings.shakeDevelop)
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
        model.router.showRoll = true
    }
}

/// The chemistry colour over the picture window while the print develops (SPEC §6.2), fading as it develops.
struct DevelopTint: View {
    let style: DevelopStyle
    let develop: Double
    let width: CGFloat

    var body: some View {
        let pw = width * 0.88
        let tint: Color = {
            switch style {
            case .scanline, .smoke, .strobe: return Color(red: 0.05, green: 0.06, blue: 0.07)
            case .sepiaWarm, .lanternWarm: return Color(red: 0.72, green: 0.52, blue: 0.30)
            case .goldTray, .goldSparkle, .emboss: return Color(red: 0.86, green: 0.72, blue: 0.40)
            case .fadeCool, .tide: return Color(red: 0.70, green: 0.80, blue: 0.88)
            case .velvetRise, .veil: return Color(red: 0.98, green: 0.94, blue: 0.95)
            default: return Color(red: 0.86, green: 0.93, blue: 0.95)
            }
        }()
        ZStack {
            tint.opacity(max(0, 0.85 - develop * 1.1))
            if style == .scanline && develop < 0.95 {
                Canvas { c, s in
                    var y: CGFloat = 0
                    while y < s.height { c.fill(Path(CGRect(x: 0, y: y, width: s.width, height: 1)), with: .color(.green.opacity(0.18 * (1 - develop)))); y += 3 }
                }
            }
        }
        .frame(width: pw, height: pw)
        .padding(.top, width * 0.06)
        .allowsHitTesting(false)
    }
}

/// Confetti, snow, sparkle, fireworks or strobe flashes while a print develops (only for worlds that have them).
struct DevelopParticles: View {
    let style: DevelopStyle
    let develop: Double

    var body: some View {
        switch style {
        case .confetti, .snowSettle, .goldSparkle, .fireworks:
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: develop >= 1)) { tl in
                Canvas { c, s in
                    let t = tl.date.timeIntervalSinceReferenceDate
                    var rng = SeededRNG(seed: 42)
                    for i in 0..<36 {
                        let x0 = CGFloat(rng.next01()) * s.width
                        let sp = 30 + 50 * rng.next01()
                        let y = CGFloat((t * sp + Double(i) * 37).truncatingRemainder(dividingBy: Double(s.height + 40))) - 20
                        let col: Color
                        switch style {
                        case .snowSettle: col = .white
                        case .goldSparkle: col = Color(red: 1, green: 0.85, blue: 0.4)
                        case .fireworks: col = [Color.yellow, .pink, .cyan, .orange][i % 4]
                        default: col = [Color.pink, .yellow, .mint, .orange, .purple][i % 5]
                        }
                        let r: CGFloat = style == .snowSettle ? 2.5 : 3
                        c.fill(Path(ellipseIn: CGRect(x: x0 + CGFloat(sin(t * 2 + Double(i))) * 6, y: y, width: r, height: r * (style == .confetti ? 1.8 : 1))),
                               with: .color(col.opacity(1 - develop * 0.7)))
                    }
                }
            }
        case .strobe:
            Color.white.opacity(develop < 0.6 && Int(develop * 20) % 2 == 0 ? 0.35 : 0)
        default:
            EmptyView()
        }
    }
}
