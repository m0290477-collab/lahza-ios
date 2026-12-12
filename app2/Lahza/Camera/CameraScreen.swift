import SwiftUI
import UIKit

/// The camera: one screen for all 29 worlds. The world decides the background, the body's material, the bezel
/// shape around the (identical) viewfinder window, the ornament, and which object each control is and where it
/// sits (layout variant). Theme code never touches the capture session.
struct CameraScreen: View {
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var router: Router
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var store: WorldStore

    var body: some View {
        GeometryReader { g in
            let fit = VariantGeometry.fit(g.size)
            let places = VariantGeometry.places(store.world.variant)
            let k = fit.k
            let o = fit.origin
            let map: (CGRect) -> CGRect = { r in CGRect(x: o.x + r.minX * k, y: o.y + r.minY * k, width: r.width * k, height: r.height * k) }
            ZStack(alignment: .topLeading) {
                WorldBackdrop()
                CameraBodyView(k: k, map: map, places: places)
                if model.drawerOpen {
                    let d = map(VariantGeometry.deck)
                    VStack {
                        Spacer(minLength: 0)
                        ProDrawer(size: CGSize(width: d.width + 16 * k, height: d.height))
                            .frame(width: d.width + 16 * k)
                            // the drawer stops above the deck's bottom band, so the PRO opener stays visible and
                            // closes it with the same tap that opened it
                            .padding(.bottom, max(4, g.size.height - (d.maxY - d.height * 0.235)))
                    }
                    .frame(width: g.size.width, height: g.size.height)
                    .transition(DrawerOpening.of(store.world).transition)
                    .zIndex(5)
                }
                PrintStage(path: PrintPath(slot: map(places[.slot] ?? VariantGeometry.deck), album: center(map(places[.album] ?? .zero)),
                                           window: map(VariantGeometry.window), screen: g.size, k: k))
                    .zIndex(6)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .ignoresSafeArea()
        .animation(DrawerOpening.of(store.world).animation(store.world), value: model.drawerOpen)
        .onAppear { Sheen.shared.start() }
        .onChange(of: store.world.id) { _, _ in Sheen.shared.nudge() }
    }

    private func center(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX, y: r.midY) }
}

/// The world's backdrop: its gradient with the board texture faintly over it (SPEC §6.1).
struct WorldBackdrop: View {
    @EnvironmentObject var store: WorldStore
    var body: some View {
        ZStack {
            W.backdrop
            if let n = store.world.textures["board"], let img = TextureCache.image(n) {
                Image(uiImage: img).resizable(resizingMode: .tile).opacity(0.08)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct CameraBodyView: View {
    let k: CGFloat
    let map: (CGRect) -> CGRect
    let places: [Control: CGRect]
    @EnvironmentObject var model: CameraControls
    @EnvironmentObject var engine: CameraEngine
    @EnvironmentObject var store: WorldStore

    var body: some View {
        let w = store.world
        let c = PartColors(store)
        let bodyR = map(VariantGeometry.body)
        let deckR = map(VariantGeometry.deck)
        let win = map(VariantGeometry.window)
        let ring = VariantGeometry.bezelRing * k
        let bezelR = win.insetBy(dx: -ring, dy: -ring)
        ZStack(alignment: .topLeading) {
            // strap on the left side
            Strap(c: c, k: k).frame(width: 18 * k, height: bodyR.height * 0.62)
                .position(x: bodyR.minX - 6 * k, y: bodyR.minY + bodyR.height * 0.55)
            part(.flash) { FlashPart(size: $0) }
            // body shell
            MaterialSurface(slot: "body", shape: RoundedRectangle(cornerRadius: 34 * k, style: .continuous), tint: store.patch[.body], bevel: 4 * k, shadow: 1.6)
                .frame(width: bodyR.width, height: bodyR.height).position(x: bodyR.midX, y: bodyR.midY)
            OrnamentLayer(kind: Self.ornament(w), rect: bodyR, k: k, c: c)
            // deck plate
            MaterialSurface(slot: "deck", shape: RoundedRectangle(cornerRadius: 22 * k, style: .continuous), bevel: 3 * k, shadow: 0.8)
                .frame(width: deckR.width, height: deckR.height).position(x: deckR.midX, y: deckR.midY)
            // badge above the window, in the world's display face
            if w.variant != .arcade {
                LahzaBadge(c: c).frame(width: map(VariantGeometry.badge).width, height: map(VariantGeometry.badge).height)
                    .position(x: map(VariantGeometry.badge).midX, y: map(VariantGeometry.badge).midY)
            }
            // bezel + live window
            BezelView(shape: w.parts.bezel, c: c, ring: ring)
                .frame(width: bezelR.width, height: bezelR.height).position(x: bezelR.midX, y: bezelR.midY)
            ViewfinderGlass(k: k, shape: w.parts.bezel)
                .frame(width: win.width, height: win.height).position(x: win.midX, y: win.midY)
            // print slot
            if let s = places[.slot] { SlotView(c: c).frame(width: map(s).width, height: map(s).height).position(x: map(s).midX, y: map(s).midY) }
            part(.settings) { SettingsPuck(size: $0) }
            part(.capture) { sz in
                SwitchPart(size: sz, on: engine.mode == .video, label: "CAPTURE", leftIcon: "camera.fill", rightIcon: "video.fill",
                           id: "switch.capture", value: engine.mode == .video ? "video" : "photo") {
                    model.setMode(engine.mode == .video ? .photo : .video)
                }
            }
            part(.camera) { sz in
                SwitchPart(size: sz, on: model.isFront, label: "CAMERA", leftIcon: "camera.fill", rightIcon: "arrow.triangle.2.circlepath.camera.fill",
                           id: "switch.camera", value: model.isFront ? "front" : "back") { model.flipCamera() }
            }
            part(.shots) { CounterPart(size: $0) }
            part(.timer) { TimerPart(size: $0) }
            part(.album) { AlbumPart(size: $0) }
            part(.look) { LookPart(size: $0, rotor: model.lookRotor) }
            part(.shutter) { ShutterPart(size: $0) }
            part(.plate) { NamePlatePart(size: $0) }
            part(.pro) { ProOpenerPart(size: $0) }
            SignatureLayer(k: k, map: map, places: places)
        }
    }

    /// The signature layer draws its own moving antenna (Funny) and crown (Royal), so the still one is left out.
    static func ornament(_ w: ThemeWorld) -> Ornament {
        switch (w.parts.signature, w.parts.ornament) {
        case (.wobbleAntenna, .antenna), (.tiltCrown, .crown): return .none
        default: return w.parts.ornament
        }
    }

    @ViewBuilder private func part<V: View>(_ ctl: Control, @ViewBuilder _ make: (CGSize) -> V) -> some View {
        if let r0 = places[ctl] {
            // Kids (bigTargets): every control is at least 72 pt each way (J5); others keep the variant's size
            let big = store.world.parts.signature == .bigTargets && ctl.touchable && ctl != .settings
            let r = big ? VariantGeometry.grow(map(r0), to: 72) : map(r0)
            make(r.size).frame(width: r.width, height: r.height).position(x: r.midX, y: r.midY)
        }
    }
}

/// "lahza" on a small plate above the window, in the world's own display face (B5).
struct LahzaBadge: View {
    let c: PartColors
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(Color(red: 0.3, green: 0.85, blue: 0.4)).frame(width: 6, height: 6).shadow(color: .green, radius: 3)
            Text(verbatim: "lahza").font(W.display(15)).foregroundStyle(W.readable(on: c.trim.tone(-0.1), prefer: c.buttons).color)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Capsule().fill(LinearGradient(colors: [c.trim.tone(0.1).color, c.trim.tone(-0.25).color], startPoint: .top, endPoint: .bottom)))
        .overlay(Capsule().strokeBorder(Color.black.opacity(0.25), lineWidth: 0.8))
        .accessibilityHidden(true)
    }
}

/// The bezel around the window: shape per world (rounded rect, TV, oval, porthole, arch, mihrab, scallop, lantern).
struct BezelView: View {
    let shape: ThemeWorld.Bezel
    let c: PartColors
    let ring: CGFloat
    var body: some View {
        let s = BezelShape.shape(shape, outer: true)
        ZStack {
            s.fill(LinearGradient(colors: [c.bezel.tone(0.3).color, c.bezel.color, c.bezel.tone(-0.35).color], startPoint: .topLeading, endPoint: .bottomTrailing))
            s.inset(by: ring * 0.4).stroke(c.bezel.tone(-0.3).color.opacity(0.6), lineWidth: 1.2)
            s.inset(by: 0.6).stroke(LinearGradient(colors: [Color.white.opacity(0.45), Color.white.opacity(0)], startPoint: .top, endPoint: .center), lineWidth: 1.2)
        }
        .shadow(color: .black.opacity(0.35), radius: 5, y: 4)
        .accessibilityHidden(true)
    }
}

extension BezelShape {
    /// The outline for a bezel kind. The live window inside always keeps the same 3:4 rectangle; only the corner
    /// treatment follows the world (round shapes get a soft rounded mask, never a crop of the 4:3 field).
    static func shape(_ b: ThemeWorld.Bezel, outer: Bool) -> AnyInsettableShape {
        switch b.shape {
        case .rrect: return AnyInsettableShape(RoundedRectangle(cornerRadius: min(b.radius, 60) * (outer ? 0.62 : 0.5), style: .continuous))
        case .tv: return AnyInsettableShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
        case .oval, .circle, .jack: return AnyInsettableShape(RoundedRectangle(cornerRadius: 70, style: .continuous))
        case .arch, .mihrab: return AnyInsettableShape(UnevenRoundedRectangle(topLeadingRadius: 120, bottomLeadingRadius: 18, bottomTrailingRadius: 18, topTrailingRadius: 120, style: .continuous))
        case .scallop: return AnyInsettableShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        }
    }
}

/// The live window: the preview, its HUD, and the glass edge. The 3:4 picture area never changes size between
/// photo and video or between worlds (B7); the corners follow the bezel.
struct ViewfinderGlass: View {
    let k: CGFloat
    let shape: ThemeWorld.Bezel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let s = BezelShape.shape(shape, outer: false)
        ZStack {
            Color.black
            ViewfinderView(u: k)
                .modifier(SwitchCover(switching: engine.switching, flipping: engine.flipping))
            ViewfinderHUD(u: k)
            s.strokeBorder(Color.black.opacity(0.5), lineWidth: 3).blur(radius: 2).allowsHitTesting(false)
        }
        .clipShape(s)
    }
}

struct SlotView: View {
    let c: PartColors
    var body: some View {
        ZStack {
            Capsule().fill(LinearGradient(colors: [c.lens.tone(0.15).color, c.lens.tone(-0.25).color], startPoint: .top, endPoint: .bottom))
            Capsule().inset(by: 4).fill(Color.black.opacity(0.85))
        }
        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
        .accessibilityElement()
        .accessibilityIdentifier("slot.print")
        .accessibilityHidden(true)
    }
}

struct Strap: View {
    let c: PartColors
    let k: CGFloat
    var body: some View {
        VStack(spacing: 0) {
            Circle().strokeBorder(Color(white: 0.75), lineWidth: 2.5 * k).frame(width: 14 * k, height: 14 * k)
            RoundedRectangle(cornerRadius: 3 * k).fill(LinearGradient(colors: [c.trim.tone(-0.3).color, c.trim.tone(-0.05).color], startPoint: .leading, endPoint: .trailing))
                .frame(width: 10 * k)
        }
        .accessibilityHidden(true)
    }
}

/// Small details that make a world's body real (B15): screws, stripes, antenna, stars, snow, studs…
struct OrnamentLayer: View {
    let kind: Ornament
    let rect: CGRect
    let k: CGFloat
    let c: PartColors

