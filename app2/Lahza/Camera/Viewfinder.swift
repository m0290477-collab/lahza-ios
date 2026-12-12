import AVFoundation
import SwiftUI
import UIKit

/// A camera drawn as a showcase (Customize preview): no live preview surface, so the camera screen keeps the
/// one Metal view the renderer draws into.
private struct ShowcaseKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var lahzaShowcase: Bool {
        get { self[ShowcaseKey.self] }
        set { self[ShowcaseKey.self] = newValue }
    }
}

/// Build 54: the camera chooser draws the camera with no screen backdrop of its own, so it blends into the chooser.
private struct NoBackdropKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var lahzaNoBackdrop: Bool {
        get { self[NoBackdropKey.self] }
        set { self[NoBackdropKey.self] = newValue }
    }
}

struct ViewfinderView: View {
    @Environment(\.lahzaShowcase) private var showcase
    let u: CGFloat
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: AppSettings
    @State private var dragAxis: Int = 0
    @State private var lastSteps: Int = 0
    /// Where the finger went down (for the long-press AE/AF lock).
    @State private var touchStart: CGPoint?
    /// A long press just locked: the lift that ends it is not a tap.
    @State private var suppressTap = false
    @AppStorage("coach.viewfinder.seen") private var coachSeen = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                if !showcase {
                    // build 55: Apple's preview layer on the phone (hardware path); the Core Image surface only for
                    // the simulator's demo source or while zebra / peaking are on
                    if engine.nativePreview { NativePreview(engine: engine) }
                    if !engine.nativePreview || engine.aidsPreview { PreviewSurface(renderer: engine.renderer) }
                    // the selected look as a light overlay (the full look is baked into every photo and video)
                    // (only over Apple's preview: the Core Image surface already draws the full look; UI tests can force
                    // it over the demo picture with -tintcheck <look> to check the blend)
                    if engine.nativePreview && !engine.aidsPreview { AsyncLookTint(lookID: model.look.id) }
                    if let check = LaunchArgs.value("-tintcheck") { LookTintOverlay(tint: LookOverlayTint.of(check)) }
                    // build 60: the last frame, blurred, over a camera / mode switch (no black gap)
                    if engine.switching, let still = engine.switchStill {
                        Image(uiImage: still).resizable().scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height).clipped()
                            .blur(radius: 8).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                if showcase || (!engine.hasFrame && engine.authorized != false && !engine.isDemo) {
                    // neutral glass until the first live frame (owner saw a solid dark red at launch)
                    // build 15: a showcase camera (picker, Customize) shows Lahza's own photo-like scene; the live camera
                    // shows dark glass with a soft reflection until its first frame (no picture / icon placeholder)
                    Group { if showcase {
                        Image(uiImage: DemoArt.scene).resizable().scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height).clipped()
                            .allowsHitTesting(false)
                    } else {
                    ZStack {
                        LinearGradient(colors: [Color(red: 0.10, green: 0.12, blue: 0.16), Color(red: 0.02, green: 0.03, blue: 0.05)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                    .clipped()
                    } }
                    .transition(.opacity)
                    .allowsHitTesting(false)
                }
                if settings.grid { GridOverlay() }
                if let p = model.focusPoint { FocusReticle(locked: model.aeafLocked).position(p) }
                FlashBurst(trigger: model.flashBurst)
                if engine.authorized == false { PermissionCard(kind: .camera).scaleEffect(0.86) }
                if engine.asleep && !showcase { SleepCover().transition(.opacity) }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { v in
                if !coachSeen { coachSeen = true }
                let p = CGPoint(x: v.location.x / max(1, geo.size.width), y: v.location.y / max(1, geo.size.height))
                if suppressTap { suppressTap = false; return }
                if model.aeafLocked { model.unlockAEAF(sound: false) }
                model.focusPoint = v.location
                model.feel.play(.focusTick)
                engine.focus(at: p)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    if model.focusPoint == v.location { model.focusPoint = nil }
                }
            })
            // long press: AE/AF lock at the finger (B10); a tap anywhere unlocks
            .simultaneousGesture(DragGesture(minimumDistance: 0)
                .onChanged { v in if touchStart == nil { touchStart = v.startLocation; suppressTap = false } }
                .onEnded { _ in touchStart = nil })
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.55, maximumDistance: 12).onEnded { _ in
                guard !showcase, let loc = touchStart else { return }
                if !coachSeen { coachSeen = true }
                let p = CGPoint(x: loc.x / max(1, geo.size.width), y: loc.y / max(1, geo.size.height))
                suppressTap = true
                model.lockAEAF(at: p, viewPoint: loc)
            })
            .simultaneousGesture(DragGesture(minimumDistance: 14)
                .onChanged { v in
                    // up/down = exposure; left/right = a swipe to the next / previous camera (build 15)
                    if dragAxis == 0 {
                        dragAxis = abs(v.translation.height) >= abs(v.translation.width) ? 1 : 2
                        lastSteps = 0
                        if dragAxis == 1 { model.scrub = .ev }
                    }
                    guard dragAxis == 1 else { return }
                    let px: CGFloat = 16 * u
                    let steps: Int = Int((-v.translation.height / px).rounded(.towardZero))
                    let delta = steps - lastSteps
                    if delta != 0 {
                        model.rotor(.ev).step(delta)
                        lastSteps = steps
                    }
                }
                .onEnded { v in
                    if !coachSeen { coachSeen = true }
                    // build 27 (owner): cameras are no longer switched from the viewfinder
                    dragAxis = 0
                    lastSteps = 0
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { model.scrub = nil }
                })
        }
        .scaleEffect(x: 1, y: 1)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("vf.preview")
    }
}

