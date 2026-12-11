import CoreImage
import CoreMotion
import SwiftUI
import UIKit

// Photo fun (owner-approved set, 2026-12-11): write on the print, shake to develop, photo booth, double exposure.
// Everything is on-device and drawn by Lahza (no downloaded assets).

// MARK: - shot modes

/// What one press of the shutter makes.
enum ShotMode: String, CaseIterable {
    case single, booth, double, dual

    /// The mode a launch starts in (UI tests can pick one); Dual only where the phone supports it.
    static var initial: ShotMode {
        let m = ShotMode(rawValue: LaunchArgs.value("-shotMode") ?? "") ?? .single
        return m == .dual && !DualCamera.supported ? .single : m
    }

    var title: String {
        switch self {
        case .single: return "Single print"
        case .booth: return "Photo booth"
        case .double: return "Double exposure"
        case .dual: return "Dual shot"
        }
    }

    var badge: String {
        switch self {
        case .single: return ""
        case .booth: return "BOOTH"
        case .double: return "DOUBLE"
        case .dual: return "DUAL"
        }
    }

    var icon: String {
        switch self {
        case .single: return "rectangle.portrait"
        case .booth: return "rectangle.split.1x2"
        case .double: return "circle.circle"
        case .dual: return "rectangle.inset.topright.filled"
        }
    }

    /// Shots one print needs.
    var shots: Int {
        switch self {
        case .single: return 1
        case .booth: return 4
        case .double: return 2
        case .dual: return 1
        }
    }

    var next: ShotMode {
        let all = ShotMode.allCases.filter { $0 != .dual || DualCamera.supported }
        return all[((all.firstIndex(of: self) ?? 0) + 1) % all.count]
    }
}

/// The mode button in the PRO drawer's top row: each tap steps Single → Photo booth → Double exposure.
struct ShotModeButton: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel

    var body: some View {
        let on = model.shotMode != .single
        Button { model.cycleShotMode() } label: {
            Image(systemName: model.shotMode.icon)
                .font(.system(size: 14 * u, weight: .bold))
                .foregroundStyle(on ? Warm.ink(on: ThemeStore.shared.theme.rgb(.body)) : Warm.ink)
                .frame(width: 33 * u, height: 33 * u)
                .background(Circle().fill(on ? Clay.coral : Warm.card))
                .overlay(Circle().strokeBorder(Warm.deep, lineWidth: 1.5))
                .shadow(color: Clay.shadow.opacity(0.25), radius: 2, y: 2)
        }
        .buttonStyle(SquishStyle())
            .accessibilityIdentifier("btn.shotMode")
            .accessibilityLabel("Shot mode")
            .accessibilityValue(model.shotMode.rawValue)
    }
}

