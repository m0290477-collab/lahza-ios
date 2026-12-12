import PhotosUI
import SceneKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum HubRoute: Hashable { case styles, capture, controls, guide, stats, achievements }

// MARK: - Settings hub

/// Settings as a hub: Customize, Styles, Capture, Controls, Guide, Replay intro, Stats and Achievements.
struct SettingsHub: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var theme: ThemeStore
    @EnvironmentObject var stats: StatsStore
    @State private var path: [HubRoute] = []
    @State private var customize = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    SheetHeader(title: "Settings", closeID: "settings.close") { model.showSettings = false }
                        .padding(.bottom, -8)
                    // build 40 (owner 05:12): the current camera, then grouped cards with an icon on every row.
                    // build 15 (owner): nothing that is in the PRO panel is repeated here (look, timer, aids, RAW...)
                    SettingsCameraHeader()
                    SCard(title: "Camera") {
                        SNavRow(icon: "camera.aperture", tint: STint.accent, title: L("hub.capture"), sub: "HDR, resolution, format, location, selfies", id: "hub.capture") { go(.capture) }
                        SNavRow(icon: "hand.tap.fill", tint: STint.orange, title: L("hub.controls"), sub: "Sounds and vibration", id: "hub.controls") { go(.controls) }
                        SNavRow(icon: "book.fill", tint: STint.green, title: L("hub.guide"), sub: L("hub.guide.s"), id: "hub.guide") { go(.guide) }
                    }
                    SLaunchCard()
                    SSavingCard()
                    SPrintsCard()
                    SFunCard()
                    StatsPanel { go(.stats) }
                    AchievementsPanel { go(.achievements) }
                    SShortcutsCard()
                    SStorageCard()
                    SAboutCard()
                    SResetCard()
                }
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 30)
            }
            .background(Warm.surface.ignoresSafeArea())
            .navigationBarHidden(true)
            .navigationDestination(for: HubRoute.self) { r in
                Group {
                    switch r {
                    case .styles: StylesView()
                    case .capture: CaptureSettingsView()
                    case .controls: ControlsSettingsView()
                    case .guide: GuideView()
                    case .stats: StatsDetailView()
                    case .achievements: AchievementsView()
                    }
                }
                .background(Warm.surface.ignoresSafeArea())
            }
        }
        .foregroundStyle(Warm.ink)
        .tint(Warm.accentText)
        .environment(\.colorScheme, .light)
        .fullScreenCover(isPresented: $customize) {
            CustomizeView()
                .environmentObject(model)
                .environmentObject(theme)
        }
        .onAppear {
            if let r = model.hubRoute { path = [r]; model.hubRoute = nil }
        }
    }

    private func go(_ r: HubRoute) {
        MainLag.shared.mark("settings")
        Feedback.shared.play(.pop, intensity: 0.7)
        path.append(r)
    }
}

/// The current camera as a little card with its colours, and a Customize button.
struct CameraHeroCard: View {
    @EnvironmentObject var theme: ThemeStore
    let customize: () -> Void

    var body: some View {
        let t = theme.theme
        HStack(spacing: 14) {
            MiniCamera(theme: t, w: 70)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: L("hub.yourCamera")).font(Clay.font(12, .heavy)).foregroundStyle(Warm.inkSoft)
                Text(verbatim: t.isPreset ? "\(t.number) \(t.name)" : L("theme.custom")).font(Clay.font(22, .heavy))
                Text(verbatim: t.shape.title).font(Clay.font(13, .semibold)).foregroundStyle(Warm.inkSoft)
            }
            Spacer()
            // no separate paintbrush button (it did the same as the Customize row); the card itself opens Customize
            Image(systemName: "chevron.right").font(.system(size: 14, weight: .heavy)).foregroundStyle(Warm.inkSoft)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LinearGradient(colors: [t.rgb(.body).muted.color.opacity(0.16), Warm.card], startPoint: .topLeading, endPoint: .bottomTrailing)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 0.75))
        .shadow(color: Clay.shadow.opacity(0.14), radius: 8, y: 4)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onTapGesture { Feedback.shared.play(.pop); customize() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("hub.hero.customize")
    }
}

/// A tiny flat drawing of the camera in a colourway (cards, guide, hero).
struct MiniCamera: View {
    let theme: CameraTheme
    let w: CGFloat
    var body: some View {
        let h: CGFloat = w * 1.9
        if let img = RealSkin.thumb(theme) {
            // build 24+: the rendered camera itself
            Image(uiImage: img).resizable().interpolation(.high).scaledToFit()
                .frame(width: w + 8, height: h + w * 0.4)
                .shadow(color: Color.black.opacity(0.45), radius: 5, y: 4)
                .overlay(alignment: .bottomTrailing) { ProLockBadge(id: theme.id, size: 20) } // launch build: Lahza Pro
        } else {
            drawn(h)
        }
    }