/// White flash over the picture each time the shutter fires.
struct FlashBurst: View {
    let trigger: Int
    @State private var on = false
    var body: some View {
        Color.white.opacity(on ? 0.92 : 0)
            .allowsHitTesting(false)
            .onChange(of: trigger) { _, _ in
                on = true
                withAnimation(.easeOut(duration: 0.35)) { on = false }
            }
    }
}

/// On-glass information: lens chips (top), recording time, manual readout, histogram, countdown,
/// the exposure / focus scale while you drag, and the look name when the dial turns.
struct ViewfinderHUD: View {
    let u: CGFloat
    @ObservedObject private var lenses = LensController.shared
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        ZStack {
            // photo fun: Dual shot shows both cameras live (back full, selfie in the corner)
            if model.shotMode == .dual {
                DualPreview(dual: model.dual)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("vf.dual")
            }
            // photo fun: double exposure shows the first shot faintly while you line up the second
            if let g = model.doubleGhost, model.shotMode == .double {
                GeometryReader { gg in
                    Image(uiImage: g).resizable().scaledToFill()
                        .frame(width: gg.size.width, height: gg.size.height).clipped()
                        .opacity(0.38)
                        .blendMode(.screen)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
                .accessibilityIdentifier("vf.doubleGhost")
            }
            VStack(spacing: 6 * u) {
                if engine.isRecording {
                    RecordTime(seconds: engine.recordSeconds, u: u)
                } else if !model.drawerOpen && model.backLenses.count > 1 && !model.isFront {
                    LensChips(u: u * 0.84, prefix: "vfchip")
                        .padding(.top, 7 * u) // clear of the glass's curved top edge
                }
                Spacer()
                // kept clear of the glass's rounded corners so nothing is clipped
                HStack(alignment: .bottom, spacing: 6 * u) {
                    if settings.histogram { HistogramView(bins: engine.histogram, u: u) }
                    Spacer(minLength: 0)
                    if engine.manual { ManualReadout(u: u) }
                }
                .padding(.horizontal, 9 * u)
                .padding(.bottom, 8 * u)
            }
            .padding(9 * u)
            if settings.filmPack && engine.mode == .photo && !engine.isRecording {
                VStack {
                    HStack { Spacer(); FilmPackCounter(u: u) }
                    Spacer()
                }
                .padding(.top, 16 * u)
                .padding(.trailing, 16 * u)
                .allowsHitTesting(false)
            }
            NewPackOverlay(trigger: model.newPackTick, u: u)
            VStack {
                HStack { SoundRecBadge(u: u); Spacer() }
                Spacer()
            }
            .padding(.top, 16 * u)
            .padding(.leading, 16 * u)
            .allowsHitTesting(false)
            if model.shotMode != .single && engine.mode == .photo && !engine.isRecording {
                VStack {
                    Spacer()
                    FunModeBadge(u: u)
                }
                .padding(.bottom, 14 * u)
                .allowsHitTesting(false)
            }
            if let s = model.scrub { ScrubScale(param: s, u: u) }
            if !engine.isRecording || LensController.shared.lens != .none {
                VStack {
                    HStack { Spacer(); LensButton(u: u) }
                    Spacer()
                    LensToast(u: u).padding(.bottom, 6 * u)
                    if LensController.shared.trayOpen { LensTray(u: u).transition(.move(edge: .bottom).combined(with: .opacity)) }
                }
                .padding(.top, 4 * u)
            }
            // build 15: the viewfinder's gestures are visible (they were only found by touching it)
            if !engine.isRecording && model.countdown == nil { GestureHints(u: u) }
            if let name = model.lookToast {
                Text(verbatim: name)
                    .font(W.font(17 * u, .heavy))
                    .foregroundStyle(Color.white)
                    .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
                    .padding(.horizontal, 14 * u).frame(height: 34 * u)
                    .background(Capsule().fill(Color.black.opacity(0.32)))
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                    .id(name)
                    .rotationEffect(.degrees(model.iconAngle))
                    .accessibilityIdentifier("vf.lookToast")
            }
            if let c = model.countdown {
                if WorldStore.shared.world.parts.signature == .splitFlapCountdown {
                    SplitFlapDigit(value: c, u: u)
                        .rotationEffect(.degrees(model.iconAngle))
                        .accessibilityIdentifier("vf.countdown")
                } else {
                    Text(verbatim: "\(c)")
                        .font(W.font(96 * u, .heavy))
                        .foregroundStyle(Color.white)
                        .shadow(color: Color.black.opacity(0.5), radius: 0, y: 4)
                        .rotationEffect(.degrees(model.iconAngle))
                        .transition(.scale.combined(with: .opacity))
                        .id(c)
                        .accessibilityIdentifier("vf.countdown")
                }
            }
            if model.aeafLocked {
                VStack {
                    Text(verbatim: "AE/AF LOCK")
                        .font(W.font(11 * u, .heavy)).tracking(1.2)
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 10 * u).frame(height: 22 * u)
                        .background(Capsule().fill(Color(red: 1, green: 0.8, blue: 0.2)))
                        .padding(.top, 40 * u)
                        .rotationEffect(.degrees(model.iconAngle))
                    Spacer()
                }
                .allowsHitTesting(false)
                .transition(.opacity)
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("vf.aeaf")
                .accessibilityLabel("Focus and exposure locked")
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: model.countdown)
        .animation(.easeOut(duration: 0.2), value: model.aeafLocked)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: model.lookToast)
        .animation(.easeOut(duration: 0.2), value: model.scrub)
        .animation(.easeOut(duration: 0.25), value: model.doubleGhost != nil)
    }
}

