import AVFoundation
import SwiftUI
import UIKit

/// Rectangular viewfinder window: chrome bezel, black gasket, live preview with a slight vignette and a
/// glass reflection, and the camera's data strip (SHUTTER · ASA · TEMP · EV).
struct ViewfinderWindow: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        GeometryReader { g in
            let inset = 10 * u
            let aspect: CGFloat = engine.mode == .video ? 9.0 / 16.0 : 3.0 / 4.0
            let pw = min(g.size.width - 2 * inset, (g.size.height - 2 * inset) * aspect)
            let ph = pw / aspect
            ZStack {
                ChromeBezel(radius: 16 * u)
                RoundedRectangle(cornerRadius: 11 * u, style: .continuous)
                    .fill(RetroColor.gasket)
                    .padding(6 * u)
                ViewfinderView(u: u)
                    .frame(width: pw, height: ph)
                if model.showAids {
                    VStack { Spacer(); AidsPanel(u: u).padding(.bottom, 16 * u) }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(width: pw + 2 * inset, height: ph + 2 * inset)
            .position(x: g.size.width / 2, y: g.size.height / 2)
            .animation(.spring(response: 0.4, dampingFraction: 0.82), value: engine.mode)
        }
    }
}

/// Polished chrome bezel (a thick rounded frame) whose highlights move with tilt.
struct ChromeBezel: View {
    let radius: CGFloat
    @ObservedObject private var light = TiltLight.shared

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(ChromeGradient.linear(light.tilt, vertical: false))
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(ChromeGradient.linear(light.tilt, vertical: true))
                .opacity(0.45)
                .blendMode(.multiply)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.9), Color.black.opacity(0.6)], startPoint: .top, endPoint: .bottom),
                              lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.6), radius: 5, x: 0, y: 4)
        .allowsHitTesting(false)
    }
}

struct ViewfinderView: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let aspect: CGFloat = engine.mode == .video ? 9.0 / 16.0 : 3.0 / 4.0
        ZStack {
            GeometryReader { geo in
                ViewfinderLayers(u: u)
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { v in
                        let p = CGPoint(x: v.location.x / max(1, geo.size.width), y: v.location.y / max(1, geo.size.height))
                        model.focusPoint = v.location
                        engine.focus(at: p)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                            if model.focusPoint == v.location { model.focusPoint = nil }
                        }
                    })
            }
            .aspectRatio(aspect, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 6 * u, style: .continuous))
            .overlay(GlassReflection(radius: 6 * u))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("vf.preview")
            VStack {
                DataStrip(u: u)
                Spacer()
            }
            .padding(.top, 4 * u)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: engine.mode)
    }
}

/// Vignette + a faint diagonal reflection on the viewfinder glass.
struct GlassReflection: View {
    let radius: CGFloat
    @ObservedObject private var light = TiltLight.shared

    var body: some View {
        let t = light.tilt
        ZStack {
            RadialGradient(colors: [.clear, Color.black.opacity(0.42)], center: .center, startRadius: 60, endRadius: 330)
            LinearGradient(stops: [
                .init(color: .clear, location: 0.0),
                .init(color: Color.white.opacity(0.09), location: 0.30 + t.width * 0.08),
                .init(color: .clear, location: 0.42 + t.width * 0.08),
                .init(color: Color.white.opacity(0.04), location: 0.48 + t.width * 0.08),
                .init(color: .clear, location: 0.56 + t.width * 0.08),
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color.black.opacity(0.85), lineWidth: 2)
        }
        .allowsHitTesting(false)
    }
}

struct ViewfinderLayers: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        ZStack {
            Color.black
            PreviewSurface(renderer: engine.renderer)
            if settings.grid { GridOverlay() }
            VStack {
                Spacer()
                HStack(alignment: .bottom) {
                    if settings.histogram { HistogramView(bins: engine.histogram, u: u) }
                    Spacer()
                    LookBadge(u: u)
                }
            }
            .padding(8 * u)
            if let p = model.focusPoint { FocusReticle().position(p) }
            if model.blink { Color.black.opacity(0.9).transition(.opacity) }
            if engine.authorized == false { PermissionOverlay() }
        }
    }
}

/// SHUTTER 1/125   ASA 100   TEMP 5200K   EV 0  (camera labels stay engraved English, like the body).
struct DataStrip: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let r = engine.readout
        HStack(spacing: 10 * u) {
            if engine.isRecording {
                RecordTime(seconds: engine.recordSeconds, u: u)
            }
            let compact = engine.mode == .video
            field(compact ? "" : "SHUTTER", CameraEngine.label(.shutter, r.shutter), id: "readout.shutter", param: nil)
            field("ASA", CameraEngine.label(.iso, Double(r.iso)), id: "chip.iso", param: .iso)
            if !compact {
                field("TEMP", CameraEngine.label(.wb, Double(r.kelvin)), id: "chip.wb", param: .wb)
            }
            field("EV", CameraEngine.label(.ev, Double(r.bias)), id: "chip.ev", param: .ev)
            if engine.rawEnabled && engine.mode == .photo {
                Text(verbatim: "RAW").font(Engrave.font(12 * u, .bold)).foregroundStyle(RetroColor.amber)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 10 * u)
        .frame(height: 24 * u)
        .background(Capsule().fill(Color.black.opacity(0.42)))
        .environment(\.layoutDirection, .leftToRight)
    }

    private func field(_ label: String, _ value: String, id: String, param: ManualParam?) -> some View {
        let active = param != nil && engine.manual && model.setParam == param
        return HStack(spacing: 3 * u) {
            if !label.isEmpty { Text(verbatim: label).font(Engrave.font(12 * u, .medium)).foregroundStyle(Color.white.opacity(0.72)) }
            Text(verbatim: value).font(Engrave.font(13.5 * u, .bold)).foregroundStyle(active ? RetroColor.amber : Color.white)
        }
        .contentShape(Rectangle())
        .onTapGesture { if let p = param { model.selectSetParam(p) } }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier(id)
        .accessibilityLabel(param.map { L("param.\($0.rawValue)") } ?? L("param.shutter"))
        .accessibilityValue(value)
        .accessibilityAddTraits(param == nil ? [] : .isButton)
    }
}

