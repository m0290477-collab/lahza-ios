import AVFoundation
import AVKit
import SwiftUI
import UIKit

/// The camera screen: the whole instant camera as one chunky glossy object on a soft backdrop,
/// drawn to the approved mockup proportions. Portrait and landscape have their own layout.
struct CameraScreen: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var theme: ThemeStore

    var body: some View {
        GeometryReader { geo in
            InstantCamera(lay: BodyLayout(size: geo.size, insets: Insets.current, shape: theme.theme.shape, topper: theme.theme.topper))
                // build 15: no rebuild on a camera change (every part observes the theme and redraws in place), so the
                // live preview never flashes, freezes or goes grey while switching
                .onAppear { model.engine.setPreviewAngle(90); LaunchClock.shared.watch(model.engine); LaunchClock.shared.screenShown() }
        }
        .overlay(alignment: .topLeading) {
            // which colourway the camera is drawn in (UI tests check the intro's pick carries over)
            Color.clear.frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityIdentifier("camera.theme")
                .accessibilityLabel("theme")
                .accessibilityValue(theme.theme.id)
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
        .onCameraCaptureEvent { event in
            if event.phase == .ended { model.fireShutter() }
        }
        .sheet(isPresented: $model.showSettings) {
            SettingsHub()
                .qaProbe()
                .environmentObject(model)
                .environmentObject(settings)
                .environmentObject(model.engine)
                .environmentObject(model.roll)
                .environmentObject(theme)
                .environmentObject(model.stats)
                .presentationDetents([.large])
                .presentationBackground(Clay.creamUI)
                .presentationCornerRadius(30)
        }
        .fullScreenCover(isPresented: $model.showRoll) {
            AlbumView()
                .qaProbe()
                .statusBarHidden(true)
                .environmentObject(model)
                .environmentObject(model.roll)
                .environmentObject(settings)
        }
        .fullScreenCover(isPresented: $model.showCustomize) {
            CustomizeView()
                .qaProbe()
                .statusBarHidden(true)
                .environmentObject(model)
                .environmentObject(theme)
        }
    }
}

/// One layout for the whole object, in fractions of the body (the mockup's proportions).
/// Portrait: viewfinder on top, two small buttons, shutter + look dial, drawer tab, wide print slot.
/// Landscape: viewfinder on the left, the controls in a column on the right.
struct BodyLayout {
    let size: CGSize
    let landscape: Bool
    let u: CGFloat
    let body: CGRect
    let corner: CGFloat
    let trim: CGFloat
    let window: CGRect
    let ring: CGFloat
    let interior: CGSize
    let albumCenter: CGPoint
    let albumD: CGFloat
    let flipCenter: CGPoint
    let flipSize: CGSize
    /// Build 55 (owner): the photo / video switch sits on the body, between the album and the selfie switch.
    let modeCenter: CGPoint
    let modeSize: CGSize
    let shutterCenter: CGPoint
    let shutterD: CGFloat
    let dialCenter: CGPoint
    let dialD: CGFloat
    let slot: CGRect
    let handle: CGRect
    let flash: CGRect
    let lamp: CGPoint
    let lug: CGPoint
    let drawer: CGRect
    /// Room under the body for a print to hang out of the slot.
    let printRoom: CGFloat
    /// Extra body height (portrait) beyond the 1.95 W mockup proportion, so the object fills the screen height.
    let stretch: CGFloat
    /// Build 66 (owner picked layout 3b "Instant Deck" with the photo-well album): the machined control deck under
    /// the viewfinder (portrait only; nil in landscape). Every control below is placed on the deck's own plate grid
    /// (1066 x 828 px, the render's size), so the pre-rendered deck and the live parts line up on every size.
    let deck: CGRect?
    let counterRect: CGRect
    let timerRect: CGRect
    let plaqueRect: CGRect
    let lookLabel: CGPoint
    /// Plate px -> points on this deck.
    static let deckPlate = CGSize(width: 1066, height: 828)

    /// Maps a y given in body widths on the 1.95 W mockup body to the screen, on the stretched body: the top
    /// band (nameplate) grows by 35 % of the stretch, the gap under the viewfinder by 25 %, and the gap above
    /// the PRO tab by the remaining 40 % (the slot stays anchored to the bottom).
    func ky(_ k: CGFloat) -> CGFloat {
        let W = body.width, e = stretch
        let eA = 0.35 * e, eB = 0.25 * e
        if k <= 0.10 { return body.minY + k * W + eA * (k / 0.10) }
        if k <= 1.25 { return body.minY + k * W + eA }
        if k <= 1.66 { return body.minY + k * W + eA + eB }
        return body.minY + k * W + e
    }

