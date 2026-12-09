import SwiftUI

/// Top plate: chrome shutter-speed dial, brand, small push buttons, mechanical frame counter.
struct TopDeck: View {
    let u: CGFloat
    let width: CGFloat
    let top: CGFloat

    var body: some View {
        let dial = 136 * u
        let counter = 84 * u
        ZStack(alignment: .topLeading) {
            SpeedDial(size: dial)
                .position(x: 16 * u + dial / 2, y: max(top - 10 * u, 28) + dial / 2)
            BrandPlate(u: u)
                .position(x: (16 * u + dial + width - 16 * u - counter) / 2, y: top + 16 * u)
            TopButtons(u: u)
                .position(x: (16 * u + dial + width - 16 * u - counter) / 2, y: top + 66 * u)
            FrameCounter(size: counter, u: u)
                .position(x: width - 18 * u - counter / 2, y: top + 30 * u)
        }
        .frame(width: width)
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
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        HStack(alignment: .top, spacing: 4 * u) {
            PushButton(u: u, caption: "FLASH", id: "btn.flash", a11y: L("a11y.flash"), lit: engine.flash != .off,
                       dim: !engine.flashAvailable || engine.mode == .video) {
                engine.cycleFlash()
            } label: { Image(systemName: flashIcon) }
            if engine.macroSupported && engine.mode == .photo {
                PushButton(u: u, caption: "MACRO", id: "btn.macro", a11y: L("macro"), lit: engine.macroOn) {
                    engine.setMacro(!engine.macroOn)
                } label: { Image(systemName: "camera.macro") }
            }
            if engine.rawSupported && engine.mode == .photo {
                PushButton(u: u, caption: "RAW", id: "btn.raw", a11y: "RAW", lit: settings.raw) {
                    settings.raw.toggle()
                } label: { Text(verbatim: "R").font(Engrave.font(13 * u, .bold)) }
            }
            PushButton(u: u, caption: "MENU", id: "btn.settings", a11y: L("a11y.settings")) {
                model.showSettings = true
            } label: { Image(systemName: "line.3.horizontal") }
        }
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
    let action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        VStack(spacing: 2 * u) {
            Button(action: action) { label }
                .buttonStyle(ChromeButtonStyle(size: 31 * u, lit: lit))
                .opacity(dim ? 0.55 : 1)
                .accessibilityIdentifier(id)
                .accessibilityLabel(a11y)
                .accessibilityValue(lit ? L("a11y.on") : L("a11y.off"))
            EngravedLabel(text: caption, size: 7.5 * u)
        }
        .frame(width: 34 * u)
    }
}

// MARK: mechanical frame counter

struct FrameCounter: View {
    let size: CGFloat
    let u: CGFloat
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 3 * u) {
            ZStack {
                RoundShadow().frame(width: size * 1.12, height: size * 1.12).offset(y: size * 0.05)
                Circle().fill(RetroColor.cream).frame(width: size * 0.82, height: size * 0.82)
                CounterDigits(value: model.frameCount, size: size)
                Triangle().fill(Color.black.opacity(0.85))
                    .frame(width: size * 0.07, height: size * 0.09)
                    .rotationEffect(.degrees(90))
                    .offset(x: size * 0.235)
                RoundedRectangle(cornerRadius: size * 0.05)
                    .fill(LinearGradient(colors: [Color.white.opacity(0.38), .clear, Color.black.opacity(0.18)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: size * 0.40, height: size * 0.33)
                ChromeArt(name: "counter_bezel.png")
                ChromeSheen(strength: 0.6).frame(width: size * 0.9, height: size * 0.9)
                    .mask(Art.view("counter_bezel.png").resizable())
            }
            .frame(width: size, height: size)
            EngravedLabel(text: "FRAME", size: 7.5 * u)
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
            .font(Engrave.font(size * 0.27, .bold))
            .monospacedDigit()
            .foregroundStyle(Color(white: 0.08))
            .contentTransition(.numericText(value: Double(value)))
            .environment(\.layoutDirection, .leftToRight)
            .frame(width: size * 0.40, height: size * 0.33)
            .clipped()
    }
}
