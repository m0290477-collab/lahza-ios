import AVFoundation
import AVKit
import SwiftUI
import UIKit

/// The camera screen: the whole instant camera as one chunky object on a soft cream-to-sky backdrop.
struct CameraScreen: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        GeometryReader { geo in
            InstantCamera(lay: BodyLayout(size: geo.size, insets: Insets.current))
        }
        .ignoresSafeArea()
        .onCameraCaptureEvent { event in
            if event.phase == .ended { model.fireShutter() }
        }
        .sheet(isPresented: $model.showSettings) {
            SettingsSheet()
                .environmentObject(model)
                .environmentObject(settings)
                .environmentObject(model.engine)
                .presentationDetents([.medium, .large])
                .presentationBackground(Clay.cream)
                .presentationCornerRadius(30)
        }
        .fullScreenCover(isPresented: $model.showRoll) {
            AlbumView()
                .statusBarHidden(true)
                .environmentObject(model)
                .environmentObject(model.roll)
                .environmentObject(settings)
        }
    }
}

/// One layout for the whole object. A single scale `u` (from width and height) so an SE and a Pro Max
/// get the same proportions; the viewfinder takes every point the body can spare.
struct BodyLayout {
    let size: CGSize
    let u: CGFloat
    let body: CGRect
    let pad: CGFloat
    let ring: CGFloat
    let interior: CGSize
    let window: CGRect
    let topStripY: CGFloat
    let controlsY: CGFloat
    let controlsH: CGFloat
    let handle: CGRect
    let slot: CGRect
    let flash: CGRect
    let corner: CGFloat

    init(size: CGSize, insets: UIEdgeInsets) {
        self.size = size
        let u = min(1.15, max(0.74, min(size.width / 402, size.height / 874)))
        self.u = u
        let side = 20 * u
        let topLimit = insets.top + 34 * u
        let bottomLimit = size.height - max(insets.bottom * 0.75, 8) - 10 * u
        let avail = bottomLimit - topLimit
        let bw = size.width - 2 * side
        pad = 16 * u
        ring = 15 * u
        let topStrip: CGFloat = 34 * u
        controlsH = 94 * u
        let handleH: CGFloat = 20 * u
        let slotH: CGFloat = 40 * u
        let gaps: CGFloat = 34 * u
        let upper: CGFloat = pad + topStrip
        let lower: CGFloat = controlsH + handleH + slotH
        let fixed: CGFloat = upper + lower + gaps
        let maxW = bw - 2 * pad - 2 * ring
        let maxH = avail - fixed - 2 * ring
        let iw = max(120, min(maxW, maxH * 0.75))
        interior = CGSize(width: iw, height: iw / 0.75)
        let bodyH = fixed + interior.height + 2 * ring
        let top = topLimit + max(0, (avail - bodyH) * 0.42)
        body = CGRect(x: side, y: top, width: bw, height: bodyH)
        corner = min(bw * 0.14, 58 * u)
        let ww = interior.width + 2 * ring, wh = interior.height + 2 * ring
        let wy = top + pad + topStrip + 8 * u
        window = CGRect(x: body.midX - ww / 2, y: wy, width: ww, height: wh)
        topStripY = top + pad + topStrip / 2
        controlsY = window.maxY + 8 * u + controlsH / 2
        let slotY = body.maxY - 12 * u - slotH
        slot = CGRect(x: body.minX + pad, y: slotY, width: bw - 2 * pad, height: slotH)
        handle = CGRect(x: body.midX - 34 * u, y: slotY - handleH - 2 * u, width: 68 * u, height: handleH)
        flash = CGRect(x: body.maxX - bw * 0.30 - 32 * u, y: top - 30 * u, width: 64 * u, height: 44 * u)
    }

    /// The viewfinder interior for a capture aspect (3:4 photo, 9:16 video keeps the same height).
    func interiorFor(video: Bool) -> CGSize {
        video ? CGSize(width: interior.height * 9 / 16, height: interior.height) : interior
    }

    /// The album button sits left of the shutter, the look dial right of it.
    var albumCenter: CGPoint { CGPoint(x: body.minX + pad + 30 * u, y: controlsY - 6 * u) }
    var dialCenter: CGPoint { CGPoint(x: body.maxX - pad - 36 * u, y: controlsY - 8 * u) }
    var shutterCenter: CGPoint { CGPoint(x: body.midX, y: controlsY) }
}

