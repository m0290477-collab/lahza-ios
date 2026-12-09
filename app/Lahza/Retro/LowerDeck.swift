import SwiftUI

/// Lower plate, row A (one row, equal gaps, same side margin as the rest of the body): shutter release
/// with its film-advance lever (the lever rests level, in its own reserved space), amber light meter,
/// PHOTO/CINE switch (with the REC lamp) and AUTO/MAN switch.
struct LowerDeckTop: View {
    let m: BodyMetrics

    var body: some View {
        let u = m.u
        HStack(alignment: .center, spacing: 0) {
            ShutterAssembly(u: u)
                .frame(width: ShutterAssembly.footprint(u), alignment: .leading)
            Spacer(minLength: 8 * u)
            LightMeter(u: u)
            Spacer(minLength: 8 * u)
            CineToggle(u: u)
            Spacer(minLength: 8 * u).frame(maxWidth: 16 * u)
            ModeToggle(u: u)
        }
        .padding(.horizontal, m.margin)
        .frame(width: m.width, height: m.rowA)
    }
}

// MARK: shutter release + film-advance lever

struct ShutterAssembly: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    static let rest: Double = 4           // lever at rest, degrees (clockwise from 3 o'clock): lies level
    static let stroke: Double = 115       // full stroke (lever swings up and away)
    static func collar(_ u: CGFloat) -> CGFloat { 88 * u }
    static func leverLength(_ u: CGFloat) -> CGFloat { 108 * u }
    static let pivot: CGFloat = 60.0 / 330.0
    /// Width the assembly needs at rest: collar half + the lever reaching out to its tip.
    static func footprint(_ u: CGFloat) -> CGFloat { collar(u) / 2 + leverLength(u) * (1 - pivot) + 2 * u }

    @State private var angle: Double = ShutterAssembly.rest
    @State private var dragging = false
    @State private var lastRatchet: Double = 0

    var body: some View {
        let collar = Self.collar(u)
        ZStack {
            lever
            RoundShadow().frame(width: collar * 1.1, height: collar * 1.1).offset(y: collar * 0.05)
            ChromeArt(name: "collar_shutter.png").frame(width: collar, height: collar)
            ShutterCap(u: u)
        }
        .frame(width: collar, height: collar)
        .coordinateSpace(name: "shutterAsm")
        .onChange(of: model.autoAdvance) { _, _ in autoWind() }
        .onChange(of: model.leverNudge) { _, _ in nudge() }
    }

    private var lever: some View {
        let len = Self.leverLength(u), thick = len * 120 / 330
        let pivot = Self.pivot
        return ZStack {
            ChromeArt(name: "lever_arm.png").frame(width: len, height: thick)
            Circle().fill(Color.white.opacity(0.001))
                .frame(width: 44 * u, height: 44 * u)
                .offset(x: len * (1 - pivot) - len / 2 - 6 * u)
                .gesture(leverDrag)
                .accessibilityElement()
                .accessibilityIdentifier("lever.advance")
                .accessibilityLabel(L("a11y.advance"))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { autoWind(complete: true) }
                .onTapGesture { autoWind(complete: true) }
        }
        .frame(width: len, height: thick)
        .rotationEffect(.degrees(angle), anchor: UnitPoint(x: pivot, y: 0.5))
        .offset(x: len * (0.5 - pivot))
        .shadow(color: .black.opacity(0.55), radius: 3 * u, x: 0, y: 3 * u)
    }

    private var leverDrag: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("shutterAsm"))
            .onChanged { v in
                let c = CGPoint(x: Self.collar(u) / 2, y: Self.collar(u) / 2)
                var a = screenAngle(v.location, c) * 180 / .pi
                if a > Self.rest + 120 { a -= 360 }
                let clamped = max(Self.rest - Self.stroke, min(Self.rest, a))
                if !dragging { dragging = true; lastRatchet = Self.rest }
                // a pawl clicks every 11 degrees of forward travel
                if lastRatchet - clamped >= 11 {
                    lastRatchet -= 11
                    model.feel.play(.leverRatchet, intensity: 0.8)
                } else if clamped - lastRatchet > 11 {
                    lastRatchet = clamped
                }
                angle = clamped
            }
            .onEnded { _ in
                dragging = false
                let done = (Self.rest - angle) / Self.stroke > 0.82
                withAnimation(.interpolatingSpring(stiffness: 260, damping: 15)) { angle = Self.rest }
                if done { model.leverStrokeCompleted() } else { model.feel.play(.endStop, intensity: 0.4) }
            }
    }

    /// Lever swings by itself (auto advance) or from a tap / accessibility action.
    private func autoWind(complete: Bool = false) {
        guard !dragging else { return }
        if complete { model.feel.play(.leverWind) }
        withAnimation(.easeIn(duration: 0.15)) { angle = Self.rest - Self.stroke }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            withAnimation(.interpolatingSpring(stiffness: 240, damping: 14)) { angle = Self.rest }
            if complete { model.leverStrokeCompleted() }
        }
    }

    private func nudge() {
        withAnimation(.easeOut(duration: 0.06)) { angle = Self.rest - 9 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.07) {
            withAnimation(.interpolatingSpring(stiffness: 400, damping: 10)) { angle = Self.rest }
        }
    }
}