    init(size: CGSize, insets: UIEdgeInsets, shape: CamShape = .classic, topper: CGFloat = 0) {
        self.size = size
        let land = size.width > size.height * 1.05
        landscape = land
        if !land {
            // the whole object (flash block + body) is centred both ways and fills the height
            // (build 14: a mood topper such as the Royal crown gets its own room above the flash)
            let availH0: CGFloat = size.height - insets.top - 6 - max(insets.bottom, 8) - 8
            let liftK: CGFloat = 0.14 * shape.flashLift
            // build 66: 2.0 W leaves the deck its room under the viewfinder on every phone
            let W0: CGFloat = max(200, min(size.width * 0.88, availH0 / (2.0 + liftK + topper)))
            let top: CGFloat = insets.top + 6 + topper * W0
            let availH: CGFloat = availH0 - topper * W0
            let W: CGFloat = max(200, min(size.width * 0.88, availH / (2.0 + liftK)))
            let lift: CGFloat = liftK * W
            // owner (build 10, device): no empty bands above the flash or under the body; the body grows taller
            // (up to 2.25 W) so the object fills the height between the safe areas with equal margins
            let bodyH: CGFloat = max(1.95 * W, min(availH - lift, 2.25 * W))
            let e: CGFloat = bodyH - 1.95 * W
            stretch = e
            let x0: CGFloat = (size.width - W) / 2
            let y0: CGFloat = top + lift + max(0, (availH - bodyH - lift) / 2)
            let b = CGRect(x: x0, y: y0, width: W, height: bodyH)
            body = b
            u = W / 340
            corner = W * shape.corner
            trim = 0.028 * W
            ring = 0.056 * W
            let ww: CGFloat = 0.86 * W
            let iw: CGFloat = ww - 2 * ring
            let ih: CGFloat = iw * 4 / 3
            interior = CGSize(width: iw, height: ih)
            let win = CGRect(x: b.midX - ww / 2, y: y0 + 0.10 * W + 0.35 * e, width: ww, height: ih + 2 * ring)
            window = win
            // build 66: the deck fills the body under the viewfinder (centred in the room left there)
            let roomTop: CGFloat = win.maxY + 0.018 * W
            let roomBottom: CGFloat = b.maxY - 0.022 * W
            let pw: CGFloat = Self.deckPlate.width, ph: CGFloat = Self.deckPlate.height
            let dW: CGFloat = min(0.948 * W, (roomBottom - roomTop) * pw / ph)
            let dH: CGFloat = dW * ph / pw
            let dk = CGRect(x: b.midX - dW / 2, y: roomTop + max(0, (roomBottom - roomTop - dH) / 2), width: dW, height: dH)
            deck = dk
            let k: CGFloat = dW / pw
            func R(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> CGRect {
                CGRect(x: dk.minX + x0 * k, y: dk.minY + y0 * k, width: (x1 - x0) * k, height: (y1 - y0) * k)
            }
            func Pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: dk.minX + x * k, y: dk.minY + y * k) }
            slot = R(48, 40, 1018, 116)
            let cap = R(48, 176, 250, 248), cams = R(272, 176, 474, 248)
            modeCenter = CGPoint(x: cap.midX, y: cap.midY); modeSize = cap.size
            flipCenter = CGPoint(x: cams.midX, y: cams.midY); flipSize = cams.size
            counterRect = R(610, 180, 790, 244)
            timerRect = R(826, 182, 1018, 244)
            let well = R(52, 318, 300, 566)
            albumCenter = CGPoint(x: well.midX, y: well.midY); albumD = well.width
            dialCenter = Pt(470, 446); dialD = 200 * k
            shutterCenter = Pt(805, 450); shutterD = 292 * k
            plaqueRect = R(48, 704, 340, 790)
            handle = R(396, 718, 1018, 778)
            lookLabel = Pt(470, 606)
            let fw: CGFloat = 0.21 * W
            let fh: CGFloat = lift + 0.14 * W
            flash = CGRect(x: b.maxX - 0.27 * W - fw / 2, y: y0 - lift, width: fw, height: fh)
            lamp = CGPoint(x: b.minX + 0.11 * W, y: y0 + 0.05 * W + 0.175 * e)
            lug = CGPoint(x: b.minX - 0.01 * W, y: win.minY + win.height * 0.42)
            // the PRO drawer slides up from the PRO bar at the bottom of the deck
            let dTop: CGFloat = win.minY + 0.12 * W
            let dBottom: CGFloat = handle.minY - 0.012 * W
            drawer = CGRect(x: b.minX + 0.03 * W, y: dTop, width: W * 0.94, height: dBottom - dTop)
            printRoom = size.height - b.maxY
        } else {
            let left: CGFloat = max(insets.left, 12) + 8
            let right: CGFloat = max(insets.right, 12) + 8
            let availW: CGFloat = size.width - left - right
            let availH: CGFloat = size.height - max(insets.bottom, 8) - 14 - max(insets.top, 6)
            let H: CGFloat = max(200, min(availH * 0.88, availW / 2.02))
            stretch = 0
            let W: CGFloat = 2.02 * H
            let lift: CGFloat = 0.10 * H * shape.flashLift
            let x0: CGFloat = left + (availW - W) / 2
            let y0: CGFloat = max(insets.top, 6) + lift + max(0, (availH - H - lift) * 0.5)
            let b = CGRect(x: x0, y: y0, width: W, height: H)
            body = b
            u = H / 330
            corner = H * shape.corner * 1.4
            trim = 0.03 * H
            ring = 0.05 * H
            let pad: CGFloat = 0.065 * H
            let wh: CGFloat = H - 2 * pad
            let ih: CGFloat = wh - 2 * ring
            let iw: CGFloat = ih * 4 / 3
            interior = CGSize(width: iw, height: ih)
            let win = CGRect(x: x0 + pad, y: y0 + pad, width: iw + 2 * ring, height: wh)
            window = win
            let colX: CGFloat = win.maxX + 0.05 * H
            let colW: CGFloat = b.maxX - pad - colX
            let cx: CGFloat = colX + colW / 2
            albumD = 0.13 * H
            albumCenter = CGPoint(x: colX + 0.1 * H, y: y0 + pad + 0.08 * H)
            flipSize = CGSize(width: 0.19 * H, height: 0.105 * H)
            flipCenter = CGPoint(x: b.maxX - pad - 0.1 * H, y: albumCenter.y)
            let gapL: CGFloat = albumCenter.x + albumD / 2, gapR: CGFloat = flipCenter.x - flipSize.width / 2
            let mw: CGFloat = min(0.19 * H, max(40, gapR - gapL - 0.04 * H))
            modeSize = CGSize(width: mw, height: mw * 0.5)
            modeCenter = CGPoint(x: (gapL + gapR) / 2, y: albumCenter.y)
            shutterD = 0.36 * H
            let sy: CGFloat = y0 + 0.47 * H
            shutterCenter = CGPoint(x: colX + shutterD / 2 + 0.01 * H, y: sy)
            dialD = 0.26 * H
            dialCenter = CGPoint(x: b.maxX - pad - dialD / 2, y: sy + 0.01 * H)
            let slotH: CGFloat = 0.125 * H
            let s = CGRect(x: colX, y: b.maxY - pad - slotH, width: colW, height: slotH)
            slot = s
            handle = CGRect(x: cx - 0.09 * H, y: s.minY - 0.012 * H - 0.05 * H, width: 0.18 * H, height: 0.05 * H)
            let fw: CGFloat = 0.2 * H
            let fh: CGFloat = lift + 0.05 * H
            flash = CGRect(x: b.maxX - 0.3 * H - fw / 2, y: y0 - lift, width: fw, height: fh)
            lamp = CGPoint(x: b.minX + 0.04 * H, y: y0 + 0.04 * H)
            lug = CGPoint(x: b.minX - 0.01 * H, y: y0 + 0.3 * H)
            drawer = win.insetBy(dx: 0.01 * H, dy: 0.0)
            printRoom = 0
            deck = nil
            counterRect = .zero; timerRect = .zero; plaqueRect = .zero; lookLabel = .zero
        }
    }

    /// The viewfinder interior for a capture aspect (3:4 photo; video keeps the height at 9:16).
    func interiorFor(video: Bool) -> CGSize {
        // build 15 (owner): the video viewfinder is exactly the photo one (no resize / jump between modes)
        if !landscape { return interior }
        if landscape {
            return video ? CGSize(width: min(interior.height * 16 / 9, interior.width * 1.12), height: interior.height) : interior
        }
        return video ? CGSize(width: interior.height * 9 / 16, height: interior.height) : interior
    }
}

struct InstantCamera: View {
    let lay: BodyLayout
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var themeStore: ThemeStore
    @Environment(\.lahzaNoBackdrop) private var noBackdrop
    @Environment(\.lahzaShowcase) private var showcase

    var body: some View {
        let real = RealSkin.on(themeStore.theme)
        ZStack(alignment: .topLeading) {
            if !noBackdrop { CameraBackdrop() }
            // the body's outline for UI tests (centring / portrait lock); draws nothing and sits under every
            // control so it never covers one
            Color.clear
                .frame(width: lay.body.width, height: lay.body.height)
                .position(x: lay.body.midX, y: lay.body.midY)
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel("camera body")
                .accessibilityIdentifier("camera.body")
            // Heat: every static part is flattened into one Metal-drawn layer (redrawn only when it changes),
            // so its blurs / shadows / blend modes are not composited again on every viewfinder frame.
            BackdropGlow(lay: lay)
                .frame(width: lay.size.width, height: lay.size.height, alignment: .topLeading)
                .drawingGroup()
                .introPart(1)
            FlashBlock(lay: lay)
                .introPart(3)
            if real {
                // photoreal body: rendered plate (frame, face, nameplate, screws, slot, seats) + a moving sheen
                RealPlate(t: themeStore.theme, lay: lay)
                    .introPart(1)
                RealSheen(lay: lay)
                    .introPart(1)
                // build 40 (owner): crisp, readable "lahza" nameplate and model label drawn over the rendered ones
                // (build 66: the deck's badge and N° plate replace them in portrait)
                if lay.deck == nil {
                    RealBodyLabels(t: themeStore.theme, lay: lay)
                        .drawingGroup()
                        .introPart(9)
                }
            } else {
                CameraShell(lay: lay)
                    .frame(width: lay.size.width, height: lay.size.height, alignment: .topLeading)
                    .drawingGroup()
                    .introPart(1)
                // build 14: the mood body's texture / stripe / pinstripe (static, flattened)
                MoodBase(lay: lay)
                    .drawingGroup()
                    .introPart(1)
                // build 9: nameplate, seam, screws, vents, grille, number plate (static, flattened)
                BodyDetails(lay: lay)
                    .drawingGroup()
                    .introPart(9)
            }
            ViewfinderWindow(lay: lay)
                .introPart(2)
            RecLampBadge(lay: lay)
            if lay.deck == nil {
                AlbumButton(d: lay.albumD, u: lay.u)
                    .flattened(pad: 14 * lay.u)
                    .introPart(4)
                    .position(lay.albumCenter)
                SelfieSwitch(size: lay.flipSize)
                    .flattened(pad: 10 * lay.u)
                    .introPart(4)
                    .position(lay.flipCenter)
                BodyModeSwitch(size: lay.modeSize)
                    .introPart(4)
                    .position(lay.modeCenter)
                ShutterButton(d: lay.shutterD, u: lay.u)
                    .flattened(pad: 16 * lay.u)
                    .introPart(5)
                    .position(lay.shutterCenter)
                LookDial(d: lay.dialD, u: lay.u)
                    .flattened(pad: 34 * lay.u)
                    .introPart(6)
                    .position(lay.dialCenter)
                DetailsLive(lay: lay)
                    .introPart(7)
                PrintSlot(u: lay.u)
                    .frame(width: lay.slot.width, height: lay.slot.height)
                    .flattened(pad: 8 * lay.u)
                    .introPart(7)
                    .position(x: lay.slot.midX, y: lay.slot.midY)
            }
            if real {
                RealStrap(t: themeStore.theme, lay: lay)
                    .introPart(8)
            } else {
                Strap(lay: lay)
                    .frame(width: lay.size.width, height: lay.size.height, alignment: .topLeading)
                    .drawingGroup()
                    .introPart(8)
            }
            // build 14: the mood's toppers and pins (static, flattened, never take taps); build 25: modelled + rendered
            if real {
                if themeStore.theme.mood != nil { RealTop(t: themeStore.theme, lay: lay).introPart(10) }
            } else {
                MoodTop(lay: lay)
                    .drawingGroup()
                    .introPart(10)
            }
            if lay.deck != nil {
                // build 66: the Instant Deck (over the body's lower half and any mood pins there) + the new badge
                InstantDeck(lay: lay)
                    .introPart(5)
                DeckBadge(lay: lay)
                    .introPart(9)
            }
            // build 54: a showcase camera (chooser, Customize) always shows the PRO drawer closed
            if !showcase { ProDrawer(lay: lay) }
            if lay.deck == nil {
                DrawerHandle(u: lay.u)
                    .frame(width: lay.handle.width, height: lay.handle.height)
                    .introPart(7)
                    .position(x: lay.handle.midX, y: lay.handle.midY)
            }
            PrintStage(lay: lay)
        }
        .frame(width: lay.size.width, height: lay.size.height)
        .environment(\.layoutDirection, .leftToRight)
    }
}

