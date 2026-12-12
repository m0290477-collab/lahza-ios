import PhotosUI
import StoreKit
import SwiftUI

/// Settings in the current world's own skin (H3, SPEC §6.8): the world's panel material and card edges, its list
/// style (grouped list, separate cards for Funny / Kids / Birthday, ledger lines for Nostalgia / Horror), its
/// display face for headings, and ink checked at 4.5:1 on its panel. One implementation, data from the world.
/// Nothing that is in the PRO drawer is repeated here (H1).
struct SettingsScreen: View {
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var router: Router
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: WorldStore
    @EnvironmentObject var stats: StatsStore
    @State private var path: [String] = []

    var body: some View {
        NavigationStack(path: $path) {
            ThemedPage(title: "Settings", closeID: "settings.close", close: { router.showSettings = false }) {
                CameraHeaderCard(change: { model.openChooser() }, customize: {
                    router.showSettings = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { router.showCustomize = true }
                })
                ThemedSection("Camera") {
                    NavRow(icon: "camera.aperture", title: "Capture", sub: "HDR, resolution, format, 4K video, location, selfies", id: "hub.capture") { go("capture") }
                    NavRow(icon: "hand.tap.fill", title: "Controls", sub: "Sounds and vibration", id: "hub.controls") { go("controls") }
                    NavRow(icon: "book.fill", title: "Guide", sub: "What every part of your camera does", id: "hub.guide") { go("guide") }
                    NavRow(icon: "camera.filters", title: "Looks", sub: "Choose which looks are on the dial", id: "hub.looks") { go("looks") }
                }
                ThemedSection("Launch") {
                    PickerRow(icon: "power", title: "Start with", id: "settings.launchCamera", selection: $settings.launchCamera,
                              options: [("", "Last camera used")] + WorldCatalog.all.map { ($0.id, "N°\($0.number) \($0.name)") })
                    NavRow(icon: "play.fill", title: "Replay intro", sub: "Watch your camera build itself again", id: "settings.replay") { model.replayIntro() }
                }
                ThemedSection("Saving", footer: "One photo per shot in your library. RAW shots are saved as they are.") {
                    ToggleRow(icon: "photo.on.rectangle", title: "Save to Photos", isOn: $settings.autoSave, id: "toggle.autoSave")
                    if settings.autoSave {
                        ToggleRow(icon: "rectangle.stack.badge.plus", title: "Add to a \"Lahza\" album", isOn: Binding(get: { settings.photosAlbum }, set: { v in
                            settings.photosAlbum = v
                            if v { LahzaAlbum.requestAccess { ok in if !ok { settings.photosAlbum = false } } }
                        }), id: "toggle.photosAlbum")
                        ToggleRow(icon: "doc.on.doc", title: "Keep the original too", isOn: $settings.saveOriginal, id: "toggle.saveOriginal")
                    }
                }
                ThemedSection("Prints") {
                    ToggleRow(icon: "rectangle.portrait.bottomhalf.inset.filled", title: "Save the whole print", sub: "Off saves the photo only", isOn: $settings.printFrame, id: "toggle.frame")
                    ToggleRow(icon: "paintpalette", title: "Frame matches your camera", isOn: $settings.themedFrames, id: "toggle.themedFrames")
                    ToggleRow(icon: "calendar", title: "Date stamp", sub: "The orange date film cameras printed", isOn: $settings.dateStamp, id: "toggle.dateStamp")
                    if settings.dateStamp {
                        PickerRow(icon: "textformat.123", title: "Date format", id: "picker.dateStyle",
                                  selection: Binding(get: { String(settings.dateStampStyle) }, set: { settings.dateStampStyle = Int($0) ?? 0 }),
                                  options: DateStamp.styles.indices.map { (String($0), DateStamp.styles[$0].title) })
                    }
                }
                ThemedSection("Film fun") {
                    ToggleRow(icon: "iphone.radiowaves.left.and.right", title: "Shake to develop", sub: "Shake while a print develops to bring it up faster", isOn: $settings.shakeDevelop, id: "toggle.shake")
                    ToggleRow(icon: "waveform", title: "Sound prints", sub: "About 3 seconds of sound with each print", isOn: Binding(get: { settings.soundPrints }, set: { v in
                        settings.soundPrints = v
                        if v { SoundPrints.requestMic { ok in if !ok { settings.soundPrints = false } } }
                    }), id: "toggle.soundPrints")
                    ToggleRow(icon: "square.stack.3d.up.fill", title: "Film packs", sub: "Shoot in packs of 10 with a counter", isOn: $settings.filmPack, id: "toggle.filmPack")
                }
                ThemedSection("You") {
                    NavRow(icon: "chart.bar.fill", title: "Stats", sub: "\(stats.shutterCount) shots, \(stats.daysUsed) days", id: "hub.stats") { go("stats") }
                    NavRow(icon: "rosette", title: "Achievements", sub: "\(stats.badges.filter(\.done).count) of \(stats.badges.count)", id: "hub.achievements") { go("achievements") }
                    NavRow(icon: "bolt.fill", title: "Shortcuts", sub: "Lock Screen, Control Center, Action button, Siri", id: "hub.shortcuts") { go("shortcuts") }
                    NavRow(icon: "app.badge.fill", title: "App icon", sub: "One for every camera", id: "hub.appicon") { go("appicon") }
                }
                StorageSection()
                ThemedSection("About") {
                    NavRow(icon: "star.fill", title: "Rate Lahza", id: "about.rate") {
                        if let s = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first { AppStore.requestReview(in: s) }
                    }
                    ShareLink(item: URL(string: "https://irqus.com/lahza/")!, subject: Text(verbatim: "Lahza"), message: Text(verbatim: "Lahza: an instant film camera for your phone.")) {
                        RowLabel(icon: "square.and.arrow.up", title: "Share Lahza", sub: nil) { EmptyView() }
                    }
                    .accessibilityIdentifier("about.share")
                    NavRow(icon: "hand.raised.fill", title: "Privacy", sub: "No accounts, no analytics, everything stays on your phone", id: "about.privacy") {
                        UIApplication.shared.open(URL(string: "https://irqus.com/lahza/privacy")!)
                    }
                    NavRow(icon: "questionmark.circle.fill", title: "Support", id: "about.support") { UIApplication.shared.open(URL(string: "https://irqus.com/lahza/support")!) }
                    NavRow(icon: "doc.text", title: "Licences", sub: "Fonts used by the cameras", id: "about.licences") { go("licences") }
                }
                ResetSection()
                Text(verbatim: "lahza " + AppVersion.string).font(W.font(12)).foregroundStyle(W.inkSoft).frame(maxWidth: .infinity)
                    .accessibilityIdentifier("settings.version")
            }
            .navigationBarHidden(true)
            .navigationDestination(for: String.self) { r in
                Group {
                    switch r {
                    case "capture": CaptureSettings()
                    case "controls": ControlsSettings()
                    case "guide": GuideScreen()
                    case "looks": LooksSettings()
                    case "stats": StatsScreen()
                    case "achievements": AchievementsScreen()
                    case "shortcuts": ShortcutsScreen()
                    case "appicon": AppIconScreen()
                    default: LicencesScreen()
                    }
                }
                .navigationBarHidden(true)
            }
        }
        .tint(W.accentText)
        .onAppear { if let r = router.settingsRoute { path = [r]; router.settingsRoute = nil } }
    }