    private func drawn(_ h: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: w * theme.shape.corner + 3, style: .continuous).fill(theme.color(.trim))
                .frame(width: w + 4, height: h + 3).offset(x: -2, y: 1)
            RoundedRectangle(cornerRadius: w * theme.shape.corner, style: .continuous)
                .fill(LinearGradient(colors: [theme.light(.body), theme.color(.body), theme.deep(.body)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: w, height: h)
            RoundedRectangle(cornerRadius: w * 0.05, style: .continuous).fill(theme.color(.flash))
                .frame(width: w * 0.21, height: w * 0.3).offset(x: w * 0.23, y: -h / 2 - w * 0.06)
            TVShape().fill(theme.color(.bezel)).frame(width: w * 0.86, height: w * 1.11).offset(y: -h / 2 + w * 0.1 + w * 0.555)
            TVShape(radius: 0.17).fill(Color(red: 0.2, green: 0.3, blue: 0.4)).frame(width: w * 0.74, height: w * 0.99).offset(y: -h / 2 + w * 0.655)
            Circle().fill(theme.color(.shutter)).frame(width: w * 0.26, height: w * 0.26).offset(x: -w * 0.02, y: h * 0.22)
            Circle().fill(theme.color(.dial)).frame(width: w * 0.2, height: w * 0.2).offset(x: w * 0.33, y: h * 0.22)
            Circle().fill(theme.color(.buttons)).frame(width: w * 0.11, height: w * 0.11).offset(x: -w * 0.34, y: h * 0.08)
            Capsule().fill(theme.color(.buttons)).frame(width: w * 0.17, height: w * 0.09).offset(x: w * 0.33, y: h * 0.08)
            Capsule().fill(theme.color(.bezel)).frame(width: w * 0.86, height: w * 0.13).offset(y: h / 2 - w * 0.12)
            // build 14: a mood body shows its emblem on the top-left corner
            if let m = theme.mood {
                MoodGlyph(mood: m, d: w * 0.32).offset(x: -w * 0.3, y: -h / 2 + w * 0.02)
            }
        }
        .frame(width: w + 8, height: h + w * 0.4)
        .shadow(color: Clay.shadow.opacity(0.25), radius: 4, y: 3)
    }
}

struct HubRow: View {
    let icon: String
    let tint: Color
    let title: String
    let sub: String
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                // build 14: a chunky moulded icon tile (Lahza's own: a thick glossy block with a highlight and
                // its edge showing underneath), drawn in-app
                ChunkyIcon(symbol: icon, tint: tint, size: 62)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: L(title)).font(Clay.font(20, .heavy)).foregroundStyle(Warm.ink)
                    Text(verbatim: L(sub)).font(.system(size: 13.5, weight: .medium)).foregroundStyle(Warm.inkSoft)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                Image(systemName: isArabicUI ? "chevron.left" : "chevron.right").font(.system(size: 14, weight: .heavy)).foregroundStyle(Warm.inkSoft)
            }
            .padding(.horizontal, 14).padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [Warm.card, Warm.card.opacity(0.92)], startPoint: .top, endPoint: .bottom)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.07), lineWidth: 0.75))
            .shadow(color: Clay.shadow.opacity(0.12), radius: 7, y: 4)
        }
        .buttonStyle(PressStyle(depth: 2))
        .accessibilityIdentifier(id)
    }
}

struct SubHeader: View {
    let title: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        HStack {
            Button { MainLag.shared.mark("settings"); Feedback.shared.play(.pop); dismiss() } label: { Image(systemName: isArabicUI ? "chevron.right" : "chevron.left") }
                .buttonStyle(ClayButtonStyle(size: 40, tone: .cream, feel: nil))
                .accessibilityIdentifier("hub.back")
                .accessibilityLabel(L("a11y.close"))
            Text(verbatim: title).font(Clay.font(24, .heavy))
            Spacer()
        }
    }
}

// MARK: - Capture + Controls

struct CaptureSettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @Environment(\.openURL) private var openURL
    @State private var locationDenied = LocationService.shared.denied

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SubHeader(title: L("hub.capture"))
                CreamPanel {
                    PanelTitle(key: "cap.hdr")
                    SettingToggle(key: "cap.hdr.t", isOn: $settings.hdr, id: "toggle.hdr")
                    Text(verbatim: L("cap.hdr.s")).font(.footnote).foregroundStyle(Warm.inkSoft)
                }
                CreamPanel {
                    PanelTitle(key: "cap.res")
                    Picker(L("cap.res"), selection: Binding(get: { settings.maxResolution }, set: { v in
                        Feedback.shared.play(.toggle, intensity: 0.6)
                        settings.maxResolution = v
                    })) {
                        Text(verbatim: L("cap.res.max")).tag(true)
                        Text(verbatim: "12 MP").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("picker.resolution")
                    Text(verbatim: L("cap.res.s")).font(.footnote).foregroundStyle(Warm.inkSoft)
                }
                CreamPanel {
                    PanelTitle(key: "settings.format")
                    Picker(L("settings.format"), selection: Binding(get: { settings.heif }, set: { v in
                        Feedback.shared.play(.toggle, intensity: 0.6)
                        settings.heif = v
                    })) {
                        Text(verbatim: "HEIF").tag(true)
                        Text(verbatim: "JPEG").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("picker.format")
                }
                // build 40: Shake to develop moved to Settings > Film fun
                CreamPanel {
                    PanelTitle(key: "cap.data")
                    SettingToggle(key: "cap.location", isOn: Binding(get: { settings.embedLocation }, set: { v in
                        settings.embedLocation = v
                        // build 63: turning it on asks for location access (system prompt, asynchronous); if access
                        // was refused before, only the Settings app can allow it: offer to open it, switch stays off
                        guard v, !LaunchArgs.uiTesting else { return }
                        let loc = LocationService.shared
                        if loc.denied {
                            settings.embedLocation = false
                            locationDenied = true
                            return
                        }
                        loc.request { ok in
                            DispatchQueue.main.async {
                                if ok { loc.start() } else { settings.embedLocation = false; locationDenied = true }
                            }
                        }
                    }), id: "toggle.location")
                    Text(verbatim: L("cap.location.s")).font(.footnote).foregroundStyle(Warm.inkSoft)
                    if locationDenied {
                        Button {
                            if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) }
                        } label: {
                            Text(verbatim: "Location access is off for Lahza. Open Settings to allow it.")
                                .font(.footnote.weight(.semibold)).foregroundStyle(Warm.accentText)
                                .multilineTextAlignment(.leading)
                                .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("location.openSettings")
                    }
                    SettingToggle(key: "cap.mirror", isOn: $settings.mirrorSelfie, id: "toggle.mirror")
                    Text(verbatim: L("cap.mirror.s")).font(.footnote).foregroundStyle(Warm.inkSoft)
                }
            }
            .padding(18)
        }
        .navigationBarHidden(true)
    }
}

