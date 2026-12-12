import Photos
import StoreKit
import SwiftUI
import UIKit

// Build 40 (owner 05:12: Settings was missing things and should look nicer). Grouped cards with an icon tile on
// every row, a header with the current camera, and the settings that were missing: launch camera, saving to
// Photos, prints (frame, date stamp), storage, shortcuts, about / feedback and Reset. Nothing that is in the PRO
// drawer (look, timer, grid / histogram / zebra / peaking, RAW, flash, lens) is repeated here. All English.

// MARK: - building blocks

/// One settings group: a small caps title over a dark rounded card whose rows are split by hairlines.
struct SCard<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let title {
                Text(verbatim: title.uppercased())
                    .sFont(12, .semibold)
                    .tracking(1.0)
                    .foregroundStyle(Warm.inkSoft)
                    .padding(.leading, 6)
            }
            VStack(spacing: 0) {
                // a hairline between the rows, inset past the icon tile
                Group(subviews: content) { rows in
                    let last = rows.last?.id
                    ForEach(rows) { row in
                        row
                        if row.id != last {
                            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 0.75).padding(.leading, 58)
                        }
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Warm.card))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.06), lineWidth: 0.75))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            if let footer {
                Text(verbatim: footer)
                    .sFont(12.5)
                    .foregroundStyle(Warm.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)
            }
        }
    }
}

/// A small filled icon tile (every row has one).
struct STile: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 30
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(LinearGradient(colors: [tint.mixedWith(.white, 0.12), tint.mixedWith(.black, 0.12)], startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6)
            Image(systemName: symbol).font(.system(size: size * 0.5, weight: .semibold)).foregroundStyle(Color.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Muted tile colours (grown-up, readable with white glyphs); the camera's accent is used for the first group.
enum STint {
    static var accent: Color { Clay.pal.accentRGB.muted.tone(-0.08).color }
    static let blue = Color(red: 0.25, green: 0.47, blue: 0.78)
    static let teal = Color(red: 0.18, green: 0.56, blue: 0.55)
    static let green = Color(red: 0.30, green: 0.58, blue: 0.36)
    static let orange = Color(red: 0.86, green: 0.50, blue: 0.20)
    static let red = Color(red: 0.80, green: 0.30, blue: 0.28)
    static let purple = Color(red: 0.50, green: 0.40, blue: 0.75)
    static let pink = Color(red: 0.80, green: 0.36, blue: 0.52)
    static let yellow = Color(red: 0.80, green: 0.62, blue: 0.16)
    static let grey = Color(red: 0.42, green: 0.43, blue: 0.46)
}

/// Icon, title (and an optional line under it), then whatever trails.
struct SRow<Trailing: View>: View {
    let icon: String
    let tint: Color
    let title: String
    var sub: String? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 14) {
            STile(symbol: icon, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).sFont(16, .medium).foregroundStyle(Warm.ink)
                if let sub {
                    Text(verbatim: sub).sFont(12.5).foregroundStyle(Warm.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }
}

/// A row that opens something (chevron).
struct SNavRow: View {
    let icon: String
    let tint: Color
    let title: String
    var sub: String? = nil
    var value: String? = nil
    let id: String
    let action: () -> Void

    var body: some View {
        Button {
            MainLag.shared.mark("settings")
            Feedback.shared.play(.pop, intensity: 0.7)
            action()
        } label: {
            SRow(icon: icon, tint: tint, title: title, sub: sub) {
                if let value { Text(verbatim: value).sFont(14.5).foregroundStyle(Warm.inkSoft).lineLimit(1) }
                Image(systemName: "chevron.right").sFont(13, .semibold).foregroundStyle(Warm.inkSoft.opacity(0.8))
            }
        }
        .buttonStyle(SRowPress())
        .accessibilityIdentifier(id)
    }
}

/// A row with a switch.
struct SToggleRow: View {
    let icon: String
    let tint: Color
    let title: String
    var sub: String? = nil
    @Binding var isOn: Bool
    let id: String
    var onChange: ((Bool) -> Void)? = nil

    var body: some View {
        SRow(icon: icon, tint: tint, title: title, sub: sub) {
            Toggle(isOn: Binding(get: { isOn }, set: { v in
                MainLag.shared.mark("settings")
                Feedback.shared.play(v ? .pop : .button, intensity: 0.7)
                isOn = v
                onChange?(v)
            })) { Text(verbatim: title) }
                .labelsHidden()
                .tint(STint.accent)
                .accessibilityIdentifier(id)
        }
    }
}

/// Row highlight while pressed (no scaling, like a list row).
struct SRowPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.white.opacity(configuration.isPressed ? 0.06 : 0))
    }
}

