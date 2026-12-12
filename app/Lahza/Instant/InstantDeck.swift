import SwiftUI
import UIKit

// Build 66 (owner 2026-12-12 02:10, picked bottom layout 3b "Instant Deck" with the photo-well album):
// a machined deck under the viewfinder: the print slot right under the window, a row of CAPTURE (photo/video) and
// CAMERA (back/selfie) slide switches with SHOTS counter + TIMER key, then the big ALBUM photo well (latest print
// under glass, count jewel), the look selector and the big shutter, and the N° plate + wide PRO pull bar at the
// bottom. A new anodised "lahza" badge with a dark window and a green jewel light sits on top of the body.
//
// Speed / heat: the deck, its accent parts and the badge are pre-rendered 3D (tools in work/lahza/b66,
// render_deck.py: raytraced heightfield, real materials, light and shadows) as two layers each: a neutral one and
// an accent one that is multiplied by the camera's accent colour, so one render serves all 29 cameras. Each static
// stack is flattened into one Metal layer; only moving parts (switch knobs, the look knob, the pressed shutter) and
// live text are drawn live. No live blur or shadow sits over the preview.

enum DeckArt {
    static let names = ["deck_base", "deck_acc", "dial_base", "dial_acc", "puck_base", "puck_acc",
                        "shutterdn_base", "shutterdn_acc", "badge_base", "badge_acc"]
    /// Plate px of padding (baked drop shadow) around the deck and badge images.
    static let deckPad: CGFloat = 40
    static let badgePad: CGFloat = 16
    static let badgePlate = CGSize(width: 452, height: 104)

    static func image(_ n: String) -> UIImage? { Art.image("\(n).webp") }

    /// Decode every deck layer once, off the main thread (they are shared by all 29 cameras).
    static func prewarm() {
        DispatchQueue.global(qos: .userInitiated).async {
            for n in names {
                let f = "\(n).webp"
                if Art.cached(f) == nil, let i = Art.decode(f) { Art.store(i, f) }
            }
        }
    }
}

/// One deck layer; the accent layer takes the camera's accent colour.
private struct DeckLayer: View {
    let name: String
    var tint: Color? = nil
    var body: some View {
        if let i = DeckArt.image(name) {
            if let tint {
                Image(uiImage: i).resizable().interpolation(.high).colorMultiply(tint)
            } else {
                Image(uiImage: i).resizable().interpolation(.high)
            }
        } else {
            Color.clear
        }
    }
}

/// A neutral + accent pair, flattened.
private struct DeckPair: View {
    let name: String
    let accent: Color
    var body: some View {
        ZStack {
            DeckLayer(name: "\(name)_base")
            DeckLayer(name: "\(name)_acc", tint: accent)
        }
        .drawingGroup()
    }
}

/// The whole deck: static plate (flattened, redrawn only when the camera changes) + live parts.
struct InstantDeck: View {
    let lay: BodyLayout
    @EnvironmentObject var themeStore: ThemeStore
    @EnvironmentObject var model: AppModel
    @Environment(\.lahzaShowcase) private var showcase

    var body: some View {
        if let d = lay.deck {
            let k = d.width / BodyLayout.deckPlate.width
            let pad = DeckArt.deckPad * k
            let accent = Deck.accent
            let _ = themeStore.revision
            ZStack(alignment: .topLeading) {
                DeckPair(name: "deck", accent: accent)
                    .frame(width: d.width + 2 * pad, height: d.height + 2 * pad)
                    .position(x: d.midX, y: d.midY)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                DeckSlotTap(lay: lay)
                DeckSwitch(kind: .capture, rect: CGRect(origin: CGPoint(x: lay.modeCenter.x - lay.modeSize.width / 2, y: lay.modeCenter.y - lay.modeSize.height / 2), size: lay.modeSize), k: k, accent: accent)
                DeckSwitch(kind: .camera, rect: CGRect(origin: CGPoint(x: lay.flipCenter.x - lay.flipSize.width / 2, y: lay.flipCenter.y - lay.flipSize.height / 2), size: lay.flipSize), k: k, accent: accent)
                DeckCounter(rect: lay.counterRect, k: k)
                DeckTimer(rect: lay.timerRect, k: k)
                DeckWell(lay: lay, k: k)
                DeckDial(lay: lay, k: k, accent: accent, rotor: model.lookRotor)
                DeckShutter(lay: lay, k: k, accent: accent)
                DeckPlaque(rect: lay.plaqueRect, k: k)
                DeckProBar(lay: lay, k: k, accent: accent)
            }
            .frame(width: lay.size.width, height: lay.size.height, alignment: .topLeading)
            .allowsHitTesting(!showcase)
            .onAppear { DeckArt.prewarm() }
        }
    }
}

