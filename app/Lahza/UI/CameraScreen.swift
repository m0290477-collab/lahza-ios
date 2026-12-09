import AVFoundation
import AVKit
import SwiftUI

struct CameraScreen: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        GeometryReader { geo in
            ZStack {
                PlateBackground(theme: settings.theme)
                CameraStack(width: geo.size.width - 24)
                    .padding(.horizontal, 12)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .onCameraCaptureEvent { event in
            if event.phase == .ended { model.fireShutter() }
        }
        .sheet(isPresented: $model.showSettings) {
            SettingsSheet()
                .environmentObject(model)
                .environmentObject(settings)
                .environmentObject(model.engine)
                .presentationDetents([.medium, .large])
                .presentationBackground(.ultraThinMaterial)
        }
        .sheet(isPresented: $model.showLooks) {
            LookPickerSheet()
                .environmentObject(model)
                .environmentObject(settings)
                .presentationDetents([.height(300)])
                .presentationBackground(.ultraThinMaterial)
        }
        .fullScreenCover(isPresented: $model.showRoll) {
            RollView()
                .environmentObject(model)
                .environmentObject(model.roll)
                .environmentObject(settings)
        }
    }
}

struct CameraStack: View {
    let width: CGFloat

    var body: some View {
        VStack(spacing: 8) {
            TopBar()
            ViewfinderView()
                .frame(maxHeight: .infinity)
            ParamStrip()
            ExposureRingView(width: width)
            DeckRow(width: width)
                .padding(.bottom, 4)
        }
        .padding(.top, 2)
    }
}

// MARK: top bar

struct TopBar: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        HStack(spacing: 10) {
            Button { model.showSettings = true } label: { Image(systemName: "slider.horizontal.3") }
                .buttonStyle(MachinedButtonStyle(theme: settings.theme, size: 42))
                .accessibilityIdentifier("btn.settings")
                .accessibilityLabel(L("a11y.settings"))
            FlashButton()
            if engine.macroSupported && engine.mode == .photo {
                Button { model.feel.play(.slide); engine.setMacro(!engine.macroOn) } label: { Image(systemName: "camera.macro") }
                    .buttonStyle(MachinedButtonStyle(theme: settings.theme, size: 42, lit: engine.macroOn))
                    .accessibilityIdentifier("btn.macro")
                    .accessibilityLabel(L("macro"))
            }
            Spacer(minLength: 4)
            if engine.rawSupported && engine.mode == .photo {
                RawChip()
            }
            ModeLeverView()
        }
        .frame(height: 50)
    }
}

struct FlashButton: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var engine: CameraEngine

    private var icon: String {
        switch engine.flash {
        case .on: return "bolt.fill"
        case .auto: return "bolt.badge.automatic.fill"
        default: return "bolt.slash"
        }
    }

    var body: some View {
        Button {
            model.feel.play(.slide, intensity: 0.7)
            engine.cycleFlash()
        } label: { Image(systemName: icon) }
            .buttonStyle(MachinedButtonStyle(theme: settings.theme, size: 42, lit: engine.flash != .off))
            .opacity(engine.flashAvailable ? 1 : 0.4)
            .accessibilityIdentifier("btn.flash")
            .accessibilityLabel(L("a11y.flash"))
    }
}

struct RawChip: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        Button {
            model.feel.play(.slide, intensity: 0.7)
            settings.raw.toggle()
        } label: {
            Text(verbatim: "RAW")
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(settings.raw ? settings.theme.accentColor : settings.theme.ink)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(Capsule().fill(Color.black.opacity(settings.raw ? 0.55 : 0.12)))
                .overlay(Capsule().strokeBorder(settings.theme.highlight, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("btn.raw")
    }
}

struct ModeLeverView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        HStack(spacing: 2) {
            Text(verbatim: "A").font(.system(size: 13, weight: .black, design: .rounded))
                .engraved(settings.theme, soft: engine.manual)
            SceneHost(part: model.leverPart)
                .frame(width: 70, height: 46)
            Text(verbatim: "M").font(.system(size: 13, weight: .black, design: .rounded))
                .engraved(settings.theme, soft: !engine.manual)
        }
        .environment(\.layoutDirection, .leftToRight)
        .contentShape(Rectangle())
        .onTapGesture { model.toggleManual() }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(L("a11y.lever"))
        .accessibilityValue(engine.manual ? L("mode.manual") : L("mode.auto"))
        .accessibilityIdentifier("lever.mode")
        .accessibilityAction { model.toggleManual() }
    }
}
