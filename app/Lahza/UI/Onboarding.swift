import AVFoundation
import SwiftUI

/// First launch (build 6): the film camera assembles itself piece by piece, each part with its own
/// sound and haptic (body slides in, top plate drops, speed dial spins in, frame counter flips, lens
/// screws in, advance lever snaps, shutter clicks). Then you choose the leather on a carousel of the
/// camera itself, then load the film and the camera opens. Replay from Settings → Replay intro.
struct OnboardingView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings

    enum Stage { case assemble, colour, load }
    @State private var stage: Stage = .assemble
    @State private var parts = IntroParts()
    @State private var titleOn = false
    @State private var flash = false
    @State private var loaded: CGFloat = 0.12
    @State private var closing = false
    @State private var choice: LeatherTheme = .black
    @State private var script: Task<Void, Never>?
    private let auto = LaunchArgs.has("--intro-demo")

    var body: some View {
        GeometryReader { g in
            let camW = min(g.size.width * 0.84, 360)
            ZStack {
                LeatherBody(theme: choice)
                    .overlay(Color.black.opacity(stage == .assemble ? 0.45 : 0.25))
                    .animation(.easeInOut(duration: 0.35), value: choice)
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    switch stage {
                    case .assemble:
                        IntroCamera(theme: choice, p: parts, width: camW)
                        IntroTitle(on: titleOn).padding(.top, 34)
                    case .colour:
                        ColourCarousel(choice: $choice, width: camW, next: { goLoad() })
                            .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 1.08)), removal: .opacity))
                    case .load:
                        LoadFilm(theme: choice, width: camW, loaded: loaded, begin: begin)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
                .foregroundStyle(.white)
                if stage == .assemble {
                    VStack {
                        HStack {
                            Spacer()
                            Button { skip() } label: {
                                Text(verbatim: L("onb.skip")).font(.system(size: 14, weight: .semibold))
                                    .padding(.horizontal, 14).frame(height: 32)
                                    .background(Capsule().fill(Color.black.opacity(0.35)))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.white.opacity(0.8))
                            .accessibilityIdentifier("onb.skip")
                        }
                        Spacer()
                    }
                    .padding(.top, g.safeAreaInsets.top + 8)
                    .padding(.horizontal, 18)
                }
                if flash { Color.white.opacity(0.85).ignoresSafeArea().allowsHitTesting(false) }
                if closing { Color.black.opacity(0.94).ignoresSafeArea().transition(.opacity) }
            }
            .ignoresSafeArea()
        }
        .environment(\.layoutDirection, .leftToRight)
        .onAppear {
            choice = settings.theme
            Feedback.shared.prepare()
            script = Task { @MainActor in await assemble() }
        }
        .onDisappear { script?.cancel() }
    }

    // MARK: the assembly, step by step

    @MainActor private func wait(_ s: Double) async -> Bool {
        try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000))
        return !Task.isCancelled
    }

    @MainActor private func assemble() async {
        let f = Feedback.shared
        guard await wait(0.35) else { return }
        // 1. leather body slides up
        f.play(.slide)
        withAnimation(.spring(response: 0.5, dampingFraction: 0.62)) { parts.body = true }
        guard await wait(0.6) else { return }
        // 2. chrome top plate drops on
        withAnimation(.spring(response: 0.34, dampingFraction: 0.5)) { parts.plate = true }
        guard await wait(0.16) else { return }
        f.play(.theme)
        guard await wait(0.42) else { return }
        // 3. speed dial spins in, clicking as it turns
        withAnimation(.spring(response: 0.7, dampingFraction: 0.58)) { parts.dial = true }
        for k in 0..<7 {
            f.play(.speedClick, intensity: 1 - Float(k) * 0.1)
            guard await wait(0.06 + Double(k) * 0.012) else { return }
        }
        guard await wait(0.12) else { return }
        // 4. frame counter flips in (-- → 00)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.55)) { parts.counter = true }
        f.play(.counterTick)
        guard await wait(0.22) else { return }
        withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { parts.counterFlip = true }
        f.play(.counterTick, intensity: 0.8)
        guard await wait(0.35) else { return }
        // 5. lens barrel screws in: a few greased ticks, then it seats with a clunk
        withAnimation(.spring(response: 0.75, dampingFraction: 0.66)) { parts.lens = true }
        for k in 0..<5 {
            f.play(.focusTick, intensity: 0.9)
            guard await wait(0.09 + Double(k) * 0.01) else { return }
        }
        f.play(.lensClunk)
        guard await wait(0.4) else { return }
        // 6. advance lever snaps home
        withAnimation(.easeOut(duration: 0.12)) { parts.leverOn = true }
        f.play(.leverWind)
        guard await wait(0.2) else { return }
        withAnimation(.interpolatingSpring(stiffness: 300, damping: 11)) { parts.leverHome = true }
        f.play(.leverReturn)
        guard await wait(0.45) else { return }
        // 7. shutter click
        withAnimation(.spring(response: 0.1, dampingFraction: 0.5)) { parts.shutterDown = true }
        f.play(.shutterDown)
        guard await wait(0.14) else { return }
        f.play(.shutterFire)
        flash = true
        withAnimation(.spring(response: 0.18, dampingFraction: 0.5)) { parts.shutterDown = false }
        withAnimation(.easeOut(duration: 0.35)) { flash = false }
        withAnimation(.easeOut(duration: 0.6).delay(0.1)) { titleOn = true }
        guard await wait(1.3) else { return }
        goColour()
    }

    private func skip() {
        script?.cancel()
        Feedback.shared.play(.button, intensity: 0.6)
        goColour()
    }

    private func goColour() {
        parts = IntroParts.done
        withAnimation(.spring(response: 0.5, dampingFraction: 0.82)) { stage = .colour }
        if auto { script = Task { @MainActor in await autoColour() } }
    }

    /// Screen-recording mode (--intro-demo): swipe through the leathers and load the film by itself.
    @MainActor private func autoColour() async {
        for t in [LeatherTheme.tan, .olive, .black] {
            guard await wait(1.1) else { return }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { choice = t }
        }
        guard await wait(1.0) else { return }
        goLoad()
        guard await wait(1.6) else { return }
        begin()
    }

    private func goLoad() {
        Feedback.shared.play(.toggle)
        if settings.theme != choice { settings.theme = choice }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { stage = .load }
        withAnimation(.easeInOut(duration: 1.2).delay(0.3)) { loaded = 0.42 }
    }

    private func begin() {
        guard !closing else { return }
        Feedback.shared.play(.leverWind)
        withAnimation(.easeIn(duration: 0.45)) { loaded = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            Feedback.shared.play(.shutterFire)
            withAnimation(.easeIn(duration: 0.18)) { closing = true }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.72) {
            if settings.theme != choice { settings.theme = choice }
            let first = !settings.onboarded
            settings.onboarded = true
            model.showOnboarding = false
            if first { model.engine.start() }
        }
    }
}