// MARK: - badge

/// The anodised "lahza" badge at the top of the body (dark window, cream letters, green jewel = ready light).
struct DeckBadge: View {
    let lay: BodyLayout
    @EnvironmentObject var themeStore: ThemeStore
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @State private var dim = false

    var body: some View {
        let W = lay.body.width
        let w = 0.40 * W
        let k = w / DeckArt.badgePlate.width
        let h = DeckArt.badgePlate.height * k
        let pad = DeckArt.badgePad * k
        let _ = themeStore.revision
        let ready = engine.running && !engine.capturing
        let blinking = model.countdown != nil
        ZStack(alignment: .topLeading) {
            DeckPair(name: "badge", accent: Deck.accent)
                .frame(width: w + 2 * pad, height: h + 2 * pad)
            // the jewel is lit in the render; it dims when the camera is not ready, and blinks amber in a countdown
            Circle()
                .fill(blinking ? Color(red: 1.0, green: 0.72, blue: 0.25).opacity(dim ? 0.15 : 0.85) : Color.black.opacity(ready ? 0 : 0.55))
                .frame(width: 21 * k, height: 21 * k)
                .position(x: pad + 52 * k, y: pad + h / 2)
        }
        .frame(width: w + 2 * pad, height: h + 2 * pad, alignment: .topLeading)
        .position(x: lay.body.midX, y: RealSkin.y(0.052, lay))
        .allowsHitTesting(false)
        .onChange(of: blinking) { _, b in
            if b { withAnimation(.easeInOut(duration: 0.25).repeatForever(autoreverses: true)) { dim = true } }
            else { withAnimation(nil) { dim = false } }
        }
        .accessibilityElement()
        .accessibilityIdentifier("body.ready")
        .accessibilityLabel(Text(verbatim: "Ready light"))
        .accessibilityValue(blinking ? "timer" : (ready ? "ready" : "off"))
    }
}

// MARK: - parts

/// Tap the print slot to open the album (as before).
private struct DeckSlotTap: View {
    let lay: BodyLayout
    @EnvironmentObject var model: AppModel
    var body: some View {
        Color.clear
            .frame(width: lay.slot.width, height: max(44, lay.slot.height))
            .contentShape(Capsule())
            .onTapGesture { MainLag.shared.mark("roll"); model.feel.play(.albumOpen); model.showRoll = true }
            .position(x: lay.slot.midX, y: lay.slot.midY)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("slot.print")
            .accessibilityLabel(Text(verbatim: "Album"))
            .accessibilityHint(Text(verbatim: "Opens your prints"))
            .accessibilityAddTraits(.isButton)
    }
}