// MARK: - header

/// The current camera: its rendered body, number + name, and Change camera (opens the chooser).
struct SettingsCameraHeader: View {
    @EnvironmentObject var theme: ThemeStore
    @EnvironmentObject var model: AppModel

    var body: some View {
        let t = theme.theme
        HStack(spacing: 16) {
            ZStack {
                Circle().fill(RadialGradient(colors: [Clay.pal.accent.opacity(0.35), Clay.pal.accent.opacity(0)], center: .center, startRadius: 0, endRadius: 58))
                    .frame(width: 112, height: 112)
                MiniCamera(theme: t, w: 46)
            }
            .frame(width: 92, height: 118)
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: "YOUR CAMERA").sFont(11.5, .semibold).tracking(1.1).foregroundStyle(Warm.accentText)
                Text(verbatim: t.isPreset ? t.name : L("theme.custom"))
                    .sFont(25, .semibold).foregroundStyle(Warm.ink)
                    .lineLimit(1).minimumScaleFactor(0.6)
                if t.isPreset {
                    Text(verbatim: "N°\(t.number) · \(t.isOccasion ? "Occasion" : (t.mood != nil ? "Mood" : "Classic"))")
                        .sFont(13, .medium, mono: true).foregroundStyle(Warm.inkSoft)
                }
                Button {
                    MainLag.shared.mark("settings")
                    Feedback.shared.play(.pop)
                    model.openChooser()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.left.arrow.right").sFont(12, .bold)
                        Text(verbatim: "Change camera").sFont(14, .semibold).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .foregroundStyle(Clay.onAccent)
                    .padding(.horizontal, 14).frame(height: 34)
                    .background(Capsule().fill(Clay.accent))
                }
                .buttonStyle(PressStyle(depth: 2))
                .padding(.top, 4)
                .accessibilityIdentifier("hub.changeCamera")
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(colors: [Clay.pal.accent.opacity(0.16), Warm.card], startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.07), lineWidth: 0.75))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hub.header")
    }
}

// MARK: - launch

struct SLaunchCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        SCard(title: "Launch") {
            SRow(icon: "power", tint: STint.accent, title: "Start with", sub: "The camera Lahza opens on") {
                Menu {
                    Picker("Start with", selection: Binding(get: { settings.launchCamera }, set: { v in
                        MainLag.shared.mark("settings")
                        Feedback.shared.play(.toggle, intensity: 0.6)
                        settings.launchCamera = v
                    })) {
                        Text(verbatim: "Last camera used").tag("")
                        ForEach(CameraTheme.presets) { t in
                            Text(verbatim: "N°\(t.number)  \(t.name)").tag(t.id)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(verbatim: startName).lineLimit(1).minimumScaleFactor(0.6)
                        Image(systemName: "chevron.up.chevron.down").sFont(11, .semibold)
                    }
                    .sFont(14.5).foregroundStyle(Warm.accentText)
                    // health audit: 44 pt tap target (the label alone was ~20 pt tall), same look
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("settings.launchCamera")
            }
            Button {
                MainLag.shared.mark("settings")
                Feedback.shared.play(.pop)
                model.replayIntro()
            } label: {
                SRow(icon: "play.fill", tint: STint.pink, title: L("settings.replay"), sub: "Watch your camera build itself again") {
                    Image(systemName: "sparkles").sFont(14, .semibold).foregroundStyle(Warm.accentText)
                }
            }
            .buttonStyle(SRowPress())
            .accessibilityIdentifier("settings.replay")
        }
    }

    private var startName: String {
        guard !settings.launchCamera.isEmpty, let t = CameraTheme.presets.first(where: { $0.id == settings.launchCamera }) else { return "Last used" }
        return t.name
    }
}

// MARK: - saving + prints

struct SSavingCard: View {
    @EnvironmentObject var settings: AppSettings
    @State private var albumDenied = false

