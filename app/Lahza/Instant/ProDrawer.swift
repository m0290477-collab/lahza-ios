import SwiftUI
import UIKit

/// Pull-up cream drawer with every pro control: AUTO/MAN, photo/video, shutter/ISO/WB/focus/EV knobs,
/// the 8 looks on a film strip, RAW / grid / histogram / zebra / peaking, lenses, macro, self-timer.
struct ProDrawer: View {
    let lay: BodyLayout
    @EnvironmentObject var model: AppModel

    static func needed(_ u: CGFloat) -> CGFloat { 352 * u }

    var body: some View {
        let u = lay.u
        let r = lay.drawer
        let du: CGFloat = u * min(1.0, r.height / Self.needed(u), r.width / (330 * u))
        let h: CGFloat = min(r.height, Self.needed(du))
        let w: CGFloat = r.width
        ZStack(alignment: .bottom) {
            if model.drawerOpen {
                DrawerTray(u: du)
                    .frame(width: w, height: h)
                    .transition(.move(edge: .bottom))
            }
        }
        .frame(width: w + 20 * u, height: h + 14 * u, alignment: .bottom)
        .clipped()
        .position(x: r.midX, y: r.maxY - (h + 14 * u) / 2)
    }
}

struct DrawerTray: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        VStack(spacing: 8 * u) {
            HStack(spacing: 8 * u) {
                // the mode pill keeps its whole words (owner, build 10: it showed "AU…" / "MA…")
                ModeSegment(u: u)
                    .fixedSize()
                    .layoutPriority(2)
                // build 55 (owner): photo / video moved onto the camera body (BodyModeSwitch)
                Spacer(minLength: 8 * u)
                Button { model.feel.play(.pop); model.showCustomize = true } label: { Image(systemName: "paintpalette.fill") }
                    .buttonStyle(ClayButtonStyle(size: 30 * u, tone: .coral, feel: nil))
                    .accessibilityIdentifier("btn.customize")
                    .accessibilityLabel(L("hub.customize"))
                Button { model.showSettings = true } label: { Image(systemName: "gearshape.fill") }
                    .buttonStyle(ClayButtonStyle(size: 30 * u, tone: .sky, feel: .pop))
                    .accessibilityIdentifier("btn.settings")
                    .accessibilityLabel(L("a11y.settings"))
            }
            .frame(height: 32 * u)
            KnobRow(u: u).frame(height: 86 * u)
            FilmStripPicker(u: u).frame(height: 60 * u)
            AidToggles(u: u).frame(height: 48 * u)
            LensRow(u: u).frame(height: 44 * u)
        }
        .padding(.horizontal, 14 * u)
        .padding(.vertical, 12 * u)
        .background(
            ZStack {
                Warm.fill(RoundedRectangle(cornerRadius: 22 * u, style: .continuous))
                // side rails like a drawer front
                HStack {
                    Capsule().fill(Warm.deep.opacity(0.55)).frame(width: 5 * u)
                    Spacer()
                    Capsule().fill(Warm.deep.opacity(0.55)).frame(width: 5 * u)
                }
                .padding(.horizontal, 5 * u).padding(.vertical, 18 * u)
            }
            .shadow(color: Clay.shadow.opacity(0.35), radius: 10 * u, y: -2 * u)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drawer.panel")
    }
}

/// AUTO | MAN segmented pill.
struct ModeSegment: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let man = engine.manual
        HStack(spacing: 0) {
            seg(L("mode.auto"), on: !man)
            seg(L("mode.manual"), on: man)
        }
        .padding(2 * u)
        .background(Capsule().fill(Warm.deep.opacity(0.6)))
        .contentShape(Capsule())
        .onTapGesture { model.toggleManual() }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("toggle.auto")
        .accessibilityLabel(L("a11y.lever"))
        .accessibilityValue(man ? L("mode.manual") : L("mode.auto"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.toggleManual() }
    }

    private func seg(_ t: String, on: Bool) -> some View {
        Text(verbatim: t)
            .font(Clay.font(11 * u, .heavy))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(on ? Warm.ink(on: ThemeStore.shared.theme.rgb(.body)) : Warm.inkSoft)
            .padding(.horizontal, 9 * u)
            .frame(height: 24 * u)
            .background(Capsule().fill(on ? Clay.coral : Color.clear).shadow(color: Clay.shadow.opacity(on ? 0.3 : 0), radius: 2, y: 1))
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: on)
    }
}