/// The big chrome release: real press travel, red inlay ring in CINE.
struct ShutterCap: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let d = 60 * u
        let down = model.shutterDown
        ZStack {
            Circle().fill(Color.black.opacity(0.75)).frame(width: d * 0.98, height: d * 0.98)
                .blur(radius: down ? 1 : 3 * u).offset(y: down ? 1 : 3 * u)
            ChromeArt(name: engine.mode == .video ? "shutter_cap_rec.png" : "shutter_cap.png")
                .frame(width: d, height: d)
                .overlay(ChromeSheen(strength: 0.7).frame(width: d * 0.62, height: d * 0.62))
                .brightness(down ? -0.07 : 0)
                .scaleEffect(down ? 0.95 : 1)
                .offset(y: down ? 2 * u : 0)
            if engine.isRecording {
                Circle().stroke(RetroColor.recRed.opacity(0.9), lineWidth: 2.5 * u)
                    .frame(width: d * 1.08, height: d * 1.08)
                    .blur(radius: 1.5)
            }
        }
        .frame(width: d, height: d)
        .animation(.spring(response: 0.12, dampingFraction: 0.5), value: down)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in model.pressShutter() }
            .onEnded { v in
                let inside = hypot(v.location.x - d / 2, v.location.y - d / 2) < d * 0.85
                model.releaseShutter(fire: inside)
            })
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("btn.shutter")
        .accessibilityLabel(engine.mode == .video ? (engine.isRecording ? L("a11y.stop") : L("a11y.record")) : L("a11y.shutter"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.fireShutter() }
    }
}

// MARK: PHOTO / CINE switch (same chrome toggle plate as AUTO/MAN) with the REC lamp

struct CineToggle: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let video = engine.mode == .video
        TogglePlate(u: u, upLabel: "PHOTO", downLabel: "CINE", down: video, downColor: RetroColor.recRed, lamp: true)
            .onTapGesture { model.setMode(video ? .photo : .video) }
            .gesture(DragGesture(minimumDistance: 6).onEnded { v in
                if v.translation.height > 6 && !video { model.setMode(.video) }
                if v.translation.height < -6 && video { model.setMode(.photo) }
            })
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("switch.capture")
            .accessibilityLabel(L("a11y.capture"))
            .accessibilityValue(video ? L("mode.video") : L("mode.photo"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { model.setMode(video ? .photo : .video) }
            .overlay(alignment: .bottom) { RecordLED(u: u).offset(y: 13 * u) }
    }
}

/// Small lamp under the CINE switch: dark when idle, pulses red while recording.
struct RecordLED: View {
    let u: CGFloat
    @EnvironmentObject var engine: CameraEngine
    @State private var pulse = false

    var body: some View {
        let on = engine.isRecording
        HStack(spacing: 3 * u) {
        Circle()
            .fill(RadialGradient(colors: on ? [Color(red: 1, green: 0.55, blue: 0.45), RetroColor.recRed, Color(red: 0.4, green: 0.02, blue: 0.02)]
                                      : [Color(red: 0.40, green: 0.11, blue: 0.08), Color(red: 0.14, green: 0.03, blue: 0.02)],
                                 center: UnitPoint(x: 0.4, y: 0.35), startRadius: 0, endRadius: 4 * u))
            .frame(width: 7 * u, height: 7 * u)
            .overlay(Circle().strokeBorder(Color.black.opacity(0.6), lineWidth: 0.8))
            .shadow(color: on ? RetroColor.recRed.opacity(pulse ? 1 : 0.4) : .clear, radius: on ? 6 * u : 0)
            .opacity(on ? (pulse ? 1 : 0.7) : 1)
            Text(verbatim: "REC").font(Engrave.font(7 * u, .bold))
                .foregroundStyle(on ? RetroColor.recRed : Color.white.opacity(0.55))
        }
            .fixedSize()
            .onChange(of: on) { _, v in
                if v { withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { pulse = true } } else { pulse = false }
            }
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("led.rec")
            .accessibilityLabel(L("a11y.recLamp"))
            .accessibilityValue(on ? L("a11y.on") : L("a11y.off"))
    }
}