    private func go(_ r: String) {
        MainLag.shared.mark("settings")
        Feedback.shared.play(.pop, intensity: 0.7)
        path.append(r)
    }
}

// MARK: - themed list kit

/// A full page in the world's settings skin: background, header in the display face, scrolling content.
struct ThemedPage<Content: View>: View {
    let title: String
    var closeID = "hub.back"
    var back = false
    let close: () -> Void
    @ViewBuilder let content: () -> Content
    @EnvironmentObject var store: WorldStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            ThemedBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: store.world.parts.settingsList == .cards ? 12 : 20) {
                    HStack {
                        Text(verbatim: title).font(W.display(30)).foregroundStyle(W.ink).lineLimit(1).minimumScaleFactor(0.6)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button { back ? dismiss() : close() } label: { Image(systemName: back ? "chevron.left" : "xmark") }
                            .buttonStyle(WorldButtonStyle(size: 42, tone: .panel, feel: .pop))
                            .accessibilityIdentifier(back ? "hub.back" : closeID)
                            .accessibilityLabel(back ? "Back" : "Close")
                    }
                    .padding(.bottom, 4)
                    content()
                }
                .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 32)
            }
        }
        .foregroundStyle(W.ink)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

/// A sub-screen page with a back button.
struct SubPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    var body: some View { ThemedPage(title: title, back: true, close: {}, content: content) }
}

