import SwiftUI
import UIKit

// R2: each world's signature interaction (SPEC §4.3) and the long-press AE/AF lock (B10).
// Rule: a signature is always additive. The plain tap / drag still does the same job, so no world hides a function.

/// What holding the shutter does in a world.
enum HoldBehavior {
    case none
    /// Night, Luxury: a half-press (hold ≥ 0.35 s) locks focus + exposure; release takes the photo.
    case halfPressLock
    /// Love: hold 0.6 s, two heartbeats, the photo fires on the beat.
    case heartbeat
    /// Energy: hold to shoot a burst (up to 6 frames, 3 per second).
    case burst
    /// Chill: hold to breathe; a slow tide feel while held, the photo fires on release.
    case longHold

    static func of(_ s: Signature) -> HoldBehavior {
        switch s {
        case .twoStage, .crownExposure: return .halfPressLock
        case .heartbeatHold: return .heartbeat
        case .burstHold: return .burst
        case .longExposureHold: return .longHold
        default: return .none
        }
    }
}

extension CameraControls {
    var signature: Signature { WorldStore.shared.world.parts.signature }

    /// The self-timer's tick: a music-box note on Christmas, a split-flap clack on New Year, the pack's tick elsewhere.
    var timerFeel: Feel {
        switch signature {
        case .musicBoxTimer: return .chime
        case .splitFlapCountdown: return .counterTick
        default: return .timerTick
        }
    }

    // MARK: AE/AF lock

    /// Long press on the glass (any world) or a half-press: lock focus + exposure at the point (nil = where it is).
    func lockAEAF(at p: CGPoint?, viewPoint: CGPoint? = nil) {
        guard engine.mode == .photo || !engine.isRecording else { return }
        if let viewPoint { focusPoint = viewPoint }
        aeafLocked = true
        feel.play(.setClick)
        engine.lockFocusExposure(at: p)
    }

    func unlockAEAF(sound: Bool = true) {
        guard aeafLocked else { return }
        aeafLocked = false
        focusPoint = nil
        if sound { feel.play(.focusTick, intensity: 0.6) }
        engine.unlockFocusExposure()
    }

    // MARK: shutter holds

    func beginSignatureHold() {
        holdWork?.cancel()
        holdConsumed = false
        let behavior = HoldBehavior.of(signature)
        guard behavior != .none, engine.mode == .photo, countdown == nil else { return }
        let w = DispatchWorkItem { [weak self] in self?.holdReached(behavior) }
        holdWork = w
        let delay: Double = behavior == .halfPressLock ? 0.35 : (behavior == .burst ? 0.45 : 0.6)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
    }

    private func holdReached(_ b: HoldBehavior) {
        guard shutterDown else { return }
        holding = true
        switch b {
        case .none: break
        case .halfPressLock:
            if !aeafLocked { lockAEAF(at: nil) }
        case .heartbeat:
            holdConsumed = true
            feel.hapticOnly(.knob, intensity: 1)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in self?.feel.hapticOnly(.knob, intensity: 0.7) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.62) { [weak self] in
                guard let self else { return }
                self.feel.play(.like)
                self.fireShutter()
                self.holding = false
            }
        case .burst:
            guard shotMode == .single, settings.timer == 0, !(settings.filmPack && packLeft == 0) else { return }
            holdConsumed = true
            burstCount = 0
            fireShutter()
            burstCount = 1
            burstTimer?.invalidate()
            burstTimer = Timer.scheduledTimer(withTimeInterval: 0.34, repeats: true) { [weak self] t in
                guard let self, self.shutterDown, self.burstCount < 6 else { t.invalidate(); return }
                if self.settings.filmPack && self.packLeft == 0 { t.invalidate(); return }
                self.burstCount += 1
                self.fireShutter()
            }
        case .longHold:
            feel.hapticOnly(.printSlide, intensity: 0.5)
        }
    }

    /// Returns true when the hold already took the shot(s).
    func endSignatureHold() -> Bool {
        holdWork?.cancel()
        holdWork = nil
        burstTimer?.invalidate()
        burstTimer = nil
        let consumed = holdConsumed
        holdConsumed = false
        if holding && HoldBehavior.of(signature) == .longHold { feel.play(.whoosh, intensity: 0.6) }
        holding = false
        return consumed
    }
}

// MARK: - signature layer on the body