struct RecordTime: View {
    let seconds: Int
    let u: CGFloat
    var body: some View {
        HStack(spacing: 4 * u) {
            Circle().fill(RetroColor.recRed).frame(width: 7 * u, height: 7 * u)
            Text(verbatim: String(format: "%02d:%02d", seconds / 60, seconds % 60))
                .font(Engrave.font(13.5 * u, .bold)).monospacedDigit()
                .foregroundStyle(RetroColor.recRed)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("vf.recording")
        .accessibilityLabel(L("a11y.recLamp"))
    }
}

struct LookBadge: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    var body: some View {
        Text(verbatim: model.look.name)
            .font(.system(size: 11 * u, weight: .semibold))
            .foregroundStyle(Color.white.opacity(0.92))
            .padding(.horizontal, 8 * u)
            .frame(height: 21 * u)
            .background(Capsule().fill(Color.black.opacity(0.45)))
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
            ctx.fill(path, with: .color(RetroColor.amber.opacity(0.8)))
        }
        .frame(width: 84 * u, height: 34 * u)
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.black.opacity(0.5)))
        .environment(\.layoutDirection, .leftToRight)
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
            .stroke(Color.white.opacity(0.28), lineWidth: 0.6)
        }
        .allowsHitTesting(false)
    }
}

struct FocusReticle: View {
    @State private var shown = false
    var body: some View {
        ZStack {
            Circle().strokeBorder(RetroColor.amber, lineWidth: 1.2)
            Rectangle().fill(RetroColor.amber).frame(width: 1, height: 10)
            Rectangle().fill(RetroColor.amber).frame(width: 10, height: 1)
        }
        .frame(width: shown ? 58 : 88, height: shown ? 58 : 88)
        .opacity(shown ? 1 : 0.2)
        .onAppear { withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) { shown = true } }
        .allowsHitTesting(false)
    }
}

/// Viewfinder aids, opened by the depth-of-field button: histogram, zebra, focus peaking, grid.
struct AidsPanel: View {
    let u: CGFloat
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        HStack(spacing: 8 * u) {
            AidSwitch(title: "HIST", on: $settings.histogram, id: "aid.histogram", a11y: L("settings.histogram"), u: u)
            AidSwitch(title: "ZEBRA", on: $settings.zebra, id: "aid.zebra", a11y: L("settings.zebra"), u: u)
            AidSwitch(title: "PEAK", on: $settings.peaking, id: "aid.peaking", a11y: L("settings.peaking"), u: u)
            AidSwitch(title: "GRID", on: $settings.grid, id: "aid.grid", a11y: L("settings.grid"), u: u)
        }
        .padding(.horizontal, 10 * u)
        .padding(.vertical, 8 * u)
        .background(RoundedRectangle(cornerRadius: 12 * u, style: .continuous).fill(Color.black.opacity(0.78)))
        .overlay(RoundedRectangle(cornerRadius: 12 * u, style: .continuous)
            .strokeBorder(LinearGradient(stops: ChromeGradient.stops, startPoint: .top, endPoint: .bottom), lineWidth: 1.5 * u))
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("aids.panel")
    }
}

struct AidSwitch: View {
    let title: String
    @Binding var on: Bool
    let id: String
    let a11y: String
    let u: CGFloat

    var body: some View {
        Button {
            Feedback.shared.play(.button, intensity: 0.7)
            on.toggle()
        } label: {
            VStack(spacing: 4 * u) {
                Circle().fill(on ? RetroColor.amber : Color(white: 0.18))
                    .frame(width: 7 * u, height: 7 * u)
                    .shadow(color: on ? RetroColor.amber : .clear, radius: 4)
                Text(verbatim: title).font(Engrave.font(11 * u, .bold)).foregroundStyle(on ? Color.white : Color.white.opacity(0.6))
            }
            .frame(width: 52 * u, height: 38 * u)
            .background(RoundedRectangle(cornerRadius: 8 * u).fill(Color.white.opacity(on ? 0.1 : 0.04)))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
        .accessibilityLabel(a11y)
        .accessibilityValue(on ? L("a11y.on") : L("a11y.off"))
    }
}

struct PermissionOverlay: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "camera.aperture").font(.system(size: 34, weight: .light))
            Text(verbatim: L("perm.denied.t")).font(.headline)
            Text(verbatim: L("perm.denied.s")).font(.footnote).multilineTextAlignment(.center).opacity(0.8)
            Button(L("perm.open")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .buttonStyle(.borderedProminent)
            .tint(RetroColor.amberDeep)
        }
        .foregroundStyle(.white)
        .padding(24)
    }
}