struct ThemedBackground: View {
    @EnvironmentObject var store: WorldStore
    var body: some View {
        ZStack {
            W.panel
            if let n = store.world.textures["panel"], let img = TextureCache.image(n) {
                Image(uiImage: img).resizable(resizingMode: .tile).opacity(0.5)
            }
            LinearGradient(colors: [W.panel.opacity(0.2), W.panel.opacity(0.75)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// A section: grouped card, separate cards (one per row) or ledger lines, as the world's list style says.
struct ThemedSection<Content: View>: View {
    let title: String
    var footer: String? = nil
    @ViewBuilder let content: () -> Content
    @EnvironmentObject var store: WorldStore

    init(_ title: String, footer: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title; self.footer = footer; self.content = content
    }

    var body: some View {
        let style = store.world.parts.settingsList
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: style == .ledger ? title : title.uppercased())
                .font(style == .ledger ? CaptureDates.font(.typed, 14) : W.font(12, .semibold)).tracking(style == .ledger ? 0 : 1.2)
                .foregroundStyle(W.inkSoft).padding(.leading, 6)
                .accessibilityAddTraits(.isHeader)
            Group {
                if style == .cards {
                    VStack(spacing: 8) { content().background(cardShape.fill(W.card)).overlay(cardShape.strokeBorder(W.accentText.opacity(0.25), lineWidth: 1)) }
                } else {
                    VStack(spacing: 0) { content() }
                        .background(cardShape.fill(style == .ledger ? Color.clear : W.card))
                        .overlay(cardShape.strokeBorder(W.inkSoft.opacity(style == .ledger ? 0 : 0.18), lineWidth: 1))
                        .overlay(alignment: .leading) { if style == .ledger { Rectangle().fill(Color.red.opacity(0.35)).frame(width: 1).padding(.leading, 40) } }
                }
            }
            if let footer { Text(verbatim: footer).font(W.font(12)).foregroundStyle(W.inkSoft).padding(.horizontal, 6) }
        }
    }

    private var cardShape: RoundedRectangle {
        let r: CGFloat = store.world.group == .classic && store.world.id == "coral" ? 28 : (store.world.parts.settingsList == .ledger ? 2 : 18)
        return RoundedRectangle(cornerRadius: r, style: .continuous)
    }
}

/// Icon chip + title + subtitle + trailing.
struct RowLabel<Trailing: View>: View {
    let icon: String
    let title: String
    let sub: String?
    @ViewBuilder let trailing: () -> Trailing
    @EnvironmentObject var store: WorldStore

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold))
                .foregroundStyle(W.onAccent)
                .frame(width: 30, height: 30)
                .background(chip.fill(W.accent))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(W.font(16, .medium)).foregroundStyle(W.ink)
                if let sub { Text(verbatim: sub).font(W.font(12.5)).foregroundStyle(W.inkSoft).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 6)
            trailing()
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .frame(minHeight: 52)
        .overlay(alignment: .bottom) {
            if store.world.parts.settingsList == .ledger { Rectangle().fill(W.inkSoft.opacity(0.35)).frame(height: 0.8) }
        }
        .contentShape(Rectangle())
    }

    private var chip: AnyInsettableShape {
        switch store.world.parts.switch {
        case .bubble, .pearl: return AnyInsettableShape(Circle())
        case .arch: return AnyInsettableShape(UnevenRoundedRectangle(topLeadingRadius: 15, bottomLeadingRadius: 4, bottomTrailingRadius: 4, topTrailingRadius: 15))
        default: return AnyInsettableShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }
}

struct NavRow: View {
    let icon: String
    let title: String
    var sub: String? = nil
    let id: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            RowLabel(icon: icon, title: title, sub: sub) { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(W.inkSoft) }
        }
        .buttonStyle(PressStyle(depth: 0.5))
        .accessibilityIdentifier(id)
    }
}