/// The visible half of each signature: small moving objects on the body that react to the shutter, the gyro, the
/// timer or a touch. Drawn above the deck, below the controls' own hit areas (only a few parts take touches).
struct SignatureLayer: View {
    let k: CGFloat
    let map: (CGRect) -> CGRect
    let places: [Control: CGRect]
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var store: WorldStore
    @ObservedObject private var sheen = Sheen.shared
    @State private var kick = 0.0
    @State private var beat = false
    @State private var drops: [CGPoint] = SignatureLayer.seedDrops()
    @State private var leverSwing = 0.0
    @State private var record = false
    @State private var ripple: CGPoint?
    @State private var hints = false

    var body: some View {
        let w = store.world
        let c = PartColors(store)
        let bodyR = map(VariantGeometry.body)
        ZStack(alignment: .topLeading) {
            switch w.parts.signature {
            case .wobbleAntenna:
                antenna(c, bodyR)
            case .tiltCrown, .tasselSway:
                swinger(c, bodyR, crown: w.parts.signature == .tiltCrown)
            case .strobeBeat:
                strobe(c, bodyR)
            case .wipeRain:
                rain(bodyR)
            case .advanceLever:
                advance(c, bodyR)
            case .jukeboxDrop:
                jukebox(c)
            case .iftarGlow:
                iftar(c)
            case .patternReveal:
                pattern(c, bodyR)
            case .constellationDial:
                constellation(c)
            case .porcelainTink:
                tink(bodyR)
            case .letterpressHints:
                letterpress(c)
            default:
                EmptyView()
            }
            if model.holding { holdHalo(c) }
        }
        .accessibilityHidden(true)
        .onChange(of: model.flashBurst) { _, _ in
            withAnimation(.spring(response: 0.18, dampingFraction: 0.25)) { kick += 1 }
            if w.parts.signature == .advanceLever {
                leverSwing = 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    model.feel.play(.leverWind, intensity: 0.7)
                    withAnimation(.spring(response: 0.5, dampingFraction: 0.55)) { leverSwing = 0 }
                }
            }
        }
        .onChange(of: model.lookIndex) { _, _ in
            guard w.parts.signature == .jukeboxDrop else { return }
            record = true
            model.feel.play(.lensClunk, intensity: 0.6)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { withAnimation(.easeOut(duration: 0.3)) { record = false } }
        }
        .onAppear { if w.parts.signature == .letterpressHints { showHints() } }
        .onChange(of: w.id) { _, _ in if store.world.parts.signature == .letterpressHints { showHints() } }
    }

    // Funny: the antenna wobbles on every shot (spring with low damping) and when you flick it.
    private func antenna(_ c: PartColors, _ r: CGRect) -> some View {
        let wob = sin(kick * 2.4) * 16
        return Capsule().fill(LinearGradient(colors: [Color(white: 0.92), Color(white: 0.6)], startPoint: .leading, endPoint: .trailing))
            .frame(width: 4 * k, height: 54 * k)
            .overlay(alignment: .top) { Circle().fill(c.lens.color).frame(width: 12 * k, height: 12 * k).offset(y: -6 * k).shadow(color: .black.opacity(0.3), radius: 1, y: 1) }
            .rotationEffect(.degrees(-12 + wob), anchor: .bottom)
            .frame(width: 44 * k, height: 66 * k)
            .contentShape(Rectangle())
            .onTapGesture {
                model.feel.play(.pop)
                withAnimation(.spring(response: 0.2, dampingFraction: 0.2)) { kick += 1 }
            }
            .position(x: r.minX + 96 * k, y: r.minY - 28 * k)
    }

    // Royal: the crown tilts with the phone; Graduation: the tassel sways with the phone and on each shot.
    private func swinger(_ c: PartColors, _ r: CGRect, crown: Bool) -> some View {
        let roll = Double(sheen.tilt.width) * (crown ? 10 : 22) + sin(kick * 2) * (crown ? 3 : 10)
        return Group {
            if crown {
                Image(systemName: "crown.fill").font(.system(size: 26 * k))
                    .foregroundStyle(LinearGradient(colors: [c.trim.tone(0.35).color, c.trim.tone(-0.3).color], startPoint: .top, endPoint: .bottom))
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 2)
                    .rotationEffect(.degrees(roll), anchor: .bottom)
                    .position(x: r.midX, y: r.minY - 12 * k)
            } else {
                VStack(spacing: 0) {
                    Rectangle().fill(c.trim.color).frame(width: 2 * k, height: 30 * k)
                    Capsule().fill(LinearGradient(colors: [c.trim.tone(0.25).color, c.trim.tone(-0.2).color], startPoint: .top, endPoint: .bottom))
                        .frame(width: 10 * k, height: 24 * k)
                }
                .rotationEffect(.degrees(roll), anchor: .top)
                .animation(.spring(response: 0.6, dampingFraction: 0.35), value: roll)
                .position(x: r.maxX + 5 * k, y: r.minY + 60 * k)
            }
        }
        .allowsHitTesting(false)
    }

    // Party: the bulbs pulse on a 120 BPM beat; each shot is a coloured strobe.
    private func strobe(_ c: PartColors, _ r: CGRect) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { t in
            let on = Int(t.date.timeIntervalSinceReferenceDate * 2) % 2 == 0
            HStack(spacing: 16 * k) {
                ForEach(0..<9, id: \.self) { i in
                    Circle().fill(((i % 2 == 0) == on ? c.lens : c.trim).color)
                        .frame(width: 7 * k, height: 7 * k)
                        .shadow(color: ((i % 2 == 0) == on ? c.lens : c.trim).color, radius: 5)
                }
            }
            .position(x: r.midX, y: r.minY + 10 * k)
        }
        .allowsHitTesting(false)
    }

    // Sad: raindrops sit on the body; wipe them away with a finger, they come back slowly.
    private func rain(_ r: CGRect) -> some View {
        let band = CGRect(x: r.minX + 60 * k, y: r.minY + 2 * k, width: r.width - 120 * k, height: 20 * k)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(drops.enumerated()), id: \.offset) { _, d in
                Capsule().fill(LinearGradient(colors: [Color.white.opacity(0.75), Color.white.opacity(0.15)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 3.5 * k, height: 6 * k)
                    .position(x: r.minX + d.x * r.width, y: r.minY + d.y * r.height)
            }
            Color.clear.contentShape(Rectangle())
                .frame(width: r.width - 120 * k, height: 22 * k)
                .position(x: r.midX, y: band.midY)
                .gesture(DragGesture(minimumDistance: 4).onChanged { v in
                    let x = (v.location.x - r.minX) / r.width
                    let before = drops.count
                    drops.removeAll { abs($0.x - x) < 0.06 }
                    if drops.count < before { model.feel.hapticOnly(.focusTick, intensity: 0.5) }
                }.onEnded { _ in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 6) { withAnimation(.easeIn(duration: 1.2)) { drops = Self.seedDrops() } }
                })
        }
    }

    static func seedDrops() -> [CGPoint] {
        var out: [CGPoint] = []
        for i in 0..<14 {
            let x: Double = 0.2 + Double((i * 37) % 60) / 100
            let y: Double = 0.01 + Double((i * 13) % 5) / 250
            out.append(CGPoint(x: x, y: y))
        }
        return out
    }

    // Nostalgia: the film-advance lever on the top right swings after each shot and ratchets back.
    private func advance(_ c: PartColors, _ r: CGRect) -> some View {
        Capsule().fill(LinearGradient(colors: [Color(white: 0.88), Color(white: 0.55)], startPoint: .top, endPoint: .bottom))
            .frame(width: 46 * k, height: 8 * k)
            .overlay(alignment: .leading) { Circle().fill(Color(white: 0.4)).frame(width: 12 * k, height: 12 * k) }
            .rotationEffect(.degrees(-leverSwing * 38), anchor: .leading)
            .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1.5)
            .position(x: r.maxX - 86 * k, y: r.minY - 3 * k)
            .allowsHitTesting(false)
    }

    // Berry: a record drops onto the look selector when the look changes.
    @ViewBuilder private func jukebox(_ c: PartColors) -> some View {
        if let lr = places[.look] {
            let r = map(lr)
            ZStack {
                Circle().fill(Color.black)
                Circle().inset(by: 4 * k).stroke(Color.white.opacity(0.12), lineWidth: 0.6)
                Circle().inset(by: 9 * k).stroke(Color.white.opacity(0.10), lineWidth: 0.6)
                Circle().fill(c.lens.color).frame(width: 12 * k, height: 12 * k)
            }
            .frame(width: 40 * k, height: 40 * k)
            .rotationEffect(.degrees(record ? 360 : 0))
            .offset(y: record ? 0 : -60 * k)
            .opacity(record ? 1 : 0)
            .animation(.spring(response: 0.35, dampingFraction: 0.6), value: record)
            .position(x: r.midX, y: r.minY - 18 * k)
            .allowsHitTesting(false)
        }
    }

    // Ramadan: the lantern shutter glows warmer after sunset (18:00 to 05:00 local time).
    @ViewBuilder private func iftar(_ c: PartColors) -> some View {
        if let sr = places[.shutter] {
            let r = map(sr)
            let h = Calendar.current.component(.hour, from: Date())
            let night = h >= 18 || h < 5
            Circle().fill(RadialGradient(colors: [Color(red: 1, green: 0.78, blue: 0.4).opacity(night ? 0.55 : 0.18), .clear], center: .center, startRadius: 2, endRadius: r.width * 0.8))
                .frame(width: r.width * 1.6, height: r.width * 1.6)
                .scaleEffect(beat ? 1.06 : 0.96)
                .animation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true), value: beat)
                .onAppear { beat = true }
                .position(x: r.midX, y: r.midY)
                .allowsHitTesting(false)
        }
    }

    // Eid: a geometric pattern on the body's sides appears as the phone tilts (light catching an engraving).
    private func pattern(_ c: PartColors, _ r: CGRect) -> some View {
        let a = min(0.5, 0.08 + abs(Double(sheen.tilt.width)) * 0.45)
        return ZStack(alignment: .topLeading) {
            ForEach(0..<2, id: \.self) { side in
                Canvas { ctx, s in
                    let step: CGFloat = 18 * k
                    var y: CGFloat = step / 2
                    while y < s.height {
                        var p = Path()
                        for i in 0..<8 {
                            let ang = Double(i) / 8 * 2 * .pi
                            let rr = (i % 2 == 0 ? 7 : 3) * k
                            let pt = CGPoint(x: s.width / 2 + cos(ang) * rr, y: y + sin(ang) * rr)
                            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                        }
                        p.closeSubpath()
                        ctx.stroke(p, with: .color(c.trim.tone(0.4).color), lineWidth: 0.7)
                        y += step
                    }
                }
                .frame(width: 18 * k, height: 380 * k)
                .position(x: side == 0 ? r.minX + 12 * k : r.maxX - 12 * k, y: r.minY + 240 * k)
            }
        }
        .opacity(a)
        .allowsHitTesting(false)
    }

    // Mystery: stars around the look selector light up to the current look.
    @ViewBuilder private func constellation(_ c: PartColors) -> some View {
        if let lr = places[.look] {
            let r = map(lr)
            let n = max(1, model.visibleLooks.count)
            ZStack {
                ForEach(0..<n, id: \.self) { i in
                    let a = Double(i) / Double(n) * 2 * .pi - .pi / 2
                    StarShape().fill(i <= model.lookIndex ? c.lens.color : Color.white.opacity(0.25))
                        .frame(width: 5 * k, height: 5 * k)
                        .shadow(color: i <= model.lookIndex ? c.lens.color : .clear, radius: 3)
                        .offset(x: cos(a) * r.width * 0.62, y: sin(a) * r.width * 0.62)
                }
            }
            .position(x: r.midX, y: r.midY)
            .animation(.easeOut(duration: 0.25), value: model.lookIndex)
            .allowsHitTesting(false)
        }
    }

    // Lilac: tap the porcelain body for a tiny "tink" and a ripple.
    private func tink(_ r: CGRect) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle())
                .frame(width: r.width - 120 * k, height: 24 * k)
                .position(x: r.midX, y: r.minY + 14 * k)
                .onTapGesture { p in
                    model.feel.play(.chime, intensity: 0.45)
                    ripple = p
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { ripple = nil }
                }
            if let p = ripple {
                Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1.2)
                    .frame(width: 30 * k, height: 30 * k)
                    .position(p)
                    .transition(.scale(scale: 0.2).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.45), value: ripple)
    }

    // Cream: on the first launches, debossed hints next to the controls (letterpress), fading after 4 s.
    @ViewBuilder private func letterpress(_ c: PartColors) -> some View {
        if hints {
            ForEach([(Control.shutter, "PRESS"), (.look, "TURN"), (.album, "PRINTS"), (.pro, "PULL")], id: \.1) { item in
                if let pr = places[item.0] {
                    let r = map(pr)
                    Text(verbatim: item.1).font(W.font(8, .bold)).tracking(2)
                        .foregroundStyle(c.ink.color.opacity(0.55))
                        .shadow(color: .white.opacity(0.5), radius: 0, y: 0.6)
                        .position(x: r.midX, y: r.minY - 7 * k)
                        .transition(.opacity)
                }
            }
            .allowsHitTesting(false)
        }
    }

    private func showHints() {
        let key = "sig.letterpress.count"
        let n = UserDefaults.standard.integer(forKey: key)
        guard n < 3 || LaunchArgs.uiTesting else { return }
        UserDefaults.standard.set(n + 1, forKey: key)
        withAnimation(.easeIn(duration: 0.4)) { hints = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { withAnimation(.easeOut(duration: 0.8)) { hints = false } }
    }

    // While a hold signature runs: a soft accent halo around the shutter (heartbeat pulses).
    @ViewBuilder private func holdHalo(_ c: PartColors) -> some View {
        if let sr = places[.shutter] {
            let r = map(sr)
            Circle().strokeBorder(c.lens.color.opacity(0.8), lineWidth: 3 * k)
                .frame(width: min(r.width, r.height) * 1.12, height: min(r.width, r.height) * 1.12)
                .scaleEffect(beat ? 1.08 : 0.98)
                .animation(.easeInOut(duration: 0.3).repeatForever(autoreverses: true), value: beat)
                .onAppear { beat = true }
                .position(x: r.midX, y: r.midY)
                .allowsHitTesting(false)
        }
    }
}