struct ControlsSettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @State private var tested = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SubHeader(title: L("hub.controls"))
                CreamPanel {
                    PanelTitle(key: "settings.feel")
                    SettingToggle(key: "settings.sounds", isOn: $settings.sounds, id: "toggle.sounds")
                    SettingToggle(key: "settings.haptics", isOn: $settings.haptics, id: "toggle.haptics")
                    Text(verbatim: L("settings.feel.note")).font(.footnote).foregroundStyle(Warm.inkSoft)
                    Button {
                        Feedback.shared.wake()
                        let seq: [Feel] = [.snap, .knob, .clack, .chime]
                        for (k, f) in seq.enumerated() {
                            DispatchQueue.main.asyncAfter(deadline: .now() + Double(k) * 0.35) { Feedback.shared.play(f) }
                        }
                        tested = true
                    } label: {
                        Label(L("ctl.test"), systemImage: "waveform")
                            .font(Clay.font(15, .heavy)).foregroundStyle(Clay.onAccent)
                            .padding(.horizontal, 16).frame(height: 44)
                            .background(Capsule().fill(Clay.accent))
                    }
                    .buttonStyle(PressStyle(depth: 2))
                    .accessibilityIdentifier("ctl.test")
                    if tested {
                        Text(verbatim: L("ctl.test.s")).font(.footnote).foregroundStyle(Warm.inkSoft)
                    }
                }
            }
            .padding(18)
        }
        .navigationBarHidden(true)
    }
}

// MARK: - Styles

struct StylesView: View {
    /// observed so the page re-tints the moment a mood camera is picked (build 14)
    @EnvironmentObject var theme: ThemeStore
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    @State private var importing = false
    @State private var importError: String?
    @State private var refresh = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                SubHeader(title: L("hub.styles"))
                // build 14: the mood camera bodies (the whole camera changes); the looks below colour the photo
                MoodBodiesPanel()
                PanelTitle(key: "styles.looks")
                Text(verbatim: L("styles.intro")).font(.system(size: 14)).foregroundStyle(Warm.inkSoft)
                if let e = importError { Text(verbatim: e).font(.footnote).foregroundStyle(Warm.accentText) }
                ForEach(LookLibrary.shared.looks) { look in
                    StyleRow(look: look)
                }
                .id(refresh)
            }
            .padding(18)
        }
        .navigationBarHidden(true)
    }
}

struct StyleRow: View {
    let look: Look
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let hidden = settings.hiddenLooks.contains(look.id)
        let current = model.look.id == look.id
        NavigationLink {
            StyleDetailView(look: look).background(Warm.surface.ignoresSafeArea())
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    LookTint.color(look.id)
                    if let img = LookSwatch.image(look.id) { Image(uiImage: img).resizable().scaledToFill() }
                }
                .frame(width: 58, height: 58)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(current ? Clay.accent : Color.white.opacity(0.12), lineWidth: current ? 2 : 0.75))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(verbatim: look.code).font(Clay.font(12, .heavy)).foregroundStyle(Warm.inkSoft).monospacedDigit()
                        Text(verbatim: look.name).font(Clay.font(17, .heavy)).foregroundStyle(Warm.ink).lineLimit(1)
                    }
                    Text(verbatim: look.note).font(.system(size: 12)).foregroundStyle(Warm.inkSoft).lineLimit(2)
                }
                Spacer(minLength: 4)
                if look.id != "natural" {
                    Button {
                        Feedback.shared.play(hidden ? .pop : .button)
                        if hidden { settings.hiddenLooks.removeAll { $0 == look.id } } else { settings.hiddenLooks.append(look.id) }
                    } label: {
                        Image(systemName: hidden ? "eye.slash" : "eye").font(.system(size: 16, weight: .bold))
                            .foregroundStyle(hidden ? Warm.inkSoft : Warm.accentText)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Warm.card))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("look.eye.\(look.id)")
                    .accessibilityLabel(L("styles.show"))
                    .accessibilityValue(hidden ? L("a11y.off") : L("a11y.on"))
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Warm.card))
            .opacity(hidden ? 0.6 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("style.\(look.id)")
    }
}