    var body: some View {
        SCard(title: "Saving", footer: albumDenied ? "Lahza needs access to your photos to make the album. You can allow it in the Settings app." : nil) {
            SToggleRow(icon: "photo.on.rectangle", tint: STint.blue, title: "Save to Photos",
                       sub: settings.autoSave ? "Every shot is also saved to your library" : "Shots stay in the Lahza album only",
                       isOn: $settings.autoSave, id: "toggle.autoSave")
            if settings.autoSave {
                SToggleRow(icon: "rectangle.stack.badge.plus", tint: STint.teal, title: "Add to a \"Lahza\" album",
                           sub: "Keeps your prints together in Photos", isOn: $settings.photosAlbum, id: "toggle.photosAlbum") { on in
                    guard on else { albumDenied = false; return }
                    LahzaAlbum.requestAccess { ok in
                        if !ok { settings.photosAlbum = false; albumDenied = true } else { albumDenied = false }
                    }
                }
                if settings.printFrame {
                    SToggleRow(icon: "doc.on.doc", tint: STint.grey, title: "Keep the original too",
                               sub: "Also saves the photo without its frame", isOn: $settings.saveOriginal, id: "toggle.saveOriginal")
                }
            }
        }
    }
}

struct SPrintsCard: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        SCard(title: "Prints", footer: "Applies to what you save and share. RAW shots are saved as they are.") {
            SRow(icon: "rectangle.portrait.bottomhalf.inset.filled", tint: STint.orange, title: "Print style") {
                Picker("Print style", selection: Binding(get: { settings.printFrame }, set: { v in
                    Feedback.shared.play(.toggle, intensity: 0.6)
                    settings.printFrame = v
                })) {
                    Text(verbatim: "Frame").tag(true)
                    Text(verbatim: "Photo").tag(false)
                }
                .pickerStyle(.segmented)
                .frame(width: 140)
                .accessibilityIdentifier("toggle.frame")
            }
            if settings.printFrame {
                SToggleRow(icon: "paintpalette", tint: STint.pink, title: L("cap.frame.theme"), isOn: $settings.themedFrames, id: "toggle.themedFrames")
            }
            SToggleRow(icon: "calendar", tint: STint.yellow, title: "Date stamp", sub: "The orange date film cameras printed",
                       isOn: $settings.dateStamp, id: "toggle.dateStamp")
            if settings.dateStamp {
                SRow(icon: "textformat.123", tint: STint.grey, title: "Date format") {
                    Menu {
                        Picker("Date format", selection: Binding(get: { settings.dateStampStyle }, set: { v in
                            Feedback.shared.play(.toggle, intensity: 0.6)
                            settings.dateStampStyle = v
                        })) {
                            ForEach(Array(DateStamp.styles.enumerated()), id: \.offset) { i, s in
                                Text(verbatim: s.title).tag(i)
                            }
                        }
                    } label: {
                        Text(verbatim: DateStamp.text(Date(), style: settings.dateStampStyle))
                            .sFont(14, .bold, mono: true)
                            .foregroundStyle(Color(DateStamp.ink))
                            .shadow(color: Color.orange.opacity(0.6), radius: 3)
                            .padding(.horizontal, 10).frame(height: 30)
                            .background(Capsule().fill(Color.black.opacity(0.5)))
                    }
                    .accessibilityIdentifier("picker.dateStyle")
                }
            }
        }
    }
}

// MARK: - storage

struct SStorageCard: View {
    @EnvironmentObject var roll: RollStore
    @State private var albumBytes: Int64?
    @State private var cacheNote: String?
    @State private var confirmClear = false

