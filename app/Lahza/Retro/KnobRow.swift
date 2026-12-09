import SwiftUI

/// Lower plate, row 2: lens barrel at the body edge, FOCUS knob, FILTER/FILM ring (the looks), SET knob.
struct KnobRow: View {
    let u: CGFloat
    let width: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            LensBarrel(u: u).position(x: 30 * u, y: 60 * u)
            FocusKnob(u: u).position(x: 102 * u, y: 54 * u)
            FilterRing(u: u).position(x: width / 2 + 10 * u, y: 60 * u)
            SetKnob(u: u).position(x: width - 74 * u, y: 54 * u)
        }
        .frame(width: width, height: 136 * u)
    }
}

// MARK: knobs

struct FocusKnob: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let d = 74 * u
        VStack(spacing: 6 * u) {
            RoundKnob(rotor: model.focusRotor, size: d, degPerStep: 15)
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("knob.focus")
                .accessibilityLabel(L("a11y.focus"))
                .accessibilityValue(CameraEngine.label(.focus, AppModel.focusStops[model.focusRotor.index]))
                .accessibilityAddTraits(.isButton)
            EngravedLabel(text: engine.manual ? "FOCUS" : "FOCUS · AF", size: 10 * u)
        }
    }
}

struct SetKnob: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let d = 74 * u
        VStack(spacing: 6 * u) {
            RoundKnob(rotor: model.setRotor, size: d, degPerStep: 14)
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("knob.set")
                .accessibilityLabel(L("a11y.set"))
                .accessibilityValue(currentLabel)
                .accessibilityAddTraits(.isButton)
            SetParamPicker(u: u)
        }
    }

    private var currentLabel: String {
        let v = model.setValues, i = model.setRotor.index
        return v.indices.contains(i) ? CameraEngine.label(model.currentSetParam, v[i]) : ""
    }
}

/// ASA · TEMP · EV engraved under the SET knob; tap one to choose what the knob sets.
struct SetParamPicker: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        HStack(spacing: 5 * u) {
            item(.iso, "ASA")
            item(.wb, "TEMP")
            item(.ev, "EV")
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func item(_ p: ManualParam, _ t: String) -> some View {
        let on = model.currentSetParam == p
        return EngravedLabel(text: t, size: 10 * u, color: on ? RetroColor.amber : nil)
            .padding(.vertical, 3 * u)
            .padding(.horizontal, 1 * u)
            .background(Color.black.opacity(0.001))
            .contentShape(Rectangle())
            .onTapGesture { model.selectSetParam(p) }
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("set.\(p.rawValue)")
            .accessibilityLabel(L("param.\(p.rawValue)"))
            .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// Black ribbed knob with a knurled chrome rim; turns with inertia and detents.
struct RoundKnob: View {
    @ObservedObject var rotor: DetentRotor
    let size: CGFloat
    let degPerStep: Double
    var art = "knob_ribbed.png"

    var body: some View {
        ZStack {
            RoundShadow().frame(width: size * 1.16, height: size * 1.16).offset(y: size * 0.06)
            RotorArt(rotor: rotor, name: art, degPerStep: degPerStep)
            ChromeSheen(strength: 0.8).frame(width: size, height: size)
        }
        .frame(width: size, height: size)
        .rotary(rotor, degPerStep: degPerStep, size: size)
    }
}

// MARK: FILTER / FILM ring

struct FilterRing: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel

    var body: some View {
        let d = 118 * u
        VStack(spacing: 2 * u) {
            ZStack {
                RoundShadow().frame(width: d * 1.1, height: d * 1.1).offset(y: d * 0.05)
                ChromeArt(name: "ring_filter.png").frame(width: d, height: d)
                RoundKnob(rotor: model.lookRotor, size: d * 0.66, degPerStep: 45, art: "knob_filter.png")
                    .accessibilityElement(children: .ignore)
                    .accessibilityIdentifier("dial.look")
                    .accessibilityLabel(L("a11y.dial"))
                    .accessibilityValue(model.look.name)
                    .accessibilityAddTraits(.isButton)
                Text(verbatim: model.look.code)
                    .font(Engrave.font(11 * u, .bold))
                    .foregroundStyle(RetroColor.amber.opacity(0.9))
                    .allowsHitTesting(false)
            }
            .frame(width: d, height: d)
            LookCaption(u: u)
        }
    }
}

struct LookCaption: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel

    var body: some View {
        Button { model.feel.play(.button, intensity: 0.6); model.showLooks = true } label: {
            HStack(spacing: 4 * u) {
                ControlCaption(text: model.look.name, size: 11.5 * u)
                Image(systemName: "chevron.up").font(.system(size: 7 * u, weight: .bold)).opacity(0.55)
            }
            .padding(.horizontal, 8 * u)
            .frame(height: 20 * u)
            .background(Capsule().fill(Color.black.opacity(0.28)))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("btn.lookName")
        .accessibilityLabel(L("looks.title"))
        .accessibilityValue(model.look.name)
    }
}

// MARK: lens barrel (selects the lens; turns vertically like a real lens ring)

struct LensBarrel: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @State private var lastY: CGFloat?