/// On the glass: which fun mode is on and how far the sequence is ("BOOTH 2/4").
struct FunModeBadge: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel

    var body: some View {
        let m = model.shotMode
        let text: String = {
            if m == .double && model.funStep == 1 { return "DOUBLE 1/2 · SHOOT AGAIN" }
            if model.funStep > 0 { return "\(m.badge) \(model.funStep)/\(m.shots)" }
            return m.badge
        }()
        HStack(spacing: 5 * u) {
            Image(systemName: m.icon).font(.system(size: 10 * u, weight: .bold))
            Text(verbatim: text).font(Clay.font(10.5 * u, .heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 10 * u).frame(height: 22 * u)
        .background(Capsule().fill(Color.black.opacity(0.45)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.8))
        .rotationEffect(.degrees(model.iconAngle))
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("vf.funBadge")
        .accessibilityLabel(m.title)
        .accessibilityValue("\(model.funStep)/\(m.shots)")
    }
}

// MARK: - composing

enum FunCompose {
    private static let ctx = CIContext(options: [.cacheIntermediates: false])

    /// Photo booth: four shots stacked in one tall strip, on the camera's paper.
    static func strip(_ shots: [Data], frame: PrintFrame, date: Date = Date()) -> UIImage? {
        let imgs = shots.compactMap { AppModel.downsample($0, maxPixel: 1400) }
        guard !imgs.isEmpty, imgs.count == shots.count else { return nil }
        let W: CGFloat = 1000, m: CGFloat = 56, gap: CGFloat = 34
        let pw: CGFloat = W - 2 * m, ph: CGFloat = (pw * 0.75).rounded()
        let bottom: CGFloat = 190
        let H: CGFloat = m + CGFloat(imgs.count) * ph + CGFloat(imgs.count - 1) * gap + bottom
        let size = CGSize(width: W, height: H)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: size, format: fmt).image { r in
            let c = r.cgContext
            let cs = CGColorSpaceCreateDeviceRGB()
            if let g = CGGradient(colorsSpace: cs, colors: [frame.paper.ui.cgColor, frame.paper2.ui.cgColor] as CFArray, locations: [0, 1]) {
                c.drawLinearGradient(g, start: .zero, end: CGPoint(x: W * 0.4, y: H), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            for (k, img) in imgs.enumerated() {
                let box = CGRect(x: m, y: m + CGFloat(k) * (ph + gap), width: pw, height: ph)
                UIColor(red: 0.36, green: 0.33, blue: 0.36, alpha: 1).setFill()
                c.fill(box)
                c.saveGState()
                c.clip(to: box)
                img.draw(in: PrintExport.aspectFill(img.size, into: box))
                c.restoreGState()
                if !frame.isClassic {
                    c.setStrokeColor(frame.accent.ui.withAlphaComponent(frame.isDark ? 0.85 : 0.7).cgColor)
                    c.setLineWidth(4)
                    c.stroke(box.insetBy(dx: -10, dy: -10))
                }
            }
            // the bottom: an accent badge and the date, like a booth stamps its strips
            let midY = H - bottom / 2 + 6
            let d: CGFloat = 30
            c.setFillColor(frame.accent.ui.cgColor)
            c.fillEllipse(in: CGRect(x: m, y: midY - d / 2, width: d, height: d))
            c.fill(CGRect(x: m + d * 1.4, y: midY - 4, width: 86, height: 8))
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "MMM d, yyyy"
            let font = UIFont.systemFont(ofSize: 40, weight: .heavy)
            let rounded = font.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 40) } ?? font
            let s = NSAttributedString(string: df.string(from: date).uppercased(),
                                       attributes: [.font: rounded, .foregroundColor: frame.mark.ui, .kern: 2])
            let ts = s.size()
            s.draw(at: CGPoint(x: W - m - ts.width, y: midY - ts.height / 2))
            UIColor(white: 0, alpha: frame.isDark ? 0.25 : 0.08).setStroke()
            c.setLineWidth(3)
            c.stroke(CGRect(origin: .zero, size: size).insetBy(dx: 1.5, dy: 1.5))
        }
    }

    /// Double exposure: the second shot laid over the first like two exposures on one frame of film
    /// (screen blend, a touch of lift so the shadows of both stay readable).
    static func double(_ a: Data, _ b: Data) -> Data? {
        let o: [CIImageOption: Any] = [.applyOrientationProperty: true]
        guard let ia = CIImage(data: a, options: o), let ib0 = CIImage(data: b, options: o) else { return nil }
        let ea = ia.extent
        // the second shot is fitted over the first (same camera: same size)
        let sx = ea.width / max(1, ib0.extent.width), sy = ea.height / max(1, ib0.extent.height)
        let k = max(sx, sy)
        var ib = ib0.transformed(by: CGAffineTransform(scaleX: k, y: k))
        ib = ib.transformed(by: CGAffineTransform(translationX: ea.midX - ib.extent.midX, y: ea.midY - ib.extent.midY)).cropped(to: ea)
        let darken = CIFilter(name: "CIColorControls", parameters: [kCIInputImageKey: ia, kCIInputBrightnessKey: -0.04, kCIInputContrastKey: 1.04])?.outputImage ?? ia
        let blend = CIFilter(name: "CIScreenBlendMode", parameters: [kCIInputImageKey: ib, kCIInputBackgroundImageKey: darken])?.outputImage ?? ib
        let out = CIFilter(name: "CIColorControls", parameters: [kCIInputImageKey: blend, kCIInputContrastKey: 1.08, kCIInputSaturationKey: 0.95])?.outputImage ?? blend
        guard let cg = ctx.createCGImage(out.cropped(to: ea), from: ea) else { return nil }
        return UIImage(cgImage: cg).jpegData(compressionQuality: 0.92)
    }
}

// MARK: - a booth strip as a print

/// A photo-booth strip: the tall image itself, fitted into the print's box (a narrow print in the album).
struct StripCard: View {
    let image: UIImage?
    var develop: Double = 1
    let width: CGFloat

    var body: some View {
        let h = PrintCard.height(for: width)
        let aspect: CGFloat = image.map { $0.size.width / max(1, $0.size.height) } ?? 0.33
        let sw = h * aspect
        ZStack {
            if let img = image {
                Image(uiImage: img).resizable()
                    .saturation(0.15 + 0.85 * develop)
                    .contrast(0.7 + 0.3 * develop)
                Color(red: 0.97, green: 0.97, blue: 0.95).opacity(0.92 * (1 - develop))
            } else {
                Color(red: 0.97, green: 0.97, blue: 0.95)
            }
        }
        .frame(width: sw, height: h)
        .clipShape(RoundedRectangle(cornerRadius: sw * 0.03, style: .continuous))
        .frame(width: width, height: h)
    }
}

