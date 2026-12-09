import SwiftUI

/// Lower plate, row 1: film-advance lever around the shutter release, depth-of-field button, PHOTO/CINE
/// switch, record LED, amber light meter and the AUTO/MAN toggle.
struct LowerDeckTop: View {
    let u: CGFloat
    let width: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            DOFButton(u: u).position(x: 194 * u, y: 24 * u)
            CineSwitch(u: u).position(x: 184 * u, y: 92 * u)
            RecordLED(u: u).position(x: width - 30 * u, y: 20 * u)
            LightMeter(u: u).position(x: width - 124 * u, y: 70 * u)
            ModeToggle(u: u).position(x: width - 30 * u, y: 76 * u)
            ShutterAssembly(u: u).position(x: 72 * u, y: 66 * u)
        }
        .frame(width: width, height: 122 * u)
    }
}

// MARK: shutter release + film-advance lever

struct ShutterAssembly: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    static let rest: Double = 44          // lever at rest, degrees (clockwise from 3 o'clock)
    static let stroke: Double = 125       // full stroke (lever swings up and away)

    @State private var angle: Double = ShutterAssembly.rest
    @State private var dragging = false
    @State private var lastRatchet: Double = 0

    var body: some View {
        let collar = 112 * u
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
        let len = 116 * u, thick = len * 120 / 330
        let pivot = 60.0 / 330.0
        return ZStack {
            ChromeArt(name: "lever_arm.png").frame(width: len, height: thick)
            Circle().fill(Color.white.opacity(0.001))
                .frame(width: 50 * u, height: 50 * u)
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
                let c = CGPoint(x: 56 * u, y: 56 * u)
                var a = screenAngle(v.location, c) * 180 / .pi
                if a > Self.rest + 60 { a -= 360 }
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
        let d = 74 * u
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

// MARK: depth-of-field button (opens the viewfinder aids)

struct DOFButton: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 6 * u) {
            Button { model.toggleAids() } label: { Circle().fill(Color.clear) }
                .buttonStyle(ChromeButtonStyle(size: 30 * u, lit: model.showAids, feel: .dof))
                .accessibilityIdentifier("btn.dof")
                .accessibilityLabel(L("a11y.aids"))
            VStack(alignment: .leading, spacing: 0) {
                EngravedLabel(text: "DEPTH OF FIELD", size: 8.5 * u)
                EngravedLabel(text: "PREVIEW · AIDS", size: 8.5 * u)
            }
        }
        .fixedSize()
    }
}

// MARK: PHOTO / CINE slide switch

struct CineSwitch: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let video = engine.mode == .video
        let w = 70 * u, h = 22 * u
        VStack(spacing: 3 * u) {
            ZStack(alignment: video ? .trailing : .leading) {
                Capsule().fill(RetroColor.gasket)
                    .overlay(Capsule().strokeBorder(LinearGradient(stops: ChromeGradient.stops, startPoint: .top, endPoint: .bottom),
                                                    lineWidth: 2 * u))
                    .shadow(color: .black.opacity(0.6), radius: 1.5, y: 1)
                Art.view("toggle_bat.png").resizable()
                    .frame(width: 30 * u, height: 18 * u)
                    .padding(.horizontal, 3 * u)
                    .shadow(color: .black.opacity(0.5), radius: 1.5, y: 1)
            }
            .frame(width: w, height: h)
            HStack {
                EngravedLabel(text: "PHOTO", size: 8 * u, color: video ? nil : RetroColor.amber)
                Spacer()
                EngravedLabel(text: "CINE", size: 8 * u, color: video ? RetroColor.recRed : nil)
            }
            .frame(width: w)
        }
        .animation(.interpolatingSpring(stiffness: 420, damping: 22), value: video)
        .contentShape(Rectangle())
        .onTapGesture { model.setMode(video ? .photo : .video) }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("switch.capture")
        .accessibilityLabel(L("a11y.capture"))
        .accessibilityValue(video ? L("mode.video") : L("mode.photo"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.setMode(video ? .photo : .video) }
    }
}

// MARK: record LED (a battery-check style lamp)

struct RecordLED: View {
    let u: CGFloat
    @EnvironmentObject var engine: CameraEngine
    @State private var pulse = false

    var body: some View {
        let on = engine.isRecording
        HStack(spacing: 5 * u) {
            EngravedLabel(text: "REC", size: 8.5 * u)
            ZStack {
                Art.view("button_small.png").resizable().frame(width: 20 * u, height: 20 * u)
                Circle()
                    .fill(RadialGradient(colors: on ? [Color(red: 1, green: 0.55, blue: 0.45), RetroColor.recRed, Color(red: 0.4, green: 0.02, blue: 0.02)]
                                              : [Color(red: 0.45, green: 0.12, blue: 0.08), Color(red: 0.16, green: 0.03, blue: 0.02)],
                                         center: UnitPoint(x: 0.4, y: 0.35), startRadius: 0, endRadius: 6 * u))
                    .frame(width: 11 * u, height: 11 * u)
                    .shadow(color: on ? RetroColor.recRed.opacity(pulse ? 1 : 0.5) : .clear, radius: on ? 7 * u : 0)
                    .opacity(on ? (pulse ? 1 : 0.65) : 1)
            }
        }
        .onChange(of: on) { _, v in
            if v { withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { pulse = true } } else { pulse = false }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("led.rec")
        .accessibilityLabel(L("a11y.recLamp"))
        .accessibilityValue(on ? L("a11y.on") : L("a11y.off"))
    }
}

// MARK: amber analog light meter

struct LightMeter: View {
    let u: CGFloat
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let w = 134 * u, h = w * 210 / 420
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
        let w = 38 * u, h = w * 2
        let man = engine.manual
        ZStack {
            ChromeArt(name: "toggle_plate.png").frame(width: w, height: h)
            VStack {
                Text(verbatim: "AUTO").font(Engrave.font(8.5 * u, .bold)).foregroundStyle(man ? Color(white: 0.25) : RetroColor.engraveRed)
                Spacer()
                Text(verbatim: "MAN").font(Engrave.font(8.5 * u, .bold)).foregroundStyle(man ? RetroColor.engraveRed : Color(white: 0.25))
            }
            .padding(.vertical, 5 * u)
            .frame(height: h)
            Art.view("toggle_bat.png").resizable()
                .frame(width: 24 * u, height: 19 * u)
                .shadow(color: .black.opacity(0.6), radius: 2, y: 2)
                .offset(y: man ? 13 * u : -13 * u)
                .animation(.interpolatingSpring(stiffness: 520, damping: 20), value: man)
        }
        .frame(width: w, height: h)
        .contentShape(Rectangle())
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