/// CAPTURE (photo / video) and CAMERA (back / selfie): a machined rail with a knurled accent knob that slides.
private struct DeckSwitch: View {
    enum Kind { case capture, camera }
    let kind: Kind
    let rect: CGRect
    let k: CGFloat
    let accent: Color
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let r = rect.height / 2
        let right: Bool = kind == .capture ? engine.mode == .video : model.isFront
        let icon: String = kind == .capture ? (right ? "video.fill" : "camera.fill") : (right ? "person.fill" : "camera.fill")
        let knobD = 90 * k
        let locked = kind == .capture && engine.isRecording
        ZStack(alignment: .topLeading) {
            ZStack {
                DeckPair(name: "puck", accent: accent)
                    .frame(width: knobD, height: knobD)
                Image(systemName: icon)
                    .font(.system(size: 30 * k, weight: .semibold))
                    .foregroundStyle(Color(white: 0.12).opacity(0.85))
                    .rotationEffect(.degrees(model.iconAngle))
                if kind == .capture && right {
                    Circle().fill(Color(red: 0.93, green: 0.16, blue: 0.14))
                        .frame(width: 12 * k, height: 12 * k)
                        .offset(x: 19 * k, y: -19 * k)
                }
            }
            .frame(width: knobD, height: knobD)
            .position(x: right ? rect.width - r : r, y: r)
        }
        .frame(width: rect.width, height: rect.height, alignment: .topLeading)
        .animation(.spring(response: 0.24, dampingFraction: 0.7), value: right)
        .opacity(locked || (kind == .camera && model.frontIndex == nil) ? 0.6 : 1)
        // 44 pt hit target round the rail
        .frame(width: max(44, rect.width), height: max(44, rect.height))
        .contentShape(Rectangle())
        .onTapGesture { act() }
        .position(x: rect.midX, y: rect.midY)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier(kind == .capture ? "switch.capture" : "toggle.flip")
        .accessibilityLabel(kind == .capture ? (right ? L("mode.video") : L("mode.photo")) : L("a11y.flip"))
        .accessibilityValue(kind == .capture ? (right ? L("mode.video") : L("mode.photo")) : (right ? L("flip.selfie") : L("flip.back")))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { act() }
    }

    private func act() {
        switch kind {
        case .capture:
            guard !engine.isRecording else { model.feel.play(.error); return }
            MainLag.shared.mark("toggle")
            model.setMode(engine.mode == .video ? .photo : .video)
        case .camera:
            model.flipCamera()
        }
    }
}

/// SHOTS: today's prints on three printed drums.
private struct DeckCounter: View {
    let rect: CGRect
    let k: CGFloat
    @EnvironmentObject var roll: RollStore
    @EnvironmentObject var model: AppModel

    var body: some View {
        let v = min(999, todayCount)
        let digits = Array(String(format: "%03d", v))
        let pad = 10 * k, gap = 6 * k
        let dw = (rect.width - 2 * pad - 2 * gap) / 3
        ZStack(alignment: .topLeading) {
            ForEach(0..<3, id: \.self) { i in
                Text(verbatim: String(digits[i]))
                    .font(.system(size: rect.height * 0.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Deck.cream)
                    .frame(width: dw, height: rect.height)
                    .offset(x: pad + CGFloat(i) * (dw + gap))
            }
        }
        .frame(width: rect.width, height: rect.height, alignment: .topLeading)
        .contentTransition(.numericText())
        .animation(.spring(response: 0.3), value: v)
        .frame(minWidth: 44, minHeight: 44)
        .background(A11yTarget())
        .position(x: rect.midX, y: rect.midY)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("body.counter")
        .accessibilityLabel(L("a11y.printsToday"))
        .accessibilityValue("\(todayCount)")
    }

    private var todayCount: Int {
        let start = Calendar.current.startOfDay(for: Date())
        var n = 0
        for it in roll.items {
            if it.date < start { break }
            n += 1
        }
        return n
    }
}

/// TIMER: a machined key; each press cycles off / 3 s / 10 s.
private struct DeckTimer: View {
    let rect: CGRect
    let k: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let s = settings.timer
        Button { model.cycleTimer() } label: {
            HStack(spacing: 8 * k) {
                Image(systemName: "timer").font(.system(size: 28 * k, weight: .semibold))
                Text(verbatim: s == 0 ? "OFF" : "\(s)s")
                    .font(.system(size: 25 * k, weight: .bold))
                    .tracking(2.5 * k)
                    .monospacedDigit()
            }
            .foregroundStyle(Color(white: 0.16).opacity(0.85))
            .shadow(color: Color.white.opacity(0.35), radius: 0, y: 0.6)
            .frame(width: rect.width, height: rect.height)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(depth: 1.2))
        .position(x: rect.midX, y: rect.midY)
        .accessibilityIdentifier("btn.timerMini")
        .accessibilityLabel(L("a11y.timer"))
        .accessibilityValue(s == 0 ? L("a11y.off") : "\(s)")
    }
}

/// ALBUM: the big photo well; the newest print lies under the glass, a jewel carries the count.
private struct DeckWell: View {
    let lay: BodyLayout
    let k: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var roll: RollStore

