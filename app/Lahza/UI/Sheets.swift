import CoreImage
import SwiftUI
import UIKit

// MARK: settings

struct SettingsSheet: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SheetHeader(title: L("settings.title"), closeID: "settings.close") { model.showSettings = false }
                ThemePanel()
                AdvancePanel()
                CapturePanel()
                AidsSettingsPanel()
                FeelPanel()
                LockPanel()
                AboutPanel()
            }
            .padding(18)
        }
        .foregroundStyle(Color(white: 0.94))
    }
}

struct SheetHeader: View {
    let title: String
    let closeID: String
    let close: () -> Void

    var body: some View {
        HStack {
            Text(verbatim: title).font(.system(size: 22, weight: .bold))
                .shadow(color: .black.opacity(0.8), radius: 0, y: -0.8)
            Spacer()
            ChromeIconButton(system: "xmark", id: closeID, a11y: L("a11y.close"), size: 34, action: close)
        }
    }
}

struct PanelTitle: View {
    let key: String
    var body: some View {
        Text(verbatim: isArabicUI ? L(key) : L(key).uppercased())
            .font(.system(size: 11, weight: .heavy))
            .latinTracking(1.2)
            .foregroundStyle(RetroColor.amber.opacity(0.85))
    }
}

struct ThemePanel: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        EngravedPanel {
            PanelTitle(key: "settings.material")
            HStack(spacing: 12) {
                ForEach(LeatherTheme.allCases) { t in
                    ThemeSwatch(theme: t, selected: settings.theme == t) { model.setTheme(t) }
                }
            }
            Text(verbatim: L("settings.material.note")).font(.footnote).opacity(0.7)
        }
    }
}

/// A leather sample in a chrome ring; the whole body behind the sheet changes live when tapped.
struct ThemeSwatch: View {
    let theme: LeatherTheme
    let selected: Bool
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            VStack(spacing: 7) {
                ZStack {
                    Circle().fill(theme.base)
                    if let tile = Art.image(theme.texture) {
                        Image(uiImage: tile).resizable(resizingMode: .tile).clipShape(Circle())
                    }
                    Circle().fill(RadialGradient(colors: [Color.white.opacity(0.18), .clear, Color.black.opacity(0.4)],
                                                 center: UnitPoint(x: 0.3, y: 0.25), startRadius: 2, endRadius: 40))
                    Circle().strokeBorder(LinearGradient(stops: ChromeGradient.stops, startPoint: .top, endPoint: .bottom), lineWidth: 3.5)
                }
                .frame(width: 60, height: 60)
                .overlay(Circle().strokeBorder(selected ? RetroColor.amber : .clear, lineWidth: 2.5).padding(-6))
                .shadow(color: .black.opacity(0.5), radius: 3, y: 2)
                Text(verbatim: theme.name).font(.system(size: 12, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("theme.\(theme.rawValue)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SettingToggle: View {
    let key: String
    @Binding var isOn: Bool
    let id: String

    var body: some View {
        Toggle(isOn: Binding(get: { isOn }, set: { v in
            Feedback.shared.play(.toggle, intensity: 0.6)
            isOn = v
        })) {
            Text(verbatim: L(key)).font(.system(size: 15, weight: .medium))
        }
        .tint(RetroColor.amberDeep)
        .accessibilityIdentifier(id)
    }
}

struct AdvancePanel: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        EngravedPanel {
            PanelTitle(key: "settings.advance")
            SettingToggle(key: "settings.advance.manual", isOn: $settings.manualAdvance, id: "toggle.advance")
            Text(verbatim: L("settings.advance.note")).font(.footnote).opacity(0.7)
        }
    }
}

struct CapturePanel: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        EngravedPanel {
            PanelTitle(key: "settings.capture")
            Picker(L("settings.format"), selection: $settings.heif) {
                Text(verbatim: "HEIF").tag(true)
                Text(verbatim: "JPEG").tag(false)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("picker.format")
            if engine.rawSupported {
                SettingToggle(key: "settings.raw", isOn: $settings.raw, id: "toggle.raw")
            }
            Text(verbatim: L("settings.raw.note")).font(.footnote).opacity(0.7)
        }
    }
}

struct AidsSettingsPanel: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        EngravedPanel {
            PanelTitle(key: "settings.viewfinder")
            SettingToggle(key: "settings.histogram", isOn: $settings.histogram, id: "toggle.histogram")
            SettingToggle(key: "settings.zebra", isOn: $settings.zebra, id: "toggle.zebra")
            SettingToggle(key: "settings.peaking", isOn: $settings.peaking, id: "toggle.peaking")
            SettingToggle(key: "settings.grid", isOn: $settings.grid, id: "toggle.grid")
        }
    }
}

struct FeelPanel: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var model: AppModel

    var body: some View {
        EngravedPanel {
            PanelTitle(key: "settings.feel")
            SettingToggle(key: "settings.sounds", isOn: $settings.sounds, id: "toggle.sounds")
            SettingToggle(key: "settings.haptics", isOn: $settings.haptics, id: "toggle.haptics")
            Text(verbatim: L("settings.feel.note")).font(.footnote).opacity(0.7)
            Button {
                Feedback.shared.play(.button)
                model.showSettings = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { model.showOnboarding = true }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "film").font(.system(size: 15, weight: .semibold))
                    Text(verbatim: L("settings.replay")).font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Image(systemName: "play.fill").font(.system(size: 12)).opacity(0.7)
                }
                .padding(.horizontal, 12).frame(height: 40)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.replay")
        }
    }
}

