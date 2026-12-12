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
                // build 64 (Machined Deck): two machined pucks, Settings in the camera's accent
                Button { model.feel.play(.pop); model.showCustomize = true } label: {
                    DeckPuck(on: false, d: 28 * u, u: u) { Image(systemName: "paintpalette.fill").font(.system(size: 12 * u, weight: .bold)) }
                }
                    .buttonStyle(SquishStyle())
                    .accessibilityIdentifier("btn.customize")
                    .accessibilityLabel(L("hub.customize"))
                Button { model.feel.play(.pop); model.showSettings = true } label: {
                    DeckPuck(on: true, d: 28 * u, u: u) { Image(systemName: "gearshape.fill").font(.system(size: 13 * u, weight: .bold)) }
                }
                    .buttonStyle(SquishStyle())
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
        // build 64 (owner picked style 1, Machined Deck): brushed graphite deck tinted by the body, bevel, screws
        .background(DeckPlate(u: u))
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
        .padding(2.5 * u)
        .background(DeckWell(shape: Capsule(), u: u))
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
        Text(verbatim: t.uppercased())
            .font(.system(size: 10 * u, weight: .semibold))
            .tracking(1.1)
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(on ? Deck.onAccent : Deck.creamDim)
            .padding(.horizontal, 10 * u)
            .frame(height: 24 * u)
            .background(Capsule().fill(on ? LinearGradient(colors: [Deck.accentLight, Deck.accent, Deck.accentDeep], startPoint: .top, endPoint: .bottom)
                                          : LinearGradient(colors: [Color.clear], startPoint: .top, endPoint: .bottom))
                .shadow(color: Color.black.opacity(on ? 0.45 : 0), radius: 2, y: 1))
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
                .font(.system(size: 11.5 * u, weight: .semibold)).monospacedDigit()
                .foregroundStyle(active ? Deck.cream : Deck.creamDim)
                .shadow(color: Color.black.opacity(0.8), radius: 0, y: -0.6)
                .lineLimit(1).minimumScaleFactor(0.6)
            Engraved(text: L("knob.\(p.rawValue)").uppercased(), size: 8 * u, weight: .medium)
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
            // build 64 (Machined Deck): cream tick scale, a knurled silver dial in a dark collar, accent pointer.
            // The scale and the dial are flattened layers; turning only rotates the cached dial layer.
            DeckTicks(count: count, d: d, u: u)
            ZStack {
                DeckDialCap(d: d, u: u)
                Capsule().fill(Deck.accent)
                    .frame(width: 2.4 * u, height: d * 0.3)
                    .offset(y: -d * 0.22)
                    .shadow(color: Color.black.opacity(0.4), radius: 0.5, y: 0.5)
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
                Engraved(text: L("drawer.look").uppercased(), size: 8.5 * u, weight: .medium)
                Text(verbatim: model.look.name).font(.system(size: 11 * u, weight: .semibold)).foregroundStyle(Deck.accentLight)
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
                                .overlay(RoundedRectangle(cornerRadius: 4 * u, style: .continuous).strokeBorder(on ? Deck.accent : Color.clear, lineWidth: 2.5 * u).padding(-2 * u))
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
            .padding(3 * u)
            .background(DeckWell(shape: RoundedRectangle(cornerRadius: 8 * u, style: .continuous), u: u))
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
            VStack(spacing: 3 * u) {
                Engraved(text: caption.uppercased(), size: 8.5 * u, weight: .bold, color: Deck.cream, tracking: 1.0)
                DeckToggle(on: b.wrappedValue, u: u)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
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
                Engraved(text: L("drawer.lens").uppercased(), size: 8.5 * u, weight: .medium)
                HStack(spacing: 4 * u) {
                    if model.isFront {
                        Text(verbatim: L("lens.front")).font(.system(size: 12 * u, weight: .semibold)).foregroundStyle(Deck.cream)
                    } else {
                        DeckLensPucks(u: u)
                    }
                    if engine.macroSupported && engine.mode == .photo && !model.isFront {
                        Button { model.toggleMacro() } label: {
                            DeckPuck(on: engine.macroOn, d: 29 * u, u: u) { Image(systemName: "camera.macro").font(.system(size: 13 * u, weight: .bold)) }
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
                DeckCapsule(on: settings.timer > 0, h: 31 * u, u: u) {
                    HStack(spacing: 5 * u) {
                        Image(systemName: "timer").font(.system(size: 13 * u, weight: .bold))
                        // build 64: one line, never "O / FF"
                        Text(verbatim: settings.timer == 0 ? L("timer.off").uppercased() : "\(settings.timer)s")
                            .font(.system(size: 11.5 * u, weight: .bold)).tracking(0.8).monospacedDigit()
                            .lineLimit(1).fixedSize()
                    }
                }
            }
            .buttonStyle(SquishStyle())
            .accessibilityIdentifier("btn.timer")
            .accessibilityLabel(L("drawer.timer"))
            .accessibilityValue(settings.timer == 0 ? L("a11y.off") : "\(settings.timer)")
        }
    }
}


/// Build 64 (Machined Deck): the lens buttons in the PRO drawer as machined pucks (selected one in the accent).
/// Same behaviour and ids as LensChips ("lens.<id>").
struct DeckLensPucks: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        HStack(spacing: 3 * u) {
            ForEach(model.backLenses) { slot in
                let idx = slot.index, lens = slot.lens
                let on = idx == engine.lensIndex && !engine.macroOn
                Button { model.selectLens(idx) } label: {
                    DeckPuck(on: on, d: 29 * u, u: u) {
                        Text(verbatim: lens.label)
                            .font(.system(size: 12 * u, weight: .bold)).monospacedDigit()
                            .rotationEffect(.degrees(model.iconAngle))
                    }
                }
                .buttonStyle(SquishStyle())
                .accessibilityIdentifier("lens.\(lens.id)")
                .accessibilityLabel(L("a11y.turret") + " " + lens.label)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}