// MARK: - ink: writing on the print's bottom border

/// One marker stroke. Points are fractions of the print's width (x 0...1, y 0...1.15), so they land in the same
/// place on screen, in the album and in the exported file.
/// Ink bar v2: `rgba` (0...1) and `width` (nib as a fraction of the card width) are optional, so prints saved by
/// earlier builds (palette index only) decode unchanged and draw with their old ink and the old medium nib.
/// `color` is still written (nearest of the five original inks) so an older build can read newer prints.
struct InkStroke: Codable, Equatable {
    var color: Int
    var points: [CGPoint]
    var rgba: [Double]? = nil
    var width: Double? = nil
}

/// One ink in the bar.
struct InkSwatch: Equatable {
    let name: String
    let rgba: [Double]
    /// The nearest of the five original inks (what an older build draws).
    let legacy: Int
    /// Gold and silver: the swatch is drawn with a metallic sheen.
    var metal = false
    var ui: UIColor { InkArt.ui(rgba) }
}

enum InkArt {
    /// The five original inks (palette index of prints saved before ink bar v2). Never reorder.
    static let colors: [UIColor] = [
        UIColor(red: 0.10, green: 0.10, blue: 0.12, alpha: 1),
        UIColor(red: 0.13, green: 0.27, blue: 0.66, alpha: 1),
        UIColor(red: 0.80, green: 0.14, blue: 0.18, alpha: 1),
        UIColor(red: 0.10, green: 0.46, blue: 0.27, alpha: 1),
        UIColor(red: 0.98, green: 0.97, blue: 0.94, alpha: 1),
    ]
    static let names = ["Black", "Blue", "Red", "Green", "White"]

    /// The curated inks, in bar order (the original five keep their exact colours).
    static let palette: [InkSwatch] = [
        InkSwatch(name: "Black", rgba: [0.10, 0.10, 0.12, 1], legacy: 0),
        InkSwatch(name: "White", rgba: [0.98, 0.97, 0.94, 1], legacy: 4),
        InkSwatch(name: "Red", rgba: [0.80, 0.14, 0.18, 1], legacy: 2),
        InkSwatch(name: "Orange", rgba: [0.95, 0.48, 0.12, 1], legacy: 2),
        InkSwatch(name: "Yellow", rgba: [0.98, 0.80, 0.16, 1], legacy: 4),
        InkSwatch(name: "Green", rgba: [0.10, 0.46, 0.27, 1], legacy: 3),
        InkSwatch(name: "Teal", rgba: [0.05, 0.55, 0.58, 1], legacy: 3),
        InkSwatch(name: "Blue", rgba: [0.13, 0.27, 0.66, 1], legacy: 1),
        InkSwatch(name: "Purple", rgba: [0.45, 0.22, 0.68, 1], legacy: 1),
        InkSwatch(name: "Pink", rgba: [0.93, 0.36, 0.62, 1], legacy: 2),
        InkSwatch(name: "Brown", rgba: [0.45, 0.28, 0.16, 1], legacy: 0),
        InkSwatch(name: "Gold", rgba: [0.80, 0.63, 0.25, 1], legacy: 0, metal: true),
        InkSwatch(name: "Silver", rgba: [0.72, 0.74, 0.77, 1], legacy: 4, metal: true),
    ]
    /// Pen thicknesses (nib as a fraction of the print's width); medium is the nib of every earlier stroke.
    static let widths: [(name: String, nib: Double)] = [("Fine", 0.0065), ("Medium", 0.011), ("Bold", 0.018)]
    /// Marker nib of strokes saved before ink bar v2.
    static let nib: CGFloat = 0.011
    /// The writable band: the thick bottom margin under the picture window.
    static let top: CGFloat = PrintGeo.inset + PrintGeo.windowK + 0.008
    static let bottom: CGFloat = PrintGeo.heightK - 0.012

    static func color(_ i: Int) -> UIColor { colors[max(0, min(colors.count - 1, i))] }

    static func ui(_ c: [Double]) -> UIColor {
        guard c.count == 4 else { return colors[0] }
        return UIColor(red: c[0], green: c[1], blue: c[2], alpha: c[3])
    }

    /// The ink a stroke is drawn with: its own RGBA, or the original palette colour for older prints.
    static func color(of s: InkStroke) -> UIColor {
        if let c = s.rgba, c.count == 4 { return ui(c) }
        return color(s.color)
    }