/// A vertical exposure scale (or horizontal focus scale) with the value, while dragging on the glass.
struct ScrubScale: View {
    let param: ManualParam
    let u: CGFloat
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let ev = param == .ev
        let rotor = model.rotor(param)
        let n = max(2, rotor.count)
        let frac = Double(rotor.index) / Double(n - 1)
        VStack(spacing: 3 * u) {
            Text(verbatim: ev ? L("scrub.exposure") : L("scrub.focus"))
                .font(W.font(8.5 * u, .heavy)).foregroundStyle(Color.white.opacity(0.8))
            Text(verbatim: model.knobLabel(param))
                .font(W.font(20 * u, .heavy)).monospacedDigit().foregroundStyle(Color.white)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.25)).frame(width: 110 * u, height: 4 * u)
                HStack(spacing: 0) {
                    ForEach(0..<11, id: \.self) { k in
                        Rectangle().fill(Color.white.opacity(k == 5 ? 0.9 : 0.5)).frame(width: 1.2, height: k % 5 == 0 ? 10 * u : 6 * u)
                        if k < 10 { Spacer(minLength: 0) }
                    }
                }
                .frame(width: 110 * u)
                Circle().fill(Color.white).frame(width: 10 * u, height: 10 * u)
                    .offset(x: 110 * u * CGFloat(frac) - 5 * u)
            }
            .frame(width: 110 * u, height: 12 * u)
        }
        .padding(.horizontal, 12 * u).padding(.vertical, 8 * u)
        .background(RoundedRectangle(cornerRadius: 14 * u, style: .continuous).fill(Color.black.opacity(0.4)))
        .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("vf.scrub")
        .accessibilityValue(model.knobLabel(param))
    }
}