struct ToggleRow: View {
    let icon: String
    let title: String
    var sub: String? = nil
    @Binding var isOn: Bool
    let id: String
    var body: some View {
        RowLabel(icon: icon, title: title, sub: sub) {
            Toggle(isOn: Binding(get: { isOn }, set: { v in
                isOn = v
                Feedback.shared.play(.toggle, intensity: 0.8)
            })) { EmptyView() }
                .labelsHidden()
                .tint(W.accent)
                .accessibilityIdentifier(id)
                .accessibilityLabel(title)
        }
    }
}

struct PickerRow: View {
    let icon: String
    let title: String
    let id: String
    @Binding var selection: String
    let options: [(String, String)]
    var body: some View {
        RowLabel(icon: icon, title: title, sub: nil) {
            Menu {
                ForEach(options, id: \.0) { o in
                    Button { selection = o.0; Feedback.shared.play(.knob, intensity: 0.7) } label: { Text(verbatim: o.1) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(verbatim: options.first(where: { $0.0 == selection })?.1 ?? "").font(W.font(14, .medium)).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(W.accentText)
            }
            .accessibilityIdentifier(id)
        }
    }
}

// MARK: - cards

struct CameraHeaderCard: View {
    let change: () -> Void
    let customize: () -> Void
    @EnvironmentObject var store: WorldStore
    var body: some View {
        let w = store.world
        HStack(spacing: 14) {
            MiniCamera(world: w, height: 84)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: "YOUR CAMERA").font(W.font(11, .semibold)).tracking(1.2).foregroundStyle(W.inkSoft)
                Text(verbatim: "N°\(w.number) \(w.name)").font(W.display(22)).foregroundStyle(W.ink).lineLimit(1).minimumScaleFactor(0.6)
                HStack(spacing: 8) {
                    Button(action: change) { Text(verbatim: "Change camera").font(W.font(13, .semibold)).foregroundStyle(W.onAccent).padding(.horizontal, 12).frame(minHeight: 36).background(Capsule().fill(W.accent)) }
                        .buttonStyle(PressStyle()).accessibilityIdentifier("hub.changeCamera")
                    Button(action: customize) { Text(verbatim: "Customize").font(W.font(13, .semibold)).foregroundStyle(W.accentText).padding(.horizontal, 12).frame(minHeight: 36).overlay(Capsule().strokeBorder(W.accentText, lineWidth: 1.2)) }
                        .buttonStyle(PressStyle()).accessibilityIdentifier("hub.customize")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(W.card))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hub.header")
    }
}

struct StorageSection: View {
    @EnvironmentObject var roll: RollStore
    @State private var size: String = "…"
    @State private var cleared = false
    var body: some View {
        ThemedSection("Storage", footer: cleared ? "Cache cleared. Your prints stay." : nil) {
            RowLabel(icon: "square.stack.3d.up", title: "Prints in Lahza", sub: nil) { Text(verbatim: "\(roll.items.count)").font(W.font(15, .semibold)).foregroundStyle(W.inkSoft) }
                .accessibilityIdentifier("storage.count")
            RowLabel(icon: "internaldrive", title: "Album size", sub: nil) { Text(verbatim: size).font(W.font(15, .semibold)).foregroundStyle(W.inkSoft) }
                .accessibilityIdentifier("storage.size")
            NavRow(icon: "trash", title: "Clear cache", sub: "Temporary files and images kept for speed", id: "storage.clear") {
                TextureCache.purge()
                RollStore.sweepTemporary()
                URLCache.shared.removeAllCachedResponses()
                cleared = true
                Feedback.shared.play(.whoosh)
            }
        }
        .task {
            let dir = roll.items.first.map { roll.url($0).deletingLastPathComponent() }
            let bytes = await Task.detached { () -> Int in
                guard let dir, let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
                return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
            }.value
            size = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
        }
    }
}

struct ResetSection: View {
    @EnvironmentObject var settings: AppSettings
    @State private var confirm = false
    var body: some View {
        ThemedSection("Reset") {
            NavRow(icon: "arrow.counterclockwise", title: "Reset settings", sub: "Your camera, prints and stats are kept", id: "settings.reset") { confirm = true }
        }
        .confirmationDialog("Reset all settings?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Reset settings", role: .destructive) { settings.resetAll(); Feedback.shared.play(.whoosh) }
        }
    }
}

enum AppVersion {
    static var string: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
            + " (" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") + ")"
    }
}