// MARK: - shapes

/// The viewfinder window: a chunky rounded square whose sides bow out a little, like an old TV tube.
struct TVShape: InsettableShape {
    var radius: CGFloat = 0.24
    var bulge: CGFloat = 0.018
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let m: CGFloat = min(r.width, r.height)
        let b: CGFloat = m * bulge
        let c: CGFloat = max(0, m * radius - insetAmount * 0.3)
        let x0 = r.minX + b, x1 = r.maxX - b, y0 = r.minY + b, y1 = r.maxY - b
        var p = Path()
        p.move(to: CGPoint(x: x0 + c, y: y0))
        p.addQuadCurve(to: CGPoint(x: x1 - c, y: y0), control: CGPoint(x: r.midX, y: y0 - 2 * b))
        p.addQuadCurve(to: CGPoint(x: x1, y: y0 + c), control: CGPoint(x: x1, y: y0))
        p.addQuadCurve(to: CGPoint(x: x1, y: y1 - c), control: CGPoint(x: x1 + 2 * b, y: r.midY))
        p.addQuadCurve(to: CGPoint(x: x1 - c, y: y1), control: CGPoint(x: x1, y: y1))
        p.addQuadCurve(to: CGPoint(x: x0 + c, y: y1), control: CGPoint(x: r.midX, y: y1 + 2 * b))
        p.addQuadCurve(to: CGPoint(x: x0, y: y1 - c), control: CGPoint(x: x0, y: y1))
        p.addQuadCurve(to: CGPoint(x: x0, y: y0 + c), control: CGPoint(x: x0 - 2 * b, y: r.midY))
        p.addQuadCurve(to: CGPoint(x: x0 + c, y: y0), control: CGPoint(x: x0, y: y0))
        p.closeSubpath()
        return p
    }

    func inset(by amount: CGFloat) -> TVShape {
        var s = self
        s.insetAmount += amount
        return s
    }
}

/// Glossy soft plastic: base gradient, a broad top-left sheen, light edge on top, shaded edge below.
struct GlossPlastic<S: InsettableShape>: View {
    let shape: S
    let base: RGB
    var sheen: Double = 0.55
    var edge: CGFloat = 2.5

    var body: some View {
        let light = base.tone(0.30).color, mid = base.color, deep = base.tone(-0.18).color
        ZStack {
            shape.fill(LinearGradient(stops: [
                .init(color: light, location: 0), .init(color: mid, location: 0.45), .init(color: deep, location: 1),
            ], startPoint: UnitPoint(x: 0.3, y: 0), endPoint: UnitPoint(x: 0.7, y: 1)))
            shape.fill(RadialGradient(colors: [Color.white.opacity(sheen * 0.55), Color.white.opacity(0)],
                                      center: UnitPoint(x: 0.28, y: 0.18), startRadius: 0, endRadius: 140))
                .blendMode(.softLight)
            shape.inset(by: edge * 0.6)
                .stroke(LinearGradient(colors: [Color.white.opacity(sheen), Color.white.opacity(0)], startPoint: .top, endPoint: .center), lineWidth: edge)
                .blur(radius: edge * 0.35)
            shape.inset(by: edge * 0.5)
                .stroke(LinearGradient(colors: [Color.black.opacity(0), base.tone(-0.42).color.opacity(0.55)], startPoint: .center, endPoint: .bottom), lineWidth: edge)
                .blur(radius: edge * 0.4)
        }
        .compositingGroup()
    }
}

// MARK: - body

/// Soft light pool behind the camera and its contact shadow on the backdrop.
struct BackdropGlow: View {
    @EnvironmentObject var themeStore: ThemeStore
    @Environment(\.lahzaNoBackdrop) private var noBackdrop
    let lay: BodyLayout
    var body: some View {
        let b = lay.body
        let dark = true // build 15: the backdrop is always near-black
        ZStack(alignment: .topLeading) {
            // build 54: in the chooser the light pool is the chooser's own (this one's frame edge showed as a box)
            if !noBackdrop {
            RadialGradient(colors: [Color.white.opacity(dark ? 0.10 : 0.8), .clear], center: .center, startRadius: 0, endRadius: max(b.width, b.height) * 0.7)
                .frame(width: b.width * 1.8, height: b.height * 1.3)
                .position(x: b.midX, y: b.midY - b.height * 0.06)
            }
            Ellipse().fill((dark ? Color.black : Clay.shadow).opacity(dark ? 0.55 : 0.32))
                .frame(width: b.width * 0.9, height: 26 * lay.u)
                .blur(radius: 16 * lay.u)
                .position(x: b.midX + 10 * lay.u, y: b.maxY + 8 * lay.u)
        }
        .allowsHitTesting(false)
    }
}

/// Body: cream rim (the shell's thickness, seen on the left and bottom), glossy faceplate, deep shadow,
/// and the recess the viewfinder sits in.
struct CameraShell: View {
    /// Observed so the part redraws the moment the colourway changes (intro pick, Customize).
    @EnvironmentObject var themeStore: ThemeStore
    let lay: BodyLayout

    var body: some View {
        let t = themeStore.theme
        let b = lay.body, u = lay.u, r = lay.corner, tr = lay.trim
        let shell = RoundedRectangle(cornerRadius: r + tr, style: .continuous)
        let face = RoundedRectangle(cornerRadius: r, style: .continuous)
        ZStack(alignment: .topLeading) {
            // drop shadow + contact shadow
            shell.fill(Clay.shadow.opacity(0.30))
                .frame(width: b.width, height: b.height)
                .blur(radius: 22 * u)
                .offset(x: b.minX, y: b.minY + 20 * u)
            shell.fill(Clay.shadow.opacity(0.25))
                .frame(width: b.width, height: b.height)
                .blur(radius: 5 * u)
                .offset(x: b.minX, y: b.minY + 6 * u)
            // the rim: a cream band all around, thicker on the left and the bottom
            GlossPlastic(shape: shell, base: t.rgb(.trim), sheen: 0.7, edge: 3 * u)
                .frame(width: b.width + 1.6 * tr, height: b.height + 1.4 * tr)
                .offset(x: b.minX - 0.8 * tr, y: b.minY - 0.15 * tr)
            shell.fill(LinearGradient(colors: [Color.black.opacity(0.0), t.rgb(.trim).tone(-0.3).color.opacity(0.45)], startPoint: .top, endPoint: .bottom))
                .frame(width: b.width + 1.6 * tr, height: b.height + 1.4 * tr)
                .offset(x: b.minX - 0.8 * tr, y: b.minY - 0.15 * tr)
                .opacity(0.35)
            // faceplate
            GlossPlastic(shape: face, base: t.rgb(.body), sheen: 0.6, edge: 4 * u)
                .frame(width: b.width, height: b.height)
                .offset(x: b.minX, y: b.minY)
            // inner rim highlight on the face edge
            face.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.55), Color.white.opacity(0.0), t.darker(.body).opacity(0.35)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.4 * u)
                .frame(width: b.width, height: b.height)
                .offset(x: b.minX, y: b.minY)
            // the viewfinder recess: the window sits into the body
            TVShape().fill(t.darker(.body).opacity(0.85))
                .frame(width: lay.window.width + 8 * u, height: lay.window.height + 8 * u)
                .blur(radius: 7 * u)
                .offset(x: lay.window.minX - 2 * u, y: lay.window.minY + 4 * u)
            TVShape().stroke(Color.white.opacity(0.45), lineWidth: 2 * u)
                .frame(width: lay.window.width + 10 * u, height: lay.window.height + 10 * u)
                .blur(radius: 1.5 * u)
                .mask(LinearGradient(colors: [.clear, .white], startPoint: .center, endPoint: .bottom))
                .offset(x: lay.window.minX - 5 * u, y: lay.window.minY - 1 * u)
            // print slot recess
            Capsule().fill(t.darker(.body).opacity(0.7))
                .frame(width: lay.slot.width + 6 * u, height: lay.slot.height + 6 * u)
                .blur(radius: 5 * u)
                .offset(x: lay.slot.minX - 3 * u, y: lay.slot.minY + 2 * u)
            // the flash block's foot: a trim collar where the block meets the top edge, so it reads as one part
            Capsule().fill(LinearGradient(colors: [t.rgb(.trim).tone(0.3).color, t.rgb(.trim).tone(-0.12).color], startPoint: .top, endPoint: .bottom))
                .frame(width: lay.flash.width * 1.12, height: 7 * u)
                .shadow(color: Clay.shadow.opacity(0.25), radius: 1.5 * u, y: 1.5 * u)
                .offset(x: lay.flash.midX - lay.flash.width * 0.56, y: b.minY - 3.5 * u)
        }
        .allowsHitTesting(false)
    }
}

