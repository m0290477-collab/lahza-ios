import SwiftUI

/// Top plate on one grid: chrome shutter-speed dial (left), mechanical frame counter (right), both on
/// the same centre line and the same side margin; the brand and the push buttons share the column
/// between them, buttons evenly spaced.
struct TopDeck: View {
    let m: BodyMetrics

    var body: some View {
        let u = m.u
        let cy = m.dialTop + m.dial / 2
        let gap = 12 * u
        let colX0 = m.margin + m.dial + gap
        let colX1 = m.width - m.margin - m.counter - gap
        let colW = max(60, colX1 - colX0)
        ZStack(alignment: .topLeading) {
            SpeedDial(size: m.dial)
                .position(x: m.margin + m.dial / 2, y: cy)
            FrameCounter(size: m.counter, u: u)
                .position(x: m.width - m.margin - m.counter / 2, y: cy + 6 * u)
            VStack(spacing: 10 * u) {
                BrandPlate(u: u)
                TopButtons(u: u, width: colW)
            }
            .frame(width: colW)
            .position(x: colX0 + colW / 2, y: m.top + 50 * u)
        }
        .frame(width: m.width)
    }
}

// MARK: shutter-speed dial

struct SpeedDial: View {
    let size: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    static let step: Double = -27   // make_retro.py SPEED_STEP_DEG, index 0 ("1") at the top

    var body: some View {
        ZStack {
            RoundShadow().frame(width: size * 1.14, height: size * 1.14).offset(y: size * 0.05)
            RotorArt(rotor: model.speedRotor, name: "dial_speed.png", degPerStep: Self.step)
            ChromeSheen(strength: 0.9).frame(width: size * 0.97, height: size * 0.97)
            IndexMark(size: size)
        }
        .frame(width: size, height: size)
        .rotary(model.speedRotor, degPerStep: Self.step, size: size)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("dial.shutter")
        .accessibilityLabel(L("a11y.speed"))
        .accessibilityValue("1/" + model.speedLabel)
        .accessibilityAddTraits(.isButton)
    }
}

/// Small red index triangle on the leather, above the dial.
struct IndexMark: View {
    let size: CGFloat
    var body: some View {
        Triangle()
            .fill(RetroColor.engraveRed)
            .frame(width: size * 0.07, height: size * 0.06)
            .shadow(color: .black.opacity(0.6), radius: 0.5, y: 0.5)
            .offset(y: -size * 0.545)
            .allowsHitTesting(false)
    }
}

struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

// MARK: brand

struct BrandPlate: View {
    let u: CGFloat
    var body: some View {
        VStack(spacing: 1 * u) {
            Text(verbatim: "LAHZA")
                .font(Engrave.font(23 * u, .bold))
                .tracking(5 * u)
                .foregroundStyle(LinearGradient(stops: ChromeGradient.stops, startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.9), radius: 0.6, x: 0, y: 1)
            Text(verbatim: "35 · FILM")
                .font(Engrave.font(8.5 * u, .semibold))
                .tracking(2.5 * u)
                .foregroundStyle(Color.white.opacity(0.55))
        }
        .fixedSize()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: small push buttons

struct TopButtons: View {
    let u: CGFloat
    let width: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            PushButton(u: u, caption: "FLASH", id: "btn.flash", a11y: L("a11y.flash"), lit: engine.flash != .off,
                       dim: !engine.flashAvailable) {
                // photo: off / auto / on; CINE: torch on / off
                if engine.flashAvailable { engine.cycleFlash() } else { model.feel.play(.endStop) }
            } label: { Image(systemName: flashIcon) }
                .frame(maxWidth: .infinity)
            if engine.macroSupported && engine.mode == .photo {
                PushButton(u: u, caption: "MACRO", id: "btn.macro", a11y: L("macro"), lit: engine.macroOn) {
                    engine.setMacro(!engine.macroOn)
                } label: { Image(systemName: "camera.macro") }
                    .frame(maxWidth: .infinity)
            }
            PushButton(u: u, caption: "AIDS", id: "btn.dof", a11y: L("a11y.aids"), lit: model.showAids, feel: .dof) {
                model.toggleAids()
            } label: { Image(systemName: "viewfinder") }
                .frame(maxWidth: .infinity)
            PushButton(u: u, caption: "MENU", id: "btn.settings", a11y: L("a11y.settings")) {
                model.showSettings = true
            } label: { Image(systemName: "line.3.horizontal") }
                .frame(maxWidth: .infinity)
        }
        .frame(width: width)
    }

    private var flashIcon: String {
        switch engine.flash {
        case .on: return "bolt.fill"
        case .auto: return "bolt.badge.automatic.fill"
        default: return "bolt.slash"
        }
    }
}

struct PushButton<Label: View>: View {
    let u: CGFloat
    let caption: String
    let id: String
    let a11y: String
    var lit = false
    var dim = false
    var feel: Feel = .button
    let action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        VStack(spacing: 3 * u) {
            Button(action: action) { label }
                .buttonStyle(ChromeButtonStyle(size: 32 * u, lit: lit, feel: feel))
                .opacity(dim ? 0.55 : 1)
                .accessibilityIdentifier(id)
                .accessibilityLabel(a11y)
                .accessibilityValue(lit ? L("a11y.on") : L("a11y.off"))
            EngravedLabel(text: caption, size: 8 * u)
        }
        .frame(width: 40 * u)
    }
}

// MARK: mechanical frame counter

struct FrameCounter: View {
    let size: CGFloat
    let u: CGFloat
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 4 * u) {
            ZStack {
                RoundShadow().frame(width: size * 1.12, height: size * 1.12).offset(y: size * 0.05)
                // the window behind the bezel: black, with a cream number drum lit like a cylinder
                Circle().fill(RetroColor.gasket).frame(width: size * 0.8, height: size * 0.8)
                RoundedRectangle(cornerRadius: size * 0.03, style: .continuous)
                    .fill(LinearGradient(stops: [
                        .init(color: Color(red: 0.55, green: 0.52, blue: 0.46), location: 0),
                        .init(color: RetroColor.cream, location: 0.3),
                        .init(color: RetroColor.cream, location: 0.62),
                        .init(color: Color(red: 0.50, green: 0.47, blue: 0.42), location: 1),
                    ], startPoint: .top, endPoint: .bottom))
                    .frame(width: size * 0.36, height: size * 0.36)
                CounterDigits(value: model.frameCount, size: size)
                ChromeArt(name: "counter_bezel.png")
                ChromeSheen(strength: 0.5).frame(width: size * 0.9, height: size * 0.9)
                    .mask(Art.view("counter_bezel.png").resizable())
            }
            .frame(width: size, height: size)
            EngravedLabel(text: "FRAME", size: 8 * u)
        }
        .background(Color.black.opacity(0.001))
        .contentShape(Rectangle())
        .onTapGesture {
            model.feel.play(.button)
            model.showRoll = true
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("btn.roll")
        .accessibilityLabel(L("a11y.roll"))
        .accessibilityValue("\(model.frameCount)")
        .accessibilityAddTraits(.isButton)
    }
}

/// Two printed digits on the counter disc; each change rolls like the real numbered wheel.
struct CounterDigits: View {
    let value: Int
    let size: CGFloat

    var body: some View {
        Text(verbatim: String(format: "%02d", value))
            .font(Engrave.font(size * 0.25, .bold))
            .monospacedDigit()
            .foregroundStyle(Color(white: 0.08))
            .contentTransition(.numericText(value: Double(value)))
            .environment(\.layoutDirection, .leftToRight)
            .frame(width: size * 0.36, height: size * 0.36)
            .clipped()
    }
}