    var body: some View {
        SCard(title: "Storage", footer: cacheNote) {
            SRow(icon: "square.stack.3d.up", tint: STint.green, title: "Prints in Lahza") {
                Text(verbatim: "\(roll.items.count)").sFont(15, .medium, mono: true).foregroundStyle(Warm.inkSoft)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("storage.count")
            SRow(icon: "internaldrive", tint: STint.blue, title: "Album size") {
                Text(verbatim: albumBytes.map(Self.bytes) ?? "…").sFont(15, .medium, mono: true).foregroundStyle(Warm.inkSoft)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("storage.size")
            Button { confirmClear = true } label: {
                SRow(icon: "trash", tint: STint.grey, title: "Clear cache", sub: "Temporary files and images kept for speed. Your prints stay.") { EmptyView() }
            }
            .buttonStyle(SRowPress())
            .accessibilityIdentifier("storage.clear")
        }
        .task(id: roll.items.count) {
            let dir = roll.dir
            albumBytes = await Task.detached(priority: .utility) { Self.size(of: dir) }.value
        }
        .confirmationDialog("Clear cache?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear cache") { clear() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(verbatim: "Your prints and settings are kept.")
        }
    }

    private func clear() {
        Feedback.shared.play(.whirr)
        let tmp = FileManager.default.temporaryDirectory
        let freed = Self.size(of: tmp)
        if let items = try? FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil) {
            for u in items { try? FileManager.default.removeItem(at: u) }
        }
        URLCache.shared.removeAllCachedResponses()
        Art.purge()
        cacheNote = "Cleared \(Self.bytes(freed))."
    }

    nonisolated static func size(of dir: URL) -> Int64 {
        var total: Int64 = 0
        if let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileSizeKey]) {
            for case let u as URL in e {
                let v = try? u.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey])
                total += Int64(v?.totalFileAllocatedSize ?? v?.fileSize ?? 0)
            }
        }
        return total
    }

    nonisolated static func bytes(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }
}

// MARK: - shortcuts

/// Lock Screen, Control Center and the side buttons, as three small pictures; tap for the steps.
struct SShortcutsCard: View {
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(verbatim: "SHORTCUTS").sFont(12, .semibold).tracking(1.0).foregroundStyle(Warm.inkSoft).padding(.leading, 6)
            Button {
                Feedback.shared.play(.pop)
                open = true
            } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        ShortcutArt(kind: 0).frame(maxWidth: .infinity)
                        ShortcutArt(kind: 1).frame(maxWidth: .infinity)
                        ShortcutArt(kind: 2).frame(maxWidth: .infinity)
                    }
                    .frame(height: 104)
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: "Open Lahza in one press").sFont(16, .medium).foregroundStyle(Warm.ink)
                            Text(verbatim: "Lock Screen, Control Center, Action button").sFont(12.5).foregroundStyle(Warm.inkSoft)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").sFont(13, .semibold).foregroundStyle(Warm.inkSoft.opacity(0.8))
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Warm.card))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.06), lineWidth: 0.75))
            }
            .buttonStyle(PressStyle(depth: 1.5))
            .accessibilityIdentifier("hub.shortcuts")
        }
        .sheet(isPresented: $open) {
            ShortcutsSheet()
                .presentationDetents([.large])
                .presentationBackground(Warm.surface)
        }
    }
}

/// A tiny phone drawing: 0 Lock Screen control, 1 Control Center tile, 2 Action button.
struct ShortcutArt: View {
    let kind: Int

    var body: some View {
        let acc = Clay.accent
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black)
            RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 1.2)
            Capsule().fill(Color.white.opacity(0.18)).frame(width: 16, height: 4).offset(y: -40)
            switch kind {
            case 0:
                VStack(spacing: 2) {
                    Text(verbatim: "9:41").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.white.opacity(0.9))
                    Spacer()
                    HStack {
                        Circle().fill(Color.white.opacity(0.18)).frame(width: 15, height: 15)
                            .overlay(Image(systemName: "flashlight.off.fill").font(.system(size: 7)).foregroundStyle(Color.white.opacity(0.7)))
                        Spacer()
                        Circle().fill(acc).frame(width: 15, height: 15)
                            .overlay(Image(systemName: "camera.aperture").font(.system(size: 8, weight: .bold)).foregroundStyle(Clay.onAccent))
                            .shadow(color: acc.opacity(0.9), radius: 4)
                    }
                    .padding(.horizontal, 7).padding(.bottom, 8)
                }
                .padding(.top, 14)
            case 1:
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(12), spacing: 4), count: 3), spacing: 4) {
                    ForEach(0..<9, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .fill(i == 4 ? acc : Color.white.opacity(0.16))
                            .frame(width: 12, height: 12)
                            .overlay { if i == 4 { Image(systemName: "camera.aperture").font(.system(size: 7, weight: .bold)).foregroundStyle(Clay.onAccent) } }
                            .shadow(color: i == 4 ? acc.opacity(0.9) : .clear, radius: 3)
                    }
                }
            default:
                Image(systemName: "camera.aperture").font(.system(size: 20, weight: .medium)).foregroundStyle(Color.white.opacity(0.85))
            }
        }
        .frame(width: 54, height: 96)
        // the side button for the Action button picture
        .overlay(alignment: .leading) {
            if kind == 2 {
                Capsule().fill(acc).frame(width: 4, height: 16).offset(x: -3, y: -22).shadow(color: acc, radius: 4)
            }
        }
        .accessibilityHidden(true)
    }
}