    /// The stroke's line width on a card `w` wide.
    static func lineWidth(of s: InkStroke, width w: CGFloat) -> CGFloat {
        let n = CGFloat(s.width ?? Double(nib))
        return max(1, min(0.04, max(0.002, n)) * w)
    }

    static func rgba(_ c: UIColor) -> [Double] {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if !c.getRed(&r, green: &g, blue: &b, alpha: &a) {
            let s = c.cgColor.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)
            let k = s?.components ?? [0, 0, 0, 1]
            if k.count >= 4 { r = k[0]; g = k[1]; b = k[2]; a = k[3] } else { r = k[0]; g = k[0]; b = k[0]; a = k.last ?? 1 }
        }
        let f = { (v: CGFloat) in (Double(min(1, max(0, v))) * 1000).rounded() / 1000 }
        return [f(r), f(g), f(b), 1]
    }

    /// The nearest of the five original inks (for older builds reading a new print).
    static func legacy(_ c: [Double]) -> Int {
        var best = 0, d = Double.greatestFiniteMagnitude
        for (i, u) in colors.enumerated() {
            let k = rgba(u)
            let e = zip(c.prefix(3), k.prefix(3)).reduce(0.0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) }
            if e < d { d = e; best = i }
        }
        return best
    }

    static func path(_ s: InkStroke, width w: CGFloat) -> CGPath {
        let p = CGMutablePath()
        guard let f = s.points.first else { return p }
        p.move(to: CGPoint(x: f.x * w, y: f.y * w))
        if s.points.count == 1 {
            p.addLine(to: CGPoint(x: f.x * w + 0.01, y: f.y * w))
            return p
        }
        // smooth through midpoints (marker feel, no corners)
        for i in 1..<s.points.count {
            let a = s.points[i - 1], b = s.points[i]
            let mid = CGPoint(x: (a.x + b.x) / 2 * w, y: (a.y + b.y) / 2 * w)
            p.addQuadCurve(to: mid, control: CGPoint(x: a.x * w, y: a.y * w))
        }
        if let l = s.points.last { p.addLine(to: CGPoint(x: l.x * w, y: l.y * w)) }
        return p
    }

    /// Draws strokes into a context whose card is `w` wide at the origin.
    static func draw(_ strokes: [InkStroke], in c: CGContext, width w: CGFloat) {
        c.saveGState()
        c.setLineCap(.round)
        c.setLineJoin(.round)
        for s in strokes {
            c.addPath(path(s, width: w))
            c.setStrokeColor(color(of: s).withAlphaComponent(0.94).cgColor)
            c.setLineWidth(lineWidth(of: s, width: w))
            c.strokePath()
        }
        c.restoreGState()
    }

    /// The image with the strokes burnt in (the image is a whole print, width = card width).
    static func burn(_ img: UIImage, _ strokes: [InkStroke]) -> UIImage {
        guard !strokes.isEmpty else { return img }
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = img.scale
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: img.size, format: fmt).image { r in
            img.draw(at: .zero)
            draw(strokes, in: r.cgContext, width: img.size.width)
        }
    }

    /// Screenshots (-scene ink): a short line of handwriting in a few inks and nibs.
    static func demoStrokes() -> [InkStroke] {
        func wave(_ x0: Double, _ x1: Double, _ y: Double, _ amp: Double, _ cycles: Double) -> [CGPoint] {
            (0...36).map { i in
                let t = Double(i) / 36
                return CGPoint(x: x0 + (x1 - x0) * t, y: y + amp * sin(t * .pi * 2 * cycles))
            }
        }
        let y = Double(top + bottom) / 2
        let picks: [(Int, Int, Double, Double)] = [(8, 2, 0.08, 0.34), (11, 1, 0.38, 0.64), (9, 0, 0.68, 0.92)]
        return picks.map { p in
            let sw = palette[p.0]
            return InkStroke(color: sw.legacy, points: wave(p.2, p.3, y, 0.022, 2.5), rgba: sw.rgba, width: widths[p.1].nib)
        }
    }
}

/// The strokes over a print card `width` wide.
struct InkLayer: View {
    let strokes: [InkStroke]
    let width: CGFloat