// MARK: - sub-screens

struct CaptureSettings: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var model: CameraControls
    @AppStorage("video.4k") private var video4k = CameraControls.default4K
    var body: some View {
        SubPage(title: "Capture") {
            ThemedSection("Photo", footer: "Max resolution uses the full sensor where your phone has it.") {
                ToggleRow(icon: "sun.max.fill", title: "Smart HDR", isOn: $settings.hdr, id: "toggle.hdr")
                PickerRow(icon: "aspectratio", title: "Resolution", id: "picker.resolution",
                          selection: Binding(get: { settings.maxResolution ? "max" : "std" }, set: { settings.maxResolution = $0 == "max" }),
                          options: [("std", "Standard"), ("max", "Max")])
                PickerRow(icon: "doc", title: "Format", id: "picker.format",
                          selection: Binding(get: { settings.heif ? "heif" : "jpeg" }, set: { settings.heif = $0 == "heif" }),
                          options: [("heif", "HEIF"), ("jpeg", "JPEG")])
            }
            ThemedSection("Video", footer: "4K HEVC records the full frame. When the phone gets hot, video drops to 1080p by itself.") {
                ToggleRow(icon: "4k.tv", title: "4K video", isOn: $video4k, id: "toggle.video4k")
            }
            ThemedSection("Location and selfies") {
                ToggleRow(icon: "location.fill", title: "Embed location", sub: "Where you took a photo, stored in the photo only", isOn: Binding(get: { settings.embedLocation }, set: { v in
                    if v {
                        let loc = LocationService.shared
                        if loc.denied { PermissionCenter.shared.show(.location); return }
                        settings.embedLocation = true
                        loc.request { ok in DispatchQueue.main.async { if !ok { settings.embedLocation = false } } }
                    } else { settings.embedLocation = false }
                }), id: "toggle.location")
                ToggleRow(icon: "person.crop.square", title: "Mirror selfies", isOn: $settings.mirrorSelfie, id: "toggle.mirror")
            }
        }
    }
}

struct ControlsSettings: View {
    @EnvironmentObject var settings: AppSettings
    var body: some View {
        SubPage(title: "Controls") {
            ThemedSection("Feel", footer: "Sounds follow the silent switch. Every camera has its own sounds and vibrations.") {
                ToggleRow(icon: "speaker.wave.2.fill", title: "Sounds", isOn: $settings.sounds, id: "toggle.sounds")
                ToggleRow(icon: "iphone.radiowaves.left.and.right", title: "Vibration", isOn: $settings.haptics, id: "toggle.haptics")
                NavRow(icon: "waveform", title: "Try your camera's feel", id: "ctl.test") {
                    for (i, f) in [Feel.shutterDown, .clack, .knob, .slide, .printSlide, .chime].enumerated() {
                        DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.35) { Feedback.shared.play(f) }
                    }
                }
            }
        }
    }
}

struct GuideScreen: View {
    @EnvironmentObject var store: WorldStore
    var body: some View {
        SubPage(title: "Guide") {
            ThemedSection("Your camera") {
                RowLabel(icon: "circle.inset.filled", title: "Shutter", sub: store.world.parts.shutter == .lever ? "Pull the lever down, or tap it" : "Press to take a print; in video, press to start and stop") { EmptyView() }
                RowLabel(icon: "dial.medium", title: "Look", sub: "Turn or slide it to change the look baked into your photos") { EmptyView() }
                RowLabel(icon: "camera.fill", title: "Capture", sub: "Photo or video, same frame") { EmptyView() }
                RowLabel(icon: "arrow.triangle.2.circlepath.camera", title: "Camera", sub: "Back or selfie") { EmptyView() }
                RowLabel(icon: "square.stack", title: "Shots", sub: "Tap to change the shot: single, photo booth, double exposure, dual") { EmptyView() }
                RowLabel(icon: "timer", title: "Timer", sub: "Off, 3 or 10 seconds") { EmptyView() }
                RowLabel(icon: "chevron.up", title: "PRO", sub: "Manual knobs, film strip, grid, histogram, zebra, peaking, RAW, lenses") { EmptyView() }
            }
            .accessibilityIdentifier("guide.diagram")
            ThemedSection("On the glass") {
                RowLabel(icon: "hand.tap", title: "Tap to focus", sub: "Hold to lock focus and exposure") { EmptyView() }
                RowLabel(icon: "arrow.up.and.down", title: "Swipe up or down", sub: "Brighter or darker") { EmptyView() }
            }
        }
    }
}

