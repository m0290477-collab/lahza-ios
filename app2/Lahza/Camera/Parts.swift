import SwiftUI
import UIKit

// The part catalogue (SPEC §4): one view per control kind. A part reads the world for its object and material,
// and calls the shared CameraControls model for its function, so every theme does the same things its own way.

/// Colours of the current camera's parts (Customize patch included).
struct PartColors {
    let body, trim, bezel, lens, buttons, dial: RGB
    let ink: RGB
    init(_ s: WorldStore) {
        body = s.color(.body); trim = s.color(.trim); bezel = s.color(.bezel); lens = s.color(.lens)
        buttons = s.color(.buttons); dial = s.color(.dial)
        ink = W.readable(on: s.world.materials["deck"]?.rgb ?? body, prefer: RGB(hex: s.world.palette.cream))
    }
}

/// A moulded / machined round knob with a knurled edge (metal) or a smooth rim (ceramic, plastic, wood).
struct KnobFace: View {
    let d: CGFloat
    let rgb: RGB
    var knurl = true
    var index: RGB? = nil
    var angle: Double = 0

    var body: some View {
        ZStack {
            Circle().fill(Color.black.opacity(0.35)).blur(radius: d * 0.04).offset(y: d * 0.05)
            Circle().fill(AngularGradient(colors: [rgb.tone(0.3).color, rgb.tone(-0.2).color, rgb.tone(0.25).color, rgb.tone(-0.25).color, rgb.tone(0.3).color], center: .center))
            if knurl {
                Canvas { c, s in
                    let r = s.width / 2
                    for i in 0..<60 {
                        let a = Double(i) / 60 * 2 * .pi
                        var p = Path()
                        p.move(to: CGPoint(x: r + cos(a) * r * 0.86, y: r + sin(a) * r * 0.86))
                        p.addLine(to: CGPoint(x: r + cos(a) * r * 0.99, y: r + sin(a) * r * 0.99))
                        c.stroke(p, with: .color(.black.opacity(0.28)), lineWidth: max(0.6, r * 0.022))
                    }
                }
            }
            Circle().inset(by: d * 0.16).fill(RadialGradient(colors: [rgb.tone(0.22).color, rgb.tone(-0.08).color], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 1, endRadius: d * 0.45))
            Circle().inset(by: d * 0.16).stroke(Color.white.opacity(0.35), lineWidth: 0.8)
            if let index {
                Capsule().fill(index.color).frame(width: max(2, d * 0.06), height: d * 0.26)
                    .offset(y: -d * 0.2).rotationEffect(.degrees(angle))
            }
        }
        .frame(width: d, height: d)
    }
}

// MARK: - shutter

struct ShutterPart: View {
    let size: CGSize
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var store: WorldStore
    @State private var down = false
    @State private var pull: CGFloat = 0
    @State private var lastTick = 0
    /// Rage: the safety guard over the button is up (it slams shut 3 s after the last shot).
    @State private var guardOpen = false
    @State private var guardWork: DispatchWorkItem?
    /// Luxury: a circular drag around the crown sets exposure instead of firing.
    @State private var crownTurning = false
    @State private var crownAngle: Double = 0
    @State private var crownSteps = 0

    var body: some View {
        let kind = store.world.parts.shutter
        let c = PartColors(store)
        Group {
            if kind == .lever { lever(c) } else { button(kind, c) }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("btn.shutter")
        .accessibilityLabel(engine.mode == .video ? (engine.isRecording ? "Stop recording" : "Record") : "Take photo")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.fireShutter() }
    }

