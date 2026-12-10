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
                var p = Path(); p.move(to: c); p.addLine(to: CGPoint(x: c.x + l * cos(a), y: c.y + l * sin(a)))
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
                var p = Path(); p.move(to: c); p.addLine(to: CGPoint(x: c.x + l * cos(a), y: c.y + l * sin(a)))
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

    static func has(_ m: Mood?) -> Bool { m == .love || m == .royal || m == .funny }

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
            let pt = CGPoint(x: c.x + rr * cos(a), y: c.y + rr * sin(a))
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
            let pt = CGPoint(x: c.x + R * cos(a), y: c.y + R * sin(a))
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
            }
        }
        .frame(width: d, height: d)
    }
}
