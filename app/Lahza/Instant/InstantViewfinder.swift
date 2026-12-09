import AVFoundation
import SwiftUI
import UIKit

/// The live viewfinder inside a chunky sky-blue window on the faceplate.
struct ViewfinderWindow: View {
    let lay: BodyLayout
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let u = lay.u
        let video = engine.mode == .video
        let inner = lay.interiorFor(video: video)
        let ring = lay.ring
        let ow = inner.width + 2 * ring, oh = inner.height + 2 * ring
        ZStack {
            ClayFill.sky(RoundedRectangle(cornerRadius: ow * 0.16, style: .continuous))
                .frame(width: ow, height: oh)
            RoundedRectangle(cornerRadius: ow * 0.16 - ring * 0.55, style: .continuous)
                .fill(Clay.skyDeep.opacity(0.7))
                .frame(width: inner.width + ring * 0.7, height: inner.height + ring * 0.7)
                .blur(radius: 1.5)
            RoundedRectangle(cornerRadius: inner.width * 0.11, style: .continuous)
                .fill(Clay.glass)
                .frame(width: inner.width + 4 * u, height: inner.height + 4 * u)
            ViewfinderView(u: u)
                .frame(width: inner.width, height: inner.height)
                .clipShape(RoundedRectangle(cornerRadius: inner.width * 0.10, style: .continuous))
            GlassShine(radius: inner.width * 0.10)
                .frame(width: inner.width, height: inner.height)
            ViewfinderHUD(u: u)
                .frame(width: inner.width, height: inner.height)
        }
        .frame(width: ow, height: oh)
        .position(x: lay.window.midX, y: lay.window.midY)
        .animation(.spring(response: 0.42, dampingFraction: 0.8), value: video)
    }
}

/// Glass dome: a soft highlight on the upper left and an inner edge shade.
struct GlassShine: View {
    let radius: CGFloat
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(stops: [
                    .init(color: Color.white.opacity(0.22), location: 0),
                    .init(color: Color.white.opacity(0.0), location: 0.28),
                    .init(color: Color.white.opacity(0.0), location: 0.8),
                    .init(color: Color.white.opacity(0.06), location: 1),
                ], startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color.black.opacity(0.35), lineWidth: 3)
                .blur(radius: 2)
        }
        .allowsHitTesting(false)
    }
}

struct ViewfinderView: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                PreviewSurface(renderer: engine.renderer)
                if settings.grid { GridOverlay() }
                if let p = model.focusPoint { FocusReticle().position(p) }
                FlashBurst(trigger: model.flashBurst)
                if engine.authorized == false { PermissionOverlay() }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { v in
                let p = CGPoint(x: v.location.x / max(1, geo.size.width), y: v.location.y / max(1, geo.size.height))
                model.focusPoint = v.location
                model.feel.play(.focusTick)
                engine.focus(at: p)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    if model.focusPoint == v.location { model.focusPoint = nil }
                }
            })
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("vf.preview")
    }
}

/// White flash over the picture each time the shutter fires.
struct FlashBurst: View {
    let trigger: Int
    @State private var on = false
    var body: some View {
        Color.white.opacity(on ? 0.92 : 0)
            .allowsHitTesting(false)
            .onChange(of: trigger) { _, _ in
                on = true
                withAnimation(.easeOut(duration: 0.35)) { on = false }
            }
    }
}

/// On-glass information: lens chips (top), recording time, manual readout, histogram, countdown.
struct ViewfinderHUD: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        ZStack {
            VStack(spacing: 6 * u) {
                if engine.isRecording {
                    RecordTime(seconds: engine.recordSeconds, u: u)
                } else if !model.drawerOpen && model.backLenses.count > 1 && !model.isFront {
                    LensChips(u: u, prefix: "vfchip")
                }
                Spacer()
                HStack(alignment: .bottom) {
                    if settings.histogram { HistogramView(bins: engine.histogram, u: u) }
                    Spacer()
                    if engine.manual { ManualReadout(u: u) }
                }
            }
            .padding(10 * u)
            if let c = model.countdown {
                Text(verbatim: "\(c)")
                    .font(Clay.font(96 * u, .heavy))
                    .foregroundStyle(Color.white)
                    .shadow(color: Clay.coralDeep.opacity(0.8), radius: 0, y: 4)
                    .transition(.scale.combined(with: .opacity))
                    .id(c)
                    .accessibilityIdentifier("vf.countdown")
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: model.countdown)
    }
}