struct StyleDetailView: View {
    let look: Look
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var sample: UIImage?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SubHeader(title: look.name)
                ZStack {
                    LookTint.color(look.id)
                    if let s = sample { Image(uiImage: s).resizable().scaledToFill() } else { ProgressView() }
                }
                .frame(height: 300)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75))
                .shadow(color: Clay.shadow.opacity(0.25), radius: 10, y: 6)
                HStack {
                    Text(verbatim: look.code).font(Clay.font(14, .heavy)).foregroundStyle(Warm.inkSoft)
                    Text(verbatim: look.name).font(Clay.font(26, .heavy))
                }
                Text(verbatim: look.note).font(.system(size: 15)).foregroundStyle(Warm.ink)
                if look.isCustom {
                    Text(verbatim: L("styles.custom.s")).font(.footnote).foregroundStyle(Warm.inkSoft)
                }
                Button {
                    model.selectLook(id: look.id, animated: true, sound: true)
                    dismiss()
                } label: {
                    Text(verbatim: L("styles.use")).font(Clay.font(17, .heavy)).foregroundStyle(Clay.onAccent)
                        .frame(maxWidth: .infinity).frame(height: 52)
                        .background(Capsule().fill(Clay.accent))
                }
                .buttonStyle(PressStyle(depth: 3))
                .accessibilityIdentifier("style.use")
                if look.isCustom {
                    Button(role: .destructive) {
                        LookLibrary.shared.removeCustom(look.id)
                        model.lookLibraryChanged(select: model.look.id == look.id ? "natural" : nil)
                        dismiss()
                    } label: {
                        Text(verbatim: L("styles.remove")).font(Clay.font(15, .heavy)).frame(maxWidth: .infinity).frame(height: 44)
                    }
                }
            }
            .padding(18)
        }
        .navigationBarHidden(true)
        .task {
            let id = look.id
            let img = await Task.detached(priority: .userInitiated) { LookSwatch.sample(id) }.value
            sample = img
        }
    }
}

// MARK: - Stats + achievements

struct StatsPanel: View {
    @EnvironmentObject var stats: StatsStore
    let open: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(verbatim: "YOUR STATS").font(.system(size: 12, weight: .semibold)).tracking(1.0).foregroundStyle(Warm.inkSoft)
                Spacer()
                Button(L("stats.more"), action: open).font(.system(size: 14, weight: .semibold)).foregroundStyle(Warm.accentText)
                    .accessibilityIdentifier("hub.stats")
            }
            .padding(.horizontal, 6)
            StatsGrid()
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Warm.card))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.06), lineWidth: 0.75))
        }
    }
}

struct StatsGrid: View {
    @EnvironmentObject var stats: StatsStore
    var body: some View {
        let df = DateFormatter()
        df.dateStyle = .medium
        let first = stats.firstShot.map { df.string(from: $0) } ?? "—"
        let most = stats.mostUsedLook.map { LookLibrary.shared.look(at: LookLibrary.shared.index(of: $0)).name } ?? "—"
        let items: [(String, String, String)] = [
            ("camera.fill", "stats.count", "\(stats.shutterCount)"),
            ("calendar", "stats.days", "\(stats.daysUsed)"),
            ("flame.fill", "stats.streak", "\(stats.currentStreak)"),
            ("trophy.fill", "stats.maxStreak", "\(stats.maxStreak)"),
            ("sparkles", "stats.first", first),
            ("camera.filters", "stats.most", most),
        ]
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                HStack(spacing: 8) {
                    Image(systemName: it.0).font(.system(size: 14, weight: .bold)).foregroundStyle(Warm.accentText).frame(width: 22)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: it.2).font(Clay.font(17, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                        Text(verbatim: L(it.1)).font(.system(size: 11, weight: .medium)).foregroundStyle(Warm.inkSoft).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Warm.surface))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("stat.\(it.1)")
            }
        }
    }
}

struct StatsDetailView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SubHeader(title: L("stats.title"))
                CreamPanel { StatsGrid() }
                Text(verbatim: L("stats.private")).font(.footnote).foregroundStyle(Warm.inkSoft)
            }
            .padding(18)
        }
        .navigationBarHidden(true)
    }
}

struct AchievementsPanel: View {
    @EnvironmentObject var stats: StatsStore
    let open: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(verbatim: "ACHIEVEMENTS").font(.system(size: 12, weight: .semibold)).tracking(1.0).foregroundStyle(Warm.inkSoft)
                Spacer()
                Button(L("ach.all"), action: open).font(.system(size: 14, weight: .semibold)).foregroundStyle(Warm.accentText)
                    .accessibilityIdentifier("hub.achievements")
            }
            .padding(.horizontal, 6)
            HStack(spacing: 0) {
                ForEach(stats.badges.prefix(4)) { b in BadgeView(badge: b, size: 58).frame(maxWidth: .infinity) }
            }
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Warm.card))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.06), lineWidth: 0.75))
        }
    }
}

struct BadgeView: View {
    let badge: StatsStore.Badge
    let size: CGFloat
    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle().fill(badge.done ? LinearGradient(colors: [Color(red: 1, green: 0.82, blue: 0.4), Color(red: 0.93, green: 0.55, blue: 0.25)], startPoint: .top, endPoint: .bottom)
                                         : LinearGradient(colors: [Clay.cream, Warm.deep], startPoint: .top, endPoint: .bottom))
                Circle().trim(from: 0, to: badge.progress).stroke(Clay.accent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(2)
                Image(systemName: badge.icon).font(.system(size: size * 0.36, weight: .bold))
                    .foregroundStyle(badge.done ? Color.white : Warm.inkSoft)
            }
            .frame(width: size, height: size)
            .shadow(color: badge.done ? Color.orange.opacity(0.4) : .clear, radius: 5, y: 3)
            Text(verbatim: badge.title).font(Clay.font(11, .heavy)).lineLimit(1).minimumScaleFactor(0.6).frame(width: size + 14)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("badge.\(badge.id)")
        .accessibilityValue(badge.done ? "done" : "\(Int(badge.progress * 100))%")
    }
}

