import SwiftUI

// Build 14: the 12 mood camera bodies (owner approved the preview sheet at 23:2x on 2026-12-09).
// Every decoration here is a static vector layer, flattened once with drawingGroup (no per-frame work, heat).
// Positions are fractions of the body width W from the body's top-left, mapped onto the stretched body with
// lay.ky like BodyDetails, and kept off every control: pins go in the gutters beside the viewfinder (left
// gutter below the strap lug, right gutter below the vents), toppers stand in the free band above the body.

private struct MoodGrid {
    let lay: BodyLayout
    var b: CGRect { lay.body }
    var W: CGFloat { b.width }
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: b.minX + x * W, y: lay.ky(y)) }
    func s(_ k: CGFloat) -> CGFloat { k * W }
    /// gutter pins beside the lower part of the viewfinder
    var leftPin: CGPoint { CGPoint(x: b.minX + 0.036 * W, y: lay.window.maxY - 0.16 * W) }
    var rightPin: CGPoint { CGPoint(x: b.maxX - 0.036 * W, y: lay.window.maxY - 0.10 * W) }
    var pinD: CGFloat { 0.056 * W }
}

/// Deterministic scatter (the same pattern every launch).
private struct Scatter {
    var state: UInt64
    init(_ seed: String) { state = seed.unicodeScalars.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1.value)) &* 1099511628211 } }
    mutating func next() -> CGFloat {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return CGFloat((state >> 33) & 0xFFFFFF) / CGFloat(0xFFFFFF)
    }
    mutating func range(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * next() }
}

// MARK: - backdrop

/// The screen behind the camera: the mood's own colours, or the cream/sky studio backdrop.
struct CameraBackdrop: View {
    @EnvironmentObject var themeStore: ThemeStore
    var body: some View {
        // build 15: near-black everywhere; the camera's accent glows softly behind it
        let acc = AppPalette.for(themeStore.theme.mood).accent
        ZStack {
            LinearGradient(colors: [Color(white: 0.06), Color(white: 0.015)], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [acc.opacity(0.30), acc.opacity(0.0)], center: UnitPoint(x: 0.5, y: 0.52), startRadius: 0, endRadius: 420)
        }
    }
}

// MARK: - texture layer (under the details and controls)

struct MoodBase: View {
    @EnvironmentObject var themeStore: ThemeStore
    let lay: BodyLayout

    var body: some View {
        let t = themeStore.theme
        if let m = t.mood, !lay.landscape {
            let g = MoodGrid(lay: lay)
            let face = RoundedRectangle(cornerRadius: lay.corner, style: .continuous)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in Self.pattern(m, ctx: ctx, g: g, t: t) }
                    .frame(width: lay.size.width, height: lay.size.height)
                    .mask(face.frame(width: lay.body.width, height: lay.body.height)
                        .position(x: lay.body.midX, y: lay.body.midY))
                if m == .nostalgia {
                    // a 70s rainbow stripe across the top band (the nameplate sits on it)
                    let bandMid = (lay.body.minY + lay.window.minY) / 2
                    let cols: [UInt32] = [0xE5533C, 0xF19A3E, 0xF6C945, 0x5BA56E]
                    let sh = g.s(0.016)
                    VStack(spacing: 0) {
                        ForEach(0..<4, id: \.self) { k in hexRGB(cols[k]).color.frame(height: sh) }
                    }
                    .frame(width: lay.body.width, height: sh * 4)
                    .position(x: lay.body.midX, y: bandMid)
                    .mask(face.frame(width: lay.body.width, height: lay.body.height)
                        .position(x: lay.body.midX, y: lay.body.midY))
                }
                if m == .luxury || m == .royal {
                    // engraved gold pinstripe just inside the edge
                    face.inset(by: g.s(0.022))
                        .stroke(t.rgb(.trim).tone(-0.05).color.opacity(0.85), lineWidth: max(1, g.s(0.004)))
                        .frame(width: lay.body.width, height: lay.body.height)
                        .position(x: lay.body.midX, y: lay.body.midY)
                }
                if m == .mystery {
                    // dim violet glow around the viewfinder
                    RoundedRectangle(cornerRadius: g.s(0.2), style: .continuous)
                        .fill(Color(red: 0.62, green: 0.52, blue: 1.0).opacity(0.35))
                        .frame(width: lay.window.width + g.s(0.05), height: lay.window.height + g.s(0.05))
                        .blur(radius: g.s(0.05))
                        .position(x: lay.window.midX, y: lay.window.midY)
                }
            }
            .frame(width: lay.size.width, height: lay.size.height, alignment: .topLeading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private static func pattern(_ m: Mood, ctx: GraphicsContext, g: MoodGrid, t: CameraTheme) {
        var r = Scatter(m.rawValue)
        let b = g.b
        func pt() -> CGPoint { CGPoint(x: b.minX + r.range(0.04, 0.96) * b.width, y: b.minY + r.range(0.03, 0.98) * b.height) }
        switch m {
        case .funny:
            for _ in 0..<44 {
                let c = pt(), d = g.s(r.range(0.014, 0.03))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)), with: .color(.white.opacity(0.5)))
            }
        case .love:
            for _ in 0..<30 {
                let c = pt(), s = g.s(r.range(0.03, 0.05))
                ctx.fill(MoodHeart().path(in: CGRect(x: c.x - s / 2, y: c.y - s / 2, width: s, height: s)), with: .color(.white.opacity(0.42)))
            }
        case .rage:
            for _ in 0..<60 {
                let c = pt(), a = r.range(-0.6, 0.6), l = g.s(r.range(0.06, 0.2))
                var p = Path(); p.move(to: c); p.addLine(to: CGPoint(x: c.x + l * CGFloat(cos(a)), y: c.y + l * CGFloat(sin(a))))
                ctx.stroke(p, with: .color(Color(red: 0.73, green: 0.70, blue: 0.71).opacity(r.range(0.2, 0.45))), lineWidth: max(0.6, g.s(0.003)))
            }
        case .luxury:
            for _ in 0..<900 {
                let c = pt(), d = g.s(r.range(0.008, 0.016))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)),
                         with: .color(Color(red: 0.36, green: 0.34, blue: 0.31).opacity(r.range(0.35, 0.6))))
            }
        case .royal:
            for _ in 0..<18 {
                let c = pt(), s = g.s(r.range(0.035, 0.055))
                ctx.fill(StarShape().path(in: CGRect(x: c.x - s / 2, y: c.y - s / 2, width: s, height: s)), with: .color(t.color(.trim).opacity(0.38)))
            }
        case .horror:
            for _ in 0..<26 {
                let c = pt(), d = g.s(r.range(0.03, 0.08))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - d / 2, y: c.y - d * 0.35, width: d, height: d * 0.7)),
                         with: .color(Color(red: 0.12, green: 0.16, blue: 0.10).opacity(0.35)))
            }
        case .party:
            let cols: [Color] = [Color(red: 1, green: 0.31, blue: 0.55), Color(red: 0.24, green: 0.78, blue: 1), Color(red: 1, green: 0.86, blue: 0.16),
                                 Color(red: 0.47, green: 1, blue: 0.47), Color(red: 0.75, green: 0.43, blue: 1)]
            for k in 0..<70 {
                let c = pt(), a = r.range(0, .pi), l = g.s(r.range(0.025, 0.04))
                var p = Path(); p.move(to: c); p.addLine(to: CGPoint(x: c.x + l * CGFloat(cos(a)), y: c.y + l * CGFloat(sin(a))))
                ctx.stroke(p, with: .color(cols[k % cols.count].opacity(0.85)), style: StrokeStyle(lineWidth: g.s(0.012), lineCap: .round))
            }
        case .nostalgia:
            break
        case .chill:
            for _ in 0..<16 {
                let c = pt(), w = g.s(0.045)
                var p = Path()
                for k in 0..<4 {
                    let x0 = c.x + CGFloat(k) * w
                    p.addArc(center: CGPoint(x: x0 + w / 2, y: c.y), radius: w / 2, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
                }
                ctx.stroke(p, with: .color(.white.opacity(0.55)), lineWidth: max(1, g.s(0.006)))
            }
        case .mystery:
            for _ in 0..<50 {
                let c = pt(), d = g.s(r.range(0.01, 0.025))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)), with: .color(Color(red: 0.71, green: 0.66, blue: 0.94).opacity(0.28)))
            }
        case .sad:
            for _ in 0..<70 {
                let c = pt(), l = g.s(r.range(0.035, 0.055))
                var p = Path(); p.move(to: c); p.addLine(to: CGPoint(x: c.x - l * 0.25, y: c.y + l))
                ctx.stroke(p, with: .color(.white.opacity(0.5)), style: StrokeStyle(lineWidth: g.s(0.008), lineCap: .round))
            }
        case .energy:
            for _ in 0..<16 {
                let c = pt(), s = g.s(r.range(0.05, 0.08))
                ctx.fill(BoltShape().path(in: CGRect(x: c.x - s * 0.3, y: c.y - s / 2, width: s * 0.6, height: s)), with: .color(Color.black.opacity(0.16)))
            }
        case .christmas:
            // falling snowflakes (six-armed, original) over the cranberry body
            for _ in 0..<34 {
                let c = pt(), R = g.s(r.range(0.012, 0.026))
                var p = Path()
                for k in 0..<6 {
                    let a = Double(k) * .pi / 3
                    let e = CGPoint(x: c.x + R * CGFloat(cos(a)), y: c.y + R * CGFloat(sin(a)))
                    p.move(to: c); p.addLine(to: e)
                    let m = CGPoint(x: c.x + R * 0.6 * CGFloat(cos(a)), y: c.y + R * 0.6 * CGFloat(sin(a)))
                    p.move(to: m); p.addLine(to: CGPoint(x: m.x + R * 0.3 * cos(a + 0.8), y: m.y + R * 0.3 * sin(a + 0.8)))
                    p.move(to: m); p.addLine(to: CGPoint(x: m.x + R * 0.3 * cos(a - 0.8), y: m.y + R * 0.3 * sin(a - 0.8)))
                }
                ctx.stroke(p, with: .color(.white.opacity(r.range(0.28, 0.5))), style: StrokeStyle(lineWidth: max(0.7, g.s(0.0035)), lineCap: .round))
            }
        case .ramadan:
            // a faint eight-point star lattice in gold over the midnight body
            for _ in 0..<22 {
                let c = pt(), R = g.s(r.range(0.02, 0.034))
                ctx.stroke(EightStar().path(in: CGRect(x: c.x - R, y: c.y - R, width: R * 2, height: R * 2)),
                           with: .color(t.color(.trim).opacity(r.range(0.25, 0.45))), lineWidth: max(0.7, g.s(0.0035)))
            }
            for _ in 0..<60 {
                let c = pt(), d = g.s(r.range(0.004, 0.009))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)), with: .color(Color(red: 1, green: 0.92, blue: 0.7).opacity(0.5)))
            }
        case .birthday:
            // rainbow sprinkles
            let cols: [Color] = [Color(red: 1, green: 0.36, blue: 0.6), Color(red: 1, green: 0.82, blue: 0.25), Color.white,
                                 Color(red: 0.55, green: 0.9, blue: 0.55), Color(red: 0.7, green: 0.55, blue: 1)]
            for k in 0..<80 {
                let c = pt(), a = r.range(0, .pi), l = g.s(r.range(0.018, 0.028))
                var p = Path(); p.move(to: c); p.addLine(to: CGPoint(x: c.x + l * CGFloat(cos(a)), y: c.y + l * CGFloat(sin(a))))
                ctx.stroke(p, with: .color(cols[k % cols.count].opacity(0.9)), style: StrokeStyle(lineWidth: g.s(0.009), lineCap: .round))
            }
        case .eid:
            // little gold crescents and soft white dots over the emerald body
            for _ in 0..<18 {
                let c = pt(), R = g.s(r.range(0.014, 0.024))
                ctx.fill(Crescent().path(in: CGRect(x: c.x - R, y: c.y - R, width: R * 2, height: R * 2)), with: .color(t.color(.buttons).opacity(r.range(0.3, 0.5))))
            }
            for _ in 0..<70 {
                let c = pt(), d = g.s(r.range(0.004, 0.008))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)), with: .color(Color.white.opacity(0.35)))
            }
        case .wedding:
            // a quiet lace of blossoms and seed pearls on the ivory body
            for _ in 0..<20 {
                let c = pt(), R = g.s(r.range(0.018, 0.03))
                ctx.stroke(Blossom().path(in: CGRect(x: c.x - R, y: c.y - R, width: R * 2, height: R * 2)),
                           with: .color(t.color(.trim).opacity(r.range(0.3, 0.45))), lineWidth: max(0.6, g.s(0.003)))
            }
            for _ in 0..<46 {
                let c = pt(), d = g.s(r.range(0.006, 0.011))
                let e = Path(ellipseIn: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d))
                ctx.fill(e, with: .color(Color.white.opacity(0.95)))
                ctx.stroke(e, with: .color(t.color(.trim).opacity(0.35)), lineWidth: 0.5)
            }
        case .newyear:
            // gold and silver confetti with a few small firework bursts
            let cols: [Color] = [Color(red: 0.95, green: 0.76, blue: 0.31), Color(red: 0.85, green: 0.86, blue: 0.9), Color(red: 0.55, green: 0.7, blue: 1)]
            for k in 0..<60 {
                let c = pt(), a = r.range(0, .pi), l = g.s(r.range(0.012, 0.022))
                var p = Path(); p.move(to: c); p.addLine(to: CGPoint(x: c.x + l * CGFloat(cos(a)), y: c.y + l * CGFloat(sin(a))))
                ctx.stroke(p, with: .color(cols[k % cols.count].opacity(0.7)), style: StrokeStyle(lineWidth: g.s(0.008), lineCap: .round))
            }
            for _ in 0..<6 {
                let c = pt(), R = g.s(r.range(0.035, 0.05))
                var p = Path()
                for k in 0..<12 {
                    let a = Double(k) * .pi / 6
                    p.move(to: CGPoint(x: c.x + R * 0.35 * CGFloat(cos(a)), y: c.y + R * 0.35 * CGFloat(sin(a))))
                    p.addLine(to: CGPoint(x: c.x + R * CGFloat(cos(a)), y: c.y + R * CGFloat(sin(a))))
                }
                ctx.stroke(p, with: .color(cols[0].opacity(0.45)), style: StrokeStyle(lineWidth: max(0.7, g.s(0.0035)), lineCap: .round))
            }
        case .kids:
            // crayon zigzags and little star doodles
            let cols: [Color] = [Color.white, Color(red: 1, green: 0.85, blue: 0.3), Color(red: 0.6, green: 0.8, blue: 1)]
            for k in 0..<16 {
                let c = pt(), l = g.s(r.range(0.05, 0.08)), zz = g.s(0.012)
                var p = Path(); p.move(to: c)
                for j in 1...5 { p.addLine(to: CGPoint(x: c.x + l * CGFloat(j) / 5, y: c.y + (j % 2 == 0 ? 0 : zz))) }
                ctx.stroke(p, with: .color(cols[k % cols.count].opacity(0.5)), style: StrokeStyle(lineWidth: g.s(0.006), lineCap: .round, lineJoin: .round))
            }
            for _ in 0..<12 {
                let c = pt(), s = g.s(r.range(0.025, 0.04))
                ctx.stroke(StarShape().path(in: CGRect(x: c.x - s / 2, y: c.y - s / 2, width: s, height: s)), with: .color(Color.white.opacity(0.45)), lineWidth: max(0.8, g.s(0.004)))
            }
        case .graduation:
            // small gold stars over the navy body
            for _ in 0..<26 {
                let c = pt(), s = g.s(r.range(0.014, 0.026))
                ctx.fill(StarShape().path(in: CGRect(x: c.x - s / 2, y: c.y - s / 2, width: s, height: s)), with: .color(t.color(.trim).opacity(r.range(0.3, 0.55))))
            }
        case .engagement:
            // four-point sparkles and small outlined hearts over the rose body
            for _ in 0..<26 {
                let c = pt(), s = g.s(r.range(0.016, 0.03))
                ctx.fill(StarShape(points: 4, inner: 0.25).path(in: CGRect(x: c.x - s / 2, y: c.y - s / 2, width: s, height: s)), with: .color(Color.white.opacity(r.range(0.4, 0.7))))
            }
            for _ in 0..<12 {
                let c = pt(), s = g.s(r.range(0.025, 0.04))
                ctx.stroke(MoodHeart().path(in: CGRect(x: c.x - s / 2, y: c.y - s / 2, width: s, height: s)), with: .color(Color.white.opacity(0.45)), lineWidth: max(0.7, g.s(0.0035)))
            }
        case .halloween:
            // pumpkin ribs: soft darker bands running down the body
            for k in 0..<9 {
                let x = b.minX + b.width * (CGFloat(k) + 0.5) / 9
                var p = Path()
                p.move(to: CGPoint(x: x, y: b.minY))
                p.addQuadCurve(to: CGPoint(x: x, y: b.maxY), control: CGPoint(x: x + (x - b.midX) * 0.12, y: b.midY))
                ctx.stroke(p, with: .color(Color(red: 0.55, green: 0.22, blue: 0.02).opacity(0.22)), lineWidth: g.s(0.014))
            }
            for _ in 0..<12 {
                let c = pt(), s = g.s(r.range(0.03, 0.045))
                ctx.fill(BatShape().path(in: CGRect(x: c.x - s, y: c.y - s * 0.4, width: s * 2, height: s * 0.8)), with: .color(Color(red: 0.11, green: 0.08, blue: 0.13).opacity(0.28)))
            }
        }
    }
}