    var body: some View {
        ZStack(alignment: .topLeading) {
            // four corner screws on every body
            ForEach(0..<4, id: \.self) { i in
                Screw(k: k)
                    .position(x: i % 2 == 0 ? rect.minX + 14 * k : rect.maxX - 14 * k, y: i < 2 ? rect.minY + 14 * k : rect.maxY - 14 * k)
            }
            switch kind {
            case .stripes:
                HStack(spacing: 3 * k) {
                    ForEach(0..<3, id: \.self) { i in Rectangle().fill([c.lens, c.trim, c.buttons][i].color).frame(width: 6 * k) }
                }
                .frame(height: 40 * k)
                .rotationEffect(.degrees(-18))
                .position(x: rect.maxX - 40 * k, y: rect.minY + 48 * k)
            case .antenna:
                Capsule().fill(LinearGradient(colors: [Color(white: 0.9), Color(white: 0.6)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 4 * k, height: 50 * k)
                    .overlay(alignment: .top) { Circle().fill(c.lens.color).frame(width: 10 * k, height: 10 * k).offset(y: -5 * k) }
                    .rotationEffect(.degrees(-14), anchor: .bottom)
                    .position(x: rect.minX + 70 * k, y: rect.minY - 22 * k)
            case .stars, .sparkle, .sprinkles:
                ForEach(0..<7, id: \.self) { i in
                    StarShape().fill(c.lens.color.opacity(0.7)).frame(width: 7 * k, height: 7 * k)
                        .position(x: rect.minX + CGFloat(30 + (i * 47) % 280) * k, y: rect.minY + CGFloat(18 + (i * 29) % 22) * k)
                }
            case .snow, .lace:
                Capsule().fill(Color.white.opacity(0.92)).frame(width: rect.width - 40 * k, height: 7 * k)
                    .position(x: rect.midX, y: rect.minY + 3 * k)
            case .studs:
                HStack(spacing: 22 * k) { ForEach(0..<6, id: \.self) { _ in Circle().fill(c.body.tone(0.15).color).frame(width: 18 * k, height: 18 * k).shadow(color: .black.opacity(0.3), radius: 1, y: 1) } }
                    .position(x: rect.midX, y: rect.minY - 6 * k)
            case .crown, .crescent:
                Image(systemName: kind == .crown ? "crown.fill" : "moon.fill").font(.system(size: 24 * k))
                    .foregroundStyle(LinearGradient(colors: [c.trim.tone(0.3).color, c.trim.tone(-0.25).color], startPoint: .top, endPoint: .bottom))
                    .position(x: rect.minX + 80 * k, y: rect.minY - 12 * k)
            case .bow:
                Image(systemName: "gift.fill").font(.system(size: 18 * k)).foregroundStyle(c.lens.color)
                    .position(x: rect.minX + 24 * k, y: rect.minY + 6 * k)
            case .web:
                Canvas { ctx, s in
                    for i in 0..<5 {
                        var p = Path()
                        p.move(to: .zero)
                        let a = Double(i) / 4 * .pi / 2
                        p.addLine(to: CGPoint(x: cos(a) * s.width, y: sin(a) * s.height))
                        ctx.stroke(p, with: .color(.white.opacity(0.35)), lineWidth: 0.7)
                    }
                    for r in stride(from: 12.0, to: Double(s.width), by: 12) {
                        ctx.stroke(Path { p in p.addArc(center: .zero, radius: r, startAngle: .zero, endAngle: .degrees(90), clockwise: false) }, with: .color(.white.opacity(0.25)), lineWidth: 0.6)
                    }
                }
                .frame(width: 60 * k, height: 60 * k)
                .position(x: rect.minX + 30 * k, y: rect.minY + 30 * k)
            case .bulbs, .neon:
                HStack(spacing: 14 * k) {
                    ForEach(0..<10, id: \.self) { i in Circle().fill((i % 2 == 0 ? c.lens : c.trim).color).frame(width: 6 * k, height: 6 * k).shadow(color: c.lens.color, radius: 4) }
                }
                .position(x: rect.midX, y: rect.maxY - 6 * k)
            default:
                EmptyView()
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct Screw: View {
    let k: CGFloat
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(white: 0.85), Color(white: 0.5)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Rectangle().fill(Color.black.opacity(0.4)).frame(width: 5 * k, height: 1 * k).rotationEffect(.degrees(35))
        }
        .frame(width: 7 * k, height: 7 * k)
    }
}