struct LockPanel: View {
    var body: some View {
        EngravedPanel {
            PanelTitle(key: "settings.lock")
            Text(verbatim: L("settings.lock.note")).font(.system(size: 14)).opacity(0.85)
        }
    }
}

struct AboutPanel: View {
    var body: some View {
        EngravedPanel {
            PanelTitle(key: "settings.privacy")
            Text(verbatim: L("settings.privacy.note")).font(.system(size: 14)).opacity(0.85)
            HStack(spacing: 16) {
                Link(L("settings.privacyLink"), destination: URL(string: "https://irqus.com/lahza/privacy")!)
                Link(L("settings.support"), destination: URL(string: "https://irqus.com/lahza/support")!)
            }
            .font(.system(size: 14, weight: .semibold))
            .tint(RetroColor.amber)
            Text(verbatim: "Lahza · لحظة  " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                 + " (" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") + ")")
                .font(.footnote).opacity(0.55)
        }
    }
}

// MARK: look picker (35 mm slide mounts)

struct LookPickerSheet: View {
    @EnvironmentObject var model: AppModel
    @State private var thumbs: [String: UIImage] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetHeader(title: L("looks.title"), closeID: "looks.close") { model.showLooks = false }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(Array(model.looks.enumerated()), id: \.element.id) { i, look in
                            SlideMount(look: look, image: thumbs[look.id] ?? Art.image("look_\(look.id).jpg"),
                                       selected: i == model.lookIndex) {
                                model.selectLook(i, animated: true)
                            }
                            .id(look.id)
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 6)
                }
                .onAppear { proxy.scrollTo(model.look.id, anchor: .center) }
            }
        }
        .padding(18)
        .foregroundStyle(Color(white: 0.94))
        .onAppear(perform: renderLive)
    }

    /// With a real camera, re-render the looks from the live frame. The bundled swatches stay as the
    /// fallback, and a render that comes out black (no frame yet) is thrown away.
    private func renderLive() {
        guard !model.engine.isDemo, let src = model.engine.lastThumb else { return }
        let looks = model.looks
        DispatchQueue.global(qos: .userInitiated).async {
            let ctx = CIContext(options: [.useSoftwareRenderer: false, .cacheIntermediates: false])
            let base = CIImage(cgImage: src)
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            var out: [String: UIImage] = [:]
            for l in looks {
                let img = LookLibrary.shared.apply(base, lookID: l.id).cropped(to: base.extent)
                guard let cg = ctx.createCGImage(img, from: base.extent, format: .RGBA8, colorSpace: cs) else { continue }
                let ui = UIGraphicsImageRenderer(size: CGSize(width: cg.width, height: cg.height)).image { _ in
                    UIImage(cgImage: cg).draw(at: .zero)
                }
                if Self.brightness(ui) > 0.02 { out[l.id] = ui }
            }
            DispatchQueue.main.async { thumbs = out }
        }
    }

    static func brightness(_ img: UIImage) -> CGFloat {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        let tiny = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4), format: fmt).image { _ in
            img.draw(in: CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        guard let cg = tiny.cgImage, let data = cg.dataProvider?.data, let p = CFDataGetBytePtr(data) else { return 0 }
        var sum = 0
        let n = CFDataGetLength(data)
        for i in 0..<n where i % 4 != 3 { sum += Int(p[i]) }
        return CGFloat(sum) / CGFloat(max(1, n * 3 / 4)) / 255
    }
}

/// A look as a 35 mm slide in a cream card mount, printed with its number and name.
struct SlideMount: View {
    let look: Look
    let image: UIImage?
    let selected: Bool
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            VStack(spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(LinearGradient(colors: [RetroColor.cream, Color(red: 0.84, green: 0.80, blue: 0.70)],
                                             startPoint: .top, endPoint: .bottom))
                    VStack(spacing: 6) {
                        ZStack {
                            Color.black
                            if let img = image { Image(uiImage: img).resizable().scaledToFill() }
                        }
                        .frame(width: 96, height: 124)
                        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.black.opacity(0.5), lineWidth: 1))
                        Text(verbatim: look.code + "  " + look.name)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(Color(red: 0.18, green: 0.14, blue: 0.10))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(width: 104)
                    }
                    .padding(.top, 10)
                    .padding(.bottom, 8)
                }
                .frame(width: 120, height: 168)
                .shadow(color: .black.opacity(0.55), radius: 5, y: 3)
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(selected ? RetroColor.amber : .clear, lineWidth: 3).padding(-4))
                .scaleEffect(selected ? 1.0 : 0.96)
                Text(verbatim: look.note).font(.system(size: 10.5)).opacity(0.75).lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(width: 120)
            }
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: selected)
        .accessibilityIdentifier("looks.card.\(look.id)")
    }
}