// MARK: - toppers and pins (above the controls' row, under the drawer; never take taps)

struct MoodTop: View {
    @EnvironmentObject var themeStore: ThemeStore
    let lay: BodyLayout

    var body: some View {
        let t = themeStore.theme
        if let m = t.mood, !lay.landscape {
            let g = MoodGrid(lay: lay)
            ZStack(alignment: .topLeading) { content(m, g: g, t: t) }
                .frame(width: lay.size.width, height: lay.size.height, alignment: .topLeading)
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityIdentifier("camera.mood")
                .accessibilityLabel("mood")
                .accessibilityValue(m.rawValue)
        }
    }

    @ViewBuilder private func content(_ m: Mood, g: MoodGrid, t: CameraTheme) -> some View {
        let top = lay.body.minY
        switch m {
        case .funny:
            // two googly eyes peeking over the top edge, stars in the gutters
            Googly(look: CGPoint(x: 0.35, y: 0.3)).frame(width: g.s(0.085), height: g.s(0.085)).position(x: g.p(0.19, 0).x, y: top - g.s(0.018))
            Googly(look: CGPoint(x: -0.3, y: 0.35)).frame(width: g.s(0.085), height: g.s(0.085)).position(x: g.p(0.285, 0).x, y: top - g.s(0.018))
            StarShape().fill(Color(red: 1, green: 0.84, blue: 0.27)).overlay(StarShape().stroke(Color.white, lineWidth: 1))
                .frame(width: g.pinD, height: g.pinD).position(g.leftPin)
            StarShape().fill(Color(red: 1, green: 0.84, blue: 0.27)).overlay(StarShape().stroke(Color.white, lineWidth: 1))
                .frame(width: g.pinD, height: g.pinD).position(g.rightPin)
        case .love:
            // hearts on the viewfinder's top corners, one in the right gutter
            let hs = g.s(0.095)
            MoodHeart().fill(t.rgb(.bezel).tone(0.18).color).overlay(MoodHeart().stroke(Color.white.opacity(0.8), lineWidth: 1.2))
                .frame(width: hs, height: hs).position(x: lay.window.minX + g.s(0.012), y: lay.window.minY + g.s(0.008))
            MoodHeart().fill(t.rgb(.bezel).tone(0.18).color).overlay(MoodHeart().stroke(Color.white.opacity(0.8), lineWidth: 1.2))
                .frame(width: hs, height: hs).position(x: lay.window.maxX - g.s(0.012), y: lay.window.minY + g.s(0.008))
            MoodHeart().fill(Color(red: 1, green: 0.35, blue: 0.51)).overlay(MoodHeart().stroke(Color.white, lineWidth: 1.2))
                .frame(width: g.pinD, height: g.pinD).position(g.rightPin)
        case .rage:
            // metal spikes along the top edge (left of the flash), studs on the bezel
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { _ in
                    SpikeShape().fill(LinearGradient(colors: [Color(white: 0.86), Color(white: 0.58)], startPoint: .leading, endPoint: .trailing))
                        .overlay(SpikeShape().stroke(Color(white: 0.35), lineWidth: 0.8))
                }
            }
            .frame(width: g.s(0.5), height: g.s(0.085))
            .position(x: g.p(0.33, 0).x, y: top - g.s(0.085) / 2 + g.s(0.012))
            let studY1 = lay.window.minY + lay.ring * 0.45, studY2 = lay.window.maxY - lay.ring * 0.45
            ForEach(0..<6, id: \.self) { k in
                let x = lay.window.minX + g.s(0.2) + CGFloat(k) * (lay.window.width - g.s(0.4)) / 5
                Stud(d: g.s(0.024)).position(x: x, y: studY1)
                Stud(d: g.s(0.024)).position(x: x, y: studY2)
            }
        case .luxury:
            // gold diamonds at the top corners of the face
            Diamond().fill(LinearGradient(colors: [Color(red: 1, green: 0.93, blue: 0.7), t.color(.trim)], startPoint: .top, endPoint: .bottom))
                .frame(width: g.s(0.04), height: g.s(0.05)).position(g.p(0.06, 0.05))
            Diamond().fill(LinearGradient(colors: [Color(red: 1, green: 0.93, blue: 0.7), t.color(.trim)], startPoint: .top, endPoint: .bottom))
                .frame(width: g.s(0.04), height: g.s(0.05)).position(g.p(0.94, 0.05))
        case .royal:
            // a gold crown standing on the flash block
            let f = lay.flash
            CrownShape().fill(LinearGradient(colors: [Color(red: 1, green: 0.9, blue: 0.55), t.color(.trim), t.rgb(.trim).tone(-0.25).color], startPoint: .top, endPoint: .bottom))
                .overlay(CrownShape().stroke(t.rgb(.trim).tone(-0.4).color, lineWidth: 1))
                .overlay(alignment: .top) {
                    HStack {
                        Jewel(d: g.s(0.022)); Spacer(); Jewel(d: g.s(0.026)); Spacer(); Jewel(d: g.s(0.022))
                    }
                    .offset(y: -g.s(0.008))
                }
                .frame(width: f.width * 0.9, height: g.s(0.07))
                .position(x: f.midX + f.width * 0.03, y: f.minY - g.s(0.07) / 2 + g.s(0.012))
        case .horror:
            // slime dripping from the top edge (clear of the nameplate and the flash), skulls in the gutters
            let slime = Color(red: 0.55, green: 0.73, blue: 0.25)
            let drips: [(CGFloat, CGFloat)] = [(0.05, 0.16), (0.17, 0.09), (0.25, 0.12), (0.89, 0.13), (0.95, 0.22)]
            ForEach(0..<drips.count, id: \.self) { i in
                let d = drips[i]
                DripShape().fill(LinearGradient(colors: [slime.opacity(0.95), Color(red: 0.42, green: 0.6, blue: 0.18)], startPoint: .top, endPoint: .bottom))
                    .frame(width: g.s(0.034), height: g.s(d.1))
                    .position(x: g.p(d.0, 0).x, y: top + g.s(d.1) / 2 - g.s(0.004))
            }
            Skull(d: g.pinD).position(g.leftPin)
            Skull(d: g.pinD).position(g.rightPin)
        case .party:
            DiscoBall(d: g.s(0.06)).position(g.leftPin)
            StarShape().fill(Color(red: 1, green: 0.88, blue: 0.3)).frame(width: g.pinD, height: g.pinD).position(g.rightPin)
            StarShape().fill(Color(red: 0.13, green: 0.88, blue: 1)).frame(width: g.s(0.04), height: g.s(0.04)).position(x: g.p(0.2, 0).x, y: top - g.s(0.03))
            StarShape().fill(Color(red: 1, green: 0.18, blue: 0.6)).frame(width: g.s(0.032), height: g.s(0.032)).position(x: g.p(0.12, 0).x, y: top - g.s(0.05))
        case .nostalgia:
            EmptyView()
        case .chill:
            SunBadge(d: g.s(0.085)).position(x: g.p(0.06, 0).x, y: top - g.s(0.022))
            Leaf(d: g.pinD).position(g.rightPin)
        case .mystery:
            QMark(size: g.s(0.07)).position(g.leftPin)
            QMark(size: g.s(0.06)).position(g.rightPin)
        case .sad:
            CloudBadge(w: g.s(0.15)).position(x: g.p(0.12, 0).x, y: top - g.s(0.022))
            DropShape().fill(Color.white.opacity(0.85)).frame(width: g.s(0.03), height: g.s(0.042)).position(g.rightPin)
        case .energy:
            BoltShape().fill(Color(red: 1, green: 0.92, blue: 0.24)).overlay(BoltShape().stroke(Color.black, lineWidth: 1.2))
                .frame(width: g.s(0.04), height: g.s(0.07)).position(g.leftPin)
            BoltShape().fill(Color(red: 1, green: 0.92, blue: 0.24)).overlay(BoltShape().stroke(Color.black, lineWidth: 1.2))
                .frame(width: g.s(0.04), height: g.s(0.07)).position(g.rightPin)
            BoltShape().fill(Color(red: 1, green: 0.92, blue: 0.24)).overlay(BoltShape().stroke(Color.black, lineWidth: 1.2))
                .frame(width: g.s(0.045), height: g.s(0.08)).rotationEffect(.degrees(-14))
                .position(x: g.p(0.16, 0).x, y: top - g.s(0.035))
        case .christmas:
            // a soft snow cap along the top edge (left of the flash), holly in the gutters, a bauble on the strap side
            SnowCap().fill(LinearGradient(colors: [Color.white, Color(red: 0.9, green: 0.94, blue: 0.98)], startPoint: .top, endPoint: .bottom))
                .overlay(SnowCap().stroke(Color(red: 0.78, green: 0.84, blue: 0.9), lineWidth: 0.8))
                .shadow(color: Color.black.opacity(0.18), radius: 1.5, y: 1.5)
                .frame(width: g.s(0.56), height: g.s(0.07))
                .position(x: g.p(0.33, 0).x, y: top + g.s(0.012))
            Holly(d: g.s(0.075)).position(g.leftPin)
            Holly(d: g.s(0.07)).position(g.rightPin)
            Bauble(d: g.s(0.06), color: t.color(.buttons)).position(x: g.p(0.08, 0).x, y: top - g.s(0.03))
        case .ramadan:
            // a crescent moon and a hanging lantern on its chain, stars in the gutters
            Crescent().fill(LinearGradient(colors: [Color(red: 1, green: 0.9, blue: 0.6), t.color(.trim)], startPoint: .top, endPoint: .bottom))
                .shadow(color: Color(red: 1, green: 0.85, blue: 0.5).opacity(0.7), radius: 4)
                .frame(width: g.s(0.075), height: g.s(0.075))
                .position(x: g.p(0.1, 0).x, y: top - g.s(0.03))
            Rectangle().fill(t.color(.trim)).frame(width: 1, height: g.s(0.05))
                .position(x: g.p(0.3, 0).x, y: top + g.s(0.022))
            Lantern(d: g.s(0.06), gold: t.color(.trim)).position(x: g.p(0.3, 0).x, y: top + g.s(0.075))
            EightStar().fill(t.color(.trim)).frame(width: g.pinD, height: g.pinD).position(g.leftPin)
            EightStar().fill(t.color(.trim)).frame(width: g.pinD * 0.85, height: g.pinD * 0.85).position(g.rightPin)
        case .birthday:
            // a party hat on the strap side, balloons in the gutters, a bunting line over the top
            PartyCone(d: g.s(0.08)).position(x: g.p(0.09, 0).x, y: top - g.s(0.035))
            Bunting(w: g.s(0.42), h: g.s(0.04)).position(x: g.p(0.36, 0).x, y: top + g.s(0.02))
            Balloon(d: g.s(0.05), color: Color(red: 1, green: 0.36, blue: 0.6)).position(g.leftPin)
            Balloon(d: g.s(0.045), color: Color(red: 1, green: 0.82, blue: 0.25)).position(g.rightPin)
        case .eid:
            // a garland of stars and crescents over the top band, a moon-and-star on the strap side
            MoonStar(d: g.s(0.08), color: Color(red: 0.95, green: 0.8, blue: 0.42))
                .shadow(color: Color(red: 1, green: 0.85, blue: 0.5).opacity(0.6), radius: 3)
                .position(x: g.p(0.09, 0).x, y: top - g.s(0.035))
            StarGarland(w: g.s(0.42), h: g.s(0.06), gold: t.color(.buttons)).position(x: g.p(0.36, 0).x, y: top + g.s(0.03))
            EightStar().fill(t.color(.buttons)).frame(width: g.pinD, height: g.pinD).position(g.leftPin)
            MoonStar(d: g.pinD, color: t.color(.buttons)).position(g.rightPin)
        case .wedding:
            // two gold rings on the strap side, a string of pearls over the top band, blossoms in the gutters
            WeddingRings(d: g.s(0.095)).position(x: g.p(0.1, 0).x, y: top - g.s(0.035))
            PearlString(w: g.s(0.42)).position(x: g.p(0.36, 0).x, y: top + g.s(0.03))
            BlossomPin(d: g.pinD, color: t.color(.trim)).position(g.leftPin)
            BlossomPin(d: g.pinD * 0.85, color: t.color(.trim)).position(g.rightPin)
        case .newyear:
            // a gold firework bursting over the strap side, sparkles in the gutters
            Firework(d: g.s(0.12), color: Color(red: 0.98, green: 0.8, blue: 0.36)).position(x: g.p(0.1, 0).x, y: top - g.s(0.045))
            Firework(d: g.s(0.07), color: Color(red: 0.8, green: 0.84, blue: 0.95)).position(x: g.p(0.22, 0).x, y: top - g.s(0.06))
            StarShape(points: 4, inner: 0.28).fill(Color(red: 0.98, green: 0.82, blue: 0.4)).frame(width: g.pinD, height: g.pinD).position(g.leftPin)
            StarShape(points: 4, inner: 0.28).fill(Color(red: 0.85, green: 0.87, blue: 0.93)).frame(width: g.pinD * 0.85, height: g.pinD * 0.85).position(g.rightPin)
        case .kids:
            // a pinwheel on the strap side, a rainbow over the top band, a star and a heart in the gutters
            Pinwheel(d: g.s(0.085)).position(x: g.p(0.09, 0).x, y: top - g.s(0.045))
            RainbowArc(w: g.s(0.16)).position(x: g.p(0.27, 0).x, y: top + g.s(0.01))
            StarShape().fill(Color(red: 1, green: 0.84, blue: 0.23)).overlay(StarShape().stroke(Color.white, lineWidth: 1))
                .frame(width: g.pinD, height: g.pinD).position(g.leftPin)
            MoodHeart().fill(Color(red: 0.24, green: 0.78, blue: 0.42)).overlay(MoodHeart().stroke(Color.white, lineWidth: 1))
                .frame(width: g.pinD * 0.85, height: g.pinD * 0.85).position(g.rightPin)
        case .graduation:
            // a mortarboard with its gold tassel on the strap side, a diploma and a star in the gutters
            Mortarboard(d: g.s(0.13), gold: t.color(.trim)).position(x: g.p(0.12, 0).x, y: top - g.s(0.035))
            Diploma(d: g.s(0.075)).position(g.leftPin)
            StarShape().fill(t.color(.trim)).frame(width: g.pinD, height: g.pinD).position(g.rightPin)
        case .engagement:
            // a solitaire ring on the strap side, sparkles above it, rose-gold hearts in the gutters
            SolitaireRing(d: g.s(0.1)).position(x: g.p(0.1, 0).x, y: top - g.s(0.04))
            StarShape(points: 4, inner: 0.25).fill(Color.white).frame(width: g.s(0.035), height: g.s(0.035)).position(x: g.p(0.2, 0).x, y: top - g.s(0.05))
            StarShape(points: 4, inner: 0.25).fill(Color.white.opacity(0.8)).frame(width: g.s(0.022), height: g.s(0.022)).position(x: g.p(0.25, 0).x, y: top - g.s(0.025))
            MoodHeart().fill(t.color(.bezel)).overlay(MoodHeart().stroke(Color.white, lineWidth: 1))
                .frame(width: g.pinD, height: g.pinD).position(g.leftPin)
            MoodHeart().fill(t.color(.buttons)).overlay(MoodHeart().stroke(Color.white, lineWidth: 1))
                .frame(width: g.pinD * 0.85, height: g.pinD * 0.85).position(g.rightPin)
        case .halloween:
            // a pumpkin stem on top, a spider hanging from its thread, bats in the gutters
            StemShape().fill(LinearGradient(colors: [Color(red: 0.42, green: 0.55, blue: 0.2), Color(red: 0.25, green: 0.34, blue: 0.12)], startPoint: .leading, endPoint: .trailing))
                .frame(width: g.s(0.05), height: g.s(0.07))
                .position(x: g.p(0.2, 0).x, y: top - g.s(0.028))
            Rectangle().fill(Color.white.opacity(0.55)).frame(width: 0.8, height: g.s(0.09))
                .position(x: g.p(0.33, 0).x, y: top + g.s(0.045))
            Spider(d: g.s(0.045)).position(x: g.p(0.33, 0).x, y: top + g.s(0.1))
            BatShape().fill(Color(red: 0.11, green: 0.08, blue: 0.13)).frame(width: g.s(0.08), height: g.s(0.035)).position(g.leftPin)
            BatShape().fill(Color(red: 0.11, green: 0.08, blue: 0.13)).frame(width: g.s(0.07), height: g.s(0.03)).position(g.rightPin)
        }
    }
}