struct ShortcutsSheet: View {
    @Environment(\.dismiss) private var dismiss

    private let steps: [(Int, String, [String])] = [
        (0, "Lock Screen", ["Touch and hold the Lock Screen, then tap Customize.", "Tap Lock Screen, then tap a control at the bottom to replace it.", "Search for Lahza and choose it. Press it any time to open the camera."]),
        (1, "Control Center", ["Swipe down from the top-right corner.", "Touch and hold an empty space, then tap Add a Control.", "Search for Lahza and add it."]),
        (2, "Action button and Camera Control", ["Open the Settings app, then Action Button.", "Swipe to Controls and choose Lahza.", "On phones with Camera Control: Settings > Camera > Camera Control, then choose Lahza."]),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(verbatim: "Shortcuts").sFont(26, .semibold).foregroundStyle(Warm.ink)
                    Spacer()
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .buttonStyle(ClayButtonStyle(size: 38, tone: .coral, feel: .pop))
                        .accessibilityIdentifier("shortcuts.close")
                        .accessibilityLabel(L("a11y.close"))
                }
                Text(verbatim: "Open Lahza without unlocking or finding the app.")
                    .sFont(15).foregroundStyle(Warm.inkSoft)
                ForEach(steps, id: \.0) { s in
                    HStack(alignment: .top, spacing: 14) {
                        ShortcutArt(kind: s.0)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(verbatim: s.1).sFont(17, .semibold).foregroundStyle(Warm.ink)
                            ForEach(Array(s.2.enumerated()), id: \.offset) { i, line in
                                HStack(alignment: .top, spacing: 8) {
                                    Text(verbatim: "\(i + 1)").sFont(11, .bold).foregroundStyle(Clay.onAccent)
                                        .frame(width: 18, height: 18).background(Circle().fill(Clay.accent))
                                    Text(verbatim: line).sFont(14).foregroundStyle(Warm.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Warm.card))
                }
            }
            .padding(20)
        }
        .environment(\.colorScheme, .dark)
        .accessibilityIdentifier("shortcuts.sheet")
    }
}

// MARK: - fun (hooks)

/// "Film fun": the photo-fun switches. Shake to develop is wired to AppSettings; features that ship later (Film pack
/// mode, Sound print...) either add a row here bound to their AppSettings value, or add themselves to `items` (a Bool
/// in UserDefaults under the item's id). Nothing is listed for a feature that does not work yet.
enum FunFeatures {
    struct Item: Identifiable {
        let id: String          // UserDefaults key of the Bool setting, also the switch's accessibility id
        let icon: String
        let title: String
        let sub: String
    }
    static var items: [Item] = []
}

struct SFunCard: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        SCard(title: "Film fun") {
            SToggleRow(icon: "iphone.radiowaves.left.and.right", tint: STint.orange, title: "Shake to develop",
                       sub: "Shake while a fresh print develops to bring it up faster", isOn: $settings.shakeDevelop, id: "toggle.shake")
            SToggleRow(icon: "waveform", tint: STint.pink, title: "Sound prints",
                       sub: "Record about 3 seconds of sound with each print. Tap the print in your album to hear it",
                       isOn: $settings.soundPrints, id: "toggle.soundPrints") { v in
                // the microphone is asked for only here, when Sound prints is turned on
                if v { SoundPrints.requestMic { ok in if !ok { settings.soundPrints = false } } }
            }
            SToggleRow(icon: "square.stack.3d.up.fill", tint: STint.purple, title: "Film packs",
                       sub: "Shoot in packs of 10 prints with a counter on the camera. Press the shutter on an empty pack to load a new one",
                       isOn: $settings.filmPack, id: "toggle.filmPack")
            ForEach(FunFeatures.items) { it in FunToggle(item: it) }
        }
    }
}