struct InstantCamera: View {
    let lay: BodyLayout
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let u = lay.u
        ZStack(alignment: .topLeading) {
            Clay.backdrop
            BackdropGlow(lay: lay)
            FlashBump(u: u)
                .frame(width: lay.flash.width, height: lay.flash.height)
                .position(x: lay.flash.midX, y: lay.flash.midY)
            CameraShell(lay: lay)
            ViewfinderWindow(lay: lay)
            TopStrip(lay: lay)
            AlbumButton(u: u)
                .position(lay.albumCenter)
            ShutterButton(u: u)
                .position(lay.shutterCenter)
            LookDial(u: u)
                .position(lay.dialCenter)
            PrintSlot(u: u)
                .frame(width: lay.slot.width, height: lay.slot.height)
                .position(x: lay.slot.midX, y: lay.slot.midY)
            Strap(lay: lay)
            ProDrawer(lay: lay)
            DrawerHandle(u: u)
                .frame(width: lay.handle.width, height: lay.handle.height)
                .position(x: lay.handle.midX, y: lay.handle.midY)
            PrintStage(lay: lay)
        }
        .frame(width: lay.size.width, height: lay.size.height)
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Soft light pool behind the camera and its contact shadow on the backdrop.
struct BackdropGlow: View {
    let lay: BodyLayout
    var body: some View {
        ZStack(alignment: .topLeading) {
            RadialGradient(colors: [Color.white.opacity(0.75), .clear], center: .center, startRadius: 0, endRadius: lay.body.width * 0.8)
                .frame(width: lay.body.width * 1.6, height: lay.body.height * 1.1)
                .position(x: lay.body.midX, y: lay.body.midY - lay.body.height * 0.1)
            Ellipse().fill(Clay.shadow.opacity(0.30))
                .frame(width: lay.body.width * 0.92, height: 26 * lay.u)
                .blur(radius: 14 * lay.u)
                .position(x: lay.body.midX + 6 * lay.u, y: lay.body.maxY + 4 * lay.u)
        }
        .allowsHitTesting(false)
    }
}

/// Body: cream side shell (the thickness), coral faceplate, soft shadow.
struct CameraShell: View {
    let lay: BodyLayout
    var body: some View {
        let b = lay.body, u = lay.u, r = lay.corner
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: r + 4 * u, style: .continuous)
                .fill(Clay.shadow.opacity(0.22))
                .frame(width: b.width, height: b.height)
                .blur(radius: 16 * u)
                .offset(x: b.minX + 8 * u, y: b.minY + 16 * u)
            ClayFill.cream(RoundedRectangle(cornerRadius: r + 4 * u, style: .continuous))
                .frame(width: b.width + 8 * u, height: b.height + 7 * u)
                .offset(x: b.minX - 4 * u, y: b.minY)
            ClayFill(shape: RoundedRectangle(cornerRadius: r, style: .continuous),
                     light: Clay.coralLight, base: Clay.coral, deep: Clay.coralDeep, highlight: 0.5)
                .frame(width: b.width, height: b.height - 2 * u)
                .offset(x: b.minX, y: b.minY)
            // recess shadow under the viewfinder window
            RoundedRectangle(cornerRadius: lay.window.width * 0.14, style: .continuous)
                .fill(Clay.coralDeep.opacity(0.75))
                .frame(width: lay.window.width - 6 * u, height: lay.window.height)
                .blur(radius: 6 * u)
                .offset(x: lay.window.minX + 3 * u, y: lay.window.minY + 9 * u)
        }
        .allowsHitTesting(false)
    }
}