// MARK: - mood shutter caps

/// Moods with their own shutter cap shape (the cap sinks with the shutter like the round one).
struct MoodCap: View {
    let mood: Mood
    let t: CameraTheme
    let cap: CGFloat
    let u: CGFloat

    static func has(_ m: Mood?) -> Bool { m == .love || m == .royal || m == .funny || m == .halloween || m == .christmas || m == .ramadan || m == .birthday || m == .eid || m == .wedding || m == .newyear || m == .kids || m == .graduation || m == .engagement }

    var body: some View {
        let c = t.rgb(.shutter)
        switch mood {
        case .love:
            ZStack {
                MoodHeart().fill(RadialGradient(colors: [c.tone(0.45).color, c.color, c.tone(-0.2).color], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: cap * 0.7))
                MoodHeart().stroke(c.tone(-0.35).color, lineWidth: 1.5 * u)
                Ellipse().fill(Color.white.opacity(0.55)).frame(width: cap * 0.24, height: cap * 0.13).blur(radius: 2 * u).offset(x: -cap * 0.2, y: -cap * 0.18)
            }
            .frame(width: cap * 1.12, height: cap * 1.05)
        case .royal:
            ZStack {
                GemShape().fill(LinearGradient(colors: [c.tone(0.35).color, c.color, c.tone(-0.3).color], startPoint: .top, endPoint: .bottom))
                GemShape().stroke(c.tone(-0.45).color, lineWidth: 1.5 * u)
                Diamond().fill(c.tone(0.45).color.opacity(0.9)).frame(width: cap * 0.46, height: cap * 0.6)
                Diamond().stroke(Color.white.opacity(0.5), lineWidth: 1).frame(width: cap * 0.46, height: cap * 0.6)
            }
            .frame(width: cap * 1.02, height: cap * 1.02)
        case .halloween:
            // a carved pumpkin cap: ribs, triangle eyes, a toothy grin, a warm glow inside
            ZStack {
                Circle().fill(RadialGradient(colors: [c.tone(0.35).color, c.color, c.tone(-0.3).color], center: UnitPoint(x: 0.38, y: 0.3), startRadius: 0, endRadius: cap * 0.62))
                ForEach(0..<4, id: \.self) { k in
                    Ellipse().stroke(c.tone(-0.35).color.opacity(0.5), lineWidth: 1.2 * u)
                        .frame(width: cap * (0.25 + 0.22 * CGFloat(k)), height: cap * 0.96)
                }
                Triangle().fill(Color(red: 1, green: 0.85, blue: 0.3)).frame(width: cap * 0.2, height: cap * 0.17).offset(x: -cap * 0.17, y: -cap * 0.1)
                Triangle().fill(Color(red: 1, green: 0.85, blue: 0.3)).frame(width: cap * 0.2, height: cap * 0.17).offset(x: cap * 0.17, y: -cap * 0.1)
                GrinShape().fill(Color(red: 1, green: 0.8, blue: 0.25)).frame(width: cap * 0.5, height: cap * 0.18).offset(y: cap * 0.19)
            }
            .frame(width: cap, height: cap)
            .clipShape(Circle())
        case .ramadan:
            // a gold eight-point star cap with a glowing centre
            ZStack {
                Circle().fill(RadialGradient(colors: [c.tone(0.4).color, c.color, c.tone(-0.3).color], center: UnitPoint(x: 0.38, y: 0.3), startRadius: 0, endRadius: cap * 0.62))
                EightStar().fill(LinearGradient(colors: [Color(red: 1, green: 0.95, blue: 0.75), c.tone(-0.15).color], startPoint: .top, endPoint: .bottom))
                    .frame(width: cap * 0.7, height: cap * 0.7)
                EightStar().stroke(c.tone(-0.45).color, lineWidth: 1 * u).frame(width: cap * 0.7, height: cap * 0.7)
                Circle().fill(Color(red: 0.12, green: 0.17, blue: 0.37)).frame(width: cap * 0.22, height: cap * 0.22)
                Circle().strokeBorder(c.tone(-0.4).color, lineWidth: 1.5 * u)
            }
            .frame(width: cap, height: cap)
            .clipShape(Circle())
        case .birthday:
            // a frosted cap with sprinkles
            ZStack {
                Circle().fill(RadialGradient(colors: [Color.white, c.color, c.tone(-0.12).color], center: UnitPoint(x: 0.38, y: 0.3), startRadius: 0, endRadius: cap * 0.62))
                ForEach(0..<14, id: \.self) { k in
                    let a = Double(k) * 2.4
                    let rr = cap * (0.12 + 0.025 * CGFloat(k % 6))
                    Capsule().fill([Color(red: 1, green: 0.36, blue: 0.6), Color(red: 1, green: 0.82, blue: 0.25), Color(red: 0.55, green: 0.85, blue: 0.95), Color(red: 0.7, green: 0.55, blue: 1)][k % 4])
                        .frame(width: cap * 0.11, height: cap * 0.035)
                        .rotationEffect(.radians(a * 1.7))
                        .offset(x: rr * CGFloat(cos(a)), y: rr * CGFloat(sin(a)))
                }
                Circle().strokeBorder(c.tone(-0.3).color, lineWidth: 1.5 * u)
            }
            .frame(width: cap, height: cap)
            .clipShape(Circle())
        case .eid:
            // an ivory cap with a gold moon and star
            ZStack {
                Circle().fill(RadialGradient(colors: [c.tone(0.4).color, c.color, c.tone(-0.2).color], center: UnitPoint(x: 0.38, y: 0.3), startRadius: 0, endRadius: cap * 0.62))
                MoonStar(d: cap * 0.56, color: Color(red: 0.86, green: 0.68, blue: 0.27))
                Circle().strokeBorder(Color(red: 0.86, green: 0.68, blue: 0.27), lineWidth: 1.5 * u)
            }
            .frame(width: cap, height: cap)
            .clipShape(Circle())
        case .wedding:
            // a single pearl
            ZStack {
                Circle().fill(RadialGradient(colors: [Color.white, Color(red: 0.97, green: 0.94, blue: 0.92), Color(red: 0.84, green: 0.78, blue: 0.76)], center: UnitPoint(x: 0.36, y: 0.3), startRadius: 0, endRadius: cap * 0.62))
                Ellipse().fill(Color.white.opacity(0.9)).frame(width: cap * 0.26, height: cap * 0.16).blur(radius: 1.5 * u).offset(x: -cap * 0.16, y: -cap * 0.2)
                Circle().strokeBorder(Color(red: 0.85, green: 0.71, blue: 0.54), lineWidth: 2 * u)
            }
            .frame(width: cap, height: cap)
            .clipShape(Circle())
        case .newyear:
            // a gold mirror-ball cap
            ZStack {
                Circle().fill(RadialGradient(colors: [c.tone(0.45).color, c.color, c.tone(-0.35).color], center: UnitPoint(x: 0.36, y: 0.3), startRadius: 0, endRadius: cap * 0.62))
                ForEach(0..<6, id: \.self) { k in
                    Rectangle().fill(Color.black.opacity(0.16)).frame(width: cap, height: max(0.6, 0.8 * u)).offset(y: cap * (CGFloat(k) - 2.5) / 6)
                    Rectangle().fill(Color.black.opacity(0.16)).frame(width: max(0.6, 0.8 * u), height: cap).offset(x: cap * (CGFloat(k) - 2.5) / 6)
                }
                StarShape(points: 4, inner: 0.25).fill(Color.white).frame(width: cap * 0.3, height: cap * 0.3).offset(x: -cap * 0.18, y: -cap * 0.2)
                Circle().strokeBorder(c.tone(-0.4).color, lineWidth: 1.5 * u)
            }
            .frame(width: cap, height: cap)
            .clipShape(Circle())
        case .kids:
            // a sunny smiley cap
            ZStack {
                Circle().fill(RadialGradient(colors: [c.tone(0.4).color, c.color, c.tone(-0.25).color], center: UnitPoint(x: 0.38, y: 0.3), startRadius: 0, endRadius: cap * 0.62))
                Ellipse().fill(Color(red: 0.16, green: 0.12, blue: 0.12)).frame(width: cap * 0.09, height: cap * 0.12).offset(x: -cap * 0.14, y: -cap * 0.08)
                Ellipse().fill(Color(red: 0.16, green: 0.12, blue: 0.12)).frame(width: cap * 0.09, height: cap * 0.12).offset(x: cap * 0.14, y: -cap * 0.08)
                Ellipse().fill(Color(red: 1, green: 0.45, blue: 0.4).opacity(0.5)).frame(width: cap * 0.13, height: cap * 0.08).offset(x: -cap * 0.27, y: cap * 0.08)
                Ellipse().fill(Color(red: 1, green: 0.45, blue: 0.4).opacity(0.5)).frame(width: cap * 0.13, height: cap * 0.08).offset(x: cap * 0.27, y: cap * 0.08)
                SmileShape().stroke(Color(red: 0.16, green: 0.12, blue: 0.12), style: StrokeStyle(lineWidth: 2.4 * u, lineCap: .round))
                    .frame(width: cap * 0.36, height: cap * 0.15).offset(y: cap * 0.16)
                Circle().strokeBorder(c.tone(-0.35).color, lineWidth: 1.5 * u)
            }
            .frame(width: cap, height: cap)
            .clipShape(Circle())
        case .graduation:
            // a gold seal with a navy star
            ZStack {
                StarShape(points: 18, inner: 0.86).fill(c.tone(-0.12).color)
                Circle().fill(RadialGradient(colors: [c.tone(0.45).color, c.color, c.tone(-0.3).color], center: UnitPoint(x: 0.38, y: 0.3), startRadius: 0, endRadius: cap * 0.5))
                    .frame(width: cap * 0.8, height: cap * 0.8)
                StarShape().fill(Color(red: 0.08, green: 0.16, blue: 0.29)).frame(width: cap * 0.34, height: cap * 0.34)
                Circle().strokeBorder(c.tone(-0.35).color, lineWidth: 1.2 * u).frame(width: cap * 0.8, height: cap * 0.8)
            }
            .frame(width: cap, height: cap)
        case .engagement:
            // a cut diamond cap with a rose-gold rim
            ZStack {
                Circle().fill(RadialGradient(colors: [Color.white, Color(red: 0.93, green: 0.95, blue: 1), Color(red: 0.78, green: 0.82, blue: 0.9)], center: UnitPoint(x: 0.36, y: 0.3), startRadius: 0, endRadius: cap * 0.62))
                GemShape().stroke(Color(red: 0.66, green: 0.72, blue: 0.84), lineWidth: 1 * u).frame(width: cap * 0.62, height: cap * 0.62)
                Diamond().stroke(Color(red: 0.66, green: 0.72, blue: 0.84), lineWidth: 1 * u).frame(width: cap * 0.62, height: cap * 0.62)
                StarShape(points: 4, inner: 0.25).fill(Color.white).frame(width: cap * 0.28, height: cap * 0.28).offset(x: -cap * 0.18, y: -cap * 0.2)
                Circle().strokeBorder(Color(red: 0.79, green: 0.51, blue: 0.48), lineWidth: 2 * u)
            }
            .frame(width: cap, height: cap)
            .clipShape(Circle())
        case .christmas:
            // a glass bauble cap with a gold band and a snow sparkle
            ZStack {
                Circle().fill(RadialGradient(colors: [c.tone(0.5).color, c.color, c.tone(-0.35).color], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: cap * 0.62))
                Rectangle().fill(Color(red: 0.12, green: 0.36, blue: 0.24).opacity(0.85)).frame(width: cap, height: cap * 0.14)
                StarShape(points: 6, inner: 0.35).fill(Color.white.opacity(0.9)).frame(width: cap * 0.22, height: cap * 0.22).offset(x: -cap * 0.2, y: -cap * 0.22)
                Circle().strokeBorder(c.tone(-0.4).color, lineWidth: 1.5 * u)
            }
            .frame(width: cap, height: cap)
            .clipShape(Circle())
        default:
            // funny: a white cap with a googly face
            ZStack {
                Circle().fill(RadialGradient(colors: [Color.white, c.color, c.tone(-0.12).color], center: UnitPoint(x: 0.38, y: 0.3), startRadius: 0, endRadius: cap * 0.62))
                Googly(look: CGPoint(x: 0.4, y: -0.2)).frame(width: cap * 0.3, height: cap * 0.3).offset(x: -cap * 0.17, y: -cap * 0.06)
                Googly(look: CGPoint(x: -0.3, y: 0.3)).frame(width: cap * 0.3, height: cap * 0.3).offset(x: cap * 0.17, y: -cap * 0.06)
                SmileShape().stroke(Color(red: 0.16, green: 0.12, blue: 0.12), style: StrokeStyle(lineWidth: 2.6 * u, lineCap: .round))
                    .frame(width: cap * 0.34, height: cap * 0.14).offset(y: cap * 0.2)
            }
            .frame(width: cap, height: cap)
        }
    }
}