    var body: some View {
        let d = lay.albumD
        let inner = 204 * k
        let latest = roll.items.first(where: { !TimeCapsule.sealed($0) && $0.strip != true })
        Button {
            MainLag.shared.mark("roll")
            model.feel.play(.albumOpen)
            model.showRoll = true
        } label: {
            ZStack {
                ZStack {
                    if let it = latest {
                        WellPrint(image: roll.thumbnail(it), w: inner * 0.84)
                            .rotationEffect(.degrees(-3))
                    }
                    // the glass over the well: a soft diagonal reflection (static)
                    RoundedRectangle(cornerRadius: 16 * k, style: .continuous)
                        .fill(LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.02), Color.clear, Color.white.opacity(0.05)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                .frame(width: inner, height: inner)
                .clipShape(RoundedRectangle(cornerRadius: 16 * k, style: .continuous))
                .drawingGroup()
                if !roll.items.isEmpty {
                    Text(verbatim: "\(min(roll.items.count, 99))")
                        .font(.system(size: 23 * k, weight: .bold))
                        .monospacedDigit()
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(Deck.cream)
                        .frame(width: 40 * k, height: 40 * k)
                        .position(x: d - 16 * k, y: 16 * k)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: d, height: d)
            .contentShape(RoundedRectangle(cornerRadius: 34 * k, style: .continuous))
        }
        .buttonStyle(PressStyle(depth: 1.5))
        .position(lay.albumCenter)
        .accessibilityIdentifier("btn.roll")
        .accessibilityLabel(L("a11y.roll"))
        .accessibilityValue("\(model.frameCount)")
    }
}

/// An instant print lying in the well (cream card, picture, deeper chin).
private struct WellPrint: View {
    let image: UIImage?
    let w: CGFloat
    var body: some View {
        let side = w * 0.07
        VStack(spacing: 0) {
            ZStack {
                Color(red: 0.2, green: 0.19, blue: 0.18)
                if let i = image { Image(uiImage: i).resizable().scaledToFill() }
            }
            .frame(width: w - 2 * side, height: w - 2 * side)
            .clipped()
            .padding(.top, side)
            Spacer(minLength: 0)
        }
        .frame(width: w, height: w * 1.13)
        .background(RoundedRectangle(cornerRadius: 2).fill(Color(red: 0.93, green: 0.91, blue: 0.86)))
        .shadow(color: Color.black.opacity(0.35), radius: 0, x: 1, y: 2)
    }
}

/// The look selector: a knurled silver knob whose accent index points at the chosen look on the tick arc; the
/// look's name is engraved below. Turn it (drag round) or tap a side, as before.
private struct DeckDial: View {
    let lay: BodyLayout
    let k: CGFloat
    let accent: Color
    @ObservedObject var rotor: DetentRotor
    @EnvironmentObject var model: AppModel

    var body: some View {
        let d = lay.dialD
        let n = max(1, model.visibleLooks.count)
        let pos = rotor.position
        // the index walks the -150...150 arc, one look per step (wrapping when the rotor wraps)
        let frac: Double = n > 1 ? (pos.truncatingRemainder(dividingBy: Double(n)) + Double(n)).truncatingRemainder(dividingBy: Double(n)) / Double(n - 1) : 0.5
        let angle = -150 + 300 * min(1, frac)
        ZStack {
            DeckPair(name: "dial", accent: accent)
                .frame(width: 240 * k, height: 240 * k)
                .rotationEffect(.degrees(angle))
        }
        .frame(width: d, height: d)
        .rotary(model.lookRotor, degPerStep: 360.0 / Double(max(n, 8)), size: d)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("dial.look")
        .accessibilityLabel(L("control.look"))
        .accessibilityValue(model.look.name)
        .position(lay.dialCenter)
        .overlay(alignment: .topLeading) {
            Text(verbatim: model.look.name.uppercased())
                .font(.system(size: 22 * k, weight: .semibold))
                .tracking(3.2 * k)
                .foregroundStyle(Deck.cream)
                .shadow(color: Color.black.opacity(0.8), radius: 0, y: -0.6)
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(width: 300 * k)
                .position(lay.lookLabel)
                .opacity(model.drawerOpen ? 0 : 1)
                .accessibilityIdentifier("label.look")
                .allowsHitTesting(false)
        }
    }
}

/// The big shutter: rendered up in the deck; pressed, the rendered "in" button takes its place.
private struct DeckShutter: View {
    let lay: BodyLayout
    let k: CGFloat
    let accent: Color
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @State private var recPulse = false

    var body: some View {
        let d = lay.shutterD
        let down = model.shutterDown
        let video = engine.mode == .video
        let cap = 0.54 * d
        ZStack {
            if down {
                DeckPair(name: "shutterdn", accent: accent)
                    .frame(width: 320 * k, height: 320 * k)
            }
            if video {
                Circle().fill(RadialGradient(colors: [Color(red: 0.98, green: 0.5, blue: 0.45), Color(red: 0.7, green: 0.08, blue: 0.06)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: cap * 0.14))
                    .frame(width: cap * (engine.isRecording ? 0.24 : 0.18), height: cap * (engine.isRecording ? 0.24 : 0.18))
                    .shadow(color: engine.isRecording ? Clay.rec : .clear, radius: recPulse ? 8 : 2)
                    .offset(y: down ? 1 : 0)
            }
            if let c = model.countdown {
                Text(verbatim: "\(c)").font(.system(size: cap * 0.36, weight: .semibold, design: .monospaced)).foregroundStyle(Color.black.opacity(0.7))
            }
        }
        .frame(width: d, height: d)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in model.pressShutter() }
            .onEnded { v in
                let inside = hypot(v.location.x - d / 2, v.location.y - d / 2) < d * 0.75
                model.releaseShutter(fire: inside)
            })
        .onChange(of: engine.isRecording) { _, r in
            if r { withAnimation(.easeInOut(duration: 0.55).repeatForever()) { recPulse = true } } else { withAnimation(.linear(duration: 0)) { recPulse = false } }
        }
        .position(lay.shutterCenter)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("btn.shutter")
        .accessibilityLabel(video ? (engine.isRecording ? L("a11y.stop") : L("a11y.record")) : L("a11y.shutter"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.fireShutter() }
    }
}

/// The camera's model plate: "N°17" over "NIGHT", engraved into the silver plaque.
private struct DeckPlaque: View {
    let rect: CGRect
    let k: CGFloat
    @EnvironmentObject var themeStore: ThemeStore
    var body: some View {
        let t = themeStore.theme
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "N°\(t.number)")
                .font(.system(size: 19 * k, weight: .bold)).tracking(3 * k)
                .foregroundStyle(Color(red: 0.29, green: 0.29, blue: 0.31))
            Text(verbatim: t.name.uppercased())
                .font(.system(size: 34 * k, weight: .bold)).tracking(3 * k)
                .foregroundStyle(Color(red: 0.12, green: 0.12, blue: 0.13))
                .lineLimit(1).minimumScaleFactor(0.45)
        }
        .shadow(color: Color.white.opacity(0.55), radius: 0, y: 0.6)
        .frame(width: rect.width - 66 * k, alignment: .leading)
        .position(x: rect.minX + 34 * k + (rect.width - 66 * k) / 2, y: rect.midY)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("body.modelLabel")
        .accessibilityLabel("N°\(t.number) \(t.name)")
    }
}