/// Flash: a tall chunky block standing up from the top edge. Tap for off / auto / on.
struct FlashBlock: View {
    /// Observed so the part redraws the moment the colourway changes (intro pick, Customize).
    @EnvironmentObject var themeStore: ThemeStore
    let lay: BodyLayout
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let t = themeStore.theme
        let u = lay.u, f = lay.flash
        let on = engine.flash != .off
        let blockShape = RoundedRectangle(cornerRadius: f.width * 0.2, style: .continuous)
        // the part of the block above the body's top edge is the only part that shows
        let lift: CGFloat = max(0, lay.body.minY - f.minY)
        // the visible face runs from the block's top to the trim collar on the body's edge (3.5 u above it):
        // the flash window takes its top, the state chip sits centred in the rest, clear of the collar
        let winTop: CGFloat = f.height * 0.06
        let winH: CGFloat = min(f.height * 0.10, lift * 0.24)
        let winBottom: CGFloat = winTop + winH
        let faceBottom: CGFloat = lift - 5.5 * u
        let band: CGFloat = max(12 * u, faceBottom - winBottom - 2 * u)
        let chipH: CGFloat = min(19 * u, band)
        let chipY: CGFloat = winBottom + 2 * u + band / 2
        Button { model.tapFlash() } label: {
            if RealSkin.on(t) {
                ZStack(alignment: .top) {
                    // rendered housing (the part above the body's top edge), lamp glow when on
                    RealPart(t: t, name: "flash", size: CGSize(width: 0.29 * lay.body.width, height: RealSkin.flashH(t) * lay.body.width))
                        .offset(y: -0.045 * lay.body.width)
                    if on {
                        RoundedRectangle(cornerRadius: 2 * u).fill(Color(red: 1, green: 0.96, blue: 0.85).opacity(0.85))
                            .frame(width: f.width * 0.64, height: 0.05 * lay.body.width)
                            .blur(radius: 2 * u)
                            .shadow(color: Color(red: 1, green: 0.9, blue: 0.6), radius: 8)
                            .offset(x: 0.006 * lay.body.width, y: 0.0225 * lay.body.width)
                    }
                    FlashStateChip(mode: engine.flash == .auto ? 2 : (on ? 1 : 0), u: u, chip: min(15 * u, chipH),
                                   fill: Color.black.opacity(0.55), glyph: Color.white.opacity(0.9))
                        .rotationEffect(.degrees(model.iconAngle))
                        .offset(y: 0.098 * lay.body.width)
                }
                .frame(width: f.width, height: f.height)
            } else {
            ZStack(alignment: .top) {
                // block shadow on the body
                blockShape.fill(Clay.shadow.opacity(0.25)).blur(radius: 4 * u).offset(x: 4 * u, y: 6 * u)
                GlossPlastic(shape: blockShape, base: t.rgb(.flash), sheen: 0.7, edge: 3 * u)
                // stepped top lip (the head leans forward like the mockup)
                GlossPlastic(shape: RoundedRectangle(cornerRadius: f.width * 0.16, style: .continuous), base: t.rgb(.flash).tone(0.08), sheen: 0.8, edge: 2.5 * u)
                    .frame(width: f.width * 1.08, height: f.height * 0.34)
                    .offset(x: f.width * 0.06, y: -1 * u)
                // flash window
                RoundedRectangle(cornerRadius: 5 * u, style: .continuous)
                    .fill(on ? LinearGradient(colors: [Color.white, Color(red: 1, green: 0.95, blue: 0.78)], startPoint: .top, endPoint: .bottom)
                             : LinearGradient(colors: [t.rgb(.flash).tone(0.5).color, t.rgb(.flash).tone(-0.1).color], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 5 * u, style: .continuous).strokeBorder(Color.white.opacity(0.7), lineWidth: 1))
                    .frame(width: f.width * 0.66, height: winH)
                    .shadow(color: on ? Color(red: 1, green: 0.9, blue: 0.5) : .clear, radius: 8)
                    .offset(x: f.width * 0.05, y: winTop)
                // flash state, on the visible face of the block (between the flash window and the body edge):
                // a high-contrast chip, bolt = on, bolt + A = auto, slashed bolt = off
                FlashStateChip(mode: engine.flash == .auto ? 2 : (on ? 1 : 0), u: u, chip: chipH,
                               fill: t.ink(on: .flash), glyph: t.rgb(.flash).luma > 0.55 ? Color.white : Color(red: 0.31, green: 0.24, blue: 0.22))
                    .rotationEffect(.degrees(model.iconAngle))
                    .offset(x: f.width * 0.03, y: chipY - chipH / 2)
            }
            .frame(width: f.width, height: f.height)
            .flattened(pad: 14 * u)
            }
        }
        .buttonStyle(PressStyle(depth: (RealSkin.on(t) ? 1.5 : 4) * lay.u))
        .accessibilityIdentifier("btn.flash")
        .accessibilityLabel(L("a11y.flash"))
        .accessibilityValue(flashValue)
        .position(x: f.midX, y: f.midY)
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
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.45), value: configuration.isPressed)
    }
}

/// A physical push: the part sinks into the body (moves down, squashes, loses its shadow).
struct PressStyle: ButtonStyle {
    var depth: CGFloat = 3
    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        configuration.label
            .scaleEffect(x: down ? 0.95 : 1, y: down ? 0.9 : 1, anchor: .bottom)
            .offset(y: down ? depth : 0)
            .brightness(down ? -0.04 : 0)
            .animation(.spring(response: 0.16, dampingFraction: 0.42), value: down)
            .onChange(of: down) { _, d in if d { Feedback.shared.play(.button, intensity: 0.5) } }
    }
}

/// A tiny recording lamp in the top-left corner of the faceplate (+ the self-timer badge).
struct RecLampBadge: View {
    let lay: BodyLayout
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var engine: CameraEngine

    var body: some View {
        let u = lay.u
        // the self-timer shows on its own mini button now; the lamp only lights while recording
        HStack(spacing: 5 * u) {
            if engine.isRecording { RecLamp(u: u) }
        }
        .position(x: lay.lamp.x, y: lay.lamp.y)
    }
}

struct RecLamp: View {
    let u: CGFloat
    @EnvironmentObject var engine: CameraEngine
    @State private var pulse = false