// MARK: - small vector parts

struct MoodHeart: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let n = 64
        for i in 0...n {
            let t = Double(i) / Double(n) * 2 * .pi
            let x = 16 * pow(sin(t), 3)
            let y = 13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t)
            let pt = CGPoint(x: r.midX + CGFloat(x / 34) * r.width, y: r.midY - CGFloat((y + 2.5) / 31) * r.height)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

struct StarShape: Shape {
    var points = 5
    var inner: CGFloat = 0.45
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2
        for i in 0..<(2 * points) {
            let a = (-90 + Double(i) * 180 / Double(points)) * .pi / 180
            let rr = i % 2 == 0 ? R : R * inner
            let pt = CGPoint(x: c.x + rr * CGFloat(cos(a)), y: c.y + rr * CGFloat(sin(a)))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

struct BoltShape: Shape {
    func path(in r: CGRect) -> Path {
        let pts: [(CGFloat, CGFloat)] = [(0.62, 0), (0.05, 0.56), (0.45, 0.56), (0.3, 1), (0.95, 0.4), (0.55, 0.4), (0.75, 0)]
        var p = Path()
        for (i, q) in pts.enumerated() {
            let pt = CGPoint(x: r.minX + q.0 * r.width, y: r.minY + q.1 * r.height)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

struct SpikeShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.08, y: r.maxY))
        p.addLine(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - r.width * 0.08, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

struct Diamond: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.midY))
        p.closeSubpath()
        return p
    }
}

