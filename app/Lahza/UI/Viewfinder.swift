import AVFoundation
import SwiftUI
import UIKit

struct ViewfinderView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let aspect: CGFloat = engine.mode == .video ? 9.0 / 16.0 : 3.0 / 4.0
        GeometryReader { geo in
            ViewfinderLayers()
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
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(ViewfinderBezel(theme: settings.theme))
        .frame(maxWidth: .infinity)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: engine.mode)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("vf.preview")
    }
}

struct ViewfinderBezel: View {
    let theme: MetalTheme
    var body: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(LinearGradient(colors: [Color.black.opacity(0.75), Color.white.opacity(theme == .black ? 0.2 : 0.65)],
                                         startPoint: .top, endPoint: .bottom), lineWidth: 2.5)
            .allowsHitTesting(false)
    }
}

struct ViewfinderLayers: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        ZStack {
            Color.black
            PreviewSurface(renderer: engine.renderer)
            if settings.grid { GridOverlay() }
            VStack {
                ReadoutBar()
                Spacer()
                HStack(alignment: .bottom) {
                    if settings.histogram { HistogramView(bins: engine.histogram) }
                    Spacer()
                    LookBadge()
                }
            }
            .padding(10)
            if engine.isRecording { RecordBadge(seconds: engine.recordSeconds) }
            if let p = model.focusPoint { FocusReticle().position(p) }
            if model.blink { Color.black.opacity(0.85).transition(.opacity) }
            if engine.authorized == false { PermissionOverlay() }
        }
    }
}

struct ReadoutBar: View {
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let r = engine.readout
        HStack(spacing: 6) {
            chip(CameraEngine.label(.shutter, r.shutter), "readout.shutter")
            chip("ISO " + CameraEngine.label(.iso, Double(r.iso)), "readout.iso")
            chip(CameraEngine.label(.wb, Double(r.kelvin)), "readout.wb")
            chip("EV " + CameraEngine.label(.ev, Double(r.bias)), "readout.ev")
            Spacer(minLength: 0)
            if engine.rawEnabled && engine.mode == .photo { chip("RAW", "readout.raw", lit: true) }
            if engine.manual { chip(L("mode.manual.short"), "readout.mode", lit: true) }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func chip(_ s: String, _ id: String, lit: Bool = false) -> some View {
        Text(verbatim: s)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundStyle(lit ? Color(red: 0.95, green: 0.78, blue: 0.42) : Color.white.opacity(0.92))
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background(Capsule().fill(Color.black.opacity(0.45)))
            .accessibilityIdentifier(id)
    }
}

struct LookBadge: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        Text(verbatim: model.look.name)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.white.opacity(0.92))
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(Capsule().fill(Color.black.opacity(0.45)))
    }
}

struct HistogramView: View {
    let bins: [Float]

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
            ctx.fill(path, with: .color(Color.white.opacity(0.75)))
        }
        .frame(width: 96, height: 40)
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.45)))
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
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .strokeBorder(Color(red: 0.95, green: 0.78, blue: 0.42), lineWidth: 1.5)
            .frame(width: shown ? 64 : 92, height: shown ? 64 : 92)
            .opacity(shown ? 1 : 0.2)
            .onAppear { withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) { shown = true } }
            .allowsHitTesting(false)
    }
}

struct RecordBadge: View {
    let seconds: Int
    var body: some View {
        VStack {
            HStack(spacing: 6) {
                Circle().fill(Color.red).frame(width: 8, height: 8)
                Text(verbatim: String(format: "%02d:%02d", seconds / 60, seconds % 60))
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(Capsule().fill(Color.black.opacity(0.55)))
            .padding(.top, 40)
            Spacer()
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityIdentifier("vf.recording")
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
            .tint(Color(red: 0.85, green: 0.68, blue: 0.38))
        }
        .foregroundStyle(.white)
        .padding(24)
    }
}
