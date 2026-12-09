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
                CapturePanel()
                AidsPanel()
                FeelPanel()
                LockPanel()
                AboutPanel()
            }
            .padding(18)
        }
    }
}

struct SheetHeader: View {
    let title: String
    let closeID: String
    let close: () -> Void

    var body: some View {
        HStack {
            Text(verbatim: title).font(.system(size: 22, weight: .bold, design: .rounded))
            Spacer()
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 14, weight: .bold))
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Color.white.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(closeID)
            .accessibilityLabel(L("a11y.close"))
        }
    }
}

struct PanelTitle: View {
    let key: String
    var body: some View {
        Text(verbatim: isArabicUI ? L(key) : L(key).uppercased())
            .font(.system(size: 11, weight: .heavy, design: .rounded))
            .latinTracking(1.2)
            .opacity(0.7)
    }
}

struct ThemePanel: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        EngravedPanel(theme: .black) {
            PanelTitle(key: "settings.material")
            HStack(spacing: 12) {
                ForEach(MetalTheme.allCases) { t in ThemeSwatch(theme: t, selected: settings.theme == t) { model.setTheme(t) } }
            }
            Text(verbatim: L("settings.material.note")).font(.footnote).opacity(0.7)
        }
    }
}

struct ThemeSwatch: View {
    let theme: MetalTheme
    let selected: Bool
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            VStack(spacing: 6) {
                MachinedCap(theme: theme)
                    .frame(width: 58, height: 58)
                    .overlay(Circle().strokeBorder(selected ? Color(red: 0.95, green: 0.78, blue: 0.42) : .clear, lineWidth: 2.5).padding(-5))
                Text(verbatim: theme.name).font(.system(size: 12, weight: .semibold, design: .rounded))
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("theme.\(theme.rawValue)")
    }
}

struct SettingToggle: View {
    let key: String
    @Binding var isOn: Bool
    let id: String

    var body: some View {
        Toggle(isOn: Binding(get: { isOn }, set: { v in
            Feedback.shared.play(.slide, intensity: 0.6)
            isOn = v
        })) {
            Text(verbatim: L(key)).font(.system(size: 15, weight: .medium, design: .rounded))
        }
        .tint(Color(red: 0.85, green: 0.68, blue: 0.38))
        .accessibilityIdentifier(id)
    }
}

struct CapturePanel: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        EngravedPanel(theme: .black) {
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

struct AidsPanel: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        EngravedPanel(theme: .black) {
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

    var body: some View {
        EngravedPanel(theme: .black) {
            PanelTitle(key: "settings.feel")
            SettingToggle(key: "settings.sounds", isOn: $settings.sounds, id: "toggle.sounds")
            SettingToggle(key: "settings.haptics", isOn: $settings.haptics, id: "toggle.haptics")
            Text(verbatim: L("settings.feel.note")).font(.footnote).opacity(0.7)
        }
    }
}

struct LockPanel: View {
    var body: some View {
        EngravedPanel(theme: .black) {
            PanelTitle(key: "settings.lock")
            Text(verbatim: L("settings.lock.note")).font(.system(size: 14, design: .rounded)).opacity(0.85)
        }
    }
}

struct AboutPanel: View {
    var body: some View {
        EngravedPanel(theme: .black) {
            PanelTitle(key: "settings.privacy")
            Text(verbatim: L("settings.privacy.note")).font(.system(size: 14, design: .rounded)).opacity(0.85)
            HStack(spacing: 16) {
                Link(L("settings.privacyLink"), destination: URL(string: "https://irqus.com/lahza/privacy")!)
                Link(L("settings.support"), destination: URL(string: "https://irqus.com/lahza/support")!)
            }
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .tint(Color(red: 0.95, green: 0.78, blue: 0.42))
            Text(verbatim: "Lahza · لحظة  " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                 + " (" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") + ")")
                .font(.footnote).opacity(0.55)
        }
    }
}

// MARK: look picker

struct LookPickerSheet: View {
    @EnvironmentObject var model: AppModel
    @State private var thumbs: [String: UIImage] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SheetHeader(title: L("looks.title"), closeID: "looks.close") { model.showLooks = false }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(model.looks.enumerated()), id: \.element.id) { i, look in
                            LookCard(look: look, image: thumbs[look.id], selected: i == model.lookIndex) {
                                model.selectLook(i, animated: true)
                            }
                            .id(look.id)
                        }
                    }
                    .padding(.horizontal, 2)
                }
                .onAppear { proxy.scrollTo(model.look.id, anchor: .center) }
            }
        }
        .padding(18)
        .onAppear(perform: render)
    }

    private func render() {
        let src = model.engine.lastThumb
        let looks = model.looks
        let ctx = model.engine.processor.stillContext
        DispatchQueue.global(qos: .userInitiated).async {
            var base: CIImage?
            if let cg = src { base = CIImage(cgImage: cg) } else if let f = DemoSource()?.frame() {
                let s = 320 / max(1, f.extent.width)
                base = f.transformed(by: CGAffineTransform(scaleX: s, y: s))
            }
            guard let small = base else { return }
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            var out: [String: UIImage] = [:]
            for l in looks {
                let img = LookLibrary.shared.apply(small, lookID: l.id)
                if let cg = ctx.createCGImage(img, from: small.extent, format: .RGBA8, colorSpace: cs) {
                    out[l.id] = UIImage(cgImage: cg)
                }
            }
            DispatchQueue.main.async { thumbs = out }
        }
    }
}

struct LookCard: View {
    let look: Look
    let image: UIImage?
    let selected: Bool
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    Color.black
                    if let img = image { Image(uiImage: img).resizable().scaledToFill() }
                }
                .frame(width: 108, height: 136)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Color(red: 0.95, green: 0.78, blue: 0.42) : Color.white.opacity(0.15), lineWidth: selected ? 2.5 : 1))
                Text(verbatim: look.code + "  " + look.name).font(.system(size: 12, weight: .bold, design: .rounded)).lineLimit(1)
                Text(verbatim: look.note).font(.system(size: 10.5, design: .rounded)).opacity(0.65).lineLimit(2)
                    .frame(width: 108, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("looks.card.\(look.id)")
    }
}