/// Octagon gem.
struct GemShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2
        for i in 0..<8 {
            let a = (-90 + 22.5 + Double(i) * 45) * .pi / 180
            let pt = CGPoint(x: c.x + R * CGFloat(cos(a)), y: c.y + R * CGFloat(sin(a)))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

struct CrownShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.18))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.25, y: r.minY + r.height * 0.6))
        p.addLine(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.75, y: r.minY + r.height * 0.6))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.18))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

struct DripShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, bulb = w * 0.5
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - w * 0.12, y: r.maxY - bulb * 1.6))
        p.addArc(center: CGPoint(x: r.midX, y: r.maxY - bulb), radius: bulb, startAngle: .degrees(-30), endAngle: .degrees(210), clockwise: false)
        p.addLine(to: CGPoint(x: r.minX + w * 0.12, y: r.maxY - bulb * 1.6))
        p.closeSubpath()
        return p
    }
}

struct DropShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let R = r.width / 2
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY - R), control: CGPoint(x: r.maxX, y: r.minY + r.height * 0.4))
        p.addArc(center: CGPoint(x: r.midX, y: r.maxY - R), radius: R, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        p.addQuadCurve(to: CGPoint(x: r.midX, y: r.minY), control: CGPoint(x: r.minX, y: r.minY + r.height * 0.4))
        return p
    }
}

struct SmileShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.midX, y: r.maxY * 1.6 - r.minY * 0.6))
        return p
    }
}

struct Googly: View {
    var look: CGPoint
    var body: some View {
        GeometryReader { g in
            let d = min(g.size.width, g.size.height)
            ZStack {
                Circle().fill(Color.white)
                Circle().strokeBorder(Color(white: 0.12), lineWidth: max(1, d * 0.1))
                Circle().fill(Color(white: 0.08)).frame(width: d * 0.46, height: d * 0.46)
                    .overlay(Circle().fill(Color.white).frame(width: d * 0.13, height: d * 0.13).offset(x: -d * 0.07, y: -d * 0.07))
                    .offset(x: look.x * d * 0.2, y: look.y * d * 0.2)
            }
            .frame(width: d, height: d)
        }
    }
}