/// Chrome toggle plate with an engraved label at each end and a bat that flips between them.
struct TogglePlate: View {
    let u: CGFloat
    let upLabel: String
    let downLabel: String
    let down: Bool
    var downColor: Color = RetroColor.engraveRed
    var lamp = false

    var body: some View {
        let w = 34 * u, h = w * 2
        ZStack {
            ChromeArt(name: "toggle_plate.png").frame(width: w, height: h)
            VStack {
                Text(verbatim: upLabel).font(Engrave.font(8 * u, .bold))
                    .foregroundStyle(down ? Color(white: 0.3) : RetroColor.engraveRed)
                Spacer()
                Text(verbatim: downLabel).font(Engrave.font(8 * u, .bold))
                    .foregroundStyle(down ? downColor : Color(white: 0.3))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.vertical, 4.5 * u)
            .frame(width: w - 4 * u, height: h)
            Art.view("toggle_bat.png").resizable()
                .frame(width: 22 * u, height: 17 * u)
                .shadow(color: .black.opacity(0.6), radius: 2, y: 2)
                .offset(y: down ? 11 * u : -11 * u)
                .animation(.interpolatingSpring(stiffness: 520, damping: 20), value: down)
        }
        .frame(width: w, height: h)
        .contentShape(Rectangle())
    }
}

// MARK: amber analog light meter

struct LightMeter: View {
    let u: CGFloat
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let w = 118 * u, h = w * 210 / 420
        ZStack {
            MeterFace(ev: engine.meterEV, width: w * 0.885, height: h * 0.79)
            ChromeArt(name: "meter_frame.png").frame(width: w, height: h)
        }
        .frame(width: w, height: h)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("meter.light")
        .accessibilityLabel(L("a11y.meter"))
        .accessibilityValue(String(format: "%+.1f EV", engine.meterEV))
    }
}

struct MeterFace: View {
    let ev: Float
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let deg = Double(max(-2.4, min(2.4, ev))) / 2.4 * 50
        ZStack(alignment: .bottom) {
            Art.view("meter_face.png").resizable()
            // needle: pivot just below the bottom edge
            Capsule()
                .fill(LinearGradient(colors: [Color(red: 0.55, green: 0.05, blue: 0.03), Color(white: 0.06)], startPoint: .top, endPoint: .bottom))
                .frame(width: max(1.4, width * 0.012), height: height * 0.86)
                .offset(y: height * 0.02)
                .rotationEffect(.degrees(deg), anchor: .bottom)
                .shadow(color: .black.opacity(0.45), radius: 1.2, x: 1.5, y: 1.5)
                .animation(.interpolatingSpring(stiffness: 70, damping: 7), value: deg)
            Circle().fill(Color(white: 0.08)).frame(width: width * 0.07, height: width * 0.07).offset(y: width * 0.022)
            LinearGradient(colors: [Color.white.opacity(0.22), .clear, .clear, Color.white.opacity(0.06)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: height * 0.12, style: .continuous))
    }
}

// MARK: AUTO / MAN toggle switch

struct ModeToggle: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let man = engine.manual
        TogglePlate(u: u, upLabel: "AUTO", downLabel: "MAN", down: man)
            .onTapGesture { model.toggleManual() }
            .gesture(DragGesture(minimumDistance: 6).onEnded { v in
                if v.translation.height > 6 && !man { model.setManualMode(true, sound: true) }
                if v.translation.height < -6 && man { model.setManualMode(false, sound: true) }
            })
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(L("a11y.lever"))
            .accessibilityValue(man ? L("mode.manual") : L("mode.auto"))
            .accessibilityIdentifier("lever.mode")
            .accessibilityAction { model.toggleManual() }
    }
}