/// Flash on top of the body: tap for off / auto / on. Lights up with pop lines when it will fire.
struct FlashBump: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let on = engine.flash != .off
        Button { model.tapFlash() } label: {
            ZStack {
                ClayFill.sky(RoundedRectangle(cornerRadius: 12 * u, style: .continuous))
                RoundedRectangle(cornerRadius: 6 * u, style: .continuous)
                    .fill(on ? Color(red: 1, green: 0.97, blue: 0.86) : Clay.skyDeep.opacity(0.55))
                    .overlay(RoundedRectangle(cornerRadius: 6 * u).strokeBorder(Color.white.opacity(0.6), lineWidth: 1))
                    .frame(width: 34 * u, height: 14 * u)
                    .shadow(color: on ? Color(red: 1, green: 0.9, blue: 0.5) : .clear, radius: 6)
                    .offset(y: -6 * u)
                HStack(spacing: 2 * u) {
                    Image(systemName: on ? "bolt.fill" : "bolt.slash.fill")
                    if engine.flash == .auto { Text(verbatim: "A") }
                }
                .font(Clay.font(11 * u, .heavy))
                .foregroundStyle(Color.white)
                .offset(y: 10 * u)
            }
        }
        .buttonStyle(SquishStyle())
        .overlay(alignment: .top) {
            if on { PopLines(count: 3, spread: 80).frame(width: 90 * u, height: 70 * u).offset(y: -14 * u) }
        }
        .opacity(engine.flashAvailable || engine.mode == .video ? 1 : 0.85)
        .accessibilityIdentifier("btn.flash")
        .accessibilityLabel(L("a11y.flash"))
        .accessibilityValue(flashValue)
    }

    private var flashValue: String {
        switch engine.flash {
        case .on: return L("a11y.on")
        case .auto: return L("mode.auto")
        default: return L("a11y.off")
        }
    }
}

/// Generic squash on press (sound comes from the action).
struct SquishStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.5), value: configuration.isPressed)
    }
}

/// Top of the faceplate: settings, recording lamp + timer badge, the name, and the selfie pill switch.
struct TopStrip: View {
    let lay: BodyLayout
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let u = lay.u, b = lay.body
        ZStack(alignment: .topLeading) {
            Button { model.showSettings = true } label: { Image(systemName: "gearshape.fill") }
                .buttonStyle(ClayButtonStyle(size: 32 * u, tone: .sky, feel: .pop))
                .accessibilityIdentifier("btn.settings")
                .accessibilityLabel(L("a11y.settings"))
                .position(x: b.minX + lay.pad + 18 * u, y: lay.topStripY)
            HStack(spacing: 6 * u) {
                RecLamp(u: u)
                if settings.timer > 0 {
                    Text(verbatim: "\(settings.timer)s")
                        .font(Clay.font(11 * u, .heavy)).foregroundStyle(Color.white)
                        .padding(.horizontal, 6 * u).frame(height: 18 * u)
                        .background(Capsule().fill(Clay.coralDeep.opacity(0.7)))
                }
            }
            .position(x: b.minX + lay.pad + 62 * u, y: lay.topStripY)
            Text(verbatim: "lahza")
                .font(Clay.font(17 * u, .heavy))
                .foregroundStyle(Clay.creamLight.opacity(0.92))
                .shadow(color: Clay.coralDeep.opacity(0.8), radius: 0, x: 0, y: 1.2)
                .position(x: b.midX, y: lay.topStripY)
                .allowsHitTesting(false)
            if model.frontIndex != nil {
                Button { model.flipCamera() } label: {
                    PillSwitch(on: model.isFront, width: 54 * u, height: 26 * u)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("toggle.flip")
                .accessibilityLabel(L("a11y.flip"))
                .accessibilityValue(model.isFront ? L("lens.front") : L("lens.back"))
                .position(x: b.maxX - lay.pad - 30 * u, y: lay.topStripY)
            }
        }
    }
}

struct RecLamp: View {
    let u: CGFloat
    @EnvironmentObject var engine: CameraEngine
    @State private var pulse = false

    var body: some View {
        let on = engine.isRecording
        Circle()
            .fill(on ? Clay.rec : Clay.coralDeep.opacity(0.55))
            .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
            .frame(width: 10 * u, height: 10 * u)
            .shadow(color: on ? Clay.rec : .clear, radius: pulse ? 6 : 2)
            .onChange(of: on) { _, v in
                if v { withAnimation(.easeInOut(duration: 0.6).repeatForever()) { pulse = true } } else { pulse = false }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("led.rec")
            .accessibilityLabel(L("a11y.recLamp"))
            .accessibilityValue(on ? "On" : "Off")
    }
}

/// Big shutter: cream button in a sky-blue ring (coral dot in video). Real press travel.
struct ShutterButton: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @State private var recPulse = false