private struct Stud: View {
    let d: CGFloat
    var body: some View {
        Circle().fill(RadialGradient(colors: [Color(white: 0.97), Color(white: 0.62)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: d * 0.6))
            .overlay(Circle().strokeBorder(Color(white: 0.3), lineWidth: 0.6))
            .frame(width: d, height: d)
    }
}

private struct Jewel: View {
    let d: CGFloat
    var body: some View {
        Circle().fill(RadialGradient(colors: [Color(red: 1, green: 0.6, blue: 0.65), Color(red: 0.88, green: 0.23, blue: 0.35)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: d * 0.6))
            .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 0.6))
            .frame(width: d, height: d)
    }
}

private struct Skull: View {
    let d: CGFloat
    var body: some View {
        let bone = Color(red: 0.92, green: 0.92, blue: 0.88)
        ZStack {
            Ellipse().fill(bone).frame(width: d, height: d * 0.85).offset(y: -d * 0.08)
            RoundedRectangle(cornerRadius: d * 0.08).fill(bone).frame(width: d * 0.56, height: d * 0.32).offset(y: d * 0.3)
            Circle().fill(Color(white: 0.08)).frame(width: d * 0.26, height: d * 0.26).offset(x: -d * 0.2, y: -d * 0.06)
            Circle().fill(Color(white: 0.08)).frame(width: d * 0.26, height: d * 0.26).offset(x: d * 0.2, y: -d * 0.06)
            Triangle().fill(Color(white: 0.15)).frame(width: d * 0.12, height: d * 0.1).rotationEffect(.degrees(180)).offset(y: d * 0.12)
        }
        .frame(width: d, height: d * 1.1)
    }
}

private struct DiscoBall: View {
    let d: CGFloat
    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [Color.white, Color(white: 0.75), Color(white: 0.5)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: d * 0.6))
            ForEach(-2..<3, id: \.self) { k in
                Rectangle().fill(Color(white: 0.45)).frame(width: d, height: 0.7).offset(y: CGFloat(k) * d * 0.17)
                Rectangle().fill(Color(white: 0.45)).frame(width: 0.7, height: d).offset(x: CGFloat(k) * d * 0.17)
            }
            .clipShape(Circle())
            StarShape(points: 4, inner: 0.3).fill(Color.white).frame(width: d * 0.4, height: d * 0.4).offset(x: -d * 0.22, y: -d * 0.22)
        }
        .frame(width: d, height: d)
    }
}

private struct SunBadge: View {
    let d: CGFloat
    var body: some View {
        ZStack {
            StarShape(points: 10, inner: 0.72).fill(Color(red: 1, green: 0.78, blue: 0.24))
            Circle().fill(Color(red: 1, green: 0.88, blue: 0.35)).frame(width: d * 0.56, height: d * 0.56)
            // sunglasses
            HStack(spacing: d * 0.02) {
                Capsule().fill(Color(white: 0.1)).frame(width: d * 0.2, height: d * 0.12)
                Capsule().fill(Color(white: 0.1)).frame(width: d * 0.2, height: d * 0.12)
            }
            .offset(y: -d * 0.02)
        }
        .frame(width: d, height: d)
    }
}

private struct Leaf: View {
    let d: CGFloat
    var body: some View {
        ZStack {
            Ellipse().fill(Color(red: 0.47, green: 0.78, blue: 0.59)).frame(width: d, height: d * 0.5)
            Rectangle().fill(Color(red: 0.27, green: 0.55, blue: 0.39)).frame(width: d, height: 1.2)
        }
        .rotationEffect(.degrees(-35))
        .frame(width: d, height: d)
    }
}

private struct QMark: View {
    let size: CGFloat
    var body: some View {
        Text(verbatim: "?")
            .font(.system(size: size, weight: .black, design: .rounded))
            .foregroundStyle(Color(red: 0.78, green: 0.71, blue: 1.0))
            .shadow(color: Color(red: 0.62, green: 0.52, blue: 1.0).opacity(0.8), radius: 4)
            .frame(width: size, height: size * 1.1)
    }
}

private struct CloudBadge: View {
    let w: CGFloat
    var body: some View {
        let c = Color(red: 0.93, green: 0.95, blue: 0.98)
        ZStack {
            Circle().fill(c).frame(width: w * 0.42, height: w * 0.42).offset(x: -w * 0.24, y: w * 0.05)
            Circle().fill(c).frame(width: w * 0.56, height: w * 0.56).offset(y: -w * 0.04)
            Circle().fill(c).frame(width: w * 0.42, height: w * 0.42).offset(x: w * 0.24, y: w * 0.05)
            Capsule().fill(c).frame(width: w * 0.9, height: w * 0.28).offset(y: w * 0.12)
        }
        .shadow(color: Color(red: 0.3, green: 0.38, blue: 0.47).opacity(0.25), radius: 2, y: 1.5)
        .frame(width: w, height: w * 0.7)
    }
}

// MARK: - mood glyph (cards, Styles)

/// A tiny emblem for a mood (on the picker cards and the Styles list).
struct MoodGlyph: View {
    let mood: Mood
    let d: CGFloat
    var body: some View {
        Group {
            switch mood {
            case .funny: Googly(look: CGPoint(x: 0.3, y: 0.3))
            case .love: MoodHeart().fill(Color(red: 0.91, green: 0.26, blue: 0.44))
            case .rage: SpikeShape().fill(Color(white: 0.75))
            case .luxury: Diamond().fill(Color(red: 0.79, green: 0.64, blue: 0.3))
            case .royal: CrownShape().fill(Color(red: 0.91, green: 0.76, blue: 0.35))
            case .horror: Skull(d: d * 0.85)
            case .party: DiscoBall(d: d * 0.9)
            case .nostalgia:
                VStack(spacing: 0) {
                    ForEach([0xE5533C, 0xF19A3E, 0xF6C945, 0x5BA56E] as [UInt32], id: \.self) { c in hexRGB(c).color }
                }
                .clipShape(RoundedRectangle(cornerRadius: d * 0.15))
            case .chill: SunBadge(d: d)
            case .mystery: QMark(size: d * 0.9)
            case .sad: CloudBadge(w: d)
            case .energy: BoltShape().fill(Color(red: 1, green: 0.92, blue: 0.24)).overlay(BoltShape().stroke(Color.black, lineWidth: 1))
            case .christmas: Holly(d: d)
            case .halloween: JackGlyph(d: d)
            case .ramadan: Crescent().fill(Color(red: 0.89, green: 0.74, blue: 0.4))
            case .birthday: Balloon(d: d * 0.7, color: Color(red: 1, green: 0.36, blue: 0.6))
            case .eid: MoonStar(d: d * 0.9, color: Color(red: 0.88, green: 0.71, blue: 0.31))
            case .wedding: WeddingRings(d: d)
            case .newyear: Firework(d: d, color: Color(red: 0.95, green: 0.76, blue: 0.31))
            case .kids: Pinwheel(d: d * 0.9)
            case .graduation: Mortarboard(d: d, gold: Color(red: 0.91, green: 0.76, blue: 0.35))
            case .engagement: SolitaireRing(d: d)
            }
        }
        .frame(width: d, height: d)
    }
}


// MARK: - occasion parts (build 19, original drawings)

/// A soft lumpy snow cap that sits on the top edge.
struct SnowCap: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        let bumps = 7
        let w = r.width / CGFloat(bumps)
        p.addLine(to: CGPoint(x: r.minX, y: r.midY))
        for k in 0..<bumps {
            let x0 = r.minX + CGFloat(k) * w
            let hk: CGFloat = [0.0, 0.25, 0.1, 0.3, 0.05, 0.2, 0.12][k % 7]
            p.addQuadCurve(to: CGPoint(x: x0 + w, y: r.midY), control: CGPoint(x: x0 + w / 2, y: r.minY + r.height * hk - r.height * 0.1))
        }
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        // drips of snow under the edge
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY), control: CGPoint(x: r.midX, y: r.maxY + r.height * 0.25))
        p.closeSubpath()
        return p
    }
}

/// Two holly leaves and three berries.
struct Holly: View {
    let d: CGFloat
    var body: some View {
        let leaf = Color(red: 0.13, green: 0.47, blue: 0.27)
        ZStack {
            HollyLeaf().fill(leaf).overlay(HollyLeaf().stroke(Color(red: 0.07, green: 0.3, blue: 0.16), lineWidth: 0.8))
                .frame(width: d * 0.62, height: d * 0.32).rotationEffect(.degrees(-28)).offset(x: -d * 0.2, y: d * 0.05)
            HollyLeaf().fill(leaf).overlay(HollyLeaf().stroke(Color(red: 0.07, green: 0.3, blue: 0.16), lineWidth: 0.8))
                .frame(width: d * 0.62, height: d * 0.32).rotationEffect(.degrees(28)).offset(x: d * 0.2, y: d * 0.05)
            ForEach(0..<3, id: \.self) { k in
                Circle().fill(RadialGradient(colors: [Color(red: 1, green: 0.45, blue: 0.42), Color(red: 0.78, green: 0.08, blue: 0.12)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: d * 0.12))
                    .frame(width: d * 0.2, height: d * 0.2)
                    .offset(x: CGFloat(k - 1) * d * 0.12, y: k == 1 ? -d * 0.12 : -d * 0.02)
            }
        }
        .frame(width: d, height: d)
    }
}

struct HollyLeaf: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        let n = 4
        for k in 0..<n {
            let x = r.minX + r.width * CGFloat(k + 1) / CGFloat(n)
            p.addQuadCurve(to: CGPoint(x: x, y: k == n - 1 ? r.midY : r.minY + r.height * 0.12), control: CGPoint(x: x - r.width / CGFloat(n) * 0.5, y: r.minY + r.height * 0.32))
        }
        for k in (0..<n).reversed() {
            let x = r.minX + r.width * CGFloat(k) / CGFloat(n)
            p.addQuadCurve(to: CGPoint(x: x, y: k == 0 ? r.midY : r.maxY - r.height * 0.12), control: CGPoint(x: x + r.width / CGFloat(n) * 0.5, y: r.maxY - r.height * 0.32))
        }
        p.closeSubpath()
        return p
    }
}