    var body: some View {
        let on = engine.isRecording
        Circle()
            .fill(RadialGradient(colors: on ? [Color(red: 1, green: 0.6, blue: 0.55), Clay.rec] : [Color.white.opacity(0.55), Color.black.opacity(0.18)],
                                 center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 6 * u))
            .overlay(Circle().strokeBorder(Color.black.opacity(0.12), lineWidth: 1))
            .frame(width: 10 * u, height: 10 * u)
            .shadow(color: on ? Clay.rec : .clear, radius: pulse ? 7 : 2)
            .onChange(of: on) { _, v in
                if v { withAnimation(.easeInOut(duration: 0.6).repeatForever()) { pulse = true } } else { withAnimation(.linear(duration: 0)) { pulse = false } }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("led.rec")
            .accessibilityLabel(L("a11y.recLamp"))
            .accessibilityValue(on ? "On" : "Off")
    }
}

/// Big shutter: a raised glossy cream push button in a recess moulded into the body.
/// Press: it sinks with real travel; in video mode a small red dot marks it, glowing while recording.
struct ShutterButton: View {
    /// Observed so the part redraws the moment the colourway changes (intro pick, Customize).
    @EnvironmentObject var themeStore: ThemeStore
    let d: CGFloat
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @State private var recPulse = false

    var body: some View {
        let t = themeStore.theme
        let down = model.shutterDown
        let video = engine.mode == .video
        let cap: CGFloat = d * 0.66
        let collar: CGFloat = d * 0.86
        let real = RealSkin.on(t)
        ZStack {
          if real {
            // rendered machined cap in an anodised knurled collar; pressed = the cap sunk 1.2 % W into the collar
            RealPart(t: t, name: down ? "shutter_down" : "shutter_up", size: CGSize(width: d * 0.44 / 0.29, height: d * 0.44 / 0.29))
                .offset(y: down ? 0.8 * u : 0)
            // a small specular glint that follows the phone's tilt
            RealGlint(d: cap)
            if video {
                Circle().fill(RadialGradient(colors: [Color(red: 0.95, green: 0.45, blue: 0.4), Color(red: 0.62, green: 0.1, blue: 0.08)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: cap * 0.12))
                    .frame(width: cap * (engine.isRecording ? 0.18 : 0.14), height: cap * (engine.isRecording ? 0.18 : 0.14))
                    .shadow(color: engine.isRecording ? Clay.rec : .clear, radius: recPulse ? 8 : 2)
                    .offset(y: down ? 0.8 * u : 0)
            }
            if let c = model.countdown {
                Text(verbatim: "\(c)").font(.system(size: cap * 0.3, weight: .semibold, design: .monospaced)).foregroundStyle(Color.black.opacity(0.7))
            }
          } else {
            // recess in the body
            Circle().fill(RadialGradient(colors: [t.darker(.body), t.deep(.body)], center: UnitPoint(x: 0.5, y: 0.35), startRadius: 0, endRadius: d * 0.5))
                .frame(width: d, height: d)
            Circle().stroke(Color.black.opacity(0.28), lineWidth: 4 * u).blur(radius: 3 * u).frame(width: d, height: d).clipShape(Circle())
            Circle().trim(from: 0.05, to: 0.45).stroke(Color.white.opacity(0.4), lineWidth: 1.5 * u)
                .frame(width: d - 2 * u, height: d - 2 * u)
            // collar
            GlossPlastic(shape: Circle(), base: t.rgb(.shutter).tone(-0.06), sheen: 0.6, edge: 2.5 * u)
                .frame(width: collar, height: collar)
                .shadow(color: Clay.shadow.opacity(0.35), radius: 3 * u, y: 3 * u)
            Circle().fill(t.rgb(.shutter).tone(-0.3).color.opacity(0.6)).frame(width: cap + 6 * u, height: cap + 6 * u).blur(radius: 2 * u)
            // the cap (build 14: Love, Royal and Funny moods have their own heart / gem / googly-face cap)
            ZStack {
                if let m = t.mood, MoodCap.has(m) {
                    MoodCap(mood: m, t: t, cap: cap, u: u)
                } else {
                    Circle().fill(RadialGradient(colors: [t.rgb(.shutter).tone(0.5).color, t.color(.shutter), t.rgb(.shutter).tone(-0.14).color],
                                                 center: UnitPoint(x: 0.38, y: 0.3), startRadius: 0, endRadius: cap * 0.62))
                    Circle().trim(from: 0.55, to: 0.85).stroke(Color.white.opacity(0.85), style: StrokeStyle(lineWidth: 2 * u, lineCap: .round))
                        .rotationEffect(.degrees(-20)).padding(cap * 0.1).blur(radius: 0.6)
                    Ellipse().fill(Color.white.opacity(0.55)).frame(width: cap * 0.32, height: cap * 0.16).blur(radius: 3 * u)
                        .offset(x: -cap * 0.14, y: -cap * 0.22)
                }
                if video {
                    Circle().fill(RadialGradient(colors: [Color(red: 1, green: 0.55, blue: 0.5), Clay.rec], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: cap * 0.12))
                        .frame(width: cap * (engine.isRecording ? 0.2 : 0.16), height: cap * (engine.isRecording ? 0.2 : 0.16))
                        .shadow(color: engine.isRecording ? Clay.rec : .clear, radius: recPulse ? 8 : 2)
                }
                if let c = model.countdown {
                    Text(verbatim: "\(c)").font(Clay.font(cap * 0.36, .heavy)).foregroundStyle(t.deep(.body))
                }
            }
            .frame(width: cap, height: cap)
            .shadow(color: Clay.shadow.opacity(down ? 0.12 : 0.45), radius: down ? 1 : 5 * u, y: down ? 1 : 6 * u)
            .scaleEffect(down ? 0.93 : 1)
            .offset(y: down ? 4 * u : 0)
          }
        }
        .frame(width: d, height: d)
        .contentShape(Circle())
        .animation(.spring(response: 0.14, dampingFraction: 0.45), value: down)
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in model.pressShutter() }
            .onEnded { v in
                let inside = hypot(v.location.x - d / 2, v.location.y - d / 2) < d * 0.75
                model.releaseShutter(fire: inside)
            })
        .onChange(of: engine.isRecording) { _, r in
            if r { withAnimation(.easeInOut(duration: 0.55).repeatForever()) { recPulse = true } } else { withAnimation(.linear(duration: 0)) { recPulse = false } }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("btn.shutter")
        .accessibilityLabel(video ? (engine.isRecording ? L("a11y.stop") : L("a11y.record")) : L("a11y.shutter"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.fireShutter() }
    }
}

/// Round button (left of the face): a little stack of prints, opens the album.
struct AlbumButton: View {
    /// Observed so the part redraws the moment the colourway changes (intro pick, Customize).
    @EnvironmentObject var themeStore: ThemeStore
    let d: CGFloat
    let u: CGFloat
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var roll: RollStore

    var body: some View {
        let t = themeStore.theme
        Button {
            MainLag.shared.mark("roll")
            model.feel.play(.printSlide)
            model.showRoll = true
        } label: {
            ZStack {
              if RealSkin.on(t) {
                RealPart(t: t, name: "album", size: CGSize(width: d * 0.22 / 0.115, height: d * 0.22 / 0.115))
              } else {
                Circle().fill(t.darker(.body).opacity(0.6)).frame(width: d + 5 * u, height: d + 5 * u).blur(radius: 1.5 * u)
                GlossPlastic(shape: Circle(), base: t.rgb(.buttons), sheen: 0.7, edge: 2 * u)
                    .shadow(color: Clay.shadow.opacity(0.35), radius: 2.5 * u, y: 3 * u)
              }
                ZStack {
                    RoundedRectangle(cornerRadius: 1.5 * u).fill(t.rgb(.trim).tone(-0.1).color).frame(width: d * 0.36, height: d * 0.42).rotationEffect(.degrees(-12))
                    MiniPrint(image: roll.items.first(where: { !TimeCapsule.sealed($0) && $0.strip != true }).flatMap { roll.thumbnail($0) }, w: d * 0.36).rotationEffect(.degrees(6))
                }
                .shadow(color: .black.opacity(0.15), radius: 1, y: 1)
                .rotationEffect(.degrees(model.iconAngle))
            }
            .frame(width: d, height: d)
        }
        .buttonStyle(PressStyle(depth: 2.5 * u))
        .overlay(alignment: .topTrailing) {
            if !roll.items.isEmpty {
                let real = RealSkin.on(t)
                Text(verbatim: "\(min(roll.items.count, 99))")
                    .font(real ? .system(size: 7.5 * u, weight: .semibold) : Clay.font(8.5 * u, .heavy)).foregroundStyle(Color.white).monospacedDigit()
                    .frame(minWidth: (real ? 13 : 15) * u, minHeight: (real ? 13 : 15) * u)
                    .background(Circle().fill(real ? Color(white: 0.1) : t.darker(.body)))
                    .overlay(Circle().strokeBorder(real ? Color.white.opacity(0.35) : Color.white, lineWidth: real ? 0.7 : 1.2))
                    // inside the button's top-right, clear of the seam line above it (owner, build 10)
                    .offset(x: 1 * u, y: 1 * u)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityIdentifier("btn.roll")
        .accessibilityLabel(L("a11y.roll"))
        .accessibilityValue("\(model.frameCount)")
    }
}

struct MiniPrint: View {
    let image: UIImage?
    let w: CGFloat
    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Color(red: 0.85, green: 0.82, blue: 0.78)
                if let i = image { Image(uiImage: i).resizable().scaledToFill() }
            }
            .frame(width: w * 0.84, height: w * 0.84)
            .clipped()
            .padding(.top, w * 0.08)
            Spacer(minLength: 0)
        }
        .frame(width: w, height: w * 1.17)
        .background(RoundedRectangle(cornerRadius: 1.5).fill(Color.white))
    }
}

/// Pill switch (right of the face): back camera <-> selfie. The track carries the "switch camera" arrows,
/// the sliding knob shows which camera is live (camera = back, person = selfie).
struct SelfieSwitch: View {
    /// Observed so the part redraws the moment the colourway changes (intro pick, Customize).
    @EnvironmentObject var themeStore: ThemeStore
    let size: CGSize
    @EnvironmentObject var model: AppModel