/// Which parts of the camera are on (each one animates in on its own spring).
struct IntroParts {
    var body = false
    var plate = false
    var dial = false
    var counter = false
    var counterFlip = false
    var lens = false
    var leverOn = false
    var leverHome = false
    var shutterDown = false

    static var done: IntroParts {
        IntroParts(body: true, plate: true, dial: true, counter: true, counterFlip: true, lens: true,
                   leverOn: true, leverHome: true, shutterDown: false)
    }
}

/// The camera seen from the front, built from the same rendered chrome parts as the camera screen.
struct IntroCamera: View {
    let theme: LeatherTheme
    let p: IntroParts
    let width: CGFloat

    var body: some View {
        let W = width
        let T = W * 0.8
        let bodyH = W * 0.52
        let ph = W * 0.1
        let plateTop = T - bodyH - ph
        ZStack(alignment: .topLeading) {
            // leather body with chrome edges
            ZStack {
                LeatherBody(theme: theme)
                Text(verbatim: "LAHZA").font(Engrave.font(W * 0.06, .bold)).tracking(W * 0.012)
                    .foregroundStyle(LinearGradient(stops: ChromeGradient.stops, startPoint: .top, endPoint: .bottom))
                    .position(x: W * 0.84, y: bodyH * 0.2)
                Text(verbatim: "35 · FILM").font(Engrave.font(W * 0.026, .semibold)).tracking(W * 0.006)
                    .foregroundStyle(Color.white.opacity(0.55))
                    .position(x: W * 0.84, y: bodyH * 0.31)
            }
            .frame(width: W, height: bodyH)
            .clipShape(RoundedRectangle(cornerRadius: W * 0.05, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: W * 0.05, style: .continuous)
                .strokeBorder(LinearGradient(stops: ChromeGradient.stops, startPoint: .top, endPoint: .bottom), lineWidth: W * 0.014))
            .shadow(color: .black.opacity(0.6), radius: 14, y: 10)
            .offset(y: T - bodyH)
            .offset(y: p.body ? 0 : 900)
            // lens mount ring + lens (screws in)
            ZStack {
                ChromeArt(name: "ring_filter.png").frame(width: W * 0.46, height: W * 0.46)
                    .opacity(p.body ? 1 : 0)
                LensMark().frame(width: W * 0.36, height: W * 0.36)
                    .rotationEffect(.degrees(p.lens ? 0 : -300))
                    .scaleEffect(p.lens ? 1 : 0.2)
                    .opacity(p.lens ? 1 : 0)
            }
            .position(x: W * 0.4, y: T - bodyH * 0.47)
            .offset(y: p.body ? 0 : 900)
            // chrome top plate drops on
            RoundedRectangle(cornerRadius: ph * 0.35, style: .continuous)
                .fill(LinearGradient(stops: ChromeGradient.stops, startPoint: .top, endPoint: .bottom))
                .overlay(ChromeGlint().clipShape(RoundedRectangle(cornerRadius: ph * 0.35, style: .continuous)))
                .shadow(color: .black.opacity(0.55), radius: 4, y: 3)
                .frame(width: W * 0.9, height: ph + 4)
                .position(x: W / 2, y: plateTop + ph / 2 + 2)
                .offset(y: p.plate ? 0 : -700)
            // advance lever (under the shutter)
            ZStack {
                ChromeArt(name: "lever_arm.png").frame(width: W * 0.24, height: W * 0.24 * 120 / 330)
                    .rotationEffect(.degrees(p.leverHome ? -14 : -118), anchor: UnitPoint(x: 60.0 / 330.0, y: 0.5))
                    .offset(x: W * 0.24 * (0.5 - 60.0 / 330.0))
            }
            .position(x: W * 0.8, y: plateTop - W * 0.005)
            .opacity(p.leverOn ? 1 : 0)
            // shutter release
            ZStack {
                RoundShadow().frame(width: W * 0.13, height: W * 0.13).offset(y: 3)
                ChromeArt(name: "shutter_cap.png").frame(width: W * 0.1, height: W * 0.1)
                    .scaleEffect(p.shutterDown ? 0.9 : 1)
                    .offset(y: p.shutterDown ? 2 : 0)
            }
            .scaleEffect(p.plate ? 1 : 0.01)
            .position(x: W * 0.8, y: plateTop - W * 0.005)
            // frame counter flips in
            ZStack {
                Circle().fill(RetroColor.gasket).frame(width: W * 0.12, height: W * 0.12)
                RoundedRectangle(cornerRadius: 2).fill(RetroColor.cream).frame(width: W * 0.06, height: W * 0.055)
                Text(verbatim: p.counterFlip ? "00" : "--").font(Engrave.font(W * 0.04, .bold)).foregroundStyle(Color(white: 0.08))
                    .rotation3DEffect(.degrees(p.counterFlip ? 0 : 180), axis: (x: 1, y: 0, z: 0))
                ChromeArt(name: "counter_bezel.png").frame(width: W * 0.15, height: W * 0.15)
            }
            .scaleEffect(p.counter ? 1 : 0.01)
            .rotation3DEffect(.degrees(p.counter ? 0 : 90), axis: (x: 1, y: 0, z: 0))
            .position(x: W * 0.6, y: plateTop + ph * 0.05)
            // shutter-speed dial spins in
            ZStack {
                RoundShadow().frame(width: W * 0.29, height: W * 0.29).offset(y: 5)
                ChromeArt(name: "dial_speed.png").frame(width: W * 0.25, height: W * 0.25)
                    .rotationEffect(.degrees(p.dial ? 0 : -540))
                ChromeSheen(strength: 0.8).frame(width: W * 0.24, height: W * 0.24)
            }
            .scaleEffect(p.dial ? 1 : 0.01)
            .position(x: W * 0.2, y: plateTop)
        }
        .frame(width: W, height: T, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("onb.camera")
        .accessibilityLabel(Text(verbatim: "Lahza"))
    }
}

struct IntroTitle: View {
    let on: Bool
    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Text(verbatim: "LAHZA").font(Engrave.font(38, .bold)).tracking(6)
                    .foregroundStyle(LinearGradient(stops: ChromeGradient.stops, startPoint: .top, endPoint: .bottom))
                Text(verbatim: "·").font(.system(size: 28, weight: .light)).opacity(0.5)
                Text(verbatim: "لحظة").font(.system(size: 34, weight: .bold))
            }
            .shadow(color: .black.opacity(0.8), radius: 1, y: 1)
            Text(verbatim: L("onb.tagline")).font(.system(size: 16, weight: .medium)).opacity(0.8)
        }
        .opacity(on ? 1 : 0)
        .offset(y: on ? 0 : 14)
    }
}