    var body: some View {
        let d = 86 * u
        let down = model.shutterDown
        let video = engine.mode == .video
        ZStack {
            Circle().fill(Clay.shadow.opacity(0.3)).frame(width: d, height: d).offset(y: 5 * u).blur(radius: 4 * u)
            ClayFill.sky(Circle()).frame(width: d, height: d)
            Circle().fill(Clay.skyDeep.opacity(0.6)).frame(width: d * 0.76, height: d * 0.76).blur(radius: 1.5)
            ZStack {
                ClayFill.cream(Circle())
                if video {
                    Circle().fill(LinearGradient(colors: [Clay.coralLight, Clay.rec], startPoint: .top, endPoint: .bottom))
                        .frame(width: d * (engine.isRecording ? 0.26 : 0.34), height: d * (engine.isRecording ? 0.26 : 0.34))
                        .clipShape(RoundedRectangle(cornerRadius: engine.isRecording ? 4 * u : d, style: .continuous))
                        .scaleEffect(recPulse ? 1.12 : 1)
                }
                if let c = model.countdown {
                    Text(verbatim: "\(c)").font(Clay.font(26 * u, .heavy)).foregroundStyle(Clay.coralDeep)
                }
            }
            .frame(width: d * 0.70, height: d * 0.70)
            .offset(y: down ? 3 * u : 0)
            .scaleEffect(down ? 0.95 : 1)
            .shadow(color: Clay.shadow.opacity(down ? 0.1 : 0.35), radius: down ? 1 : 3, y: down ? 1 : 4 * u)
        }
        .frame(width: d, height: d)
        .contentShape(Circle())
        .animation(.spring(response: 0.16, dampingFraction: 0.55), value: down)
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in model.pressShutter() }
            .onEnded { v in
                let inside = hypot(v.location.x - d / 2, v.location.y - d / 2) < d * 0.75
                model.releaseShutter(fire: inside)
            })
        .onChange(of: engine.isRecording) { _, r in
            if r { withAnimation(.easeInOut(duration: 0.55).repeatForever()) { recPulse = true } } else { recPulse = false }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("btn.shutter")
        .accessibilityLabel(video ? (engine.isRecording ? L("a11y.stop") : L("a11y.record")) : L("a11y.shutter"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.fireShutter() }
    }
}

/// Album button: a tiny stack of prints showing the newest one.
struct AlbumButton: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var roll: RollStore

    var body: some View {
        let d = 54 * u
        Button {
            model.feel.play(.printSlide)
            model.showRoll = true
        } label: {
            ZStack {
                ClayFill.sky(Circle())
                ZStack {
                    RoundedRectangle(cornerRadius: 2 * u).fill(Clay.creamDeep).frame(width: 24 * u, height: 29 * u).rotationEffect(.degrees(-10))
                    MiniPrint(image: roll.items.first.flatMap { roll.thumbnail($0) }, u: u).rotationEffect(.degrees(6))
                }
                .offset(y: -1 * u)
                if !roll.items.isEmpty {
                    Text(verbatim: "\(min(roll.items.count, 99))")
                        .font(Clay.font(10 * u, .heavy)).foregroundStyle(Color.white).monospacedDigit()
                        .frame(minWidth: 18 * u, minHeight: 18 * u)
                        .background(Circle().fill(Clay.coralDeep))
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.5))
                        .offset(x: d * 0.34, y: -d * 0.34)
                }
            }
            .frame(width: d, height: d)
        }
        .buttonStyle(SquishStyle())
        .shadow(color: Clay.shadow.opacity(0.3), radius: 3, y: 3)
        .accessibilityIdentifier("btn.roll")
        .accessibilityLabel(L("a11y.roll"))
        .accessibilityValue("\(model.frameCount)")
    }
}

struct MiniPrint: View {
    let image: UIImage?
    let u: CGFloat
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Clay.creamDeep
                if let i = image { Image(uiImage: i).resizable().scaledToFill() }
            }
            .frame(width: 20 * u, height: 20 * u)
            .clipped()
            .padding(.top, 2 * u)
            Spacer(minLength: 0)
        }
        .frame(width: 24 * u, height: 29 * u)
        .background(RoundedRectangle(cornerRadius: 2 * u).fill(Clay.creamLight))
        .shadow(color: .black.opacity(0.15), radius: 1, y: 1)
    }
}