/// 0.5 · 1 · 2 lens chips: only the back lenses this phone has.
struct LensChips: View {
    let u: CGFloat
    let prefix: String
    var light = false
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        HStack(spacing: 5 * u) {
            ForEach(model.backLenses) { slot in
                let idx = slot.index, lens = slot.lens
                let on = idx == engine.lensIndex && !engine.macroOn
                Button { model.selectLens(idx) } label: {
                    Text(verbatim: lens.label)
                        .font(W.font(light ? 14 * u : 11.5 * u, .heavy))
                        .monospacedDigit()
                        .foregroundStyle(chipText(on))
                        .rotationEffect(.degrees(model.iconAngle))
                        .frame(width: light ? 38 * u : 27 * u, height: light ? 38 * u : 27 * u)
                        .background(Circle().fill(chipFill(on)))
                        .overlay(Circle().strokeBorder(light ? W.panelDeep : Color.white.opacity(0.25), lineWidth: light ? 1.5 : 1))
                        .shadow(color: light ? W.shadow.opacity(0.25) : .clear, radius: 2, y: 2)
                }
                .buttonStyle(SquishStyle())
                .accessibilityIdentifier("\(prefix).\(lens.id)")
                .accessibilityLabel(L("a11y.turret") + " " + lens.label)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(light ? 0 : 4 * u)
        .background(Capsule().fill(light ? Color.clear : Color.black.opacity(0.42)))
    }

    private func chipFill(_ on: Bool) -> Color {
        light ? (on ? W.accent : Color(white: 0.97)) : (on ? Color(white: 0.97) : Color.black.opacity(0.35))
    }

    private func chipText(_ on: Bool) -> Color {
        light ? (on ? Color.white : Color(white: 0.15)) : (on ? Color(white: 0.15) : Color.white)
    }
}

/// Manual mode: what the camera is set to, on the glass. Shrinks (and drops WB) to fit any width.
struct ManualReadout: View {
    let u: CGFloat
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        ViewThatFits(in: .horizontal) {
            chip(full: true)
            chip(full: false)
        }
        .accessibilityIdentifier("vf.readout")
    }

    private func chip(full: Bool) -> some View {
        HStack(spacing: 5 * u) {
            Text(verbatim: "M").foregroundStyle(Color(red: 1, green: 0.72, blue: 0.62))
            Text(verbatim: model.knobLabel(.shutter))
            Text(verbatim: "ISO" + model.knobLabel(.iso))
            if full { Text(verbatim: model.knobLabel(.wb)) }
        }
        .font(W.font(9.5 * u, .heavy))
        .monospacedDigit()
        .foregroundStyle(Color.white)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 7 * u)
        .frame(height: 19 * u)
        .background(Capsule().fill(Color.black.opacity(0.45)))
    }
}

struct RecordTime: View {
    let seconds: Int
    let u: CGFloat
    var body: some View {
        HStack(spacing: 5 * u) {
            Circle().fill(W.rec).frame(width: 8 * u, height: 8 * u)
            Text(verbatim: String(format: "%02d:%02d", seconds / 60, seconds % 60))
                .font(W.font(13 * u, .heavy)).monospacedDigit()
                .foregroundStyle(Color.white)
        }
        .padding(.horizontal, 10 * u)
        .frame(height: 24 * u)
        .background(Capsule().fill(Color.black.opacity(0.45)))
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("vf.recording")
        .accessibilityLabel(L("a11y.recLamp"))
    }
}

struct HistogramView: View {
    let bins: [Float]
    let u: CGFloat

    var body: some View {
        Canvas { ctx, size in
            guard bins.count > 1 else { return }
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height))
            for (i, v) in bins.enumerated() {
                let x = CGFloat(i) / CGFloat(bins.count - 1) * size.width
                path.addLine(to: CGPoint(x: x, y: size.height - CGFloat(v) * (size.height - 3)))
            }
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.closeSubpath()
            ctx.fill(path, with: .color(Color(white: 0.97).opacity(0.85)))
        }
        .frame(width: 60 * u, height: 24 * u)
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.42)))
        .accessibilityIdentifier("vf.histogram")
    }
}

struct GridOverlay: View {
    var body: some View {
        GeometryReader { g in
            Path { p in
                for i in 1...2 {
                    let x = g.size.width * CGFloat(i) / 3
                    let y = g.size.height * CGFloat(i) / 3
                    p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: g.size.height))
                    p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: g.size.width, y: y))
                }
            }
            .stroke(Color.white.opacity(0.22), lineWidth: 0.6)
        }
        .allowsHitTesting(false)
        .accessibilityIdentifier("vf.grid")
        .accessibilityHidden(true) // launch build: decorative for VoiceOver
    }
}