/// Choose the leather: the camera itself on a carousel; every page clicks like a detent.
struct ColourCarousel: View {
    @Binding var choice: LeatherTheme
    let width: CGFloat
    let next: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Text(verbatim: L("onb.colour.t")).font(.system(size: 24, weight: .bold))
                .shadow(color: .black.opacity(0.8), radius: 1, y: 1)
            TabView(selection: $choice) {
                ForEach(LeatherTheme.allCases) { t in
                    VStack(spacing: 14) {
                        IntroCamera(theme: t, p: .done, width: width * 0.86)
                        Text(verbatim: t.name).font(.system(size: 17, weight: .semibold)).opacity(0.9)
                    }
                    .tag(t)
                    .accessibilityElement(children: .ignore)
                    .accessibilityIdentifier("onb.colour.\(t.rawValue)")
                    .accessibilityLabel(t.name)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: width * 0.86 * 0.8 + 50)
            .onChange(of: choice) { _, _ in Feedback.shared.play(.filterClick) }
            HStack(spacing: 22) {
                arrow("chevron.left", -1)
                HStack(spacing: 10) {
                    ForEach(LeatherTheme.allCases) { t in
                        Circle().fill(t == choice ? RetroColor.amber : Color.white.opacity(0.3))
                            .frame(width: t == choice ? 10 : 7, height: t == choice ? 10 : 7)
                    }
                }
                .animation(.spring(response: 0.3, dampingFraction: 0.6), value: choice)
                arrow("chevron.right", 1)
            }
            ChromeCapsuleButton(title: L("onb.colour.next"), id: "onb.colour.next", action: next)
                .padding(.top, 8)
        }
    }

    private func arrow(_ icon: String, _ d: Int) -> some View {
        Button {
            let all = LeatherTheme.allCases
            let i = all.firstIndex(of: choice) ?? 0
            let n = (i + d + all.count) % all.count
            withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { choice = all[n] }
        } label: { Image(systemName: icon) }
            .buttonStyle(ChromeButtonStyle(size: 38))
            .accessibilityIdentifier(d < 0 ? "onb.colour.prev" : "onb.colour.nextPage")
    }
}