/// Look dial: a knurled cream dial with weather-style marks; turn it (or tap a side) for the next look.
struct LookDial: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel

    var body: some View {
        let d = 64 * u
        VStack(spacing: 4 * u) {
            ZStack {
                Circle().fill(Clay.shadow.opacity(0.3)).offset(y: 4 * u).blur(radius: 3 * u)
                DialFace(rotor: model.lookRotor, count: model.looks.count, u: u)
                Circle().fill(swatchColor).frame(width: 14 * u, height: 14 * u)
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                    .shadow(color: .black.opacity(0.2), radius: 1, y: 1)
                Triangle().fill(Clay.creamLight).frame(width: 9 * u, height: 7 * u).offset(y: -d / 2 - 6 * u)
            }
            .frame(width: d, height: d)
            .rotary(model.lookRotor, degPerStep: 45, size: d)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("dial.look")
            .accessibilityLabel(L("control.look"))
            .accessibilityValue(model.look.name)
            Text(verbatim: model.look.name)
                .font(Clay.font(10.5 * u, .heavy))
                .foregroundStyle(Clay.creamLight)
                .shadow(color: Clay.coralDeep.opacity(0.8), radius: 0, y: 1)
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(width: 92 * u)
                .accessibilityIdentifier("label.look")
        }
    }

    private var swatchColor: Color { LookTint.color(model.look.id) }
}

/// A representative colour for each look (dial dot and film strip).
enum LookTint {
    static func color(_ id: String) -> Color {
        switch id {
        case "baghdad_dusk": return Color(red: 0.86, green: 0.47, blue: 0.47)
        case "desert_gold": return Color(red: 0.92, green: 0.72, blue: 0.36)
        case "tigris_night": return Color(red: 0.25, green: 0.42, blue: 0.66)
        case "silver60": return Color(white: 0.55)
        case "souq_brass": return Color(red: 0.74, green: 0.50, blue: 0.24)
        case "palm_grove": return Color(red: 0.42, green: 0.65, blue: 0.40)
        case "basra_haze": return Color(red: 0.72, green: 0.70, blue: 0.86)
        default: return Color(red: 0.94, green: 0.90, blue: 0.80)
        }
    }
}

struct DialFace: View {
    @ObservedObject var rotor: DetentRotor
    let count: Int
    let u: CGFloat

    var body: some View {
        ZStack {
            // knurled rim
            Circle().fill(Clay.creamDeep)
            ForEach(0..<36, id: \.self) { k in
                Capsule().fill(Clay.creamLight.opacity(0.9))
                    .frame(width: 2 * u, height: 5 * u)
                    .offset(y: -29 * u)
                    .rotationEffect(.degrees(Double(k) * 10))
            }
            ClayFill.cream(Circle()).padding(5 * u)
            ForEach(0..<count, id: \.self) { k in
                Image(systemName: Self.marks[k % Self.marks.count])
                    .font(.system(size: 8 * u, weight: .bold))
                    .foregroundStyle(Clay.ink.opacity(0.75))
                    .offset(y: -18 * u)
                    .rotationEffect(.degrees(-Double(k) * 45))
            }
        }
        .rotationEffect(.degrees(rotor.position * 45))
    }

    static let marks = ["sun.max.fill", "sunset.fill", "sun.haze.fill", "moon.stars.fill", "circle.lefthalf.filled", "flame.fill", "leaf.fill", "cloud.fill"]
}

struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// The print slot: sky-blue lip around a dark opening. Tap it to open the album.
struct PrintSlot: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel

    var body: some View {
        GeometryReader { g in
            ZStack {
                ClayFill.sky(Capsule())
                Capsule().fill(LinearGradient(colors: [Color(red: 0.16, green: 0.12, blue: 0.13), Color(red: 0.32, green: 0.22, blue: 0.22)],
                                              startPoint: .top, endPoint: .bottom))
                    .frame(width: g.size.width * 0.8, height: 9 * u)
                    .overlay(Capsule().stroke(Clay.skyDeep, lineWidth: 1.5))
            }
        }
        .shadow(color: Clay.coralDeep.opacity(0.5), radius: 3, y: 2)
        .onTapGesture { model.feel.play(.printSlide); model.showRoll = true }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("slot.print")
    }
}