    var body: some View {
        let t = themeStore.theme
        let on = model.isFront
        let h = size.height
        Button { model.flipCamera() } label: {
            if RealSkin.on(t) {
                ZStack {
                    RealPart(t: t, name: "fliptrack", size: CGSize(width: size.width * 0.30 / 0.19, height: size.height * 0.20 / 0.095))
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: h * 0.28, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .rotationEffect(.degrees(model.iconAngle))
                        .frame(width: size.width - h, height: h)
                        .frame(width: size.width, alignment: on ? .leading : .trailing)
                    ZStack {
                        RealPart(t: t, name: "flipknob", size: CGSize(width: h * 0.14 / 0.095, height: h * 0.14 / 0.095))
                        Image(systemName: on ? "person.fill" : "camera.fill")
                            .font(.system(size: h * 0.26, weight: .medium))
                            .foregroundStyle(Color.black.opacity(0.6))
                            .rotationEffect(.degrees(model.iconAngle))
                    }
                    .frame(width: h, height: h)
                    .frame(width: size.width, alignment: on ? .trailing : .leading)
                }
                .frame(width: size.width, height: h)
                .animation(.spring(response: 0.22, dampingFraction: 0.7), value: on)
            } else {
            ZStack {
                Capsule().fill(t.darker(.body).opacity(0.6)).frame(width: size.width + 4, height: h + 4).blur(radius: 1.5)
                GlossPlastic(shape: Capsule(), base: t.rgb(.buttons), sheen: 0.7, edge: 2)
                    .overlay(Capsule().inset(by: 2).stroke(Color.black.opacity(0.12), lineWidth: 2).blur(radius: 1.5).offset(y: 1).clipShape(Capsule()))
                // the free end of the track: switch-camera arrows
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: h * 0.34, weight: .heavy))
                    .foregroundStyle(t.ink(on: .buttons).opacity(0.75))
                    .rotationEffect(.degrees(model.iconAngle))
                    .frame(width: size.width - h, height: h)
                    .frame(maxWidth: .infinity, alignment: on ? .leading : .trailing)
                    .padding(.horizontal, 2)
                ZStack {
                    GlossPlastic(shape: Circle(), base: t.rgb(.trim), sheen: 0.9, edge: 1.5)
                    Image(systemName: on ? "person.fill" : "camera.fill")
                        .font(.system(size: h * 0.34, weight: .bold))
                        .foregroundStyle(Clay.bodyInk.opacity(0.85))
                        .rotationEffect(.degrees(model.iconAngle))
                }
                .frame(width: h - 6, height: h - 6)
                .padding(3)
                .shadow(color: Clay.shadow.opacity(0.35), radius: 2, y: 2)
                .frame(maxWidth: .infinity, alignment: on ? .trailing : .leading)
            }
            .frame(width: size.width, height: h)
            .animation(.spring(response: 0.26, dampingFraction: 0.55), value: on)
            }
        }
        .buttonStyle(PressStyle(depth: 2))
        .opacity(model.frontIndex == nil ? 0.5 : 1)
        .accessibilityIdentifier("toggle.flip")
        .accessibilityLabel(L("a11y.flip"))
        .accessibilityValue(on ? L("flip.selfie") : L("flip.back"))
    }
}

/// Build 55 (owner): photo / video on the body, a two-position slide switch built from the same parts as the
/// selfie switch (the camera's own rendered track and knob on real bodies, gloss plastic in the body's colours on
/// drawn ones). Camera glyph on the left, video glyph on the right; the knob carries the live mode (a red dot in
/// video). Tapping it goes through AppModel.setMode (feel + the non-blocking engine switch). Locked while recording.
struct BodyModeSwitch: View {
    @EnvironmentObject var themeStore: ThemeStore
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var engine: CameraEngine
    @Environment(\.lahzaShowcase) private var showcase
    let size: CGSize