// MARK: - per-world PRO drawer openings (SPEC §6.6)

/// How a world's PRO drawer arrives. Contents are the same everywhere; only the motion and hinge differ.
enum DrawerOpening {
    case slide      // Machined Deck (bar): straight up on rails
    case print      // tab: rises like a print leaving the slot, slight scale
    case lid        // Love, Royal, Engagement: a ring-box lid hinged at its bottom edge
    case curtain    // tassel: drops open like a theatre curtain from the top
    case coinFlap   // arcade coin flap: swings up on a bottom hinge, fast
    case side       // band lever: slides in from the right edge
    case unfurl     // ribbon: unrolls upward from the bottom
    case bounce     // bead / chain / spider thread: pulled up on a spring, overshoots

    static func of(_ w: ThemeWorld) -> DrawerOpening {
        switch w.parts.signature {
        case .ringBoxLid, .heartbeatHold, .tiltCrown: return .lid
        default: break
        }
        switch w.parts.pro {
        case .bar: return .slide
        case .tab: return .print
        case .coinflap: return .coinFlap
        case .bandlever: return .side
        case .ribbon: return .unfurl
        case .tassel: return .curtain
        case .bead, .chain, .spider: return .bounce
        }
    }

    var transition: AnyTransition {
        switch self {
        case .slide: return .move(edge: .bottom).combined(with: .opacity)
        case .print: return .modifier(active: DrawerFX(y: 120, scale: 0.9, opacity: 0), identity: DrawerFX())
        case .lid: return .modifier(active: DrawerFX(hinge: -88, anchor: .bottom, opacity: 0.2), identity: DrawerFX())
        case .curtain: return .modifier(active: DrawerFX(scaleY: 0.02, anchor: .top, opacity: 0.4), identity: DrawerFX())
        case .coinFlap: return .modifier(active: DrawerFX(hinge: 90, anchor: .bottom, opacity: 0), identity: DrawerFX())
        case .side: return .move(edge: .trailing).combined(with: .opacity)
        case .unfurl: return .modifier(active: DrawerFX(scaleY: 0.05, anchor: .bottom, opacity: 0.3), identity: DrawerFX())
        case .bounce: return .modifier(active: DrawerFX(y: 300, opacity: 1), identity: DrawerFX())
        }
    }

    /// The spring for this opening (the bouncy ones overshoot on purpose).
    func animation(_ w: ThemeWorld) -> Animation {
        let s = w.parts.spring
        switch self {
        case .bounce: return .spring(response: 0.5, dampingFraction: 0.55)
        case .coinFlap: return .spring(response: 0.28, dampingFraction: 0.7)
        case .lid: return .spring(response: 0.55, dampingFraction: 0.72)
        case .curtain, .unfurl: return .spring(response: 0.48, dampingFraction: 0.82)
        default: return .spring(response: s.response, dampingFraction: s.damping)
        }
    }
}

struct DrawerFX: ViewModifier {
    var y: CGFloat = 0
    var scale: CGFloat = 1
    var scaleY: CGFloat = 1
    var hinge: Double = 0
    var anchor: UnitPoint = .center
    var opacity: Double = 1
    func body(content: Content) -> some View {
        content
            .scaleEffect(x: scale, y: scale * scaleY, anchor: anchor)
            .rotation3DEffect(.degrees(hinge), axis: (x: 1, y: 0, z: 0), anchor: anchor, perspective: 0.45)
            .offset(y: y)
            .opacity(opacity)
    }
}