struct FocusReticle: View {
    var locked = false
    @State private var shown = false
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(locked ? Color(red: 1, green: 0.8, blue: 0.2) : W.accent, lineWidth: locked ? 2.5 : 2)
            Circle().fill(locked ? Color(red: 1, green: 0.8, blue: 0.2) : W.accent).frame(width: 5, height: 5)
        }
        .frame(width: shown ? 58 : 86, height: shown ? 58 : 86)
        .opacity(shown ? 1 : 0.2)
        .onAppear { withAnimation(.spring(response: 0.25, dampingFraction: 0.55)) { shown = true } }
        .allowsHitTesting(false)
    }
}

struct PermissionOverlay: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "camera.fill").font(.system(size: 30, weight: .bold))
            Text(verbatim: L("perm.denied.t")).font(W.font(17))
            Text(verbatim: L("perm.denied.s")).font(.footnote).multilineTextAlignment(.center).opacity(0.85)
            Button(L("perm.open")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .buttonStyle(.borderedProminent)
            .tint(W.body)
        }
        .foregroundStyle(.white)
        .padding(24)
    }
}


/// Covers a camera switch: the frozen last frame blurs, and between back and front the picture flips over
/// (edge-on at the moment the camera changes), so no dark or wrongly turned frame is ever seen.
struct SwitchCover: ViewModifier {
    let switching: Bool
    let flipping: Bool
    @State private var angle: Double = 0

    func body(content: Content) -> some View {
        content
            .blur(radius: switching ? 14 : 0)
            .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .onChange(of: switching) { _, on in
                // build 62 (owner, b61 recording: black for 1-2 s on every flip): the picture no longer waits
                // edge-on (= black glass) until the new camera's first frame. It turns over in 0.28 s on its own
                // clock and lands showing the blurred last frame; the new camera un-blurs it when it is live.
                if on && flipping {
                    withAnimation(.easeIn(duration: 0.13)) { angle = 90 }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) {
                        var t = Transaction(); t.disablesAnimations = true
                        withTransaction(t) { angle = -90 }
                        withAnimation(.easeOut(duration: 0.15)) { angle = 0 }
                    }
                } else if !on && angle != 0 {
                    withAnimation(.easeOut(duration: 0.12)) { angle = 0 }
                }
            }
    }
}


