import SwiftUI

struct DeckRow: View {
    let width: CGFloat

    var body: some View {
        let u = min(1.15, max(0.78, width / 366))
        HStack(alignment: .center, spacing: 6 * u) {
            VStack(spacing: 10 * u) {
                RollPorthole(size: 54 * u)
                CaptureSwitch(width: 62 * u)
            }
            .frame(width: 66 * u)
            VStack(spacing: 2) {
                FilmDialView()
                    .frame(width: 100 * u, height: 86 * u)
                LookNamePlate()
            }
            ShutterView()
                .frame(width: 104 * u, height: 100 * u)
            VStack(spacing: 2) {
                TurretView()
                    .frame(width: 80 * u, height: 72 * u)
                LensPlate()
            }
        }
        .frame(width: width)
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Angle (radians, screen space, clockwise positive) of a point around a center.
private func angle(_ p: CGPoint, _ c: CGPoint) -> Double {
    atan2(Double(p.y - c.y), Double(p.x - c.x))
}

private func wrapDelta(_ d: Double) -> Double {
    var x = d
    while x > .pi { x -= 2 * .pi }
    while x < -.pi { x += 2 * .pi }
    return x
}

// MARK: film dial

struct FilmDialView: View {
    @EnvironmentObject var model: AppModel
    @State private var lastAngle: Double?
    @State private var lastTime: Date = .distantPast
    @State private var speed: Double = 0

    var body: some View {
        GeometryReader { g in
            let c = CGPoint(x: g.size.width / 2, y: g.size.height * 0.52)
            SceneHost(part: model.dialPart)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 4)
                    .onChanged { v in
                        let a = angle(v.location, c)
                        if let la = lastAngle {
                            let d = wrapDelta(a - la)
                            let now = Date()
                            let dt = max(0.004, now.timeIntervalSince(lastTime))
                            let dp = d / Double(FilmDialPart.step)
                            speed = dp / dt
                            lastTime = now
                            model.dialRotor.drag(by: dp)
                        } else {
                            model.dialRotor.beginDrag()
                            lastTime = Date()
                        }
                        lastAngle = a
                    }
                    .onEnded { _ in
                        lastAngle = nil
                        model.dialRotor.endDrag(velocity: speed * 0.6)
                        speed = 0
                    })
                .simultaneousGesture(SpatialTapGesture().onEnded { v in
                    model.dialRotor.step(v.location.x >= g.size.width / 2 ? 1 : -1)
                })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("dial.look")
        .accessibilityLabel(L("a11y.dial"))
        .accessibilityValue(model.look.name)
        .accessibilityAddTraits(.isButton)
        .accessibilityAdjustableAction { dir in model.dialRotor.step(dir == .increment ? 1 : -1) }
    }
}

struct LookNamePlate: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Button { model.showLooks = true } label: {
            HStack(spacing: 4) {
                Text(verbatim: model.look.code)
                    .font(.system(size: 9, weight: .heavy, design: .monospaced))
                    .foregroundStyle(settings.theme.accentColor)
                Text(verbatim: model.look.name)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .engraved(settings.theme)
            }
            .padding(.horizontal, 6)
            .frame(height: 20)
            .background(Capsule().fill(Color.black.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("btn.lookName")
    }
}

// MARK: shutter

struct ShutterView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @State private var down = false

    var body: some View {
        GeometryReader { g in
            SceneHost(part: model.shutterPart)
                .contentShape(Circle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !down { down = true; model.shutterDown() }
                    }
                    .onEnded { v in
                        down = false
                        let inside = v.location.x > -20 && v.location.y > -20 &&
                            v.location.x < g.size.width + 20 && v.location.y < g.size.height + 20
                        model.shutterUp(fire: inside)
                    })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("btn.shutter")
        .accessibilityLabel(engine.mode == .video ? (engine.isRecording ? L("a11y.stop") : L("a11y.record")) : L("a11y.shutter"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.fireShutter() }
    }
}

// MARK: lens turret

struct TurretView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: AppSettings
    @State private var lastAngle: Double?