    private func button(_ kind: ShutterKind, _ c: PartColors) -> some View {
        let d = min(size.width, size.height)
        let rec = engine.mode == .video
        return ZStack {
            // collar / bezel around the button
            Circle().fill(LinearGradient(colors: [c.trim.tone(0.25).color, c.trim.tone(-0.3).color], startPoint: .top, endPoint: .bottom))
                .frame(width: d, height: d)
                .shadow(color: .black.opacity(0.4), radius: d * 0.04, y: d * 0.03)
            if kind == .ring || kind == .arcade || kind == .mushroom {
                Circle().strokeBorder(kind == .mushroom ? AnyShapeStyle(stripes) : AnyShapeStyle(c.lens.tone(-0.1).color), lineWidth: d * 0.09)
                    .frame(width: d * 0.92, height: d * 0.92)
            }
            face(kind, c, d: d * (kind == .mushroom ? 0.78 : 0.68), rec: rec)
                .scaleEffect(down ? 0.93 : 1)
                .offset(y: down ? d * 0.02 : 0)
            if engine.isRecording {
                Circle().strokeBorder(W.rec, lineWidth: 3).frame(width: d * 0.98, height: d * 0.98)
            }
        }
        .overlay { if store.world.parts.signature == .guardSlam { guardFlap(d: d) } }
        .rotationEffect(.degrees(store.world.parts.signature == .crownExposure ? crownAngle : 0))
        .contentShape(Circle().inset(by: -max(0, (VariantGeometry.minTarget - d) / 2)))
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { v in
                if !down { down = true; crownTurning = false; crownSteps = 0; model.pressShutter(); openGuard() }
                if store.world.parts.signature == .crownExposure { turnCrown(v, d: d) }
            }
            .onEnded { v in
                let inside = abs(v.translation.width) < d && abs(v.translation.height) < d
                down = false
                let turned = crownTurning
                crownTurning = false
                withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { crownAngle = 0 }
                model.releaseShutter(fire: inside && !turned)
                scheduleGuardClose()
            })
        .animation(.spring(response: 0.16, dampingFraction: 0.6), value: down)
    }

    // Rage (guardSlam): the striped safety guard flips up on the first press (the press still fires) and slams
    // back down 3 s after the last shot.
    private func guardFlap(d: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: d * 0.18, style: .continuous)
            .fill(stripes)
            .overlay(RoundedRectangle(cornerRadius: d * 0.18, style: .continuous).fill(Color.black.opacity(0.18)))
            .overlay(RoundedRectangle(cornerRadius: d * 0.18, style: .continuous).strokeBorder(Color.black.opacity(0.6), lineWidth: 1.5))
            .frame(width: d * 0.86, height: d * 0.86)
            .rotation3DEffect(.degrees(guardOpen ? -112 : 0), axis: (x: 1, y: 0, z: 0), anchor: .top, perspective: 0.6)
            .opacity(guardOpen ? 0.85 : 0.92)
            .shadow(color: .black.opacity(0.4), radius: 3, y: 3)
            .allowsHitTesting(false)
            .animation(.spring(response: guardOpen ? 0.22 : 0.16, dampingFraction: guardOpen ? 0.55 : 0.9), value: guardOpen)
    }

    private func openGuard() {
        guard store.world.parts.signature == .guardSlam, !guardOpen else { return }
        guardWork?.cancel()
        Feedback.shared.play(.toggle)
        guardOpen = true
    }

    private func scheduleGuardClose() {
        guard store.world.parts.signature == .guardSlam else { return }
        guardWork?.cancel()
        let w = DispatchWorkItem {
            guardOpen = false
            Feedback.shared.play(.endStop)
        }
        guardWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: w)
    }

    // Luxury (crownExposure): drag around the crown like a watch crown; every 20° is 1/3 EV.
    private func turnCrown(_ v: DragGesture.Value, d: CGFloat) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let a0 = atan2(v.startLocation.y - c.y, v.startLocation.x - c.x)
        let a1 = atan2(v.location.y - c.y, v.location.x - c.x)
        var da = (a1 - a0) * 180 / .pi
        if da > 180 { da -= 360 }
        if da < -180 { da += 360 }
        let dist = hypot(v.translation.width, v.translation.height)
        if !crownTurning && dist > 14 && abs(da) > 12 {
            crownTurning = true
            Feedback.shared.play(.setClick)
        }
        guard crownTurning else { return }
        crownAngle = da
        let steps = Int((da / 20).rounded(.towardZero))
        if steps != crownSteps {
            model.rotor(.ev).step(steps - crownSteps)
            crownSteps = steps
        }
    }

    private var stripes: some ShapeStyle {
        AngularGradient(gradient: Gradient(stops: (0..<16).flatMap { i -> [Gradient.Stop] in
            let a = Double(i) / 16, b = Double(i + 1) / 16
            let col: Color = i % 2 == 0 ? Color(red: 0.98, green: 0.80, blue: 0.10) : .black
            return [.init(color: col, location: a), .init(color: col, location: b)]
        }), center: .center)
    }

    @ViewBuilder private func face(_ kind: ShutterKind, _ c: PartColors, d: CGFloat, rec: Bool) -> some View {
        let main: RGB = rec ? RGB(0.86, 0.2, 0.18) : (kind == .ring || kind == .arcade || kind == .mushroom || kind == .start ? c.lens : c.buttons)
        ZStack {
            Circle().fill(RadialGradient(colors: [main.tone(0.35).color, main.color, main.tone(-0.3).color],
                                         center: UnitPoint(x: 0.38, y: 0.3), startRadius: 1, endRadius: d * 0.6))
            Ellipse().fill(Color.white.opacity(0.35)).frame(width: d * 0.45, height: d * 0.22).offset(x: -d * 0.08, y: -d * 0.24).blur(radius: d * 0.03)
            Circle().stroke(main.tone(-0.4).color.opacity(0.6), lineWidth: 1)
            glyph(kind, c, d: d)
        }
        .frame(width: d, height: d)
    }

    @ViewBuilder private func glyph(_ kind: ShutterKind, _ c: PartColors, d: CGFloat) -> some View {
        let g = store.world.parts.glyph
        let ink = W.readable(on: c.buttons, prefer: c.trim).color.opacity(0.85)
        switch (kind, g) {
        case (_, .heart): Image(systemName: "heart.fill").font(.system(size: d * 0.34)).foregroundStyle(ink)
        case (_, .star): StarShape().fill(ink).frame(width: d * 0.38, height: d * 0.38)
        case (_, .moon): Crescent().fill(ink).frame(width: d * 0.34, height: d * 0.34)
        case (_, .diamond): Image(systemName: "diamond.fill").font(.system(size: d * 0.3)).foregroundStyle(ink)
        case (_, .droplet): Image(systemName: "drop.fill").font(.system(size: d * 0.3)).foregroundStyle(ink)
        case (_, .crest): Image(systemName: "shield.fill").font(.system(size: d * 0.3)).foregroundStyle(ink)
        case (_, .pearl): Circle().fill(RadialGradient(colors: [.white, Color(white: 0.85)], center: .topLeading, startRadius: 1, endRadius: d * 0.2)).frame(width: d * 0.3, height: d * 0.3)
        case (.crown, _): Image(systemName: "crown.fill").font(.system(size: d * 0.3)).foregroundStyle(ink)
        case (.candle, _): Image(systemName: "flame.fill").font(.system(size: d * 0.34)).foregroundStyle(Color.orange)
        case (.lantern, _): EightStar().fill(ink).frame(width: d * 0.36, height: d * 0.36)
        case (.countdown, _): Text(verbatim: "10").font(W.display(d * 0.26)).foregroundStyle(ink)
        case (.start, _): Text(verbatim: "GO").font(W.display(d * 0.24)).foregroundStyle(ink)
        case (.pushbar, _): Capsule().fill(ink.opacity(0.6)).frame(width: d * 0.5, height: d * 0.12)
        default: EmptyView()
        }
    }

    /// Lever on the body's right edge: pull down (resistance curve, ratchet per 10 %, fires past 70 %), or tap.
    private func lever(_ c: PartColors) -> some View {
        let h = size.height, w = size.width
        return ZStack(alignment: .top) {
            Capsule().fill(LinearGradient(colors: [c.trim.tone(-0.35).color, c.trim.tone(-0.1).color], startPoint: .leading, endPoint: .trailing))
                .frame(width: w * 0.5, height: h)
            VStack(spacing: 0) {
                Capsule().fill(LinearGradient(colors: [c.trim.tone(0.35).color, c.trim.tone(-0.2).color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: w * 0.7, height: h * 0.32)
                Circle().fill(RadialGradient(colors: [c.buttons.tone(0.3).color, c.buttons.tone(-0.25).color], center: .topLeading, startRadius: 1, endRadius: w))
                    .frame(width: w * 1.3, height: w * 1.3)
                    .shadow(color: .black.opacity(0.45), radius: 3, y: 2)
            }
            .offset(y: pull * h * 0.55)
        }
        .frame(width: w, height: h)
        .contentShape(Rectangle().inset(by: -15))
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { v in
                if !down { down = true; model.pressShutter(); lastTick = 0 }
                let raw = max(0, min(1, v.translation.height / (h * 0.55)))
                // light first, heavier in the middle
                let p = raw < 0.3 ? raw : 0.3 + (raw - 0.3) * 0.8
                pull = p
                let tick = Int(p * 10)
                if tick > lastTick {
                    lastTick = tick
                    Feedback.shared.play(.leverRatchet, intensity: Float(0.4 + p * 0.6))
                    // Horror (creakyLever): the old lever creaks as it goes down
                    if store.world.parts.signature == .creakyLever && tick % 2 == 0 { Feedback.shared.play(.leverWind, intensity: 0.35 + Float(p) * 0.3) }
                }
            }
            .onEnded { v in
                let fired = pull >= 0.56 || (abs(v.translation.height) < 6 && abs(v.translation.width) < 6)
                down = false
                withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { pull = 0 }
                if pull >= 0.56 { Feedback.shared.play(.leverReturn) }
                model.releaseShutter(fire: fired)
            })
    }
}