/// camera icon · coral pill · video icon.
struct CaptureSwitch: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let video = engine.mode == .video
        HStack(spacing: 6 * u) {
            Image(systemName: "camera.fill").foregroundStyle(video ? Warm.inkSoft : Warm.ink)
            PillSwitch(on: video, width: 46 * u, height: 24 * u, onTone: Clay.coral, offTone: Clay.coral)
            Image(systemName: "video.fill").foregroundStyle(video ? Warm.ink : Warm.inkSoft)
        }
        .font(.system(size: 12 * u, weight: .bold))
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

/// Shutter · ISO · WB · Focus · EV as chunky rotary knobs.
struct KnobRow: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            knob(.shutter, .cream)
            knob(.iso, .sky)
            knob(.wb, .coral)
            knob(.focus, .cream)
            knob(.ev, .sky)
        }
    }

    private func knob(_ p: ManualParam, _ tone: ClayButtonStyle.Tone) -> some View {
        let count = max(2, model.knobValues[p]?.count ?? 2)
        let active = engine.manual || p == .ev
        return VStack(spacing: 3 * u) {
            ClayKnob(rotor: model.rotor(p), count: count, tone: tone, d: 46 * u, u: u)
                .accessibilityIdentifier("knob.\(p.rawValue)")
                .accessibilityLabel(L("param.\(p.rawValue)"))
                .accessibilityValue(model.knobLabel(p))
            Text(verbatim: model.knobLabel(p))
                .font(Clay.font(11 * u, .heavy)).monospacedDigit()
                .foregroundStyle(active ? Warm.accentText : Warm.inkSoft)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(verbatim: L("knob.\(p.rawValue)"))
                .font(Clay.font(9 * u, .bold))
                .foregroundStyle(Warm.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
    }
}

/// One knob: tick arc, ribbed plastic cap, pointer. Turning it clicks once per stop.
struct ClayKnob: View {
    @ObservedObject var rotor: DetentRotor
    let count: Int
    let tone: ClayButtonStyle.Tone
    let d: CGFloat
    let u: CGFloat

    var body: some View {
        let step = 270.0 / Double(max(1, count - 1))
        ZStack {
            // tick arc
            ForEach(0..<min(count, 14), id: \.self) { k in
                let frac = Double(k) / Double(max(1, min(count, 14) - 1))
                Circle().fill(Warm.ink.opacity(0.35))
                    .frame(width: 2.6 * u, height: 2.6 * u)
                    .offset(y: -d / 2 - 5 * u)
                    .rotationEffect(.degrees(-135 + 270 * frac))
            }
            // build 23: a machined aluminium knob (spun finish, fine knurl, engraved accent pointer), no candy plastic
            Circle().fill(Color.black.opacity(0.55)).frame(width: d, height: d).offset(y: 2 * u).blur(radius: 2 * u)
            ZStack {
                Circle().fill(AngularGradient(colors: [Color(white: 0.86), Color(white: 0.62), Color(white: 0.92), Color(white: 0.58),
                                                       Color(white: 0.88), Color(white: 0.64), Color(white: 0.86)], center: .center))
                    .frame(width: d, height: d)
                ForEach(0..<36, id: \.self) { k in
                    Rectangle().fill(Color.black.opacity(0.22)).frame(width: 0.8 * u, height: 3.5 * u)
                        .offset(y: -d / 2 + 1.75 * u)
                        .rotationEffect(.degrees(Double(k) * 10))
                }
                Circle().fill(RadialGradient(colors: [Color(white: 0.9), Color(white: 0.74)], center: UnitPoint(x: 0.4, y: 0.35), startRadius: 0, endRadius: d * 0.4))
                    .frame(width: d * 0.72, height: d * 0.72)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.18), lineWidth: 0.6))
                Capsule().fill(Clay.pal.accentRGB.mixed(RGB(0.1, 0.1, 0.1), 0.25).color)
                    .frame(width: 2.2 * u, height: d * 0.22)
                    .offset(y: -d * 0.25)
            }
            .rotationEffect(.degrees(-135 + rotor.position * step))
        }
        .frame(width: d + 14 * u, height: d + 14 * u)
        .rotary(rotor, degPerStep: max(8, step), size: d + 14 * u)
    }

    @ViewBuilder private var fill: some View {
        switch tone {
        case .sky: ClayFill.sky(Circle())
        case .coral: ClayFill.coral(Circle())
        case .cream: ClayFill(shape: Circle(), light: Warm.card, base: Clay.cream, deep: Warm.deep, highlight: 0.8)
        }
    }
}