/// The wide PRO pull bar: tap, or drag up / down, to open or close the drawer.
private struct DeckProBar: View {
    let lay: BodyLayout
    let k: CGFloat
    let accent: Color
    @EnvironmentObject var model: AppModel
    var body: some View {
        let r = lay.handle
        ZStack {
            if model.drawerOpen {
                // the engraved chevron turns over while the drawer is up
                Image(systemName: "chevron.down")
                    .font(.system(size: 15 * k, weight: .heavy))
                    .foregroundStyle(accent)
                    .padding(4 * k)
                    .background(Capsule().fill(Color(red: 0.29, green: 0.29, blue: 0.31)))
                    .offset(x: -46 * k)
            }
        }
        .frame(width: r.width, height: max(44, r.height))
        .contentShape(Rectangle().inset(by: -4))
        .onTapGesture { model.setDrawer(!model.drawerOpen) }
        .gesture(DragGesture(minimumDistance: 8).onEnded { v in
            if v.translation.height < -10 { model.setDrawer(true) }
            if v.translation.height > 10 { model.setDrawer(false) }
        })
        .position(x: r.midX, y: r.midY)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("drawer.handle")
        .accessibilityLabel(L("drawer.title"))
        .accessibilityValue(model.drawerOpen ? L("a11y.on") : L("a11y.off"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.setDrawer(!model.drawerOpen) }
    }
}