struct AchievementsView: View {
    @EnvironmentObject var stats: StatsStore
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SubHeader(title: L("ach.title"))
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                    ForEach(stats.badges) { b in
                        VStack(spacing: 6) {
                            BadgeView(badge: b, size: 74)
                            Text(verbatim: b.detail).font(.system(size: 12)).foregroundStyle(Warm.inkSoft).multilineTextAlignment(.center)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity)
                        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Warm.card))
                    }
                }
            }
            .padding(18)
        }
        .navigationBarHidden(true)
    }
}

// MARK: - Guide

struct GuideView: View {
    @EnvironmentObject var theme: ThemeStore

    private let callouts: [(String, CGPoint)] = [
        ("guide.flash", CGPoint(x: 0.73, y: 0.03)), ("guide.viewfinder", CGPoint(x: 0.5, y: 0.3)), ("guide.album", CGPoint(x: 0.16, y: 0.62)),
        ("guide.selfie", CGPoint(x: 0.84, y: 0.62)), ("guide.shutter", CGPoint(x: 0.48, y: 0.73)), ("guide.dial", CGPoint(x: 0.84, y: 0.74)),
        ("guide.drawer", CGPoint(x: 0.5, y: 0.86)), ("guide.slot", CGPoint(x: 0.5, y: 0.93)),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SubHeader(title: L("hub.guide"))
                ZStack {
                    MiniCamera(theme: theme.theme, w: 150)
                    GeometryReader { g in
                        ForEach(Array(callouts.enumerated()), id: \.offset) { i, c in
                            Text(verbatim: "\(i + 1)")
                                .font(Clay.font(13, .heavy)).foregroundStyle(Clay.onAccent)
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(Clay.accent))
                                .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                                .position(x: g.size.width * c.1.x, y: g.size.height * c.1.y)
                        }
                    }
                    .frame(width: 158, height: 345)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .accessibilityIdentifier("guide.diagram")
                CreamPanel {
                    ForEach(Array(callouts.enumerated()), id: \.offset) { i, c in
                        HStack(alignment: .top, spacing: 10) {
                            Text(verbatim: "\(i + 1)").font(Clay.font(13, .heavy)).foregroundStyle(Clay.onAccent)
                                .frame(width: 24, height: 24).background(Circle().fill(Clay.accent))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: L(c.0)).font(Clay.font(15, .heavy))
                                Text(verbatim: L(c.0 + ".s")).font(.system(size: 13)).foregroundStyle(Warm.inkSoft).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                CreamPanel {
                    PanelTitle(key: "guide.drawer.t")
                    Text(verbatim: L("guide.drawer.body")).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                }
                CreamPanel {
                    PanelTitle(key: "guide.gestures.t")
                    Text(verbatim: L("guide.gestures.body")).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                }
                CreamPanel {
                    PanelTitle(key: "settings.lock")
                    Text(verbatim: L("settings.lock.note")).font(.system(size: 14)).foregroundStyle(Warm.inkSoft)
                }
            }
            .padding(18)
        }
        .navigationBarHidden(true)
    }
}

// MARK: - Customize

/// Customize the camera: a 3D camera you can turn, tabs per part, an 18-colour palette plus a colour wheel,
/// the numbered colourways and the body shape.
/// Build 55 (owner: Customize slow): the preview has its own theme store, so a tap restyles only the preview and
/// never the camera screen (viewfinder, drawer, app colours) behind the cover; Done commits to the app's store.
struct CustomizeView: View {
    @EnvironmentObject var model: AppModel
    /// the app's store (committed on Done)
    @EnvironmentObject var appStore: ThemeStore
    /// the preview's own store: picks land here only
    @StateObject private var store = ThemeStore(local: ThemeStore.shared.theme)
    @State private var working: CameraTheme = ThemeStore.shared.theme
    @State private var part: CamPart = .body
    @State private var zoomReset = false
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func select(_ p: CamPart) {
        Feedback.shared.play(.toggle, intensity: 0.5)
        zoomReset = false
        part = p
        pulse = true
        withAnimation(.easeOut(duration: 0.6).delay(0.25)) { pulse = false }
    }