/// The 8 looks as frames on a strip of film.
struct FilmStripPicker: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4 * u) {
            HStack(spacing: 6 * u) {
                Text(verbatim: L("drawer.look")).font(Clay.font(9 * u, .bold)).foregroundStyle(Warm.inkSoft)
                Text(verbatim: model.look.name).font(Clay.font(11 * u, .heavy)).foregroundStyle(Warm.accentText)
                    .accessibilityIdentifier("drawer.lookName")
                Spacer()
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5 * u) {
                        ForEach(model.visibleLooks) { look in
                            let on = look.id == model.look.id
                            Button { model.selectLook(id: look.id) } label: {
                                ZStack {
                                    LookTint.color(look.id)
                                    if let img = LookSwatch.image(look.id) { Image(uiImage: img).resizable().scaledToFill() }
                                }
                                .frame(width: 44 * u, height: 32 * u)
                                .clipShape(RoundedRectangle(cornerRadius: 3 * u, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 4 * u, style: .continuous).strokeBorder(on ? Clay.coral : Color.clear, lineWidth: 2.5 * u).padding(-2 * u))
                                .scaleEffect(on ? 1.06 : 1)
                            }
                            .buttonStyle(.plain)
                            .id(look.id)
                            .accessibilityIdentifier("look.\(look.id)")
                            .accessibilityLabel(look.name)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 8 * u)
                    .padding(.vertical, 7 * u)
                    .background(FilmBand(u: u))
                }
                .onAppear { proxy.scrollTo(model.look.id, anchor: .center) }
            }
            .frame(height: 46 * u)
            .clipShape(RoundedRectangle(cornerRadius: 6 * u, style: .continuous))
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.7), value: model.lookIndex)
    }
}

/// Dark film base with sprocket holes along both edges.
struct FilmBand: View {
    let u: CGFloat
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 5 * u), with: .color(Color(red: 0.17, green: 0.15, blue: 0.15)))
            var x: CGFloat = 4 * u
            while x < size.width - 4 * u {
                for y in [1.8 * u, size.height - 5.3 * u] {
                    ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: 4 * u, height: 3.5 * u), cornerRadius: 1), with: .color(Clay.cream.opacity(0.85)))
                }
                x += 9 * u
            }
        }
    }
}