/// 0.5 · 1 · 2 lens chips: only the back lenses this phone has.
struct LensChips: View {
    let u: CGFloat
    let prefix: String
    var light = false
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        HStack(spacing: 5 * u) {
            ForEach(model.backLenses) { slot in
                let idx = slot.index, lens = slot.lens
                let on = idx == engine.lensIndex && !engine.macroOn
                Button { model.selectLens(idx) } label: {
                    Text(verbatim: lens.label)
                        .font(Clay.font(light ? 14 * u : 11.5 * u, .heavy))
                        .monospacedDigit()
                        .foregroundStyle(chipText(on))
                        .frame(width: light ? 38 * u : 27 * u, height: light ? 38 * u : 27 * u)
                        .background(Circle().fill(chipFill(on)))
                        .overlay(Circle().strokeBorder(light ? Clay.creamDeep : Color.white.opacity(0.25), lineWidth: light ? 1.5 : 1))
                        .shadow(color: light ? Clay.shadow.opacity(0.25) : .clear, radius: 2, y: 2)
                }
                .buttonStyle(SquishStyle())
                .accessibilityIdentifier("\(prefix).\(lens.id)")
                .accessibilityLabel(L("a11y.turret") + " " + lens.label)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(light ? 0 : 4 * u)
        .background(Capsule().fill(light ? Color.clear : Color.black.opacity(0.42)))
    }

    private func chipFill(_ on: Bool) -> Color {
        light ? (on ? Clay.sky : Clay.creamLight) : (on ? Clay.creamLight : Color.black.opacity(0.35))
    }

    private func chipText(_ on: Bool) -> Color {
        light ? (on ? Color.white : Clay.ink) : (on ? Clay.ink : Color.white)
    }
}

/// Manual mode: what the camera is set to, on the glass.
struct ManualReadout: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        HStack(spacing: 6 * u) {
            Text(verbatim: "M").foregroundStyle(Clay.coralLight)
            Text(verbatim: model.knobLabel(.shutter))
            Text(verbatim: "ISO " + model.knobLabel(.iso))
            Text(verbatim: model.knobLabel(.wb))
        }
        .font(Clay.font(10.5 * u, .heavy))
        .monospacedDigit()
        .foregroundStyle(Color.white)
        .lineLimit(1)
        .padding(.horizontal, 8 * u)
        .frame(height: 20 * u)
        .background(Capsule().fill(Color.black.opacity(0.45)))
        .accessibilityIdentifier("vf.readout")
    }
}

struct RecordTime: View {
    let seconds: Int
    let u: CGFloat
    var body: some View {
        HStack(spacing: 5 * u) {
            Circle().fill(Clay.rec).frame(width: 8 * u, height: 8 * u)
            Text(verbatim: String(format: "%02d:%02d", seconds / 60, seconds % 60))
                .font(Clay.font(13 * u, .heavy)).monospacedDigit()
                .foregroundStyle(Color.white)
        }
        .padding(.horizontal, 10 * u)
        .frame(height: 24 * u)
        .background(Capsule().fill(Color.black.opacity(0.45)))
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("vf.recording")
        .accessibilityLabel(L("a11y.recLamp"))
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
            ctx.fill(path, with: .color(Clay.creamLight.opacity(0.85)))
        }
        .frame(width: 76 * u, height: 30 * u)
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.42)))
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
            .stroke(Color.white.opacity(0.22), lineWidth: 0.6)
        }
        .allowsHitTesting(false)
        .accessibilityIdentifier("vf.grid")
    }
}

struct FocusReticle: View {
    @State private var shown = false
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Clay.skyLight, lineWidth: 2)
            Circle().fill(Clay.skyLight).frame(width: 5, height: 5)
        }
        .frame(width: shown ? 58 : 86, height: shown ? 58 : 86)
        .opacity(shown ? 1 : 0.2)
        .onAppear { withAnimation(.spring(response: 0.25, dampingFraction: 0.55)) { shown = true } }
        .allowsHitTesting(false)
    }
}

struct PermissionOverlay: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "camera.fill").font(.system(size: 30, weight: .bold))
            Text(verbatim: L("perm.denied.t")).font(Clay.font(17))
            Text(verbatim: L("perm.denied.s")).font(.footnote).multilineTextAlignment(.center).opacity(0.85)
            Button(L("perm.open")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .buttonStyle(.borderedProminent)
            .tint(Clay.coral)
        }
        .foregroundStyle(.white)
        .padding(24)
    }
}