/// Build 15 (owner: "you'd never know there are controls in it"): small chips on the glass that show the
/// viewfinder gestures and the exposure value, dim after 3 s but never vanish, pulse once on open and on a camera
/// change; and a one-time coach card. Tap the EV chip to show the exposure scale.
struct GestureHints: View {
    let u: CGFloat
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var store: WorldStore
    @AppStorage("coach.viewfinder.seen") private var coachSeen = false
    @State private var bright = true
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            // EV (left edge, vertical swipe)
            Button {
                model.feel.play(.focusTick)
                model.scrub = .ev
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { if model.scrub == .ev { model.scrub = nil } }
                wake()
            } label: {
                VStack(spacing: 2 * u) {
                    Image(systemName: "chevron.up").font(.system(size: 7 * u, weight: .heavy))
                    Image(systemName: "sun.max.fill").font(.system(size: 10 * u, weight: .bold))
                    Text(verbatim: model.knobLabel(.ev)).font(W.font(8 * u, .heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    Image(systemName: "chevron.down").font(.system(size: 7 * u, weight: .heavy))
                }
                .foregroundStyle(Color.white)
                .frame(width: 30 * u, height: 62 * u)
                .background(Capsule().fill(Color.black.opacity(0.38)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                .shadow(color: .black.opacity(0.4), radius: 2)
                .frame(width: 44 * u, height: 70 * u)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("vf.hint.ev")
            .accessibilityLabel(L("scrub.exposure"))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.leading, 4 * u)
            if showCoach {
                // build 17 (owner: the coach never went away): a real button, fits its text, keeps clear of the EV
                // chip on the left, hides when the PRO panel opens, after 4 s, or on any touch on the glass; seen once ever
                VStack(spacing: 6 * u) {
                    Image(systemName: "hand.point.up.left.fill").font(.system(size: 20 * u))
                        .offset(x: pulse && !reduceMotion ? 12 * u : -12 * u)
                    Text(verbatim: L("coach.vf")).font(W.font(10.5 * u, .heavy)).multilineTextAlignment(.center)
                        .lineLimit(nil).minimumScaleFactor(0.75)
                        .fixedSize(horizontal: false, vertical: true)
                    Button { dismissCoach() } label: {
                        Text(verbatim: L("coach.ok")).font(W.font(10 * u, .heavy)).foregroundStyle(Color.black)
                            .padding(.horizontal, 14 * u).frame(minHeight: 26 * u).background(Capsule().fill(Color.white))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("vf.coach.ok")
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 12 * u).padding(.vertical, 10 * u)
                .background(RoundedRectangle(cornerRadius: 14 * u, style: .continuous).fill(Color.black.opacity(0.66)))
                .contentShape(RoundedRectangle(cornerRadius: 14 * u, style: .continuous))
                .onTapGesture { dismissCoach() }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("vf.coach")
                // the EV chip column (4 + 44 pt) stays uncovered on the left, mirrored on the right
                .padding(.horizontal, 54 * u)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
                .onAppear {
                    let delay: Double = LaunchArgs.uiTesting ? 30 : 4
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { dismissCoach() }
                }
            }
        }
        .opacity(bright ? 1 : 0.45)
        .scaleEffect(pulse && !reduceMotion ? 1.0 : 1.0)
        .onAppear { wake(); pulseOnce() }
        .onChange(of: store.world.id) { _, _ in wake(); pulseOnce() }
        .onChange(of: model.drawerOpen) { _, open in if open { dismissCoach() } }
    }

    /// Shown once ever: hidden in UI tests unless a test asks for it (--coach); never while the PRO panel is open.
    private var showCoach: Bool {
        !coachSeen && !model.drawerOpen && (!LaunchArgs.uiTesting || LaunchArgs.has("--coach"))
    }

    private func dismissCoach() {
        guard !coachSeen else { return }
        withAnimation(.easeOut(duration: 0.25)) { coachSeen = true }
    }

    private func wake() {
        withAnimation(.easeOut(duration: 0.2)) { bright = true }
        let stamp = Date()
        lastWake = stamp
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { if lastWake == stamp { withAnimation(.easeInOut(duration: 0.6)) { bright = false } } }
    }
    @State private var lastWake = Date()

    private func pulseOnce() {
        guard !reduceMotion else { return }
        withAnimation(.easeInOut(duration: 0.5).repeatCount(2, autoreverses: true)) { pulse.toggle() }
    }
}


/// Build 55 (idle power): after a while with nothing touched the camera rests; any touch wakes it.
struct SleepCover: View {
    @EnvironmentObject var model: CameraControls
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            Color.black.opacity(0.35)
            VStack(spacing: 8) {
                Image(systemName: "moon.zzz.fill").font(.system(size: 26, weight: .semibold))
                Text(verbatim: "Tap to wake").font(.system(size: 15, weight: .bold, design: .rounded))
            }
            .foregroundStyle(Color.white.opacity(0.92))
        }
        .contentShape(Rectangle())
        .onTapGesture { model.noteActivity() }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("vf.sleep")
        .accessibilityLabel(Text(verbatim: "Camera resting. Tap to wake"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.noteActivity() }
    }
}


/// The original demo picture (showcase cameras, simulator).
enum DemoArt {
    static let scene: UIImage = {
        if let u = Bundle.main.url(forResource: "demo_scene", withExtension: "jpg"), let i = UIImage(contentsOfFile: u.path) { return i }
        return UIImage()
    }()
}


/// New Year: the self-timer as a split-flap digit (top half flips down on every second).
struct SplitFlapDigit: View {
    let value: Int
    let u: CGFloat
    @State private var flip = 0.0
    var body: some View {
        let w = 92 * u, h = 120 * u
        ZStack {
            RoundedRectangle(cornerRadius: 10 * u).fill(Color(white: 0.08))
            Text(verbatim: "\(value)").font(.system(size: 84 * u, weight: .heavy, design: .monospaced)).foregroundStyle(Color(white: 0.95))
            Rectangle().fill(Color.black).frame(height: 2 * u)
            // the falling flap
            RoundedRectangle(cornerRadius: 10 * u).fill(Color(white: 0.14))
                .frame(width: w, height: h / 2)
                .offset(y: -h / 4)
                .rotation3DEffect(.degrees(flip), axis: (x: 1, y: 0, z: 0), anchor: .bottom, perspective: 0.5)
                .opacity(flip < 89 ? 1 : 0)
        }
        .frame(width: w, height: h)
        .shadow(color: .black.opacity(0.5), radius: 6, y: 4)
        .onChange(of: value) { _, _ in
            flip = 0
            withAnimation(.easeIn(duration: 0.22)) { flip = 90 }
        }
        .onAppear { withAnimation(.easeIn(duration: 0.22)) { flip = 90 } }
    }
}