    var body: some View {
        Canvas { ctx, _ in
            for s in strokes {
                ctx.stroke(Path(InkArt.path(s, width: width)), with: .color(Color(uiColor: InkArt.color(of: s)).opacity(0.94)),
                           style: StrokeStyle(lineWidth: InkArt.lineWidth(of: s, width: width), lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: width, height: PrintCard.height(for: width))
        .allowsHitTesting(false)
    }
}

/// Write on the print with a finger: a marker on the bottom border, curated inks + any colour, three nibs, undo.
struct InkEditor: View {
    let item: RollItem
    let done: () -> Void
    @EnvironmentObject var roll: RollStore
    @State private var strokes: [InkStroke] = []
    @State private var current: InkStroke?
    /// The picked ink: a palette index, or -1 for the custom colour.
    @State private var pick = 0
    @State private var nib = 1
    @State private var loaded = false
    /// Health audit: the print's picture, decoded once off the main thread at screen size (it was a full-size
    /// decode on the main thread on every redraw, i.e. every finger-move sample while writing).
    @State private var picture: UIImage?
    /// The last custom colour ("r,g,b"), kept as the custom swatch for next time.
    @AppStorage("ink.custom") private var customStore = ""

    private var custom: [Double]? {
        let v = customStore.split(separator: ",").compactMap { Double($0) }
        return v.count == 3 ? v + [1] : nil
    }
    private var inkRGBA: [Double] {
        if pick < 0, let c = custom { return c }
        return InkArt.palette[max(0, min(InkArt.palette.count - 1, pick))].rgba
    }
    private var inkColor: Color { Color(uiColor: InkArt.ui(inkRGBA)) }
    private var lastProbe: String {
        guard let s = strokes.last else { return "none" }
        let c: [Double] = s.rgba ?? InkArt.rgba(InkArt.color(s.color))
        let rgb: String = c.prefix(3).map { String(format: "%.2f", $0) }.joined(separator: ",")
        let nibText: String = String(format: "%.4f", s.width ?? Double(InkArt.nib))
        return rgb + " " + nibText
    }

    var body: some View {
        GeometryReader { g in
            let w = min(g.size.width - 32, (g.size.height - 316) / PrintGeo.heightK)
            ZStack {
                Clay.backdrop.ignoresSafeArea()
                VStack(spacing: 18) {
                    HStack {
                        Button { Feedback.shared.play(.pop); done() } label: { Image(systemName: "xmark") }
                            .buttonStyle(ClayButtonStyle(size: 46, tone: .cream, feel: nil))
                            .accessibilityIdentifier("ink.cancel")
                            .accessibilityLabel("Cancel")
                        Spacer()
                        Text(verbatim: "Write on the print").font(Clay.font(16, .heavy)).foregroundStyle(Color.white)
                        Spacer()
                        Button { save() } label: { Image(systemName: "checkmark") }
                            .buttonStyle(ClayButtonStyle(size: 46, tone: .coral, feel: nil))
                            .accessibilityIdentifier("ink.done")
                            .accessibilityLabel("Done")
                    }
                    .padding(.horizontal, 16)
                    Spacer(minLength: 0)
                    ZStack(alignment: .topLeading) {
                        RollPrint(item: item, image: picture ?? roll.thumbnail(item), width: w, showInk: false)
                            .task(id: item.file) {
                                let px = Int(max(g.size.width, g.size.height) * UIScreen.main.scale)
                                picture = await PrintImages.load(roll.url(item), maxPixel: px, bare: false)
                            }
                        // the writable band, shown until the first stroke
                        if strokes.isEmpty && current == nil {
                            let band = CGRect(x: w * 0.04, y: w * InkArt.top, width: w * 0.92, height: w * (InkArt.bottom - InkArt.top))
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                                .foregroundStyle(Color.black.opacity(0.28))
                                .overlay(Text(verbatim: "Write here").font(Clay.font(14, .heavy)).foregroundStyle(Color.black.opacity(0.35)))
                                .frame(width: band.width, height: band.height)
                                .offset(x: band.minX, y: band.minY)
                                .allowsHitTesting(false)
                        }
                        InkLayer(strokes: strokes + (current.map { [$0] } ?? []), width: w)
                    }
                    .frame(width: w, height: PrintCard.height(for: w))
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { v in drag(v.location, w: w) }
                        .onEnded { _ in endStroke() })
                    .shadow(color: Clay.shadow.opacity(0.3), radius: 14, y: 10)
                    .accessibilityElement(children: .ignore)
                    .accessibilityIdentifier("ink.canvas")
                    .accessibilityValue("\(strokes.count)")
                    Spacer(minLength: 0)
                    inkBar
                        .padding(.horizontal, 16)
                        .padding(.bottom, 10)
                }
                .padding(.top, 10)
            }
        }
        .overlay(alignment: .topLeading) {
            // UI tests: the ink and nib of the last stroke ("r,g,b nib")
            Color.clear.frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityIdentifier("ink.last")
                .accessibilityLabel("last stroke")
                .accessibilityValue(lastProbe)
                .allowsHitTesting(false)
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            strokes = roll.items.first(where: { $0.id == item.id })?.ink ?? item.ink ?? []
            if let pf = roll.items.first(where: { $0.id == item.id })?.frameSpec ?? item.frameSpec, pf.isDark { pick = 1 }
            if LaunchArgs.value("-scene") == "ink" {
                // screenshots: a line of handwriting, gold bold picked
                if strokes.isEmpty { strokes = InkArt.demoStrokes() }
                pick = 11
                nib = 2
            }
        }
    }

    // MARK: ink bar

    private var inkBar: some View {
        VStack(spacing: 8) {
            ScrollViewReader { sv in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(InkArt.palette.indices, id: \.self) { i in
                            let sw = InkArt.palette[i]
                            Button { choose(i) } label: { swatch(fill: swatchStyle(sw), selected: pick == i) }
                                .buttonStyle(.plain)
                                .id(i)
                                .accessibilityIdentifier("ink.color.\(i)")
                                .accessibilityLabel(sw.name)
                                .accessibilityAddTraits(pick == i ? .isSelected : [])
                        }
                        if let c = custom {
                            Button { choose(-1) } label: { swatch(fill: AnyShapeStyle(Color(uiColor: InkArt.ui(c))), selected: pick == -1) }
                                .buttonStyle(.plain)
                                .id(-1)
                                .accessibilityIdentifier("ink.custom")
                                .accessibilityLabel("Your colour")
                                .accessibilityAddTraits(pick == -1 ? .isSelected : [])
                        }
                        rainbow.id(-2)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                }
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.035),
                                             .init(color: .black, location: 0.965), .init(color: .clear, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
                .accessibilityIdentifier("ink.palette")
                .onAppear { DispatchQueue.main.async { sv.scrollTo(pick, anchor: .center) } }
            }
            HStack(spacing: 10) {
                nibControl
                Spacer(minLength: 4)
                Button {
                    guard !strokes.isEmpty else { Feedback.shared.play(.endStop, intensity: 0.5); return }
                    Feedback.shared.play(.button)
                    strokes.removeLast()
                } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(ClayButtonStyle(size: 40, tone: .cream, feel: nil))
                    .accessibilityIdentifier("ink.undo")
                    .accessibilityLabel("Undo")
                    .opacity(strokes.isEmpty ? 0.45 : 1)
            }
            .padding(.horizontal, 12)
        }
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Clay.creamLight.opacity(0.92)))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: pick)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: nib)
    }

    private func swatchStyle(_ s: InkSwatch) -> AnyShapeStyle {
        guard s.metal else { return AnyShapeStyle(Color(uiColor: s.ui)) }
        let c = s.rgba
        let lift = { (k: Double) in Color(red: min(1, c[0] * k), green: min(1, c[1] * k), blue: min(1, c[2] * k)) }
        return AnyShapeStyle(LinearGradient(stops: [.init(color: lift(1.28), location: 0), .init(color: lift(0.92), location: 0.45),
                                                    .init(color: lift(1.18), location: 0.62), .init(color: lift(0.72), location: 1)],
                                            startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private func swatch(fill: AnyShapeStyle, selected: Bool) -> some View {
        Circle().fill(fill)
            .frame(width: 28, height: 28)
            .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.35), radius: 1.5, y: 1)
            .padding(5)
            .overlay(Circle().strokeBorder(Color.white, lineWidth: selected ? 2.5 : 0).opacity(selected ? 1 : 0))
            .scaleEffect(selected ? 1.06 : 1)
            .contentShape(Circle())
    }

    /// Any colour: Apple's colour picker behind a rainbow swatch; the pick becomes the custom swatch.
    private var rainbow: some View {
        let bind = Binding<Color>(
            get: { inkColor },
            set: { c in
                let v = InkArt.rgba(UIColor(c))
                customStore = v.prefix(3).map { String(format: "%.3f", $0) }.joined(separator: ",")
                if pick != -1 { Feedback.shared.hapticOnly(.focusTick, intensity: 0.5); pick = -1 }
            })
        return ZStack {
            Circle()
                .fill(AngularGradient(colors: [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .pink, .red], center: .center))
                .frame(width: 28, height: 28)
                .overlay(Circle().fill(Color.white).frame(width: 9, height: 9).overlay(Image(systemName: "plus").font(.system(size: 6, weight: .black)).foregroundStyle(Color.black.opacity(0.7))))
                .padding(5)
                .allowsHitTesting(false)
            ColorPicker(selection: bind, supportsOpacity: false) { Text(verbatim: "Any colour") }
                .labelsHidden()
                .scaleEffect(1.3)
                .opacity(0.02)
        }
        .frame(width: 38, height: 38)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ink.picker")
        .accessibilityLabel("Any colour")
    }

    private var nibControl: some View {
        HStack(spacing: 2) {
            ForEach(InkArt.widths.indices, id: \.self) { i in
                Button {
                    guard nib != i else { return }
                    Feedback.shared.hapticOnly(.focusTick, intensity: 0.45)
                    nib = i
                } label: {
                    Capsule().fill(inkColor)
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5))
                        .frame(width: 22, height: ([2.5, 4.5, 8] as [CGFloat])[i])
                        .frame(width: 42, height: 32)
                        .background(Capsule().fill(Color.white.opacity(nib == i ? 0.16 : 0)))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(nib == i ? 0.55 : 0), lineWidth: 1))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ink.width.\(i)")
                .accessibilityLabel(InkArt.widths[i].name)
                .accessibilityAddTraits(nib == i ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.black.opacity(0.28)))
    }

    private func choose(_ i: Int) {
        guard pick != i else { return }
        Feedback.shared.hapticOnly(.focusTick, intensity: 0.5)
        pick = i
    }

    private func drag(_ p: CGPoint, w: CGFloat) {
        let x = p.x / max(1, w), y = p.y / max(1, w)
        if current == nil {
            // a stroke starts only on the bottom border (a little grace above it)
            guard y >= InkArt.top - 0.03, y <= PrintGeo.heightK else { return }
            Feedback.shared.hapticOnly(.focusTick, intensity: 0.35)
            let c = inkRGBA
            current = InkStroke(color: pick >= 0 ? InkArt.palette[pick].legacy : InkArt.legacy(c), points: [],
                                rgba: c, width: InkArt.widths[nib].nib)
        }
        let q = CGPoint(x: min(0.98, max(0.02, x)), y: min(InkArt.bottom, max(InkArt.top, y)))
        if let last = current?.points.last, hypot(last.x - q.x, last.y - q.y) < 0.003 { return }
        current?.points.append(q)
    }

    private func endStroke() {
        if let c = current, !c.points.isEmpty { strokes.append(c) }
        current = nil
    }

    private func save() {
        endStroke()
        Feedback.shared.play(.snap, intensity: 0.7)
        roll.setInk(item.id, strokes)
        done()
    }
}