// MARK: - look selector

struct LookPart: View {
    let size: CGSize
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var store: WorldStore
    @ObservedObject var rotor: DetentRotor
    @State private var dragging = false
    @State private var lastX: CGFloat = 0
    @State private var lastStatic = Date.distantPast

    var body: some View {
        let kind = store.world.parts.look
        let c = PartColors(store)
        let linear = kind == .roller || kind == .tuning || kind == .splitflap
        ZStack {
            if linear { linearFace(kind, c) } else { rotaryFace(kind, c) }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 2)
            .onChanged { v in
                if !dragging { dragging = true; lastX = 0; rotor.beginDrag() }
                let dx = (linear ? v.translation.width : v.translation.width - v.translation.height * 0.6)
                let step = linear ? max(26, size.width / 7) : 26
                rotor.drag(by: Double((dx - lastX) / step))
                lastX = dx
                // Sunny, Mint (tuneNeedle): soft radio static between stations
                if store.world.parts.signature == .tuneNeedle {
                    let off = abs(rotor.position - rotor.position.rounded())
                    if off > 0.3, Date().timeIntervalSince(lastStatic) > 0.18 {
                        lastStatic = Date()
                        Feedback.shared.play(.paint, intensity: 0.25)
                    }
                }
            }
            .onEnded { v in
                dragging = false
                let vel = (linear ? v.predictedEndTranslation.width - v.translation.width : v.predictedEndTranslation.width - v.translation.width) / 40
                rotor.endDrag(velocity: Double(vel))
            })
        .simultaneousGesture(TapGesture().onEnded { rotor.step(1) })
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("dial.look")
        .accessibilityLabel("Look")
        .accessibilityValue(model.look.name)
        .accessibilityAdjustableAction { d in rotor.step(d == .increment ? 1 : -1) }
    }

    private var angle: Double { rotor.position / Double(max(1, rotor.count)) * 300 - 150 }

    @ViewBuilder private func rotaryFace(_ kind: LookKind, _ c: PartColors) -> some View {
        let d = min(size.width, size.height) * 0.86
        ZStack {
            // detent ticks around the dial, one per look
            Canvas { ctx, s in
                let r = min(s.width, s.height) / 2
                let n = max(2, rotor.count)
                for i in 0..<n {
                    let a = (Double(i) / Double(n) * 300 - 150 - 90) * .pi / 180
                    var p = Path()
                    p.move(to: CGPoint(x: s.width / 2 + cos(a) * r * 0.9, y: s.height / 2 + sin(a) * r * 0.9))
                    p.addLine(to: CGPoint(x: s.width / 2 + cos(a) * r, y: s.height / 2 + sin(a) * r))
                    ctx.stroke(p, with: .color(c.ink.color.opacity(i == rotor.index ? 1 : 0.45)), lineWidth: i == rotor.index ? 2.4 : 1.2)
                }
            }
            switch kind {
            case .gear, .cake, .shapes:
                ZStack {
                    StarShape(points: 14, inner: 0.82).fill(LinearGradient(colors: [c.dial.tone(0.2).color, c.dial.tone(-0.25).color], startPoint: .top, endPoint: .bottom))
                    Circle().inset(by: d * 0.22).fill(c.dial.tone(0.1).color)
                    Capsule().fill(c.lens.color).frame(width: 4, height: d * 0.22).offset(y: -d * 0.18)
                }
                .frame(width: d, height: d).rotationEffect(.degrees(angle))
            case .star, .astrolabe:
                ZStack {
                    KnobFace(d: d, rgb: c.dial, knurl: false)
                    EightStar().fill(c.trim.color.opacity(0.85)).frame(width: d * 0.62, height: d * 0.62).rotationEffect(.degrees(angle))
                    Capsule().fill(c.lens.color).frame(width: 3, height: d * 0.3).offset(y: -d * 0.22).rotationEffect(.degrees(angle))
                }
            case .bezel, .encoder:
                ZStack {
                    Circle().strokeBorder(LinearGradient(colors: [c.trim.tone(0.3).color, c.trim.tone(-0.3).color], startPoint: .top, endPoint: .bottom), lineWidth: d * 0.16)
                    if kind == .encoder {
                        Circle().trim(from: 0, to: CGFloat(rotor.position + 1) / CGFloat(max(1, rotor.count)))
                            .stroke(c.lens.color, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                            .frame(width: d * 0.7, height: d * 0.7)
                    }
                    KnobFace(d: d * 0.62, rgb: c.dial, knurl: kind == .encoder, index: c.lens, angle: angle)
                }
                .frame(width: d, height: d)
            case .cauldron:
                ZStack {
                    KnobFace(d: d, rgb: c.dial, knurl: false, index: c.lens, angle: angle)
                    Circle().inset(by: d * 0.3).fill(RadialGradient(colors: [c.lens.tone(0.3).color.opacity(0.9), .clear], center: .center, startRadius: 0, endRadius: d * 0.3))
                }
            default:
                KnobFace(d: d, rgb: c.dial, knurl: kind == .knurled || kind == .rotary, index: c.lens, angle: angle)
            }
            Text(verbatim: model.look.name.uppercased())
                .font(W.font(9, .semibold)).tracking(1.2)
                .foregroundStyle(c.ink.color)
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(width: size.width)
                .offset(y: size.height / 2 + 7)
        }
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: rotor.index)
    }

    @ViewBuilder private func linearFace(_ kind: LookKind, _ c: PartColors) -> some View {
        let w = size.width, h = size.height
        let n = max(2, rotor.count)
        let frac = CGFloat(rotor.position) / CGFloat(n - 1)
        ZStack {
            RoundedRectangle(cornerRadius: h * 0.25, style: .continuous)
                .fill(LinearGradient(colors: [c.dial.tone(-0.15).color, c.dial.tone(0.15).color, c.dial.tone(-0.2).color], startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: h * 0.25, style: .continuous).strokeBorder(c.trim.color, lineWidth: 2)
            if kind == .tuning {
                // a printed scale and a red needle
                HStack(spacing: 0) {
                    ForEach(0..<n, id: \.self) { i in
                        Rectangle().fill(W.readable(on: c.dial, prefer: c.ink).color.opacity(i == rotor.index ? 1 : 0.5)).frame(width: 1.2, height: i % 2 == 0 ? h * 0.36 : h * 0.22)
                        if i < n - 1 { Spacer(minLength: 0) }
                    }
                }
                .padding(.horizontal, w * 0.06)
                Capsule().fill(Color(red: 0.86, green: 0.18, blue: 0.16)).frame(width: 2.5, height: h * 0.8)
                    .position(x: w * 0.06 + (w * 0.88) * frac, y: h / 2)
            } else if kind == .splitflap {
                Text(verbatim: model.look.name.uppercased()).font(.system(size: h * 0.36, weight: .heavy, design: .monospaced))
                    .foregroundStyle(Color.white).padding(.horizontal, 8).frame(height: h * 0.7)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.85)))
                    .overlay(Rectangle().fill(Color.white.opacity(0.25)).frame(height: 1))
                    .id(rotor.index).transition(.asymmetric(insertion: .move(edge: .top), removal: .move(edge: .bottom)).combined(with: .opacity))
            } else {
                // thumb-roller: ridges that scroll with the position
                Canvas { ctx, s in
                    let ridge: CGFloat = 7
                    let off = CGFloat(rotor.position * 14).truncatingRemainder(dividingBy: ridge)
                    var x = -off
                    while x < s.width {
                        ctx.fill(Path(CGRect(x: x, y: s.height * 0.15, width: 2, height: s.height * 0.7)), with: .color(.black.opacity(0.18)))
                        x += ridge
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: h * 0.25, style: .continuous))
                Text(verbatim: model.look.name).font(W.font(11, .semibold))
                    .foregroundStyle(W.readable(on: c.lens, prefer: c.buttons).color)
                    .padding(.horizontal, 10).frame(height: h * 0.5)
                    .background(Capsule().fill(c.lens.color))
            }
        }
        .frame(width: w, height: h * 0.8)
        .animation(.spring(response: 0.22, dampingFraction: 0.8), value: rotor.index)
    }
}