    var body: some View {
        let w = 48 * u, h = 116 * u
        VStack(spacing: 5 * u) {
            BarrelBody(rotor: model.lensRotor, labels: lensLabels, width: w, height: h)
                .frame(width: w, height: h)
            EngravedLabel(text: "LENS", size: 10 * u)
        }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 3)
                .onChanged { v in
                    let per = h * 0.26
                    if let ly = lastY {
                        model.lensRotor.drag(by: Double((v.location.y - ly) / per))
                    } else {
                        model.lensRotor.beginDrag()
                    }
                    lastY = v.location.y
                }
                .onEnded { v in
                    lastY = nil
                    model.lensRotor.endDrag(velocity: Double(v.velocity.height / (h * 0.26)) * 0.4)
                })
            .simultaneousGesture(TapGesture().onEnded { model.nextLens() })
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("turret.lens")
            .accessibilityLabel(L("a11y.turret"))
            .accessibilityValue(currentLabel)
            .accessibilityAddTraits(.isButton)
            .accessibilityAdjustableAction { dir in model.lensRotor.step(dir == .increment ? 1 : -1) }
    }

    private var lensLabels: [String] {
        let l = engine.lenses.map { $0.label == "F" ? "F" : $0.label }
        return l.isEmpty ? ["1"] : l
    }

    private var currentLabel: String {
        if engine.macroOn { return L("macro") }
        guard let l = engine.currentLens else { return "1×" }
        return l.label == "F" ? L("lens.front") : l.label + "×"
    }
}

/// The barrel seen from the side: a black ring with engraved aperture numbers, a knurled chrome grip and
/// the lens ring with focal marks. Numbers foreshorten as the ring turns.
struct BarrelBody: View {
    @ObservedObject var rotor: DetentRotor
    let labels: [String]
    let width: CGFloat
    let height: CGFloat

    static let apertures = ["16", "11", "8", "5.6", "4", "2.8", "2", "1.4"]

    var body: some View {
        let colA = width * 0.30, colB = width * 0.24, colC = width * 0.36
        HStack(spacing: 0) {
            NumberBand(texts: Self.apertures, phase: 3.5 + rotor.position * 0.0, step: 0.36, width: colA, height: height,
                       color: Color.white.opacity(0.85), size: width * 0.17, red: 5)
                .background(cylinder(dark: true))
            KnurlBand(phase: rotor.position, width: colB, height: height)
            NumberBand(texts: labels, phase: rotor.position, step: 0.62, width: colC, height: height,
                       color: RetroColor.amber, size: width * 0.24, red: nil)
                .background(cylinder(dark: true))
        }
        .clipShape(RoundedRectangle(cornerRadius: width * 0.08, style: .continuous))
        .overlay(alignment: .trailing) {
            Rectangle().fill(RetroColor.engraveRed).frame(width: width * 0.05, height: height * 0.07)
        }
        .shadow(color: .black.opacity(0.7), radius: 4, x: 3, y: 3)
    }

    private func cylinder(dark: Bool) -> some View {
        LinearGradient(stops: [
            .init(color: Color(white: 0.02), location: 0),
            .init(color: Color(white: 0.16), location: 0.28),
            .init(color: Color(white: 0.30), location: 0.38),
            .init(color: Color(white: 0.10), location: 0.6),
            .init(color: Color(white: 0.02), location: 1),
        ], startPoint: .top, endPoint: .bottom)
    }
}

/// Engraved numbers on a turning ring: each sits at an angle on the cylinder; y = sin, scale = cos.
struct NumberBand: View {
    let texts: [String]
    let phase: Double
    let step: Double
    let width: CGFloat
    let height: CGFloat
    let color: Color
    let size: CGFloat
    let red: Int?

    var body: some View {
        ZStack {
            ForEach(Array(texts.enumerated()), id: \.offset) { i, t in
                let a = (Double(i) - phase) * step
                if abs(a) < 1.45 {
                    Text(verbatim: t)
                        .font(Engrave.font(size, .semibold))
                        .foregroundStyle(i == red ? RetroColor.engraveRed : color)
                        .scaleEffect(x: 1, y: max(0.08, cos(a)))
                        .opacity(pow(max(0, cos(a)), 1.4))
                        .position(x: width / 2, y: height / 2 + CGFloat(sin(a)) * height * 0.47)
                }
            }
        }
        .frame(width: width, height: height)
        .allowsHitTesting(false)
    }
}

/// Knurled chrome grip band: ridges slide past as the ring turns.
struct KnurlBand: View {
    let phase: Double
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        Canvas { ctx, size in
            let r = size.height / 2
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(stops: [.init(color: Color(white: 0.25), location: 0), .init(color: Color(white: 0.95), location: 0.3),
                                 .init(color: Color(white: 0.55), location: 0.5), .init(color: Color(white: 0.2), location: 0.75),
                                 .init(color: Color(white: 0.05), location: 1)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            let n = 40
            for k in 0..<n {
                let a = (Double(k) / Double(n)) * 2 * .pi - phase * 0.62
                let wrapped = atan2(sin(a), cos(a))
                guard abs(wrapped) < 1.5 else { continue }
                let y = r + CGFloat(sin(wrapped)) * r * 0.96
                let lw = max(0.4, CGFloat(cos(wrapped)) * 1.6)
                var p = Path()
                p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
                ctx.stroke(p, with: .color(Color.black.opacity(0.55)), lineWidth: lw)
            }
        }
        .frame(width: width, height: height)
        .allowsHitTesting(false)
    }
}