    var body: some View {
        GeometryReader { g in
            let c = CGPoint(x: g.size.width / 2, y: g.size.height * 0.52)
            ZStack {
                SceneHost(part: model.turretPart)
                Text(verbatim: lensText)
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .engraved(settings.theme)
                    .offset(y: -g.size.height * 0.06)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 4)
                .onChanged { v in
                    let a = angle(v.location, c)
                    if let la = lastAngle {
                        model.turretRotor.drag(by: wrapDelta(a - la) / Double(model.turretPart.step))
                    } else {
                        model.turretRotor.beginDrag()
                    }
                    lastAngle = a
                }
                .onEnded { _ in
                    lastAngle = nil
                    model.turretRotor.endDrag(velocity: 0)
                })
            .simultaneousGesture(TapGesture().onEnded { model.nextLens() })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("turret.lens")
        .accessibilityLabel(L("a11y.turret"))
        .accessibilityValue(lensText)
        .accessibilityAddTraits(.isButton)
        .accessibilityAdjustableAction { dir in model.turretRotor.step(dir == .increment ? 1 : -1) }
    }

    private var lensText: String {
        if engine.macroOn { return "✿" }
        guard let l = engine.currentLens else { return "1×" }
        return l.label == "F" ? "F" : l.label + "×"
    }
}

struct LensPlate: View {
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Text(verbatim: engine.macroOn ? L("macro") : (engine.currentLens?.position == .front ? L("lens.front") : L("lens.back")))
            .font(.system(size: 9.5, weight: .bold, design: .rounded))
            .latinTracking(0.8)
            .engraved(settings.theme, soft: true)
            .frame(height: 20)
    }
}

// MARK: roll + photo/video switch

struct RollPorthole: View {
    let size: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var roll: RollStore
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Button { model.showRoll = true } label: {
            ZStack {
                MachinedCap(theme: settings.theme)
                Group {
                    if let first = roll.items.first, let img = roll.thumbnail(first) {
                        Image(uiImage: img).resizable().scaledToFill()
                    } else {
                        Color.black.opacity(0.85)
                        Image(systemName: "photo.stack").font(.system(size: size * 0.3)).foregroundStyle(.white.opacity(0.5))
                    }
                }
                .frame(width: size - 9, height: size - 9)
                .clipShape(Circle())
            }
            .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("btn.roll")
        .accessibilityLabel(L("a11y.roll"))
    }
}

struct CaptureSwitch: View {
    let width: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let video = engine.mode == .video
        let h = width * 0.5
        ZStack(alignment: video ? .trailing : .leading) {
            Capsule().fill(Color.black.opacity(0.55))
                .overlay(Capsule().strokeBorder(settings.theme.highlight, lineWidth: 0.8))
            HStack {
                Image(systemName: "camera.fill").font(.system(size: h * 0.36))
                Spacer()
                Image(systemName: "video.fill").font(.system(size: h * 0.36))
            }
            .foregroundStyle(Color.white.opacity(0.55))
            .padding(.horizontal, h * 0.28)
            MachinedCap(theme: settings.theme)
                .frame(width: h - 4, height: h - 4)
                .overlay(Image(systemName: video ? "video.fill" : "camera.fill")
                    .font(.system(size: h * 0.34, weight: .semibold))
                    .foregroundStyle(video ? Color.red.opacity(0.85) : settings.theme.ink))
                .padding(2)
        }
        .frame(width: width, height: h)
        .animation(.spring(response: 0.28, dampingFraction: 0.72), value: video)
        .contentShape(Capsule())
        .onTapGesture { model.setMode(video ? .photo : .video) }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("switch.capture")
        .accessibilityLabel(L("a11y.capture"))
        .accessibilityValue(video ? L("mode.video") : L("mode.photo"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.setMode(video ? .photo : .video) }
    }
}