/// Last step: load the film. The leader is pulled onto the spool and the camera opens.
struct LoadFilm: View {
    let theme: LeatherTheme
    let width: CGFloat
    let loaded: CGFloat
    let begin: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            IntroCamera(theme: theme, p: .done, width: width * 0.62)
            Text(verbatim: L("onb.load.t")).font(.system(size: 22, weight: .bold))
            FilmGate(loaded: loaded)
                .frame(width: width, height: 84)
            OnboardingRows().frame(width: width + 10)
            OnboardingBegin(begin: begin).padding(.top, 6)
            Text(verbatim: L("onb.privacy"))
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
                .opacity(0.6)
                .frame(width: width)
        }
    }
}

struct ChromeCapsuleButton: View {
    let title: String
    let id: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Color(white: 0.1))
                .frame(width: 260, height: 54)
                .background(Capsule().fill(LinearGradient(stops: ChromeGradient.stops, startPoint: .top, endPoint: .bottom)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.6), lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 8, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

/// The app's chrome lens mark in a polished bezel.
struct LensMark: View {
    var body: some View {
        ZStack {
            RoundShadow().scaleEffect(1.15).offset(y: 8)
            Image("LahzaMark").resizable().scaledToFill().clipShape(Circle())
            Circle().strokeBorder(LinearGradient(stops: ChromeGradient.stops, startPoint: .top, endPoint: .bottom), lineWidth: 6)
            ChromeSheen(strength: 0.5)
        }
        .accessibilityHidden(true)
    }
}

/// Film canister on the left, the gate in the middle, the take-up spool on the right. `loaded` (0...1)
/// is how far the leader has been pulled across.
struct FilmGate: View {
    let loaded: CGFloat

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let canW = w * 0.2
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.55))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(LinearGradient(stops: ChromeGradient.stops, startPoint: .top, endPoint: .bottom), lineWidth: 1.5))
                FilmStripShape(frames: 3)
                    .frame(width: max(0, (w - canW) * loaded), height: h * 0.56)
                    .offset(x: canW * 0.85)
                    .overlay(alignment: .leading) {
                        Text(verbatim: "LAHZA 400  ▸ 1")
                            .font(Engrave.font(9, .semibold))
                            .foregroundStyle(Color(red: 1.0, green: 0.62, blue: 0.22).opacity(0.8))
                            .offset(x: canW * 0.85 + 14, y: -h * 0.17)
                            .opacity(loaded > 0.3 ? 1 : 0)
                    }
                Canister()
                    .frame(width: canW, height: h * 0.86)
                    .offset(x: 8)
                Spool()
                    .frame(width: h * 0.62, height: h * 0.62)
                    .rotationEffect(.degrees(Double(loaded) * 720))
                    .offset(x: w - h * 0.62 - 10)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .accessibilityHidden(true)
    }
}