private struct FunToggle: View {
    let item: FunFeatures.Item
    @AppStorage private var on: Bool
    init(item: FunFeatures.Item) {
        self.item = item
        _on = AppStorage(wrappedValue: false, item.id)
    }
    var body: some View {
        SToggleRow(icon: item.icon, tint: STint.orange, title: item.title, sub: item.sub, isOn: $on, id: "fun.\(item.id)")
    }
}

// MARK: - about

struct SAboutCard: View {
    @Environment(\.requestReview) private var requestReview
    @Environment(\.openURL) private var openURL
    @State private var whatsNew = false
    @State private var thanks = false

    static let appURL = URL(string: "https://irqus.com/lahza/")!
    static let reviewURL = URL(string: "https://apps.apple.com/app/id6844960938?action=write-review")!

    var body: some View {
        SCard(title: "About") {
            SNavRow(icon: "sparkles", tint: STint.purple, title: "What's New", sub: "In this version", id: "about.whatsNew") { whatsNew = true }
            SNavRow(icon: "star.fill", tint: STint.yellow, title: "Rate Lahza", id: "about.rate") { requestReview() }
            SNavRow(icon: "square.and.pencil", tint: STint.orange, title: "Write a review", id: "about.review") { openURL(Self.reviewURL) }
            ShareLink(item: Self.appURL, subject: Text(verbatim: "Lahza"), message: Text(verbatim: "Lahza: an instant film camera for your phone.")) {
                SRow(icon: "square.and.arrow.up", tint: STint.blue, title: "Share Lahza") {
                    Image(systemName: "chevron.right").sFont(13, .semibold).foregroundStyle(Warm.inkSoft.opacity(0.8))
                }
            }
            .buttonStyle(SRowPress())
            .simultaneousGesture(TapGesture().onEnded { Feedback.shared.play(.pop) })
            .accessibilityIdentifier("about.share")
            SNavRow(icon: "hand.raised.fill", tint: STint.teal, title: L("settings.privacyLink"), sub: L("settings.privacy.note"), id: "about.privacy") {
                openURL(URL(string: "https://irqus.com/lahza/privacy")!)
            }
            SNavRow(icon: "questionmark.circle.fill", tint: STint.green, title: L("settings.support"), id: "about.support") {
                openURL(URL(string: "https://irqus.com/lahza/support")!)
            }
            SNavRow(icon: "heart.text.square.fill", tint: STint.pink, title: "Acknowledgements", id: "about.thanks") { thanks = true }
        }
        .sheet(isPresented: $whatsNew) { InfoSheet(title: "What's New", items: Self.news).presentationBackground(Warm.surface) }
        .sheet(isPresented: $thanks) { InfoSheet(title: "Acknowledgements", items: Self.credits).presentationBackground(Warm.surface) }
    }

    static let news: [(String, String, String)] = [
        ("slider.horizontal.3", "A new Settings", "Your camera at the top, tidy groups, and new options: start-up camera, saving, date stamp, storage and shortcuts."),
        ("bolt.fill", "Straight to the camera", "After the first launch Lahza opens on your camera, ready to shoot. Replay the film any time from Settings."),
        ("theatermasks.fill", "Photo fun", "Write on your prints, shake to develop, photo booth strips and double exposures."),
        ("calendar", "Date stamp", "Add the orange film date to your prints, in three formats."),
        ("rectangle.stack.badge.plus", "A Lahza album in Photos", "Keep every print together in Photos, and keep the unframed original if you like."),
        ("textformat.size", "Readable labels", "The lahza nameplate and each camera's model label are bigger and sharper."),
        ("film", "3D intro films", "Your camera builds itself piece by piece, from the circuit board to the first print."),
        ("camera.fill", "29 real cameras", "Classics, moods and occasions, each with its own rendered body, frame and look."),
        ("wand.and.stars", "Photo editor", "Templates, frames, filters, adjustments and stickers, with Auto, Undo and Revert."),
        ("bolt.fill", "Smoother camera chooser", "Cameras switch one at a time, with no blank frames."),
        ("app.badge", "New app icon", "A rendered lens close-up."),
    ]

