import SwiftUI

// Build 9: toy-camera details on the body (owner: the camera screen felt empty). Everything here follows the
// colourway, is drawn once and flattened into a static Metal layer (no per-frame work). Portrait only (the UI
// is portrait-locked). Positions are fractions of the body width W from the body's top-left corner.

private struct BodyGrid {
    let lay: BodyLayout
    var b: CGRect { lay.body }
    var W: CGFloat { b.width }
    /// y in body widths on the mockup body, mapped onto the (possibly taller) real body
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: b.minX + x * W, y: lay.ky(y)) }
    /// a point at an absolute screen y (rows that follow a laid-out part)
    func at(_ x: CGFloat, y: CGFloat) -> CGPoint { CGPoint(x: b.minX + x * W, y: y) }
    func s(_ k: CGFloat) -> CGFloat { k * W }
}

/// Static details: embossed nameplate, a seam under the window, screws, side vents, a speaker grille and the
/// colourway's number plate.
struct BodyDetails: View {
    @EnvironmentObject var themeStore: ThemeStore
    let lay: BodyLayout

    var body: some View {
        let t = themeStore.theme
        let g = BodyGrid(lay: lay)
        let ink = t.ink(on: .body)
        let hi = Color.white.opacity(0.55)
        let lo = t.darker(.body).opacity(0.55)
        let seamY: CGFloat = lay.window.maxY + g.s(0.022)
        // the lowest row (grille, colourway label) lines up with the PRO tab's centre
        let lowY: CGFloat = lay.handle.midY
        ZStack(alignment: .topLeading) {
            if !lay.landscape {
                // embossed nameplate centred on the body, in the middle of the top band (owner, build 10: it was
                // off-centre and crowded the flash). It stops short of the flash block's left edge.
                Nameplate(t: t, w: Self.plateW(lay), h: g.s(0.056))
                    .position(x: Self.plateX(lay), y: g.p(0, 0.055).y)
                // build 27 (owner): no hairline seam across the body above the controls; only its two screws stay
                Screw(d: g.s(0.03), t: t).position(g.at(0.075, y: seamY))
                Screw(d: g.s(0.03), t: t).position(g.at(0.925, y: seamY))
                Screw(d: g.s(0.026), t: t).position(g.p(0.5, 1.922))
                // side vents on the right edge, beside the viewfinder
                VStack(spacing: g.s(0.022)) {
                    ForEach(0..<5, id: \.self) { _ in
                        Capsule().fill(lo).frame(width: g.s(0.03), height: g.s(0.011))
                            .overlay(Capsule().stroke(hi, lineWidth: 0.6).offset(y: 0.6))
                    }
                }
                .position(g.p(0.965, 0.62))
                // speaker grille under the look dial
                Grille(cols: 8, rows: 2, dot: g.s(0.014), gap: g.s(0.026), t: t)
                    .position(g.at(0.83, y: lowY))
                // the colourway's name, engraved like a model label (not a second counter)
                HStack(spacing: g.s(0.012)) {
                    Image(systemName: "paintpalette.fill").font(.system(size: g.s(0.036), weight: .bold))
                    Text(verbatim: (t.isPreset ? t.name : "Lahza").uppercased())
                        .font(.system(size: g.s(0.038), weight: .heavy, design: .rounded))
                        .tracking(g.s(0.004))
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                .foregroundStyle(ink.opacity(0.82))
                .shadow(color: Color.white.opacity(0.5), radius: 0, y: 0.8)
                .frame(width: g.s(0.29), height: g.s(0.06))
                .position(g.at(0.155, y: lowY))
            }
        }
        .frame(width: lay.size.width, height: lay.size.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The nameplate is centred on the body (0.36 W wide, under the flash's collar with a clear gap).
    static func plateW(_ lay: BodyLayout) -> CGFloat { 0.36 * lay.body.width }
    static func plateX(_ lay: BodyLayout) -> CGFloat { lay.body.midX }
}

private struct Nameplate: View {
    let t: CameraTheme
    let w: CGFloat
    let h: CGFloat
    var body: some View {
        let plate = t.rgb(.trim)
        Text(verbatim: "lahza")
            .font(.system(size: h * 0.7, weight: .heavy, design: .rounded))
            .foregroundStyle(t.ink(on: .trim).opacity(0.9))
            // embossed: a light edge under the letters
            .shadow(color: Color.white.opacity(0.7), radius: 0, x: 0, y: 0.8)
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(.leading, h * 0.9)
            .frame(width: w, height: h)
            .background(Capsule().fill(LinearGradient(colors: [plate.tone(0.22).color, plate.tone(-0.08).color], startPoint: .top, endPoint: .bottom)))
            .overlay(Capsule().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.8), plate.tone(-0.35).color.opacity(0.6)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .environment(\.layoutDirection, .leftToRight)
    }
}

private struct Screw: View {
    let d: CGFloat
    let t: CameraTheme
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [t.rgb(.trim).tone(0.25).color, t.rgb(.trim).tone(-0.25).color], startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().strokeBorder(t.darker(.body).opacity(0.5), lineWidth: 0.8)
            Capsule().fill(t.rgb(.trim).tone(-0.45).color).frame(width: d * 0.62, height: max(0.8, d * 0.14)).rotationEffect(.degrees(35))
        }
        .frame(width: d, height: d)
    }
}

private struct Grille: View {
    let cols: Int
    let rows: Int
    let dot: CGFloat
    let gap: CGFloat
    let t: CameraTheme
    var body: some View {
        VStack(spacing: gap - dot) {
            ForEach(0..<rows, id: \.self) { r in
                HStack(spacing: gap - dot) {
                    ForEach(0..<(r == 1 ? cols : cols - 1), id: \.self) { _ in
                        Circle().fill(t.darker(.body).opacity(0.7)).frame(width: dot, height: dot)
                            .overlay(Circle().stroke(Color.white.opacity(0.45), lineWidth: 0.6).offset(y: 0.6))
                    }
                }
            }
        }
    }
}

/// Live bits, each redrawn only when its value changes: the prints-today counter window, the ready LED in the
/// nameplate (glows when the camera is running, blinks only while the self-timer counts) and the self-timer
/// mini button (off / 3 s / 10 s).
struct DetailsLive: View {
    @EnvironmentObject var themeStore: ThemeStore
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var roll: RollStore
    let lay: BodyLayout

    var body: some View {
        let t = themeStore.theme
        let g = BodyGrid(lay: lay)
        ZStack(alignment: .topLeading) {
            if !lay.landscape && RealSkin.on(t) {
                // real body: the LED glows behind the rendered lens, a black mechanical counter, a rubber timer key
                ReadyLED(d: g.s(0.02), ready: engine.running && !engine.capturing, blinking: model.countdown != nil)
                    .opacity(0.85)
                    .position(x: lay.body.minX + 0.355 * lay.body.width, y: RealSkin.y(0.055, lay))
                RealCounter(value: todayCount, w: g.s(0.19), h: g.s(0.066))
                    .frame(minWidth: 44, minHeight: 44) // health audit: 44 pt VoiceOver frame, same look
                    .background(A11yTarget()) // health audit: VoiceOver frames are the union of what is drawn, so an invisible 44 pt square
                    .position(g.p(0.155, 1.43))
                    .accessibilityElement(children: .ignore)
                    .accessibilityIdentifier("body.counter")
                    .accessibilityLabel(L("a11y.printsToday"))
                    .accessibilityValue("\(todayCount)")
                Button { model.cycleTimer() } label: {
                    RealTimerKey(seconds: settings.timer, d: g.s(0.085))
                }
                .buttonStyle(PressStyle(depth: 1.2))
                .position(g.p(0.155, 1.555))
                .accessibilityIdentifier("btn.timerMini")
                .accessibilityLabel(L("a11y.timer"))
                .accessibilityValue(settings.timer == 0 ? L("a11y.off") : "\(settings.timer)")
            } else if !lay.landscape {
                ReadyLED(d: g.s(0.026), ready: engine.running && !engine.capturing, blinking: model.countdown != nil)
                    .position(x: BodyDetails.plateX(lay) - BodyDetails.plateW(lay) / 2 + g.s(0.035), y: g.p(0, 0.055).y)
                CounterWindow(t: t, value: todayCount, w: g.s(0.2), h: g.s(0.078))
                    .flattened(pad: 3)
                    .frame(minWidth: 44, minHeight: 44) // health audit: 44 pt VoiceOver frame, same look
                    .background(A11yTarget()) // health audit: VoiceOver frames are the union of what is drawn, so an invisible 44 pt square
                    .position(g.p(0.155, 1.43))
                    .accessibilityElement(children: .ignore)
                    .accessibilityIdentifier("body.counter")
                    .accessibilityLabel(L("a11y.printsToday"))
                    .accessibilityValue("\(todayCount)")
                Button { model.cycleTimer() } label: {
                    TimerMini(t: t, seconds: settings.timer, d: g.s(0.085))
                }
                .buttonStyle(PressStyle(depth: 2))
                .flattened(pad: 4)
                .position(g.p(0.155, 1.555))
                .accessibilityIdentifier("btn.timerMini")
                .accessibilityLabel(L("a11y.timer"))
                .accessibilityValue(settings.timer == 0 ? L("a11y.off") : "\(settings.timer)")
            }
        }
        .frame(width: lay.size.width, height: lay.size.height, alignment: .topLeading)
    }

    private var todayCount: Int {
        // health audit: newest first, so stop at the first older print (this view redraws with every engine
        // readout; it walked all 300 prints with a calendar lookup each time)
        let cal = Calendar.current
        return roll.items.prefix(while: { cal.isDateInToday($0.date) }).count
    }
}

/// Health audit: a practically invisible 44 x 44 pt square. SwiftUI sizes an accessibility element to what its
/// children draw (a 6 pt LED, a 27 x 13 pt counter), so this gives those controls a 44 pt VoiceOver / hit frame
/// without changing how the body looks.
private struct A11yTarget: View {
    var body: some View {
        Rectangle().fill(Color.black.opacity(0.011)).frame(width: 44, height: 44).allowsHitTesting(false)
    }
}

private struct ReadyLED: View {
    let d: CGFloat
    let ready: Bool
    let blinking: Bool
    @State private var dim = false

    var body: some View {
        let lit = Color(red: 0.45, green: 0.95, blue: 0.55)
        let amber = Color(red: 1.0, green: 0.72, blue: 0.25)
        let c = blinking ? amber : lit
        Circle()
            .fill(RadialGradient(colors: ready || blinking ? [Color.white, c] : [Color.white.opacity(0.5), Color.black.opacity(0.25)],
                                 center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: d * 0.6))
            .overlay(Circle().strokeBorder(Color.black.opacity(0.25), lineWidth: 0.7))
            .frame(width: d, height: d)
            .opacity(blinking && dim ? 0.25 : 1)
            .frame(minWidth: 44, minHeight: 44) // health audit: 44 pt VoiceOver frame, same look
            .background(A11yTarget()) // health audit: VoiceOver frames are the union of what is drawn, so an invisible 44 pt square
            .onChange(of: blinking) { _, b in
                if b { withAnimation(.easeInOut(duration: 0.25).repeatForever(autoreverses: true)) { dim = true } }
                else { withAnimation(nil) { dim = false } }
            }
            .accessibilityElement()
            .accessibilityIdentifier("body.ready")
            .accessibilityLabel(Text(verbatim: "Ready light")) // launch build: VoiceOver
            .accessibilityValue(blinking ? "timer" : (ready ? "ready" : "off"))
    }
}

private struct CounterWindow: View {
    let t: CameraTheme
    let value: Int
    let w: CGFloat
    let h: CGFloat
    var body: some View {
        let digits = String(format: "%03d", min(999, value))
        ZStack {
            RoundedRectangle(cornerRadius: h * 0.3, style: .continuous).fill(t.darker(.body))
            RoundedRectangle(cornerRadius: h * 0.22, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.97, green: 0.95, blue: 0.9), Color(red: 0.88, green: 0.85, blue: 0.8)], startPoint: .top, endPoint: .bottom))
                .padding(h * 0.12)
            HStack(spacing: h * 0.06) {
                ForEach(Array(digits.enumerated()), id: \.offset) { _, ch in
                    Text(verbatim: String(ch))
                        .font(.system(size: h * 0.56, weight: .heavy, design: .monospaced))
                        .foregroundStyle(Color(red: 0.25, green: 0.2, blue: 0.2))
                        .frame(width: h * 0.42, height: h * 0.66)
                        .background(RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(0.7)))
                        .overlay(Rectangle().fill(Color.black.opacity(0.12)).frame(height: 0.7))
                }
            }
            // index tick
            TickTriangle().fill(Clay.rec).frame(width: h * 0.16, height: h * 0.12).offset(y: -h * 0.42)
        }
        .frame(width: w, height: h)
        .environment(\.layoutDirection, .leftToRight)
    }
}

private struct TickTriangle: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY)); p.closeSubpath() }
    }
}

private struct TimerMini: View {
    let t: CameraTheme
    let seconds: Int
    let d: CGFloat
    var body: some View {
        HStack(spacing: d * 0.08) {
            Image(systemName: "timer").font(.system(size: d * 0.42, weight: .bold))
            Text(verbatim: seconds == 0 ? "OFF" : "\(seconds)s").font(.system(size: d * 0.34, weight: .black, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .foregroundStyle(t.ink(on: .buttons))
        .padding(.horizontal, d * 0.22)
        .frame(width: d * 2.1, height: d)
        .background(Capsule().fill(LinearGradient(colors: [t.light(.buttons), t.color(.buttons), t.deep(.buttons)], startPoint: .top, endPoint: .bottom)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.6), lineWidth: 1))
        .environment(\.layoutDirection, .leftToRight)
    }
}