struct Bauble: View {
    let d: CGFloat
    let color: Color
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: d * 0.04).fill(Color(red: 0.85, green: 0.7, blue: 0.35)).frame(width: d * 0.26, height: d * 0.16).offset(y: -d * 0.5)
            Circle().fill(RadialGradient(colors: [Color.white.opacity(0.9), color, color.opacity(0.75)], center: UnitPoint(x: 0.32, y: 0.28), startRadius: 0, endRadius: d * 0.6))
                .frame(width: d, height: d)
        }
        .frame(width: d, height: d * 1.2)
    }
}

struct BatShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height
        func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * w, y: r.minY + y * h) }
        p.move(to: q(0.5, 0.25))
        p.addLine(to: q(0.46, 0.05)); p.addLine(to: q(0.43, 0.3))
        p.addQuadCurve(to: q(0.0, 0.2), control: q(0.2, 0.05))
        p.addQuadCurve(to: q(0.12, 0.62), control: q(0.1, 0.45))
        p.addQuadCurve(to: q(0.26, 0.58), control: q(0.2, 0.5))
        p.addQuadCurve(to: q(0.38, 0.7), control: q(0.33, 0.58))
        p.addQuadCurve(to: q(0.5, 1.0), control: q(0.45, 0.78))
        p.addQuadCurve(to: q(0.62, 0.7), control: q(0.55, 0.78))
        p.addQuadCurve(to: q(0.74, 0.58), control: q(0.67, 0.58))
        p.addQuadCurve(to: q(0.88, 0.62), control: q(0.8, 0.5))
        p.addQuadCurve(to: q(1.0, 0.2), control: q(0.9, 0.45))
        p.addQuadCurve(to: q(0.57, 0.3), control: q(0.8, 0.05))
        p.addLine(to: q(0.54, 0.05))
        p.closeSubpath()
        return p
    }
}

struct StemShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.2, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX + r.width * 0.55, y: r.minY), control: CGPoint(x: r.minX + r.width * 0.1, y: r.midY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.12))
        p.addQuadCurve(to: CGPoint(x: r.minX + r.width * 0.8, y: r.maxY), control: CGPoint(x: r.minX + r.width * 0.55, y: r.midY))
        p.closeSubpath()
        return p
    }
}

struct GrinShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        // zig-zag teeth along the top, smooth curve below
        let n = 5
        for k in 0..<n {
            let x0 = r.minX + r.width * CGFloat(k) / CGFloat(n)
            p.addLine(to: CGPoint(x: x0 + r.width / CGFloat(n) / 2, y: r.minY + r.height * 0.35))
            p.addLine(to: CGPoint(x: x0 + r.width / CGFloat(n), y: r.minY))
        }
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY), control: CGPoint(x: r.midX, y: r.maxY * 1.5 - r.minY * 0.5))
        p.closeSubpath()
        return p
    }
}

struct Spider: View {
    let d: CGFloat
    var body: some View {
        let ink = Color(red: 0.1, green: 0.07, blue: 0.12)
        ZStack {
            ForEach(0..<4, id: \.self) { k in
                let a = Double(k) * 22 - 33
                Capsule().fill(ink).frame(width: d * 1.15, height: max(0.8, d * 0.06)).rotationEffect(.degrees(a))
            }
            Circle().fill(ink).frame(width: d * 0.5, height: d * 0.5).offset(y: d * 0.08)
            Circle().fill(ink).frame(width: d * 0.32, height: d * 0.32).offset(y: -d * 0.2)
            Circle().fill(Color.red.opacity(0.9)).frame(width: d * 0.07, height: d * 0.07).offset(x: -d * 0.06, y: -d * 0.22)
            Circle().fill(Color.red.opacity(0.9)).frame(width: d * 0.07, height: d * 0.07).offset(x: d * 0.06, y: -d * 0.22)
        }
        .frame(width: d * 1.2, height: d)
    }
}

/// Jack-o'-lantern emblem for the picker cards.
struct JackGlyph: View {
    let d: CGFloat
    var body: some View {
        ZStack {
            Ellipse().fill(Color(red: 0.95, green: 0.5, blue: 0.1)).frame(width: d, height: d * 0.84)
            Triangle().fill(Color(red: 0.2, green: 0.1, blue: 0.05)).frame(width: d * 0.2, height: d * 0.17).offset(x: -d * 0.17, y: -d * 0.08)
            Triangle().fill(Color(red: 0.2, green: 0.1, blue: 0.05)).frame(width: d * 0.2, height: d * 0.17).offset(x: d * 0.17, y: -d * 0.08)
            GrinShape().fill(Color(red: 0.2, green: 0.1, blue: 0.05)).frame(width: d * 0.5, height: d * 0.16).offset(y: d * 0.16)
            StemShape().fill(Color(red: 0.35, green: 0.5, blue: 0.18)).frame(width: d * 0.18, height: d * 0.2).offset(y: -d * 0.46)
        }
        .frame(width: d, height: d)
    }
}


// MARK: - occasion parts (build 20, original drawings)

/// Eight-point star (two overlapping squares).
struct EightStar: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2
        for i in 0..<16 {
            let a = (-90 + Double(i) * 22.5) * .pi / 180
            let rr = i % 2 == 0 ? R : R * 0.72
            let pt = CGPoint(x: c.x + rr * CGFloat(cos(a)), y: c.y + rr * CGFloat(sin(a)))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

struct Crescent: Shape {
    func path(in r: CGRect) -> Path {
        let R = min(r.width, r.height) / 2
        let c = CGPoint(x: r.midX, y: r.midY)
        var outer = Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: R * 2, height: R * 2))
        let inner = Path(ellipseIn: CGRect(x: c.x - R * 0.55, y: c.y - R * 1.02, width: R * 1.8, height: R * 1.8))
        outer = outer.subtracting(inner)
        return outer
    }
}

/// A small fanoos-style lantern: domed cap, glowing panels, gold frame.
struct Lantern: View {
    let d: CGFloat
    let gold: Color
    var body: some View {
        ZStack {
            Circle().fill(Color(red: 1, green: 0.8, blue: 0.4).opacity(0.45)).frame(width: d * 1.5, height: d * 1.5).blur(radius: d * 0.25)
            VStack(spacing: 0) {
                Circle().fill(gold).frame(width: d * 0.16, height: d * 0.16)
                Triangle().fill(gold).rotationEffect(.degrees(180)).frame(width: d * 0.5, height: d * 0.22)
                RoundedRectangle(cornerRadius: d * 0.06).fill(LinearGradient(colors: [Color(red: 1, green: 0.93, blue: 0.62), Color(red: 1, green: 0.66, blue: 0.25)], startPoint: .top, endPoint: .bottom))
                    .overlay(HStack(spacing: d * 0.1) { ForEach(0..<2, id: \.self) { _ in Rectangle().fill(gold).frame(width: max(1, d * 0.04)) } })
                    .overlay(RoundedRectangle(cornerRadius: d * 0.06).stroke(gold, lineWidth: max(1, d * 0.05)))
                    .frame(width: d * 0.46, height: d * 0.5)
                Triangle().fill(gold).frame(width: d * 0.4, height: d * 0.16)
            }
        }
        .frame(width: d, height: d * 1.2)
    }
}

struct PartyCone: View {
    let d: CGFloat
    var body: some View {
        ZStack {
            // Triangle() points down; turned over so the cone stands on its base
            Triangle().fill(LinearGradient(colors: [Color(red: 0.86, green: 0.2, blue: 0.48), Color(red: 1, green: 0.36, blue: 0.6)], startPoint: .leading, endPoint: .trailing))
                .rotationEffect(.degrees(180))
            Triangle().fill(Color.white.opacity(0.35)).scaleEffect(x: 0.35, y: 1, anchor: .top).rotationEffect(.degrees(180)).offset(x: -d * 0.08)
            Circle().fill(Color(red: 1, green: 0.84, blue: 0.27)).frame(width: d * 0.22, height: d * 0.22).offset(y: -d * 0.5)
        }
        .frame(width: d * 0.7, height: d)
        .rotationEffect(.degrees(-12))
    }
}

struct Balloon: View {
    let d: CGFloat
    let color: Color
    var body: some View {
        VStack(spacing: 0) {
            Ellipse().fill(RadialGradient(colors: [Color.white.opacity(0.9), color, color.opacity(0.85)], center: UnitPoint(x: 0.32, y: 0.28), startRadius: 0, endRadius: d * 0.6))
                .frame(width: d, height: d * 1.18)
            Triangle().fill(color).rotationEffect(.degrees(180)).frame(width: d * 0.16, height: d * 0.1)
            Rectangle().fill(Color.white.opacity(0.7)).frame(width: 0.8, height: d * 0.4)
        }
        .frame(width: d, height: d * 1.7)
    }
}

/// A string of little flags.
struct Bunting: View {
    let w: CGFloat
    let h: CGFloat
    var body: some View {
        let cols: [Color] = [Color(red: 1, green: 0.36, blue: 0.6), Color(red: 1, green: 0.82, blue: 0.25), Color(red: 0.55, green: 0.85, blue: 0.95), Color(red: 0.7, green: 0.55, blue: 1), Color.white]
        ZStack(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.8)).frame(height: 1)
            HStack(spacing: w * 0.02) {
                ForEach(0..<7, id: \.self) { k in
                    Triangle().fill(cols[k % cols.count]).frame(width: w * 0.11, height: h)
                }
            }
        }
        .frame(width: w, height: h)
    }
}


// MARK: - occasion parts (build 21, original drawings)

/// Five round petals.
struct Blossom: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2
        for i in 0..<5 {
            let a = Double(i) * 2 * .pi / 5 - .pi / 2
            let pc = CGPoint(x: c.x + R * 0.5 * CGFloat(cos(a)), y: c.y + R * 0.5 * CGFloat(sin(a)))
            p.addEllipse(in: CGRect(x: pc.x - R * 0.5, y: pc.y - R * 0.5, width: R, height: R))
        }
        return p
    }
}