// MARK: - shake to develop

/// Develops a fresh print from white. Shaking the phone (like shaking a real instant print) speeds it up,
/// with a light tick for each shake. Motion runs only while a print is developing.
final class ShakeDeveloper: ObservableObject {
    @Published private(set) var develop: Double = 0
    @Published private(set) var shaking = false
    var onDone: (() -> Void)?

    private static let motion = CMMotionManager()
    private var raw: Double = 0
    private var boost: Double = 0
    private var timer: Timer?
    private var lastTick: CFTimeInterval = 0
    private var lastHaptic: CFTimeInterval = 0
    private var duration: Double = 3.6
    private var target: Double = 1
    private var finished = false

    var running: Bool { timer != nil }

    func start(duration: Double, target: Double = 1, shake: Bool) {
        guard timer == nil, !finished else { return }
        self.duration = duration
        self.target = target
        lastTick = CACurrentMediaTime()
        if shake && !LaunchArgs.uiTesting {
            let m = Self.motion
            if m.isDeviceMotionAvailable {
                if m.isDeviceMotionActive { m.stopDeviceMotionUpdates() }
                m.deviceMotionUpdateInterval = 1.0 / 30
                m.startDeviceMotionUpdates(to: .main) { [weak self] dm, _ in
                    guard let self, let a = dm?.userAcceleration else { return }
                    let g = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
                    if g > 0.85 { self.shook(g) }
                }
            }
        }
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.005
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func shook(_ g: Double) {
        boost = min(7, boost + g * 1.1)
        if !shaking { shaking = true }
        let now = CACurrentMediaTime()
        if now - lastHaptic > 0.11 {
            lastHaptic = now
            Feedback.shared.hapticOnly(.focusTick, intensity: Float(min(1, 0.3 + g * 0.25)))
        }
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = min(0.1, now - lastTick)
        lastTick = now
        raw = min(target, raw + dt / duration * (1 + boost))
        boost = max(0, boost - dt * 3.5)
        if shaking && boost < 0.2 { shaking = false }
        develop = 1 - (1 - raw) * (1 - raw)
        if raw >= target {
            finished = true
            stop()
            onDone?()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if Self.motion.isDeviceMotionActive { Self.motion.stopDeviceMotionUpdates() }
        if shaking { shaking = false }
    }

    deinit {
        timer?.invalidate()
        if Self.motion.isDeviceMotionActive { Self.motion.stopDeviceMotionUpdates() }
    }
}

// MARK: - film pack

/// Optional film packs (Settings, off by default): 10 prints per pack, a counter on the glass, and a new pack
/// slides in when the shutter is pressed on an empty one. With packs off nothing changes.
enum FilmPack {
    static let size = 10
    static var left: Int {
        get { UserDefaults.standard.object(forKey: "filmPackLeft") as? Int ?? size }
        set { UserDefaults.standard.set(max(0, min(size, newValue)), forKey: "filmPackLeft") }
    }
}

/// The pack counter on the glass (top right): a tiny cartridge and the prints left.
struct FilmPackCounter: View {
    let u: CGFloat
    @EnvironmentObject var model: AppModel

    var body: some View {
        let left = model.packLeft
        HStack(spacing: 4 * u) {
            ZStack {
                RoundedRectangle(cornerRadius: 1.5 * u).fill(Color.white.opacity(0.9)).frame(width: 11 * u, height: 13 * u)
                RoundedRectangle(cornerRadius: 0.8 * u).fill(Color.black.opacity(0.75)).frame(width: 7 * u, height: 6 * u).offset(y: -1.5 * u)
            }
            Text(verbatim: left == 0 ? "EMPTY" : "\(left)")
                .font(Clay.font(11 * u, .heavy)).monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
        }
        .foregroundStyle(left <= 2 ? Color(red: 1, green: 0.62, blue: 0.5) : Color.white)
        .padding(.horizontal, 8 * u).frame(height: 22 * u)
        .background(Capsule().fill(Color.black.opacity(0.45)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.8))
        .rotationEffect(.degrees(model.iconAngle))
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: left)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("vf.filmPack")
        .accessibilityLabel("Film pack")
        .accessibilityValue("\(left)")
    }
}

/// A fresh pack slides up into the camera, clicks home and the counter jumps back to 10.
struct NewPackOverlay: View {
    let trigger: Int
    let u: CGFloat
    @State private var phase = 0 // 0 hidden, 1 sliding in, 2 seated, 3 gone