/// RAW · GRID · HIST · ZEBRA · PEAK.
struct AidToggles: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        HStack(spacing: 0) {
            if engine.rawSupported && engine.mode == .photo {
                item("RAW", $settings.raw, "toggle.raw", L("settings.raw"))
            }
            item(L("aid.grid"), $settings.grid, "aid.grid", L("settings.grid"))
            item(L("aid.hist"), $settings.histogram, "aid.histogram", L("settings.histogram"))
            item(L("aid.zebra"), $settings.zebra, "aid.zebra", L("settings.zebra"))
            item(L("aid.peak"), $settings.peaking, "aid.peaking", L("settings.peaking"))
        }
    }

    private func item(_ caption: String, _ b: Binding<Bool>, _ id: String, _ a11y: String) -> some View {
        Button {
            b.wrappedValue.toggle()
            model.toggleAid(b.wrappedValue)
        } label: {
            VStack(spacing: 5 * u) {
                Text(verbatim: caption).font(Clay.font(9 * u, .heavy)).foregroundStyle(Warm.ink).lineLimit(1).minimumScaleFactor(0.6)
                PillSwitch(on: b.wrappedValue, width: 40 * u, height: 22 * u)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityLabel(a11y)
        .accessibilityValue(b.wrappedValue ? L("a11y.on") : L("a11y.off"))
    }
}

/// LENS chips (+ MACRO) on the left, SELF-TIMER on the right.
struct LensRow: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        HStack(spacing: 8 * u) {
            VStack(alignment: .leading, spacing: 3 * u) {
                Text(verbatim: L("drawer.lens")).font(Clay.font(9 * u, .bold)).foregroundStyle(Warm.inkSoft)
                HStack(spacing: 6 * u) {
                    if model.isFront {
                        Text(verbatim: L("lens.front")).font(Clay.font(12 * u, .heavy)).foregroundStyle(Warm.ink)
                    } else {
                        LensChips(u: u * 0.86, prefix: "lens", light: true)
                    }
                    if engine.macroSupported && engine.mode == .photo && !model.isFront {
                        Button { model.toggleMacro() } label: {
                            Image(systemName: "camera.macro")
                                .font(.system(size: 14 * u, weight: .bold))
                                .foregroundStyle(engine.macroOn ? Warm.ink(on: ThemeStore.shared.theme.rgb(.buttons)) : Warm.ink)
                                .frame(width: 33 * u, height: 33 * u)
                                .background(Circle().fill(engine.macroOn ? Clay.sky : Warm.card))
                                .overlay(Circle().strokeBorder(Warm.deep, lineWidth: 1.5))
                                .shadow(color: Clay.shadow.opacity(0.25), radius: 2, y: 2)
                        }
                        .buttonStyle(SquishStyle())
                        .accessibilityIdentifier("btn.macro")
                        .accessibilityLabel(L("macro"))
                        .accessibilityValue(engine.macroOn ? L("a11y.on") : L("a11y.off"))
                    }
                }
            }
            Spacer(minLength: 4 * u)
            // photo fun: single print / photo booth / double exposure
            ShotModeButton(u: u)
            Button { model.cycleTimer() } label: {
                HStack(spacing: 5 * u) {
                    Image(systemName: "timer").font(.system(size: 14 * u, weight: .bold))
                    Text(verbatim: settings.timer == 0 ? L("timer.off") : "\(settings.timer)s")
                        .font(Clay.font(12 * u, .heavy)).monospacedDigit()
                }
                .foregroundStyle(settings.timer > 0 ? Warm.ink(on: ThemeStore.shared.theme.rgb(.body)) : Warm.ink)
                .padding(.horizontal, 11 * u)
                .frame(height: 33 * u)
                .background(Capsule().fill(settings.timer > 0 ? Clay.coral : Warm.card))
                .overlay(Capsule().strokeBorder(Warm.deep, lineWidth: 1.5))
                .shadow(color: Clay.shadow.opacity(0.25), radius: 2, y: 2)
            }
            .buttonStyle(SquishStyle())
            .accessibilityIdentifier("btn.timer")
            .accessibilityLabel(L("drawer.timer"))
            .accessibilityValue(settings.timer == 0 ? L("a11y.off") : "\(settings.timer)")
        }
    }
}