/// A crescent with a small star in its opening.
struct MoonStar: View {
    let d: CGFloat
    let color: Color
    var body: some View {
        ZStack {
            Crescent().fill(color).frame(width: d, height: d)
            StarShape().fill(color).frame(width: d * 0.32, height: d * 0.32).offset(x: d * 0.24, y: -d * 0.04)
        }
        .frame(width: d, height: d)
    }
}

/// A string with stars and crescents hanging from it.
struct StarGarland: View {
    let w: CGFloat
    let h: CGFloat
    let gold: Color
    var body: some View {
        ZStack(alignment: .top) {
            Rectangle().fill(gold.opacity(0.9)).frame(height: 1)
            HStack(alignment: .top, spacing: 0) {
                ForEach(0..<6, id: \.self) { k in
                    VStack(spacing: 0) {
                        Rectangle().fill(gold.opacity(0.8)).frame(width: 0.8, height: h * (k % 2 == 0 ? 0.4 : 0.18))
                        Group {
                            if k % 2 == 0 { EightStar().fill(gold) } else { Crescent().fill(gold) }
                        }
                        .frame(width: h * 0.42, height: h * 0.42)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .shadow(color: Color(red: 1, green: 0.85, blue: 0.45).opacity(0.5), radius: 2)
        .frame(width: w, height: h, alignment: .top)
    }
}

/// Two interlocked gold rings with a small stone.
struct WeddingRings: View {
    let d: CGFloat
    var body: some View {
        let gold = LinearGradient(colors: [Color(red: 1, green: 0.93, blue: 0.72), Color(red: 0.8, green: 0.62, blue: 0.3)], startPoint: .topLeading, endPoint: .bottomTrailing)
        ZStack {
            Circle().strokeBorder(gold, lineWidth: d * 0.09).frame(width: d * 0.62, height: d * 0.62).offset(x: -d * 0.17)
            Circle().strokeBorder(gold, lineWidth: d * 0.09).frame(width: d * 0.62, height: d * 0.62).offset(x: d * 0.17, y: d * 0.04)
            Diamond().fill(Color.white).overlay(Diamond().stroke(Color(red: 0.7, green: 0.76, blue: 0.88), lineWidth: 0.8))
                .frame(width: d * 0.16, height: d * 0.18).offset(x: d * 0.17, y: -d * 0.28)
        }
        .frame(width: d, height: d)
        .shadow(color: Color.black.opacity(0.18), radius: 1.5, y: 1)
    }
}

struct BlossomPin: View {
    let d: CGFloat
    let color: Color
    var body: some View {
        ZStack {
            Blossom().fill(Color.white)
            Blossom().stroke(color, lineWidth: 0.8)
            Circle().fill(color).frame(width: d * 0.28, height: d * 0.28)
        }
        .frame(width: d, height: d)
        .shadow(color: Color.black.opacity(0.15), radius: 1, y: 0.8)
    }
}

/// A gently sagging string of pearls.
struct PearlString: View {
    let w: CGFloat
    var body: some View {
        let n = 15
        ZStack(alignment: .topLeading) {
            ForEach(0..<n, id: \.self) { k in
                let t: CGFloat = CGFloat(k) / CGFloat(n - 1)
                let px: CGFloat = w * 0.02 + t * w * 0.96
                let sag: CGFloat = 4 * t * (1 - t)
                let py: CGFloat = w * 0.02 + sag * w * 0.08
                Circle().fill(RadialGradient(colors: [Color.white, Color(red: 0.93, green: 0.89, blue: 0.85)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: w * 0.02))
                    .frame(width: w * 0.035, height: w * 0.035)
                    .shadow(color: Color.black.opacity(0.18), radius: 0.8, y: 0.6)
                    .position(x: px, y: py)
            }
        }
        .frame(width: w, height: w * 0.12)
    }
}

/// A firework burst.
struct Firework: View {
    let d: CGFloat
    let color: Color
    var body: some View {
        ZStack {
            Circle().fill(color.opacity(0.25)).frame(width: d * 0.7, height: d * 0.7).blur(radius: d * 0.12)
            ForEach(0..<12, id: \.self) { k in
                Capsule().fill(LinearGradient(colors: [color.opacity(0.0), color], startPoint: .bottom, endPoint: .top))
                    .frame(width: max(1, d * 0.05), height: d * 0.3)
                    .offset(y: -d * 0.28)
                    .rotationEffect(.degrees(Double(k) * 30))
            }
            Circle().fill(Color.white).frame(width: d * 0.1, height: d * 0.1)
        }
        .frame(width: d, height: d)
    }
}


// MARK: - occasion parts (build 22, original drawings)

/// One pinwheel blade in the top-right quarter (rotated for the others).
struct PinBlade: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.midY))
        p.addLine(to: CGPoint(x: r.midX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.2), control: CGPoint(x: r.maxX - r.width * 0.08, y: r.minY - r.height * 0.04))
        p.closeSubpath()
        return p
    }
}

struct Pinwheel: View {
    let d: CGFloat
    var body: some View {
        let cols: [Color] = [Color(red: 1, green: 0.29, blue: 0.24), Color(red: 1, green: 0.82, blue: 0.23), Color(red: 0.18, green: 0.49, blue: 0.96), Color(red: 0.24, green: 0.78, blue: 0.42)]
        ZStack {
            Capsule().fill(Color(white: 0.94)).frame(width: max(1.5, d * 0.06), height: d * 0.7).offset(y: d * 0.36)
            ZStack {
                ForEach(0..<4, id: \.self) { k in
                    PinBlade().fill(cols[k]).rotationEffect(.degrees(Double(k) * 90))
                }
                Circle().fill(Color.white).frame(width: d * 0.12, height: d * 0.12)
            }
            .frame(width: d, height: d)
            .shadow(color: Color.black.opacity(0.18), radius: 1.2, y: 1)
        }
        .frame(width: d, height: d)
    }
}

/// A five-band rainbow (upper half circles).
struct RainbowArc: View {
    let w: CGFloat
    var body: some View {
        let cols: [Color] = [Color(red: 1, green: 0.29, blue: 0.24), Color(red: 1, green: 0.6, blue: 0.15), Color(red: 1, green: 0.84, blue: 0.23),
                             Color(red: 0.24, green: 0.78, blue: 0.42), Color(red: 0.18, green: 0.49, blue: 0.96)]
        ZStack {
            ForEach(0..<5, id: \.self) { k in
                Circle().trim(from: 0.5, to: 1.0)
                    .stroke(cols[k], style: StrokeStyle(lineWidth: w * 0.045, lineCap: .round))
                    .frame(width: w * (1 - 0.09 * CGFloat(k)), height: w * (1 - 0.09 * CGFloat(k)))
            }
        }
        .frame(width: w, height: w)
    }
}

/// A graduation cap with a gold tassel.
struct Mortarboard: View {
    let d: CGFloat
    let gold: Color
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: d * 0.05).fill(Color(red: 0.07, green: 0.09, blue: 0.15)).frame(width: d * 0.5, height: d * 0.22).offset(y: d * 0.12)
            Diamond().fill(LinearGradient(colors: [Color(red: 0.22, green: 0.25, blue: 0.35), Color(red: 0.06, green: 0.07, blue: 0.11)], startPoint: .top, endPoint: .bottom))
                .frame(width: d, height: d * 0.36)
            Diamond().stroke(Color.white.opacity(0.25), lineWidth: 0.8).frame(width: d, height: d * 0.36)
            Path { p in
                p.move(to: CGPoint(x: d * 0.5, y: d * 0.5))
                p.addQuadCurve(to: CGPoint(x: d * 0.86, y: d * 0.68), control: CGPoint(x: d * 0.8, y: d * 0.48))
            }
            .stroke(gold, lineWidth: max(1, d * 0.025))
            Circle().fill(gold).frame(width: d * 0.07, height: d * 0.07)
            Capsule().fill(gold).frame(width: d * 0.06, height: d * 0.2).position(x: d * 0.86, y: d * 0.78)
        }
        .frame(width: d, height: d)
        .shadow(color: Color.black.opacity(0.25), radius: 1.5, y: 1)
    }
}

/// A rolled diploma tied with a red ribbon.
struct Diploma: View {
    let d: CGFloat
    var body: some View {
        ZStack {
            Capsule().fill(LinearGradient(colors: [Color(red: 1, green: 0.98, blue: 0.92), Color(red: 0.86, green: 0.82, blue: 0.72)], startPoint: .top, endPoint: .bottom))
                .frame(width: d, height: d * 0.3)
            Rectangle().fill(Color(red: 0.75, green: 0.16, blue: 0.2)).frame(width: d * 0.1, height: d * 0.3)
        }
        .rotationEffect(.degrees(-30))
        .frame(width: d, height: d)
        .shadow(color: Color.black.opacity(0.2), radius: 1, y: 0.8)
    }
}

/// A rose-gold ring with a cut stone.
struct SolitaireRing: View {
    let d: CGFloat
    var body: some View {
        let rose = LinearGradient(colors: [Color(red: 1, green: 0.86, blue: 0.8), Color(red: 0.79, green: 0.51, blue: 0.48)], startPoint: .topLeading, endPoint: .bottomTrailing)
        ZStack {
            Circle().strokeBorder(rose, lineWidth: d * 0.08).frame(width: d * 0.66, height: d * 0.66).offset(y: d * 0.14)
            GemShape().fill(LinearGradient(colors: [Color.white, Color(red: 0.82, green: 0.88, blue: 1)], startPoint: .top, endPoint: .bottom))
                .overlay(GemShape().stroke(Color(red: 0.6, green: 0.68, blue: 0.85), lineWidth: 0.8))
                .frame(width: d * 0.3, height: d * 0.3).offset(y: -d * 0.25)
            StarShape(points: 4, inner: 0.2).fill(Color.white).frame(width: d * 0.2, height: d * 0.2).offset(x: d * 0.2, y: -d * 0.38)
        }
        .frame(width: d, height: d)
        .shadow(color: Color.black.opacity(0.18), radius: 1.5, y: 1)
    }
}