    static let credits: [(String, String, String)] = [
        ("swift", "Built with Apple frameworks", "SwiftUI, AVFoundation, Core Image, Metal, Vision, Photos and WidgetKit."),
        ("cube.transparent", "Blender", "Camera bodies and intro films were rendered with Blender (GNU GPL). The renders and models are Lahza's own."),
        ("sparkles", "Intel Open Image Denoise", "Used to clean up the renders (Apache License 2.0)."),
        ("textformat", "DejaVu Sans", "Type on the rendered camera labels (free Bitstream Vera licence)."),
        ("paintpalette", "Original designs", "Every camera, sound, look, frame, sticker and sample photo in Lahza was made for Lahza."),
    ]
}

struct InfoSheet: View {
    let title: String
    let items: [(String, String, String)]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(verbatim: title).sFont(26, .semibold).foregroundStyle(Warm.ink)
                    Spacer()
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .buttonStyle(ClayButtonStyle(size: 38, tone: .coral, feel: .pop))
                        .accessibilityIdentifier("info.close")
                        .accessibilityLabel(L("a11y.close"))
                }
                ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                    HStack(alignment: .top, spacing: 14) {
                        STile(symbol: it.0, tint: Clay.pal.accentRGB.muted.tone(-0.1).color, size: 36)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: it.1).sFont(16, .semibold).foregroundStyle(Warm.ink)
                            Text(verbatim: it.2).sFont(14).foregroundStyle(Warm.inkSoft).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                Text(verbatim: "lahza " + SVersion.string).font(.footnote).foregroundStyle(Warm.inkSoft).padding(.top, 6)
            }
            .padding(20)
        }
        .environment(\.colorScheme, .dark)
        .accessibilityIdentifier("info.sheet")
    }
}

enum SVersion {
    static var string: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
            + " (" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") + ")"
    }
}

// MARK: - reset + footer

struct SResetCard: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var model: AppModel
    @State private var confirm = false
    @State private var done = false

    var body: some View {
        VStack(spacing: 14) {
            Button {
                Feedback.shared.play(.button)
                confirm = true
            } label: {
                Text(verbatim: done ? "Settings reset" : "Reset all settings")
                    .sFont(16, .medium)
                    .foregroundStyle(Color(red: 1.0, green: 0.45, blue: 0.42))
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Warm.card))
            }
            .buttonStyle(SRowPress())
            .accessibilityIdentifier("settings.reset")
            .confirmationDialog("Reset all settings?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Reset", role: .destructive) {
                    settings.resetAll()
                    model.applySettings()
                    Feedback.shared.play(.chime)
                    done = true
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(verbatim: "Every setting goes back to how it came. Your camera, prints and stats are kept.")
            }
            VStack(spacing: 4) {
                Image("LahzaMark").resizable().scaledToFit().frame(width: 26, height: 26).opacity(0.7)
                Text(verbatim: "lahza " + SVersion.string).sFont(12.5, .medium).foregroundStyle(Warm.inkSoft)
                Text(verbatim: "No accounts. No analytics. Everything stays on your phone.").sFont(11.5).foregroundStyle(Warm.inkSoft.opacity(0.8))
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("settings.version")
        }
    }
}


// MARK: - Dynamic Type (health audit)

/// Settings text follows the reader's text size (Dynamic Type), from the same sizes as before at the default
/// setting, up to 1.6x; the type audit flagged every fixed-size label on these pages.
private struct SFontModifier: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let base: CGFloat
    let weight: Font.Weight
    let mono: Bool

    init(_ base: CGFloat, _ weight: Font.Weight, mono: Bool) {
        _size = ScaledMetric(wrappedValue: base, relativeTo: .body)
        self.base = base
        self.weight = weight
        self.mono = mono
    }

    func body(content: Content) -> some View {
        let f = Font.system(size: min(size, base * 1.6), weight: weight)
        return content.font(mono ? f.monospacedDigit() : f)
    }
}

extension View {
    func sFont(_ size: CGFloat, _ weight: Font.Weight = .regular, mono: Bool = false) -> some View {
        modifier(SFontModifier(size, weight, mono: mono))
    }
}