    var body: some View {
        let t = themeStore.theme
        let video = engine.mode == .video
        let h = size.height
        let real = RealSkin.on(t)
        ZStack {
            if real {
                RealPart(t: t, name: "fliptrack", size: CGSize(width: size.width * 0.30 / 0.19, height: h * 0.20 / 0.095))
            } else {
                Capsule().fill(t.darker(.body).opacity(0.6)).frame(width: size.width + 4, height: h + 4).blur(radius: 1.5)
                GlossPlastic(shape: Capsule(), base: t.rgb(.buttons), sheen: 0.7, edge: 2)
                    .overlay(Capsule().inset(by: 2).stroke(Color.black.opacity(0.12), lineWidth: 2).blur(radius: 1.5).offset(y: 1).clipShape(Capsule()))
            }
            // the free end shows the other mode, engraved into the track
            Image(systemName: video ? "camera.fill" : "video.fill")
                .font(.system(size: h * 0.30, weight: real ? .medium : .heavy))
                .foregroundStyle(real ? Color.white.opacity(0.55) : t.ink(on: .buttons).opacity(0.7))
                .rotationEffect(.degrees(model.iconAngle))
                .frame(width: size.width - h, height: h)
                .frame(width: size.width, alignment: video ? .leading : .trailing)
            ZStack {
                if real {
                    RealPart(t: t, name: "flipknob", size: CGSize(width: h * 0.14 / 0.095, height: h * 0.14 / 0.095))
                } else {
                    GlossPlastic(shape: Circle(), base: t.rgb(.trim), sheen: 0.9, edge: 1.5)
                        .padding(3)
                        .shadow(color: Clay.shadow.opacity(0.35), radius: 2, y: 2)
                }
                Image(systemName: video ? "video.fill" : "camera.fill")
                    .font(.system(size: h * 0.27, weight: .bold))
                    .foregroundStyle(real ? Color.black.opacity(0.6) : Clay.bodyInk.opacity(0.85))
                    .rotationEffect(.degrees(model.iconAngle))
                if video {
                    Circle().fill(Color(red: 0.93, green: 0.16, blue: 0.14))
                        .frame(width: h * 0.16, height: h * 0.16)
                        .overlay(Circle().stroke(Color.white.opacity(0.7), lineWidth: 0.8))
                        .offset(x: h * 0.24, y: -h * 0.24)
                }
            }
            .frame(width: h, height: h)
            .frame(width: size.width, alignment: video ? .trailing : .leading)
        }
        .frame(width: size.width, height: h)
        .animation(.spring(response: 0.24, dampingFraction: 0.68), value: video)
        .opacity(engine.isRecording ? 0.55 : 1)
        // 44 pt hit target round the drawn switch
        .frame(width: max(44, size.width), height: max(44, h))
        .contentShape(Rectangle())
        .onTapGesture { toggle() }
        .allowsHitTesting(!showcase)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("switch.capture")
        .accessibilityLabel(video ? L("mode.video") : L("mode.photo"))
        .accessibilityValue(video ? L("mode.video") : L("mode.photo"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { toggle() }
    }

    private func toggle() {
        guard !engine.isRecording else { model.feel.play(.error); return }
        MainLag.shared.mark("toggle")
        model.setMode(engine.mode == .video ? .photo : .video)
    }
}

/// Look dial: a big knurled cream dial with weather-style marks; turn it (or tap a side) for the next look.
struct LookDial: View {
    /// Observed so the part redraws the moment the colourway changes (intro pick, Customize).
    @EnvironmentObject var themeStore: ThemeStore
    let d: CGFloat
    let u: CGFloat
    @EnvironmentObject var model: AppModel

    var body: some View {
        let t = themeStore.theme
        let real = RealSkin.on(t)
        ZStack {
          if real {
            // rendered knurled aluminium wheel; the look marks are engraved on top and turn with it
            RealPart(t: t, name: "dial", size: CGSize(width: d * 0.38 / 0.235, height: d * 0.38 / 0.235))
            RealDialMarks(rotor: model.lookRotor, count: model.visibleLooks.count, d: d, marks: model.visibleLooks.map { LookTint.mark($0.id) },
                          ink: t.id == "night" ? Color(white: 0.12) : Color(white: 0.1))
          } else {
            // the dial's side (its thickness) and its shadow on the body
            Circle().fill(Clay.shadow.opacity(0.35)).frame(width: d, height: d).offset(x: 3 * u, y: 7 * u).blur(radius: 4 * u)
            Circle().fill(t.rgb(.dial).tone(-0.28).color).frame(width: d, height: d).offset(y: 4.5 * u)
            DialFace(rotor: model.lookRotor, count: model.visibleLooks.count, d: d, u: u, base: t.rgb(.dial), marks: model.visibleLooks.map { LookTint.mark($0.id) })
                .frame(width: d, height: d)
            // pointer above, and a small one on the side like the mockup
            Triangle().fill(t.rgb(.trim).tone(0.4).color).frame(width: 9 * u, height: 7 * u)
                .shadow(color: Clay.shadow.opacity(0.3), radius: 1, y: 1)
                .offset(y: -d / 2 - 8 * u)
            Triangle().fill(t.rgb(.trim).tone(0.4).color).frame(width: 6 * u, height: 5 * u)
                .rotationEffect(.degrees(-90))
                .offset(x: -d / 2 - 8 * u)
          }
        }
        .frame(width: d, height: d)
        .rotary(model.lookRotor, degPerStep: 360.0 / Double(max(model.visibleLooks.count, 8)), size: d)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("dial.look")
        .accessibilityLabel(L("control.look"))
        .accessibilityValue(model.look.name)
        .overlay(alignment: .bottom) {
            Text(verbatim: real ? model.look.name.uppercased() : model.look.name)
                .font(real ? .system(size: 7.5 * u, weight: .semibold) : Clay.font(9.5 * u, .heavy))
                .tracking(real ? 1.4 * u : 0)
                .foregroundStyle(real ? RealSkin.ink(t).opacity(0.75) : t.ink(on: .body).opacity(0.85))
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(width: d * 1.3)
                // clear of the dial's knurled edge and its side (owner, build 10: "Natural" touched the dial)
                .offset(y: 22 * u)
                .opacity(model.drawerOpen ? 0 : 1)
                .accessibilityIdentifier("label.look")
                .allowsHitTesting(false)
        }
    }
}

/// A representative colour and mark for each look.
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
        case "natural": return Color(red: 0.94, green: 0.90, blue: 0.80)
        case "fireside": return Color(red: 0.80, green: 0.25, blue: 0.22)
        case "pumpkin_night": return Color(red: 0.96, green: 0.52, blue: 0.14)
        case "lantern_glow": return Color(red: 0.88, green: 0.72, blue: 0.38)
        case "frosting": return Color(red: 1.0, green: 0.62, blue: 0.78)
        case "crayon_pop": return Color(red: 1.0, green: 0.45, blue: 0.3)
        case "honor_roll": return Color(red: 0.91, green: 0.76, blue: 0.35)
        case "rose_glow": return Color(red: 0.95, green: 0.55, blue: 0.62)
        case "eid_morning": return Color(red: 0.35, green: 0.75, blue: 0.58)
        case "veil": return Color(red: 0.95, green: 0.82, blue: 0.78)
        case "midnight_spark": return Color(red: 0.95, green: 0.78, blue: 0.3)
        default: return Color(red: 0.80, green: 0.62, blue: 0.85)
        }
    }

    static func mark(_ id: String) -> String {
        switch id {
        case "natural": return "sun.max"
        case "baghdad_dusk": return "sunset"
        case "desert_gold": return "sun.haze"
        case "tigris_night": return "moon.stars"
        case "silver60": return "circle.lefthalf.filled"
        case "souq_brass": return "flame"
        case "palm_grove": return "leaf"
        case "basra_haze": return "cloud.sun"
        case "fireside": return "snowflake"
        case "pumpkin_night": return "moon.haze"
        case "lantern_glow": return "moon.stars.fill"
        case "frosting": return "birthday.cake"
        case "crayon_pop": return "pencil.and.scribble"
        case "honor_roll": return "graduationcap"
        case "rose_glow": return "suit.heart"
        case "eid_morning": return "sun.horizon"
        case "veil": return "heart"
        case "midnight_spark": return "sparkles"
        default: return "sparkles"
        }
    }
}

struct DialFace: View {
    @ObservedObject var rotor: DetentRotor
    let count: Int
    let d: CGFloat
    let u: CGFloat
    let base: RGB
    let marks: [String]

    var body: some View {
        let n = max(1, count)
        let step = 360.0 / Double(max(n, 8))
        ZStack {
            // knurled rim
            Circle().fill(base.tone(-0.12).color)
            ForEach(0..<48, id: \.self) { k in
                Capsule().fill(base.tone(0.35).color.opacity(0.9))
                    .frame(width: 1.6 * u, height: d * 0.07)
                    .offset(y: -d / 2 + d * 0.035)
                    .rotationEffect(.degrees(Double(k) * 7.5))
            }
            Circle().fill(RadialGradient(colors: [base.tone(0.45).color, base.color, base.tone(-0.1).color],
                                         center: UnitPoint(x: 0.36, y: 0.3), startRadius: 0, endRadius: d * 0.5))
                .padding(d * 0.075)
            Circle().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.8), Color.black.opacity(0.12)], startPoint: .top, endPoint: .bottom), lineWidth: 1.2 * u)
                .padding(d * 0.075)
            // build 27 (owner: the icons must be ordered so you know what you pick): one icon per look, evenly
            // spaced with a tick each; the look under the pointer is large and full strength, neighbours fade
            DialIconRing(rotor: rotor, count: count, d: d, marks: marks, ink: Color(red: 0.31, green: 0.24, blue: 0.22), radius: 0.27, tickRadius: 0.385)
                .rotationEffect(.degrees(-rotor.position * step))
            Circle().fill(RadialGradient(colors: [base.tone(0.4).color, base.tone(-0.06).color],
                                         center: UnitPoint(x: 0.38, y: 0.32), startRadius: 0, endRadius: d * 0.1))
                .frame(width: d * 0.2, height: d * 0.2)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.12), lineWidth: 0.8))
                .shadow(color: Color.black.opacity(0.18), radius: 1.5 * u, y: 1 * u)
        }
        .rotationEffect(.degrees(rotor.position * step))
    }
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

/// The print slot: a wide glossy lip around a dark opening. Tap it to open the album.
struct PrintSlot: View {
    /// Observed so the part redraws the moment the colourway changes (intro pick, Customize).
    @EnvironmentObject var themeStore: ThemeStore
    let u: CGFloat
    @EnvironmentObject var model: AppModel