/// An original film canister: olive with a cream label band and chrome caps.
struct Canister: View {
    var body: some View {
        VStack(spacing: 0) {
            cap
            ZStack {
                LinearGradient(colors: [Color(red: 0.16, green: 0.20, blue: 0.12), Color(red: 0.34, green: 0.40, blue: 0.24),
                                        Color(red: 0.12, green: 0.15, blue: 0.09)], startPoint: .leading, endPoint: .trailing)
                VStack(spacing: 1) {
                    Text(verbatim: "LAHZA").font(Engrave.font(10, .bold)).foregroundStyle(Color(red: 0.2, green: 0.16, blue: 0.1))
                    Text(verbatim: "400").font(Engrave.font(13, .bold)).foregroundStyle(Color(red: 0.75, green: 0.18, blue: 0.1))
                }
                .padding(.vertical, 3)
                .frame(maxWidth: .infinity)
                .background(RetroColor.cream.opacity(0.92))
            }
            cap
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .shadow(color: .black.opacity(0.6), radius: 3, x: 2, y: 2)
    }

    private var cap: some View {
        LinearGradient(stops: ChromeGradient.stops, startPoint: .leading, endPoint: .trailing).frame(height: 8)
    }
}

struct Spool: View {
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(stops: ChromeGradient.stops, startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().fill(Color.black.opacity(0.8)).padding(9)
            ForEach(0..<6, id: \.self) { k in
                Capsule().fill(Color(white: 0.7)).frame(width: 3, height: 14)
                    .offset(y: -9).rotationEffect(.degrees(Double(k) * 60))
            }
        }
    }
}

struct OnboardingRows: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            OnboardingRow(icon: "camera.aperture", title: L("onb.camera.t"), text: L("onb.camera.s"))
            OnboardingRow(icon: "mic", title: L("onb.mic.t"), text: L("onb.mic.s"))
            OnboardingRow(icon: "photo.badge.plus", title: L("onb.photos.t"), text: L("onb.photos.s"))
        }
    }
}

struct OnboardingRow: View {
    let icon: String
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                Art.view("button_small.png").resizable()
                Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color(white: 0.15))
            }
            .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.system(size: 15, weight: .semibold))
                Text(verbatim: text).font(.system(size: 13)).opacity(0.7)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}

struct OnboardingBegin: View {
    let begin: () -> Void
    @State private var down = false

    var body: some View {
        Button(action: begin) {
            Text(verbatim: L("onb.begin"))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Color(white: 0.1))
                .frame(maxWidth: 300)
                .frame(height: 56)
                .background(Capsule().fill(LinearGradient(stops: ChromeGradient.stops, startPoint: .top, endPoint: .bottom)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.6), lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 8, y: 4)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 30)
        .accessibilityIdentifier("onb.begin")
    }
}