struct LooksSettings: View {
    @EnvironmentObject var settings: AppSettings
    var body: some View {
        SubPage(title: "Looks") {
            ThemedSection("On the dial", footer: "Natural always stays.") {
                ForEach(LookLibrary.shared.looks, id: \.id) { look in
                    let hidden = settings.hiddenLooks.contains(look.id)
                    ToggleRow(icon: "camera.filters", title: look.name, isOn: Binding(get: { !hidden }, set: { on in
                        guard look.id != "natural" else { return }
                        if on { settings.hiddenLooks.removeAll { $0 == look.id } } else { settings.hiddenLooks.append(look.id) }
                    }), id: "look.eye.\(look.id)")
                }
            }
        }
    }
}

struct StatsScreen: View {
    @EnvironmentObject var stats: StatsStore
    var body: some View {
        SubPage(title: "Stats") {
            ThemedSection("Your shots", footer: "Counted on your phone only.") {
                stat("camera.fill", "Shots", stats.shutterCount)
                stat("video.fill", "Videos", stats.videoCount)
                stat("person.crop.circle", "Selfies", stats.selfieCount)
                stat("calendar", "Days with Lahza", stats.daysUsed)
                stat("flame.fill", "Current streak", stats.currentStreak)
                stat("trophy.fill", "Best streak", stats.maxStreak)
                stat("moon.stars.fill", "Night shots", stats.nightShots)
            }
        }
    }
    private func stat(_ i: String, _ t: String, _ v: Int) -> some View {
        RowLabel(icon: i, title: t, sub: nil) { Text(verbatim: "\(v)").font(W.font(16, .semibold)).foregroundStyle(W.accentText) }
            .accessibilityElement(children: .combine)
    }
}

struct AchievementsScreen: View {
    @EnvironmentObject var stats: StatsStore
    var body: some View {
        SubPage(title: "Achievements") {
            ThemedSection("Badges") {
                ForEach(stats.badges) { b in
                    RowLabel(icon: b.icon, title: b.title, sub: b.detail) {
                        if b.done { Image(systemName: "checkmark.seal.fill").foregroundStyle(W.accentText) }
                        else { Text(verbatim: "\(Int(b.progress * 100))%").font(W.font(13, .semibold)).foregroundStyle(W.inkSoft) }
                    }
                    .accessibilityIdentifier("badge.\(b.id)")
                }
            }
        }
    }
}

struct ShortcutsScreen: View {
    var body: some View {
        SubPage(title: "Shortcuts") {
            ThemedSection("Open Lahza in one press") {
                RowLabel(icon: "lock.fill", title: "Lock Screen", sub: "Touch and hold the Lock Screen, Customize, then add Lahza to a control") { EmptyView() }
                RowLabel(icon: "switch.2", title: "Control Center", sub: "Swipe down, tap +, Add a Control, then Lahza") { EmptyView() }
                RowLabel(icon: "button.horizontal.top.press", title: "Action button", sub: "Settings app, Action Button, Controls, Lahza") { EmptyView() }
                RowLabel(icon: "camera.shutter.button", title: "Camera Control", sub: "Press to open Lahza; slide to change camera") { EmptyView() }
                RowLabel(icon: "mic.fill", title: "Siri", sub: "\"Take a photo with Lahza\", \"Open Luxury in Lahza\"") { EmptyView() }
            }
            .accessibilityIdentifier("shortcuts.sheet")
        }
    }
}

struct LicencesScreen: View {
    private var text: String {
        Bundle.main.url(forResource: "FONT_LICENSES_OFL", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }
    var body: some View {
        SubPage(title: "Licences") {
            ThemedSection("Fonts", footer: "Special Elite, Mountains of Christmas and Luckiest Guy are under the Apache License 2.0. All other fonts are under the SIL Open Font License 1.1. Sounds, textures and art are original to Lahza.") {
                Text(verbatim: text).font(.system(size: 11, design: .monospaced)).foregroundStyle(W.inkSoft).padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