    var body: some View {
        ZStack {
            if phase == 1 || phase == 2 {
                VStack(spacing: 6 * u) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8 * u, style: .continuous)
                            .fill(LinearGradient(colors: [Color(white: 0.2), Color(white: 0.08)], startPoint: .top, endPoint: .bottom))
                        RoundedRectangle(cornerRadius: 4 * u, style: .continuous)
                            .fill(Color.black)
                            .frame(width: 92 * u, height: 70 * u)
                            .offset(y: -10 * u)
                        HStack(spacing: 3 * u) {
                            ForEach(0..<5, id: \.self) { k in
                                Capsule().fill([Color(red: 0.95, green: 0.35, blue: 0.35), Color(red: 1, green: 0.62, blue: 0.2), Color(red: 1, green: 0.85, blue: 0.3),
                                                Color(red: 0.35, green: 0.75, blue: 0.45), Color(red: 0.3, green: 0.55, blue: 0.95)][k])
                                    .frame(width: 10 * u, height: 3 * u)
                            }
                        }
                        .offset(y: 38 * u)
                    }
                    .frame(width: 120 * u, height: 112 * u)
                    .shadow(color: .black.opacity(0.5), radius: 8 * u, y: 5 * u)
                    Text(verbatim: "NEW PACK · \(FilmPack.size)")
                        .font(Clay.font(13 * u, .heavy)).foregroundStyle(Color.white)
                        .padding(.horizontal, 10 * u).frame(height: 24 * u)
                        .background(Capsule().fill(Color.black.opacity(0.5)))
                }
                .scaleEffect(phase == 2 ? 1 : 0.86)
                .offset(y: phase == 1 ? 220 * u : 0)
                .transition(.opacity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("New film pack")
                .accessibilityIdentifier("vf.newPack")
            }
        }
        .allowsHitTesting(false)
        .onChange(of: trigger) { _, _ in run() }
    }

    private func run() {
        phase = 1
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.72)) { phase = 2 }
        }
        // UI tests: stay up a little longer so the (busy, animating) app can be queried while it shows
        DispatchQueue.main.asyncAfter(deadline: .now() + (LaunchArgs.uiTesting ? 4 : 1.25)) {
            withAnimation(.easeIn(duration: 0.3)) { phase = 3 }
        }
    }
}