/// Coral pull tab of the pro drawer (above the slot). Drag up or tap to open, down or tap to close.
struct DrawerHandle: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack {
            ClayFill(shape: RoundedRectangle(cornerRadius: 9 * u, style: .continuous),
                     light: Clay.coralLight, base: Clay.coral, deep: Clay.coralDeep, highlight: 0.7)
            HStack(spacing: 3 * u) {
                ForEach(0..<3, id: \.self) { _ in Capsule().fill(Color.white.opacity(0.75)).frame(width: 3 * u, height: 9 * u) }
            }
            Image(systemName: model.drawerOpen ? "chevron.down" : "chevron.up")
                .font(.system(size: 8 * u, weight: .heavy)).foregroundStyle(Color.white.opacity(0.9))
                .offset(x: 22 * u)
        }
        .shadow(color: Clay.shadow.opacity(0.35), radius: 3, y: 2)
        .contentShape(Rectangle().inset(by: -10 * u))
        .onTapGesture { model.setDrawer(!model.drawerOpen) }
        .gesture(DragGesture(minimumDistance: 8).onEnded { v in
            if v.translation.height < -10 { model.setDrawer(true) }
            if v.translation.height > 10 { model.setDrawer(false) }
        })
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("drawer.handle")
        .accessibilityLabel(L("drawer.title"))
        .accessibilityValue(model.drawerOpen ? L("a11y.on") : L("a11y.off"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.setDrawer(!model.drawerOpen) }
    }
}

/// Braided cream strap hanging from a metal lug on the left side of the body.
struct Strap: View {
    let lay: BodyLayout
    var body: some View {
        let u = lay.u, b = lay.body
        let lug = CGPoint(x: b.minX - 2 * u, y: lay.window.minY + lay.window.height * 0.22)
        let path = Path { p in
            p.move(to: CGPoint(x: lug.x, y: lug.y + 10 * u))
            p.addCurve(to: CGPoint(x: b.minX - 10 * u, y: lay.controlsY + 10 * u),
                       control1: CGPoint(x: lug.x - 14 * u, y: lug.y + 70 * u),
                       control2: CGPoint(x: b.minX - 15 * u, y: lay.controlsY - 60 * u))
            p.addCurve(to: CGPoint(x: b.minX + b.width * 0.20, y: lay.slot.midY + 14 * u),
                       control1: CGPoint(x: b.minX - 6 * u, y: lay.slot.midY + 6 * u),
                       control2: CGPoint(x: b.minX + b.width * 0.06, y: lay.slot.midY + 22 * u))
            p.addCurve(to: CGPoint(x: b.minX + 6 * u, y: lay.handle.minY - 6 * u),
                       control1: CGPoint(x: b.minX + b.width * 0.30, y: lay.slot.midY + 6 * u),
                       control2: CGPoint(x: b.minX + 20 * u, y: lay.handle.minY + 4 * u))
        }
        ZStack {
            path.stroke(Clay.shadow.opacity(0.25), style: StrokeStyle(lineWidth: 9 * u, lineCap: .round)).offset(x: 2 * u, y: 4 * u).blur(radius: 2)
            path.stroke(Color(red: 0.88, green: 0.82, blue: 0.70), style: StrokeStyle(lineWidth: 8.5 * u, lineCap: .round))
            path.stroke(Color(red: 0.97, green: 0.93, blue: 0.84), style: StrokeStyle(lineWidth: 6 * u, lineCap: .round))
            path.stroke(Color(red: 0.80, green: 0.73, blue: 0.60).opacity(0.85),
                        style: StrokeStyle(lineWidth: 6 * u, lineCap: .butt, dash: [1.6 * u, 3.2 * u]))
            path.stroke(Color.white.opacity(0.6), style: StrokeStyle(lineWidth: 1.2 * u, lineCap: .round)).offset(x: -1.2 * u, y: -1 * u)
            // lug ring + metal sleeve
            Circle().strokeBorder(LinearGradient(colors: [Color(white: 0.95), Color(white: 0.55)], startPoint: .top, endPoint: .bottom), lineWidth: 2.6 * u)
                .frame(width: 15 * u, height: 15 * u)
                .position(lug)
            RoundedRectangle(cornerRadius: 2.5 * u)
                .fill(LinearGradient(colors: [Color(white: 0.92), Color(white: 0.6), Color(white: 0.85)], startPoint: .leading, endPoint: .trailing))
                .frame(width: 10 * u, height: 16 * u)
                .position(x: lug.x - 1 * u, y: lug.y + 14 * u)
        }
        .allowsHitTesting(false)
    }
}