    /// Where each part sits on the camera (to zoom onto it).
    private func focusRect(_ p: CamPart, lay: BodyLayout) -> CGRect {
        let W = lay.body.width
        func around(_ c: CGPoint, _ d: CGFloat) -> CGRect { CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d) }
        switch p {
        case .body: return lay.body
        case .trim: return CGRect(x: lay.body.minX - 0.04 * W, y: lay.body.minY - 0.02 * W, width: 0.6 * W, height: 0.6 * W)
        case .bezel, .lens: return lay.window
        case .buttons:
            return CGRect(x: lay.body.minX + 0.04 * W, y: lay.albumCenter.y - 0.1 * W, width: 0.92 * W, height: 0.2 * W)
        case .dial: return around(lay.dialCenter, lay.dialD * 1.5)
        case .flash: return lay.flash.insetBy(dx: -0.08 * W, dy: -0.04 * W)
        case .shutter: return around(lay.shutterCenter, lay.shutterD * 1.35)
        }
    }

    private func partAt(_ pt: CGPoint, lay: BodyLayout) -> CamPart? {
        for p in [CamPart.shutter, .dial, .flash, .buttons, .bezel] where focusRect(p, lay: lay).contains(pt) { return p }
        return lay.body.contains(pt) ? .body : nil
    }

    private let tabs: [CamPart] = [.body, .trim, .bezel, .lens, .buttons, .dial, .flash, .shutter]

    var body: some View {
        VStack(spacing: 0) {
            // the real camera body (same parts and layout as the camera screen), in the colourway being edited
            // (owner, build 10: the old 3D preview had different buttons, dial and flash)
            GeometryReader { g in
                let size = CGSize(width: g.size.width, height: max(200, g.size.height - 40))
                let lay = BodyLayout(size: size, insets: .zero, shape: store.theme.shape, topper: store.theme.topper)
                let r = focusRect(part, lay: lay)
                // build 15: the preview zooms and pans onto the part being coloured (Body = the whole camera)
                let k: CGFloat = (reduceMotion || zoomReset) ? 1 : max(1, min(2.6, size.width / (r.width * 1.5), size.height / (r.height * 1.5)))
                let ox: CGFloat = k == 1 ? 0 : size.width / 2 - r.midX * k
                let oy: CGFloat = k == 1 ? 0 : size.height / 2 - r.midY * k
                ZStack(alignment: .topLeading) {
                    InstantCamera(lay: lay)
                        .frame(width: size.width, height: size.height)
                        .environmentObject(model.engine)
                        .environmentObject(model.roll)
                        .environmentObject(model.settings)
                        .environmentObject(store)
                        .environment(\.lahzaShowcase, true)
                        .allowsHitTesting(false)
                    // the other parts dim a little, the chosen one gets a soft pulsing outline
                    if part != .body && !zoomReset {
                        Rectangle().fill(Color.black.opacity(0.28))
                            .reverseMask { RoundedRectangle(cornerRadius: 18 * lay.u, style: .continuous).frame(width: r.width + 14, height: r.height + 14).position(x: r.midX, y: r.midY) }
                            .allowsHitTesting(false)
                        RoundedRectangle(cornerRadius: 18 * lay.u, style: .continuous)
                            .strokeBorder(Color.white.opacity(pulse ? 0.9 : 0), lineWidth: 3)
                            .shadow(color: Color.white.opacity(pulse ? 0.8 : 0), radius: 8)
                            .frame(width: r.width + 14, height: r.height + 14)
                            .position(x: r.midX, y: r.midY)
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { zoomReset = true } }
                .onTapGesture { loc in
                    // tap a part on the camera to pick its tab (in un-zoomed coordinates)
                    if let hit = partAt(loc, lay: lay) { select(hit) }
                }
                .scaleEffect(k, anchor: .topLeading)
                .offset(x: ox, y: oy + 40)
                .animation(reduceMotion ? .easeInOut(duration: 0.25) : .spring(response: 0.35, dampingFraction: 0.86), value: part)
                .animation(.spring(response: 0.35, dampingFraction: 0.86), value: zoomReset)
                .simultaneousGesture(MagnifyGesture().onEnded { _ in withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { zoomReset = true } })
                .accessibilityHidden(true)
            }
                .frame(maxHeight: .infinity)
                .clipped()
                .overlay(alignment: .top) {
                    Text(verbatim: L("hub.customize")).font(Clay.font(22, .heavy)).foregroundStyle(Clay.ink).padding(.top, 14)
                }
                .accessibilityIdentifier("customize.3d")
            VStack(spacing: 12) {
                ScrollViewReader { strip in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(CameraTheme.presets) { t in
                            if t.isOccasion && t.id == CameraTheme.presets.first(where: { $0.isOccasion })?.id {
                                // build 19: the occasion cameras get their own group in the strip
                                VStack(spacing: 2) {
                                    Image(systemName: "sparkles").font(.system(size: 14, weight: .heavy))
                                    Text(verbatim: L("picker.occasions")).font(Clay.font(11, .heavy)).fixedSize()
                                }
                                .foregroundStyle(Clay.ink)
                                .padding(.horizontal, 8).frame(height: 62)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.08)))
                                .accessibilityIdentifier("customize.occasions")
                            }
                            Button { apply(t, sweep: true) } label: {
                                ThemeCard(theme: t, selected: working.id == t.id).scaleEffect(0.72).frame(width: 80, height: 62)
                            }
                            .buttonStyle(.plain)
                            .id(t.id)
                            .accessibilityIdentifier("customize.preset.\(t.id)")
                        }
                    }
                    .padding(.horizontal, 14)
                    // room above the cards so the selected card's check badge is not cut by the strip
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                }
                .accessibilityIdentifier("customize.presets")
                // build 18: open with the camera you have centred in the strip (it was often off screen)
                .onAppear { DispatchQueue.main.async { strip.scrollTo(working.id, anchor: .center) } }
                }
                ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(tabs) { p in
                            Button {
                                select(p)
                            } label: {
                                Text(verbatim: p.title).font(Clay.font(15, .heavy))
                                    .foregroundStyle(part == p ? Clay.ink : Clay.inkSoft)
                                    .padding(.horizontal, 12).frame(height: 34)
                                    .background(Capsule().fill(part == p ? Clay.creamDeep : Color.clear))
                                    // launch build: 44 pt tall hit area, same drawn pill
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(p)
                            .accessibilityIdentifier("customize.tab.\(p.rawValue)")
                        }
                    }
                    .padding(.horizontal, 14)
                }
                // the chosen tab is always fully in view (the last one was cut at the edge)
                .onChange(of: part) { _, p in withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(p, anchor: .center) } }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                    ForEach(Array(CameraTheme.palette.enumerated()), id: \.offset) { i, c in
                        Button { set(c) } label: {
                            Circle().fill(RadialGradient(colors: [c.tone(0.3).color, c.color, c.tone(-0.15).color], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 22))
                                .overlay(Circle().strokeBorder(working.rgb(part) == c ? Clay.ink : Color.white, lineWidth: working.rgb(part) == c ? 3 : 2))
                                .frame(width: 38, height: 38)
                                .shadow(color: Clay.shadow.opacity(0.25), radius: 2, y: 2)
                        }
                        .buttonStyle(SquishStyle())
                        .accessibilityIdentifier("customize.swatch.\(i)")
                        .accessibilityLabel(Text(verbatim: "Colour \(i + 1) of \(CameraTheme.palette.count)")) // launch build: VoiceOver
                        .accessibilityAddTraits(working.rgb(part) == c ? [.isSelected] : [])
                    }
                }
                .padding(.horizontal, 18)
                // body shape + any colour on one row, all on screen (the shapes used to sit off screen in the tab strip)
                HStack(spacing: 6) {
                    ForEach(CamShape.allCases) { s in
                        Button {
                            Feedback.shared.play(.theme, intensity: 0.7)
                            var t = working
                            t.shape = s
                            t.id = "custom"
                            apply(t, sweep: false)
                        } label: {
                            Text(verbatim: s.title).font(Clay.font(13, .heavy))
                                .foregroundStyle(working.shape == s ? Clay.onAccent : Clay.ink)
                                .padding(.horizontal, 10).frame(height: 30)
                                .background(Capsule().fill(working.shape == s ? Clay.accent : Clay.creamDeep.opacity(0.5)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("customize.shape.\(s.rawValue)")
                    }
                    Spacer(minLength: 6)
                    Text(verbatim: L("customize.wheel")).font(Clay.font(14, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
                    ColorPicker(selection: Binding(get: { working.color(part) }, set: { set(RGB($0)) }), supportsOpacity: false) { EmptyView() }
                        .labelsHidden()
                        .accessibilityIdentifier("customize.wheel")
                }
                .padding(.horizontal, 18)
                HStack(spacing: 16) {
                    Button {
                        Feedback.shared.play(.drawerClose)
                        model.showCustomize = false
                        dismissSelf()
                    } label: { Image(systemName: "xmark") }
                        .buttonStyle(ClayButtonStyle(size: 50, tone: .cream, feel: nil))
                        .accessibilityIdentifier("customize.cancel")
                        .accessibilityLabel(L("a11y.close"))
                    Button {
                        Feedback.shared.play(.chime)
                        appStore.commit(working)
                        model.showCustomize = false
                        dismissSelf()
                    } label: {
                        Text(verbatim: L("customize.done")).font(Clay.font(18, .heavy)).foregroundStyle(Clay.onAccent)
                            .frame(width: 160, height: 52).background(Capsule().fill(Clay.accent))
                    }
                    .buttonStyle(PressStyle(depth: 3))
                    .accessibilityIdentifier("customize.done")
                    // build 55: the share card is drawn only when Share is tapped (it was redrawn after every pick)
                    Button {
                        Feedback.shared.play(.pop)
                        if let img = renderShare() { ShareSheet.present([img]) }
                    } label: {
                        Image(systemName: "square.and.arrow.up").font(.system(size: 19, weight: .bold)).foregroundStyle(Clay.ink)
                            .frame(width: 50, height: 50).background(Circle().fill(Clay.creamLight))
                            .shadow(color: Clay.shadow.opacity(0.25), radius: 3, y: 2)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("customize.share")
                    .accessibilityLabel(L("customize.share"))
                }
                .padding(.bottom, 8)
            }
            .padding(.top, 12)
            .background(
                RoundedRectangle(cornerRadius: 30, style: .continuous).fill(Clay.creamUI)
                    .shadow(color: Clay.shadow.opacity(0.2), radius: 12, y: -4)
                    .ignoresSafeArea(edges: .bottom)
            )
        }
        .background(Clay.backdrop.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .foregroundStyle(Clay.ink)
        // launch build: keep the children's own ids (shape buttons, Done) instead of inheriting this one
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("customize.view")
        .onAppear {
            working = appStore.theme
            if store.theme != working { store.preview(working) }
            // build 27 (owner): the preview always shows the camera with the PRO drawer closed, so every part
            // (shutter, dial, buttons, lens ring) can be seen while colouring; the drawer comes back on exit
            drawerWasOpen = model.drawerOpen
            if model.drawerOpen { var tr = Transaction(); tr.disablesAnimations = true; withTransaction(tr) { model.drawerOpen = false } }
        }
        .onDisappear {
            if drawerWasOpen { model.drawerOpen = true }
        }
    }
    @State private var drawerWasOpen = false

    @Environment(\.dismiss) private var dismiss
    private func dismissSelf() { dismiss() }

    private func set(_ c: RGB) {
        Feedback.shared.play(.pop, intensity: 0.7)
        var t = working
        t.set(part, c)
        t.id = "custom"
        apply(t, sweep: false)
    }

    private func apply(_ t: CameraTheme, sweep: Bool) {
        MainLag.shared.mark("custom")
        if sweep { Feedback.shared.play(.theme) }
        working = t
        // Owner (2026-12-11): switching cameras here made the phone hot and slow. Each tap built a hidden SceneKit
        // camera (never shown), rendered the share card at 3x on the main thread and decoded the new body on the
        // main thread. Now the body is decoded in the background first (neighbours queued behind it) and the
        // share card is drawn once the picking stops.
        if RealSkin.on(t), !RealSkin.isReady(t) {
            RealSkin.prepare(t, urgent: true) { if working == t { store.preview(t) } }
        } else {
            store.preview(t)
        }
        if t.isPreset { RealSkin.prefetch(around: t.id) }
    }

    private func renderShare() -> UIImage? {
        let card = VStack(spacing: 12) {
            MiniCamera(theme: working, w: 180)
            Text(verbatim: working.isPreset ? "\(working.number) \(working.name)" : L("theme.custom")).font(Clay.font(30, .heavy)).foregroundStyle(Clay.ink)
            Text(verbatim: "lahza").font(Clay.font(18, .heavy)).foregroundStyle(Clay.inkSoft)
        }
        .padding(40)
        .background(Clay.creamUI)
        let r = ImageRenderer(content: card)
        r.scale = 3
        return r.uiImage
    }
}


// MARK: - mood camera bodies (build 14)

/// Styles: a grid of the 12 mood camera bodies (plus the classic colourways). One tap picks it: the camera
/// changes at once (shown selected with a check), saved like a Customize pick.
struct MoodBodiesPanel: View {
    @EnvironmentObject var theme: ThemeStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelTitle(key: "styles.moods")
            Text(verbatim: L("styles.moods.s")).font(.system(size: 14)).foregroundStyle(Warm.inkSoft)
            ForEach([false, true], id: \.self) { occ in
            if occ {
                // build 19: the occasion cameras in their own group
                Text(verbatim: L("picker.occasions")).font(Clay.font(17, .heavy)).foregroundStyle(Warm.ink).padding(.top, 6)
                    .accessibilityIdentifier("styles.occasions")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                ForEach(CameraTheme.presets.filter { $0.isOccasion == occ }) { t in
                    let selected = theme.theme.id == t.id || (theme.theme.mood != nil && theme.theme.mood == t.mood && !theme.theme.isPreset)
                    Button {
                        Feedback.shared.play(selected ? .toggle : .theme)
                        if !selected { theme.commit(t) }
                    } label: {
                        VStack(spacing: 6) {
                            MiniCamera(theme: t, w: 46)
                                .frame(height: 112)
                            HStack(spacing: 4) {
                                if let m = t.mood { MoodGlyph(mood: m, d: 14) }
                                // audit S5: "Energy", "Lilac", "Mint" were cut off (one line, scaled to 0.6 next to the
                                // glyph on narrow cells); now they may wrap onto a second line instead of clipping
                                Text(verbatim: t.name).font(Clay.font(13, .heavy)).lineLimit(2).minimumScaleFactor(0.85)
                                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                                    .layoutPriority(1)
                            }
                            .padding(.horizontal, 4)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .foregroundStyle(Warm.ink)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Warm.card))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(selected ? Warm.ink : Color.white, lineWidth: selected ? 3 : 1.5))
                        .overlay(alignment: .topTrailing) {
                            if selected {
                                Image(systemName: "checkmark.circle.fill").font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(Color.white, Warm.ink).padding(6)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .buttonStyle(SquishStyle())
                    .accessibilityElement(children: .ignore)
                    .accessibilityIdentifier("styles.body.\(t.id)")
                    .accessibilityLabel(t.number + " " + t.name)
                    .accessibilityValue(selected ? "selected" : "")
                    .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                }
            }
            }
        }
    }
}


/// A thick glossy icon block: the tile's darker edge shows under it, a soft highlight on top, the symbol
/// embossed. Original Lahza art (build 14).
struct ChunkyIcon: View {
    let symbol: String
    let tint: Color
    let size: CGFloat

    var body: some View {
        // build 23: a machined graphite tile with a hairline edge and a fine line icon in the muted accent
        let r = size * 0.24
        ZStack {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.19), Color(white: 0.12)], startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.03)], startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
            Image(systemName: symbol).font(.system(size: size * 0.36, weight: .regular)).foregroundStyle(RGB(tint).muted.mixed(RGB(0.93, 0.91, 0.88), 0.25).color)
        }
        .frame(width: size * 0.78, height: size * 0.78)
        .frame(width: size, height: size)
        .drawingGroup()
    }
}

/// Build 55: the system share sheet for something made on tap (Customize's share card).
enum ShareSheet {
    static func present(_ items: [Any]) {
        guard let root = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController else { return }
        var top = root
        while let p = top.presentedViewController { top = p }
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let pop = vc.popoverPresentationController {
            pop.sourceView = top.view
            pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 60, width: 1, height: 1)
        }
        top.present(vc, animated: true)
    }
}