    var body: some View {
        let t = themeStore.theme
        GeometryReader { g in
            let h = g.size.height, w = g.size.width
            ZStack {
              if RealSkin.on(t) {
                Color.clear
              } else {
                GlossPlastic(shape: Capsule(), base: t.rgb(.bezel), sheen: 0.75, edge: 3 * u)
                    .shadow(color: Clay.shadow.opacity(0.35), radius: 4 * u, y: 4 * u)
                Capsule().fill(LinearGradient(colors: [Color(red: 0.10, green: 0.08, blue: 0.09), Color(red: 0.26, green: 0.20, blue: 0.20)],
                                              startPoint: .top, endPoint: .bottom))
                    .frame(width: w * 0.78, height: h * 0.32)
                    .overlay(Capsule().stroke(t.rgb(.bezel).tone(-0.35).color, lineWidth: 1.5))
                    .offset(y: h * 0.06)
                Capsule().trim(from: 0.55, to: 0.95).stroke(Color.white.opacity(0.35), lineWidth: 1.2)
                    .frame(width: w * 0.78, height: h * 0.32).offset(y: h * 0.06)
              }
            }
        }
        .contentShape(Capsule())
        .onTapGesture { MainLag.shared.mark("roll"); model.feel.play(.albumOpen); model.showRoll = true }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("slot.print")
        .accessibilityLabel(Text(verbatim: "Album")) // launch build: VoiceOver
        .accessibilityHint(Text(verbatim: "Opens your prints"))
        .accessibilityAddTraits(.isButton)
    }
}

/// The pro drawer's pull tab: a wide cream tab with a grip and a "PRO" label, right above the print slot,
/// so it can't be mistaken for the round album button. Drag up or tap to open, down or tap to close.
struct DrawerHandle: View {
    /// Observed so the part redraws the moment the colourway changes (intro pick, Customize).
    @EnvironmentObject var themeStore: ThemeStore
    let u: CGFloat
    @EnvironmentObject var model: AppModel

    var body: some View {
        let t = themeStore.theme
        GeometryReader { g in
            let h = g.size.height
            if RealSkin.on(t) {
                RealTab(t: t, open: model.drawerOpen, u: u)
            } else {
            ZStack {
                GlossPlastic(shape: RoundedRectangle(cornerRadius: h * 0.42, style: .continuous), base: t.rgb(.trim), sheen: 0.8, edge: 1.5 * u)
                    .shadow(color: Clay.shadow.opacity(0.35), radius: 2 * u, y: 2 * u)
                HStack(spacing: 5 * u) {
                    Image(systemName: model.drawerOpen ? "chevron.down" : "chevron.up")
                        .font(.system(size: h * 0.36, weight: .heavy))
                    Text(verbatim: L("drawer.tab"))
                        .font(Clay.font(h * 0.40, .heavy))
                        .lineLimit(1).minimumScaleFactor(0.6)
                    // grip ridges
                    VStack(spacing: 2 * u) {
                        ForEach(0..<3, id: \.self) { _ in Capsule().fill(Clay.bodyInk.opacity(0.25)).frame(width: 10 * u, height: 1.6 * u) }
                    }
                }
                .foregroundStyle(Clay.bodyInk.opacity(0.85))
                .padding(.horizontal, 8 * u)
            }
            }
        }
        .contentShape(Rectangle().inset(by: -6 * u))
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

/// Braided cream rope strap from a metal ring on the left side. It hangs down beside the body and never
/// crosses the print slot.
struct Strap: View {
    let lay: BodyLayout
    var body: some View {
        let u = lay.u, b = lay.body
        let lug = lay.lug
        // the loop ends inside the body's height: nothing hangs below the camera
        let bottomY: CGFloat = lay.landscape ? b.maxY - 10 * u : b.maxY - 0.16 * b.width
        let outX: CGFloat = b.minX - max(14 * u, min(30 * u, b.minX - 4))
        let path = Path { p in
            p.move(to: CGPoint(x: lug.x - 1 * u, y: lug.y + 22 * u))
            p.addCurve(to: CGPoint(x: outX, y: (lug.y + bottomY) / 2 + 30 * u),
                       control1: CGPoint(x: lug.x - 10 * u, y: lug.y + 80 * u),
                       control2: CGPoint(x: outX - 4 * u, y: (lug.y + bottomY) / 2 - 40 * u))
            // the loop stays clear of the body edge (it overlapped it on device)
            p.addCurve(to: CGPoint(x: b.minX - 9 * u, y: bottomY),
                       control1: CGPoint(x: outX + 4 * u, y: bottomY - 50 * u),
                       control2: CGPoint(x: b.minX - 20 * u, y: bottomY - 6 * u))
            p.addCurve(to: CGPoint(x: b.minX - 6 * u, y: lug.y + 60 * u),
                       control1: CGPoint(x: b.minX - 3 * u, y: bottomY + 2 * u),
                       control2: CGPoint(x: b.minX - 4 * u, y: (lug.y + bottomY) / 2 + 60 * u))
        }
        let rope = Color(red: 0.95, green: 0.90, blue: 0.79)
        ZStack {
            path.stroke(Clay.shadow.opacity(0.25), style: StrokeStyle(lineWidth: 8 * u, lineCap: .round)).offset(x: 3 * u, y: 5 * u).blur(radius: 2.5 * u)
            path.stroke(Color(red: 0.80, green: 0.73, blue: 0.60), style: StrokeStyle(lineWidth: 7.5 * u, lineCap: .round))
            path.stroke(rope, style: StrokeStyle(lineWidth: 5.6 * u, lineCap: .round))
            path.stroke(Color(red: 0.78, green: 0.70, blue: 0.56).opacity(0.9),
                        style: StrokeStyle(lineWidth: 5.6 * u, lineCap: .butt, dash: [1.4 * u, 2.6 * u], dashPhase: 0))
            path.stroke(Color.white.opacity(0.65), style: StrokeStyle(lineWidth: 1.1 * u, lineCap: .round)).offset(x: -1.1 * u, y: -0.8 * u)
            // metal ring + crimp sleeve
            Circle().strokeBorder(LinearGradient(colors: [Color(white: 0.97), Color(white: 0.55), Color(white: 0.85)], startPoint: .top, endPoint: .bottom), lineWidth: 2.8 * u)
                .frame(width: 15 * u, height: 15 * u)
                .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
                .position(lug)
            RoundedRectangle(cornerRadius: 2.5 * u)
                .fill(LinearGradient(colors: [Color(white: 0.95), Color(white: 0.58), Color(white: 0.86)], startPoint: .leading, endPoint: .trailing))
                .frame(width: 9 * u, height: 17 * u)
                .shadow(color: .black.opacity(0.2), radius: 1, y: 1)
                .position(x: lug.x - 1 * u, y: lug.y + 16 * u)
        }
        .allowsHitTesting(false)
    }
}


/// The flash mode on the flash block: bolt = on, bolt + A = auto, slashed bolt = off. Big enough to read.
struct FlashStateChip: View {
    let mode: Int // 0 off, 1 on, 2 auto
    let u: CGFloat
    let chip: CGFloat
    let fill: Color
    let glyph: Color

    var body: some View {
        let fs: CGFloat = min(14 * u, chip * 0.74)
        HStack(spacing: 1.5 * u) {
            Image(systemName: mode == 0 ? "bolt.slash.fill" : "bolt.fill")
            if mode == 2 { Text(verbatim: "A") }
        }
        .font(.system(size: fs, weight: .semibold))
        .foregroundStyle(glyph)
        .padding(.horizontal, 5 * u)
        .frame(minWidth: chip * 1.25, minHeight: chip, maxHeight: chip)
        .background(Capsule().fill(fill.opacity(mode == 0 ? 0.78 : 0.92)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8))
        .accessibilityHidden(true)
    }
}


extension View {
    /// Flattens a part into one Metal-rendered layer that is redrawn only when the part changes, so its blurs,
    /// shadows and blend modes are not re-composited on every viewfinder frame (heat). `pad` keeps shadows whole.
    func flattened(pad: CGFloat = 0) -> some View {
        padding(pad).drawingGroup().padding(-pad)
    }
}


// MARK: - intro staging (build 14)

/// How far the intro has assembled the camera (parts with a higher stage are not there yet). 99 = whole camera.
struct IntroStageKey: EnvironmentKey { static let defaultValue = 99 }
extension EnvironmentValues {
    var introStage: Int {
        get { self[IntroStageKey.self] }
        set { self[IntroStageKey.self] = newValue }
    }
}

struct IntroPart: ViewModifier {
    @Environment(\.introStage) private var stage
    let n: Int
    func body(content: Content) -> some View {
        let shown = stage >= n
        content
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown ? 1 : 0.55)
            .offset(y: shown ? 0 : -40)
            .animation(.spring(response: 0.42, dampingFraction: 0.55), value: shown)
    }
}

extension View {
    /// A camera part that pops in at intro stage `n` (always shown outside the intro).
    func introPart(_ n: Int) -> some View { modifier(IntroPart(n: n)) }
}