// MARK: - switches (capture photo/video, camera back/front)

struct SwitchPart: View {
    let size: CGSize
    let on: Bool
    let label: String
    let leftIcon: String
    let rightIcon: String
    let id: String
    let value: String
    let action: () -> Void
    @EnvironmentObject var store: WorldStore

    var body: some View {
        let kind = store.world.parts.switch
        let c = PartColors(store)
        let h = min(size.height * 0.62, 34), w = size.width * 0.94
        VStack(spacing: 2) {
            Text(verbatim: label).font(W.font(8, .semibold)).tracking(1.4).foregroundStyle(c.ink.color.opacity(0.85))
                .lineLimit(1).minimumScaleFactor(0.6)
            Button(action: action) {
                face(kind, c, w: w, h: h)
            }
            .buttonStyle(PressStyle(depth: 1))
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier(id)
        .accessibilityLabel(label.capitalized)
        .accessibilityValue(value)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }

    @ViewBuilder private func face(_ kind: SwitchKind, _ c: PartColors, w: CGFloat, h: CGFloat) -> some View {
        let icons = HStack {
            Image(systemName: leftIcon).opacity(on ? 0.45 : 1)
            Spacer()
            Image(systemName: rightIcon).opacity(on ? 1 : 0.45)
        }
        .font(.system(size: h * 0.42, weight: .semibold))
        .foregroundStyle(c.ink.color)
        .padding(.horizontal, h * 0.32)
        switch kind {
        case .piano, .bubble, .tab:
            // two keys: the selected one pressed in
            HStack(spacing: 3) {
                key(c, icon: leftIcon, down: !on, kind: kind, h: h)
                key(c, icon: rightIcon, down: on, kind: kind, h: h)
            }
            .frame(width: w, height: h)
        case .pearl, .bat, .knife, .rocker:
            ZStack {
                Capsule().fill(c.trim.tone(-0.35).color).overlay(Capsule().strokeBorder(Color.black.opacity(0.3), lineWidth: 1))
                icons
                // the toggle lever / pearl
                Group {
                    if kind == .pearl {
                        Circle().fill(RadialGradient(colors: [.white, c.buttons.tone(-0.1).color], center: .topLeading, startRadius: 1, endRadius: h))
                    } else {
                        RoundedRectangle(cornerRadius: 3).fill(LinearGradient(colors: [c.buttons.tone(0.35).color, c.buttons.tone(-0.3).color], startPoint: .top, endPoint: .bottom))
                    }
                }
                .frame(width: h * (kind == .pearl ? 0.8 : 0.5), height: h * 0.8)
                .rotationEffect(.degrees(kind == .bat || kind == .knife ? (on ? 18 : -18) : 0))
                .offset(x: on ? w / 2 - h * 0.55 : -w / 2 + h * 0.55)
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1.5)
            }
            .frame(width: w, height: h)
        default:
            // slide rail with a knurled puck (3b), arched pills
            ZStack {
                (kind == .arch ? AnyShape(UnevenRoundedRectangle(topLeadingRadius: h / 2, bottomLeadingRadius: 4, bottomTrailingRadius: 4, topTrailingRadius: h / 2)) : AnyShape(Capsule()))
                    .fill(LinearGradient(colors: [Color.black.opacity(0.55), Color.black.opacity(0.3)], startPoint: .top, endPoint: .bottom))
                icons
                Circle().fill(AngularGradient(colors: [c.lens.tone(0.3).color, c.lens.tone(-0.25).color, c.lens.tone(0.3).color], center: .center))
                    .overlay(Circle().inset(by: h * 0.18).stroke(Color.white.opacity(0.35), lineWidth: 1))
                    .frame(width: h * 0.86, height: h * 0.86)
                    .offset(x: on ? w / 2 - h * 0.5 : -w / 2 + h * 0.5)
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1.5)
            }
            .frame(width: w, height: h)
        }
    }

    private func key(_ c: PartColors, icon: String, down: Bool, kind: SwitchKind, h: CGFloat) -> some View {
        let shape = kind == .bubble ? AnyInsettableShape(Capsule()) : AnyInsettableShape(RoundedRectangle(cornerRadius: kind == .tab ? 2 : 5, style: .continuous))
        return ZStack {
            shape.fill(LinearGradient(colors: [c.buttons.tone(down ? -0.15 : 0.2).color, c.buttons.tone(down ? -0.3 : -0.12).color], startPoint: .top, endPoint: .bottom))
            shape.strokeBorder(Color.black.opacity(0.25), lineWidth: 0.8)
            Image(systemName: icon).font(.system(size: h * 0.4, weight: .semibold))
                .foregroundStyle(W.readable(on: c.buttons, prefer: c.trim).color.opacity(down ? 1 : 0.6))
        }
        .offset(y: down ? 2 : 0)
        .shadow(color: .black.opacity(down ? 0.1 : 0.35), radius: down ? 0.5 : 2, y: down ? 0.5 : 2)
    }
}

