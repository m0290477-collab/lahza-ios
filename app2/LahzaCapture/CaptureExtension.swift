import AVKit
import LockedCameraCapture
import SwiftUI

/// Lock Screen / Control Center camera: viewfinder with the chosen look, shutter, look and lens buttons.
@main
struct LahzaCaptureExtension: LockedCameraCaptureExtension {
    var body: some LockedCameraCaptureExtensionScene {
        LockedCameraCaptureUIScene { session in
            LockedCaptureView(session: session)
        }
    }
}

struct LockedCaptureView: View {
    let session: LockedCameraCaptureSession
    @StateObject private var engine = CameraEngine()
    @State private var lookIndex = 0
    @State private var count = 0
    @State private var pressed = false
    @State private var theme: LahzaCaptureContext?

    private func hex(_ s: String?, _ fb: Color) -> Color {
        guard var h = s else { return fb }
        if h.hasPrefix("#") { h.removeFirst() }
        guard let v = UInt32(h, radix: 16) else { return fb }
        return Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [hex(theme?.body, .black).opacity(0.55), Color.black], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 14) {
                LockedTopBar(lookName: LookLibrary.shared.look(at: lookIndex).name, count: count, openApp: openApp)
                if let t = theme, let n = t.worldName {
                    Text(verbatim: "N\u{00BA}\(t.worldNumber ?? 0)  " + n.uppercased())
                        .font(.system(size: 12, weight: .bold)).tracking(2)
                        .foregroundStyle(hex(t.cream, .white))
                        .padding(.horizontal, 12).frame(height: 24)
                        .background(Capsule().fill(hex(t.accent, .gray).opacity(0.85)))
                }
                PreviewSurface(renderer: engine.renderer)
                    .aspectRatio(3.0 / 4.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(hex(theme?.accent, .white).opacity(theme == nil ? 0.25 : 0.8), lineWidth: 2))
                    .onCameraCaptureEvent { e in
                        if e.phase == .ended { engine.capturePhoto() }
                    }
                Spacer(minLength: 0)
                LockedControls(lookIndex: $lookIndex, pressed: $pressed,
                               shoot: { engine.capturePhoto() },
                               flip: flip,
                               look: setLook)
            }
            .padding(16)
        }
        .foregroundStyle(.white)
        .onAppear(perform: setup)
    }

    private func setup() {
        Feedback.shared.prepare()
        engine.onShutterFired = { Feedback.shared.play(.shutterFire) }
        engine.onCaptured = { m in
            count += 1
            PhotoSaver.save(m) { _ in
                if let r = m.rawURL { try? FileManager.default.removeItem(at: r) }
            }
        }
        Task { @MainActor in
            if let ctx = try? await LahzaCaptureIntent.appContext {
                theme = ctx
                setLook(LookLibrary.shared.index(of: ctx.lookID))
            }
            engine.start()
        }
    }

    /// After unlocking: continue in the full app, on its camera.
    private func openApp() {
        Feedback.shared.play(.toggle)
        Task { try? await session.openApplication(for: NSUserActivity(activityType: NSUserActivityTypeLockedCameraCapture)) }
    }

    private func setLook(_ i: Int) {
        let n = LookLibrary.shared.looks.count
        lookIndex = ((i % n) + n) % n
        engine.lookID = LookLibrary.shared.look(at: lookIndex).id
    }

    private func flip() {
        Feedback.shared.play(.lensClunk)
        guard !engine.lenses.isEmpty else { return }
        let front = engine.lenses.firstIndex(where: { $0.position == .front })
        let back = engine.lenses.firstIndex(where: { $0.id == "w" }) ?? 0
        if engine.currentLens?.position == .front { engine.selectLens(back) } else if let f = front { engine.selectLens(f) }
    }
}

struct LockedTopBar: View {
    let lookName: String
    let count: Int
    let openApp: () -> Void

    var body: some View {
        HStack {
            Button(action: openApp) {
                HStack(spacing: 6) {
                    Text(verbatim: "lahza").font(.system(size: 17, weight: .semibold))
                    Image(systemName: "arrow.up.forward.app").font(.system(size: 13, weight: .semibold)).opacity(0.7)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "Open Lahza"))
            Spacer()
            Text(verbatim: lookName).font(.system(size: 13, weight: .semibold, design: .rounded)).opacity(0.8)
            if count > 0 {
                Text(verbatim: "\(count)").font(.system(size: 12, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 7).frame(height: 20)
                    .background(Capsule().fill(Color(red: 0.85, green: 0.68, blue: 0.38).opacity(0.85)))
            }
        }
    }
}

struct LockedControls: View {
    @Binding var lookIndex: Int
    @Binding var pressed: Bool
    let shoot: () -> Void
    let flip: () -> Void
    let look: (Int) -> Void

    var body: some View {
        HStack {
            Button {
                Feedback.shared.play(.filterClick)
                look(lookIndex + 1)
            } label: {
                Image(systemName: "camera.filters").font(.system(size: 20, weight: .semibold))
                    .frame(width: 54, height: 54).background(Circle().fill(Color.white.opacity(0.12)))
            }
            Spacer()
            Circle()
                .fill(LinearGradient(colors: [Color(white: 0.96), Color(white: 0.62), Color(white: 0.88), Color(white: 0.45)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.6), lineWidth: 2).padding(6))
                .frame(width: 84, height: 84)
                .scaleEffect(pressed ? 0.93 : 1)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !pressed { pressed = true; Feedback.shared.play(.shutterDown) }
                    }
                    .onEnded { _ in
                        pressed = false
                        shoot()
                    })
            Spacer()
            Button(action: flip) {
                Image(systemName: "arrow.triangle.2.circlepath.camera").font(.system(size: 20, weight: .semibold))
                    .frame(width: 54, height: 54).background(Circle().fill(Color.white.opacity(0.12)))
            }
        }
        .buttonStyle(.plain)
        .environment(\.layoutDirection, .leftToRight)
    }
}
