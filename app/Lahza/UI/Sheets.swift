import SwiftUI
import UIKit

// MARK: settings (cream sheet)

struct SheetHeader: View {
    let title: String
    let closeID: String
    let close: () -> Void

    var body: some View {
        HStack {
            Text(verbatim: title).font(Clay.font(24, .heavy))
            Spacer()
            Button(action: close) { Image(systemName: "xmark") }
                .buttonStyle(ClayButtonStyle(size: 40, tone: .coral, feel: .pop))
                .accessibilityIdentifier(closeID)
                .accessibilityLabel(L("a11y.close"))
                // the raised button and its shadow stay whole inside the sheet (owner, build 10: clipped top-right)
                .padding(6)
        }
        .padding(.top, 8)
    }
}

/// A soft white card on the cream sheet.
struct CreamPanel<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Warm.card))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Warm.deep.opacity(0.6), lineWidth: 1))
            .shadow(color: Clay.shadow.opacity(0.12), radius: 6, y: 3)
    }
}

struct PanelTitle: View {
    let key: String
    var body: some View {
        Text(verbatim: isArabicUI ? L(key) : L(key).uppercased())
            .font(Clay.font(11, .heavy))
            .latinTracking(1.1)
            .foregroundStyle(Warm.accentText)
    }
}

struct SettingToggle: View {
    let key: String
    @Binding var isOn: Bool
    let id: String

    var body: some View {
        Toggle(isOn: Binding(get: { isOn }, set: { v in
            Feedback.shared.play(v ? .pop : .button, intensity: 0.7)
            isOn = v
        })) {
            Text(verbatim: L(key)).font(Clay.font(15, .semibold))
        }
        .tint(Clay.sky)
        .accessibilityIdentifier(id)
    }
}

struct IntroPanel: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        CreamPanel {
            PanelTitle(key: "settings.intro")
            Button {
                Feedback.shared.play(.pop)
                model.replayIntro()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                    Text(verbatim: L("settings.replay")).font(Clay.font(15, .heavy))
                    Spacer()
                    Image(systemName: "play.fill")
                }
                .foregroundStyle(Warm.ink(on: ThemeStore.shared.theme.rgb(.body)))
                .padding(.horizontal, 16)
                .frame(height: 46)
                .background(ClayFill.coral(Capsule()))
            }
            .buttonStyle(SquishStyle())
            .accessibilityIdentifier("settings.replay")
            SettingToggle(key: "settings.introEvery", isOn: $settings.introEveryLaunch, id: "settings.introEvery")
        }
    }
}

struct CapturePanel: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        CreamPanel {
            PanelTitle(key: "settings.capture")
            Picker(L("settings.format"), selection: Binding(get: { settings.heif }, set: { v in
                Feedback.shared.play(.toggle, intensity: 0.6)
                settings.heif = v
            })) {
                Text(verbatim: "HEIF").tag(true)
                Text(verbatim: "JPEG").tag(false)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("picker.format")
            Text(verbatim: L("settings.drawer.note")).font(.footnote).foregroundStyle(Warm.inkSoft)
        }
    }
}

struct FeelPanel: View {
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        CreamPanel {
            PanelTitle(key: "settings.feel")
            SettingToggle(key: "settings.sounds", isOn: $settings.sounds, id: "toggle.sounds")
            SettingToggle(key: "settings.haptics", isOn: $settings.haptics, id: "toggle.haptics")
            Text(verbatim: L("settings.feel.note")).font(.footnote).foregroundStyle(Warm.inkSoft)
        }
    }
}

struct LockPanel: View {
    var body: some View {
        CreamPanel {
            PanelTitle(key: "settings.lock")
            Text(verbatim: L("settings.lock.note")).font(.system(size: 14)).foregroundStyle(Warm.inkSoft)
        }
    }
}

struct AboutPanel: View {
    var body: some View {
        CreamPanel {
            PanelTitle(key: "settings.privacy")
            Text(verbatim: L("settings.privacy.note")).font(.system(size: 14)).foregroundStyle(Warm.inkSoft)
            HStack(spacing: 16) {
                Link(L("settings.privacyLink"), destination: URL(string: "https://irqus.com/lahza/privacy")!)
                Link(L("settings.support"), destination: URL(string: "https://irqus.com/lahza/support")!)
            }
            .font(Clay.font(14, .heavy))
            .tint(Clay.skyDeep)
            Text(verbatim: "lahza  " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                 + " (" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") + ")")
                .font(.footnote).foregroundStyle(Warm.inkSoft)
        }
    }
}