// MARK: - counter (SHOTS): shows prints left / taken; tap steps the shot mode

struct CounterPart: View {
    let size: CGSize
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var roll: RollStore
    @EnvironmentObject var store: WorldStore

    var body: some View {
        let c = PartColors(store)
        let n = settings.filmPack ? model.packLeft : roll.items.count
        let digits = String(format: "%03d", min(999, n))
        let kind = store.world.parts.counter
        VStack(spacing: 2) {
            Text(verbatim: model.shotMode == .single ? "SHOTS" : model.shotMode.badge).font(W.font(8, .semibold)).tracking(1.4)
                .foregroundStyle(c.ink.color.opacity(0.85)).lineLimit(1).minimumScaleFactor(0.6)
            Button { model.cycleShotMode() } label: { face(kind, digits, c, n: n) }
                .buttonStyle(PressStyle(depth: 1))
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("btn.shots")
        .accessibilityLabel("Shot mode")
        .accessibilityValue("\(model.shotMode.rawValue), \(n)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.cycleShotMode() }
    }

    @ViewBuilder private func face(_ kind: CounterKind, _ s: String, _ c: PartColors, n: Int) -> some View {
        let h = min(size.height * 0.6, 32)
        switch kind {
        case .abacus, .baubles, .candles, .lamps:
            HStack(spacing: h * 0.18) {
                ForEach(0..<3, id: \.self) { i in
                    Circle().fill(i < (n % 4) ? c.lens.color : c.buttons.tone(-0.3).color.opacity(0.7))
                        .overlay(Circle().stroke(Color.black.opacity(0.25), lineWidth: 0.8))
                        .shadow(color: i < (n % 4) ? c.lens.color.opacity(0.7) : .clear, radius: 4)
                        .frame(width: h * 0.62, height: h * 0.62)
                }
            }
            .frame(height: h)
        case .needle:
            ZStack {
                Circle().trim(from: 0.55, to: 0.95).stroke(c.ink.color.opacity(0.6), lineWidth: 1.5).frame(width: h * 1.6, height: h * 1.6).offset(y: h * 0.35)
                Capsule().fill(Color.red).frame(width: 2, height: h * 0.7).offset(y: -h * 0.05).rotationEffect(.degrees(Double(n % 10) * 12 - 54), anchor: .bottom)
                Text(verbatim: s).font(.system(size: h * 0.32, weight: .bold, design: .monospaced)).foregroundStyle(c.ink.color).offset(y: h * 0.42)
            }
            .frame(height: h)
        case .roman:
            Text(verbatim: n > 0 && n < 40 ? Self.roman(n) : s).font(W.display(h * 0.55)).foregroundStyle(c.ink.color)
                .padding(.horizontal, 8).frame(height: h).background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.35)))
        default:
            let lcd = kind == .sevenseg || kind == .lcd
            HStack(spacing: 2) {
                ForEach(Array(s.enumerated()), id: \.offset) { _, ch in
                    Text(verbatim: String(ch))
                        .font(.system(size: h * 0.6, weight: lcd ? .bold : .semibold, design: .monospaced))
                        .foregroundStyle(lcd ? c.lens.color : Color(white: 0.92))
                        .shadow(color: lcd ? c.lens.color.opacity(0.7) : .clear, radius: 3)
                        .frame(width: h * 0.66, height: h)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(kind == .window ? 0.55 : 0.85)))
                        .overlay(Rectangle().fill(Color.white.opacity(kind == .flip || kind == .splitflap ? 0.18 : 0)).frame(height: 0.8))
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 4).fill(c.trim.tone(-0.4).color))
        }
    }

    static func roman(_ n: Int) -> String {
        let t: [(Int, String)] = [(10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")]
        var v = n, out = ""
        for (k, s) in t { while v >= k { out += s; v -= k } }
        return out
    }
}

// MARK: - timer

struct TimerPart: View {
    let size: CGSize
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: WorldStore

    var body: some View {
        let c = PartColors(store)
        let t = settings.timer
        let kind = store.world.parts.timer
        let h = min(size.height * 0.6, 32)
        VStack(spacing: 2) {
            Text(verbatim: "TIMER").font(W.font(8, .semibold)).tracking(1.4).foregroundStyle(c.ink.color.opacity(0.85))
            Button { model.cycleTimer() } label: {
                HStack(spacing: 4) {
                    Image(systemName: icon(kind)).font(.system(size: h * 0.42, weight: .semibold))
                        .rotationEffect(.degrees(t == 0 ? 0 : (t == 3 ? 120 : 240)))
                    Text(verbatim: t == 0 ? "OFF" : "\(t)s").font(W.font(h * 0.4, .bold)).monospacedDigit()
                }
                .foregroundStyle(W.readable(on: c.buttons, prefer: RGB(0.12, 0.11, 0.11)).color)
                .padding(.horizontal, 10).frame(minWidth: size.width * 0.8, minHeight: h)
                .background(shape(kind).fill(LinearGradient(colors: [c.buttons.tone(0.18).color, c.buttons.tone(-0.18).color], startPoint: .top, endPoint: .bottom)))
                .overlay(shape(kind).strokeBorder(t > 0 ? c.lens.color : Color.black.opacity(0.25), lineWidth: t > 0 ? 2 : 0.8))
                .shadow(color: .black.opacity(0.3), radius: 2, y: 2)
            }
            .buttonStyle(PressStyle(depth: 1.5))
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("btn.timer")
        .accessibilityLabel("Self-timer")
        .accessibilityValue(t == 0 ? "Off" : "\(t) seconds")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.cycleTimer() }
    }

    private func icon(_ k: TimerKind) -> String {
        switch k {
        case .hourglass: return "hourglass"
        case .windup, .key, .pianokey: return "key.horizontal.fill"
        case .crescent: return "moon.fill"
        case .clockwork: return "clock.fill"
        default: return "timer"
        }
    }

    private func shape(_ k: TimerKind) -> AnyInsettableShape {
        switch k {
        case .knob, .clockwork, .crescent, .redbutton: return AnyInsettableShape(Capsule())
        default: return AnyInsettableShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }
}

/// Type-erased insettable shape (fill + strokeBorder).
struct AnyInsettableShape: InsettableShape {
    private let make: (CGRect, CGFloat) -> Path
    private var inset: CGFloat = 0
    init<S: InsettableShape>(_ s: S) { make = { r, i in s.inset(by: i).path(in: r) } }
    func path(in rect: CGRect) -> Path { make(rect, inset) }
    func inset(by amount: CGFloat) -> AnyInsettableShape { var c = self; c.inset += amount; return c }
}

// MARK: - album

struct AlbumPart: View {
    let size: CGSize
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var roll: RollStore
    @EnvironmentObject var store: WorldStore

    var body: some View {
        let c = PartColors(store)
        let kind = store.world.parts.album
        let latest = roll.items.first.flatMap { roll.thumbnail($0) }
        let d = min(size.width, size.height * 1.05)
        Button {
            MainLag.shared.mark("roll")
            model.feel.play(.albumOpen)
            model.router.showRoll = true
        } label: {
            ZStack {
                frame(kind, c, d: d)
                photo(latest, kind: kind, d: d)
                if !roll.items.isEmpty {
                    Text(verbatim: "\(min(roll.items.count, 999))")
                        .font(W.font(10, .bold)).monospacedDigit()
                        .foregroundStyle(W.readable(on: c.lens, prefer: RGB(1, 1, 1)).color)
                        .padding(.horizontal, 6).frame(minWidth: 20, minHeight: 20)
                        .background(Capsule().fill(c.lens.color))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
                        .offset(x: d * 0.42, y: -d * 0.4)
                }
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(depth: 2))
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("btn.roll")
        .accessibilityLabel("Album")
        .accessibilityValue("\(roll.items.count) prints")
        .accessibilityAddTraits(.isButton)
    }

    private func outline(_ k: AlbumKind) -> AnyInsettableShape {
        switch k {
        case .bubble, .porthole: return AnyInsettableShape(Circle())
        case .locket: return AnyInsettableShape(Ellipse())
        case .niche: return AnyInsettableShape(UnevenRoundedRectangle(topLeadingRadius: 40, bottomLeadingRadius: 6, bottomTrailingRadius: 6, topTrailingRadius: 40))
        default: return AnyInsettableShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    @ViewBuilder private func frame(_ k: AlbumKind, _ c: PartColors, d: CGFloat) -> some View {
        let s = outline(k)
        ZStack {
            if k == .fanned || k == .stack {
                ForEach(0..<3, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.96))
                        .frame(width: d * 0.62, height: d * 0.72)
                        .rotationEffect(.degrees(Double(i - 1) * (k == .fanned ? 12 : 4)))
                        .shadow(color: .black.opacity(0.3), radius: 2, y: 1.5)
                }
            } else {
                s.fill(LinearGradient(colors: [c.trim.tone(0.3).color, c.trim.tone(-0.3).color], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: d * 0.94, height: d * 0.94)
                    .shadow(color: .black.opacity(0.4), radius: 3, y: 2)
                s.inset(by: d * 0.07).fill(Color.black.opacity(0.55)).frame(width: d * 0.94, height: d * 0.94)
                if k == .drawer {
                    Capsule().fill(c.lens.color).frame(width: d * 0.3, height: 4).offset(y: d * 0.4)
                }
            }
        }
    }

    @ViewBuilder private func photo(_ img: UIImage?, kind: AlbumKind, d: CGFloat) -> some View {
        let w = d * 0.56
        ZStack {
            RoundedRectangle(cornerRadius: 2).fill(Color(white: 0.97))
            if let img {
                Image(uiImage: img).resizable().scaledToFill().frame(width: w * 0.86, height: w * 0.86).clipped().offset(y: -w * 0.06)
            } else {
                Rectangle().fill(Color(white: 0.75)).frame(width: w * 0.86, height: w * 0.86).offset(y: -w * 0.06)
            }
        }
        .frame(width: w, height: w * 1.15)
        .rotationEffect(.degrees(kind == .fanned ? 4 : -3))
        .shadow(color: .black.opacity(0.35), radius: 2, y: 1.5)
    }
}

// MARK: - name plate (decorative, readable: B5)

struct NamePlatePart: View {
    let size: CGSize
    @EnvironmentObject var store: WorldStore

    var body: some View {
        let w = store.world
        let c = PartColors(store)
        let k = w.parts.nameplate
        let plate: RGB = k == .neon || k == .splitflap ? RGB(0.06, 0.06, 0.07) : (k == .sticker || k == .block ? c.lens : c.trim.tone(0.15))
        let ink: RGB = k == .neon ? c.lens : W.readable(on: plate, prefer: RGB(hex: w.palette.ink))
        HStack(spacing: 6) {
            Text(verbatim: "N°\(w.number)").font(W.font(min(size.height * 0.3, 11), .semibold)).foregroundStyle(ink.color.opacity(0.8))
            Text(verbatim: k == .script ? w.name : w.name.uppercased())
                .font(W.display(min(size.height * 0.48, 20)))
                .foregroundStyle(ink.color)
                .shadow(color: k == .neon ? c.lens.color : .clear, radius: 5)
                .lineLimit(1).minimumScaleFactor(0.5)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: size.width, minHeight: min(size.height * 0.72, 40))
        .background(
            RoundedRectangle(cornerRadius: k == .sticker || k == .ribbon ? 12 : 4, style: .continuous)
                .fill(LinearGradient(colors: [plate.tone(0.18).color, plate.tone(-0.12).color], startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1.5)
        )
        .overlay(alignment: .leading) { if k == .riveted || k == .plaque { screws } }
        .frame(width: size.width, height: size.height)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("camera.theme")
        .accessibilityLabel("\(w.name) camera")
        .accessibilityValue(w.id)
    }

    private var screws: some View {
        HStack {
            Circle().fill(Color.black.opacity(0.35)).frame(width: 4, height: 4)
            Spacer()
            Circle().fill(Color.black.opacity(0.35)).frame(width: 4, height: 4)
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - PRO opener

struct ProOpenerPart: View {
    let size: CGSize
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var store: WorldStore

    var body: some View {
        let c = PartColors(store)
        let k = store.world.parts.pro
        Button { model.setDrawer(!model.drawerOpen) } label: {
            ZStack {
                face(k, c)
                HStack(spacing: 6) {
                    Image(systemName: model.drawerOpen ? "chevron.down" : "chevron.up").font(.system(size: 10, weight: .bold)).foregroundStyle(c.lens.color)
                    Text(verbatim: "PRO").font(W.font(12, .bold)).tracking(2.5)
                        .foregroundStyle(W.readable(on: faceRGB(k, c), prefer: c.ink).color)
                }
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(depth: 1.5))
        .offset(y: k == .spider && model.drawerOpen ? 6 : 0)
        .gesture(DragGesture(minimumDistance: 12).onEnded { v in
            if k == .spider || k == .chain || k == .bead {
                // Halloween (spiderPull) and the pull-strings: pull down on the thread to open, pull again to close
                if v.translation.height > 10 { model.setDrawer(!model.drawerOpen) } else if v.translation.height < -10 { model.setDrawer(true) }
            } else if v.translation.height < -10 { model.setDrawer(true) } else if v.translation.height > 10 { model.setDrawer(false) }
        })
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("drawer.handle")
        .accessibilityLabel("PRO controls")
        .accessibilityValue(model.drawerOpen ? "open" : "closed")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.setDrawer(!model.drawerOpen) }
    }

    private func faceRGB(_ k: ProKind, _ c: PartColors) -> RGB {
        switch k {
        case .bar, .coinflap: return RGB(0.12, 0.12, 0.13)
        default: return c.buttons
        }
    }

    @ViewBuilder private func face(_ k: ProKind, _ c: PartColors) -> some View {
        let f = faceRGB(k, c)
        let h = min(size.height * 0.6, 30)
        switch k {
        case .tassel, .bead, .chain, .spider:
            ZStack(alignment: .top) {
                Rectangle().fill(c.trim.color).frame(width: 2, height: h * 1.1)
                Capsule().fill(LinearGradient(colors: [f.tone(0.2).color, f.tone(-0.2).color], startPoint: .top, endPoint: .bottom))
                    .frame(width: size.width * 0.72, height: h)
                    .offset(y: h * 0.25)
            }
        case .ribbon:
            RoundedRectangle(cornerRadius: 3).fill(LinearGradient(colors: [c.lens.tone(0.15).color, c.lens.tone(-0.15).color], startPoint: .top, endPoint: .bottom))
                .frame(width: size.width * 0.9, height: h)
                .shadow(color: .black.opacity(0.3), radius: 2, y: 1.5)
        default:
            ZStack {
                Capsule().fill(LinearGradient(colors: [f.tone(0.12).color, f.tone(-0.1).color], startPoint: .top, endPoint: .bottom))
                HStack {
                    knurl
                    Spacer()
                    knurl
                }
                .padding(.horizontal, 6)
            }
            .frame(width: size.width * 0.96, height: h)
            .overlay(Capsule().strokeBorder(Color.black.opacity(0.4), lineWidth: 1))
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1.5)
        }
    }

    private var knurl: some View {
        HStack(spacing: 1.5) { ForEach(0..<6, id: \.self) { _ in Rectangle().fill(Color.white.opacity(0.18)).frame(width: 1, height: 14) } }
    }
}

// MARK: - flash + settings

struct FlashPart: View {
    let size: CGSize
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var store: WorldStore

    var body: some View {
        let c = PartColors(store)
        Button { model.tapFlash() } label: {
            ZStack(alignment: .top) {
                UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 10)
                    .fill(LinearGradient(colors: [c.trim.tone(0.2).color, c.trim.tone(-0.2).color], startPoint: .top, endPoint: .bottom))
                VStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 3).fill(LinearGradient(colors: [Color(white: 0.98), Color(white: 0.82)], startPoint: .top, endPoint: .bottom))
                        .overlay(HStack(spacing: 2) { ForEach(0..<7, id: \.self) { _ in Rectangle().fill(Color.black.opacity(0.06)).frame(width: 1) } })
                        .frame(width: size.width * 0.7, height: size.height * 0.32)
                        .shadow(color: engine.flash == .off ? .clear : Color.white, radius: engine.flash == .off ? 0 : 6)
                    Image(systemName: engine.flash == .on ? "bolt.fill" : (engine.flash == .auto ? "bolt.badge.automatic.fill" : "bolt.slash.fill"))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(W.readable(on: c.trim, prefer: c.buttons).color)
                }
                .padding(.top, 6)
            }
            .frame(width: size.width, height: size.height)
            .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(depth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("btn.flash")
        .accessibilityLabel("Flash")
        .accessibilityValue(engine.flash == .on ? "On" : (engine.flash == .auto ? "Auto" : "Off"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.tapFlash() }
    }
}

struct SettingsPuck: View {
    let size: CGSize
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var store: WorldStore
    var body: some View {
        let c = PartColors(store)
        Button {
            model.feel.play(.button)
            model.router.showSettings = true
        } label: {
            Image(systemName: "gearshape.fill").font(.system(size: 13, weight: .semibold))
                .foregroundStyle(W.readable(on: c.trim, prefer: c.buttons).color)
                .frame(width: size.width, height: size.height)
                .background(Capsule().fill(LinearGradient(colors: [c.trim.tone(0.2).color, c.trim.tone(-0.25).color], startPoint: .top, endPoint: .bottom)))
                .overlay(Capsule().strokeBorder(Color.black.opacity(0.3), lineWidth: 0.8))
                .contentShape(Rectangle().inset(by: -6))
        }
        .buttonStyle(PressStyle(depth: 1))
        .accessibilityIdentifier("btn.settings")
        .accessibilityLabel("Settings")
    }
}

/// A small round puck of the theme's control material (drawer rows, shot-mode button).
struct WorldPuck<Label: View>: View {
    let on: Bool
    let d: CGFloat
    @ViewBuilder let label: () -> Label
    var body: some View {
        let c = PartColors(WorldStore.shared)
        let fill = on ? c.lens : c.buttons
        ZStack {
            Circle().fill(LinearGradient(colors: [fill.tone(0.2).color, fill.tone(-0.2).color], startPoint: .top, endPoint: .bottom))
            Circle().strokeBorder(Color.black.opacity(0.3), lineWidth: 0.8)
            label().foregroundStyle(W.readable(on: fill, prefer: RGB(0.1, 0.1, 0.1)).color)
        }
        .frame(width: d, height: d)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }
}

/// A tiny self-contained camera picture for places outside the camera screen (unlock sheet, chooser strip).
struct MiniCamera: View {
    let world: ThemeWorld
    let height: CGFloat
    var body: some View {
        let body = WorldStore.base(world, .body), trim = WorldStore.base(world, .trim), lens = WorldStore.base(world, .lens)
        let w = height * 0.62
        ZStack {
            RoundedRectangle(cornerRadius: w * 0.14, style: .continuous)
                .fill(LinearGradient(colors: [body.tone(0.15).color, body.tone(-0.2).color], startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: w * 0.1, style: .continuous).fill(trim.color)
                .frame(width: w * 0.84, height: w * 0.84 * 4 / 3 * 0.8).offset(y: -height * 0.12)
            RoundedRectangle(cornerRadius: w * 0.07, style: .continuous).fill(Color.black.opacity(0.75))
                .frame(width: w * 0.7, height: w * 0.7 * 4 / 3 * 0.8).offset(y: -height * 0.12)
            Circle().fill(lens.color).frame(width: w * 0.3, height: w * 0.3).offset(x: w * 0.22, y: height * 0.3)
            Circle().fill(trim.tone(0.2).color).frame(width: w * 0.2, height: w * 0.2).offset(x: -w * 0.22, y: height * 0.3)
        }
        .frame(width: w, height: height)
    }
}
