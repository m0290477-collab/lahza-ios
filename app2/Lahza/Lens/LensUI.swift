import SwiftUI
import UIKit

// R3 UI (SPEC §7.2): a face button on the glass opens the lens tray at the bottom of the viewfinder: category chips,
// then one lens per swipe with a live preview on the glass, a haptic tick per lens, "None" first. Skinned with the
// world's colours; the last lens is remembered per camera.

final class LensController: ObservableObject {
    static let shared = LensController()
    @Published var trayOpen = false
    @Published private(set) var lens: LensID = .none
    @Published var category: LensCategory = .fun
    @Published var toast: String?

    private init() {
        LensEngine.shared.onCritical = { [weak self] in
            self?.lens = .none
            self?.show("Lenses paused: the phone is very warm")
        }
    }

    /// The world changed (or the app started): its colours, and the lens last used with this camera.
    func worldChanged(_ w: ThemeWorld) {
        LensEngine.shared.style = Self.style(for: w)
        let saved = LensID(rawValue: UserDefaults.standard.string(forKey: "lens." + w.id) ?? "") ?? .none
        if saved != lens { apply(saved, save: false) }
    }

    func select(_ l: LensID) {
        guard l != lens else { return }
        Feedback.shared.play(l == .none ? .button : .knob, intensity: 0.7)
        apply(l, save: true)
        if !l.hint.isEmpty { show(l.hint) }
    }

    private func apply(_ l: LensID, save: Bool) {
        lens = l
        if l != .none { category = l.category }
        LensEngine.shared.lens = l
        if LaunchArgs.uiTesting, l != .none { LensEngine.shared.inject([Self.demoFace]) }
        if save { UserDefaults.standard.set(l.rawValue, forKey: "lens." + WorldStore.shared.world.id) }
    }

    func toggleTray() {
        Feedback.shared.play(trayOpen ? .drawerClose : .drawerOpen, intensity: 0.6)
        withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) { trayOpen.toggle() }
    }

    func show(_ s: String) {
        withAnimation(.easeOut(duration: 0.2)) { toast = s }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            if self?.toast == s { withAnimation(.easeIn(duration: 0.2)) { self?.toast = nil } }
        }
    }

    static func style(for w: ThemeWorld) -> LensStyle {
        func ui(_ hex: String) -> UIColor { let c = RGB(hex: hex); return UIColor(red: c.r, green: c.g, blue: c.b, alpha: 1) }
        return LensStyle(worldID: w.id, accent: ui(w.palette.accent), trim: ui(w.materials["trim"]?.color ?? w.palette.accent),
                         glow: ui(w.palette.glow), cream: ui(w.palette.cream))
    }

    /// A centred face for UI tests and the simulator (its demo picture has no face for Vision to find).
    static var demoFace: LensFace {
        let b = CGRect(x: 0.3, y: 0.32, width: 0.4, height: 0.34)
        func ring(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat, _ n: Int, from: Double = 0, to: Double = 2 * .pi) -> [CGPoint] {
            (0..<n).map { i in let a = from + (to - from) * Double(i) / Double(max(1, n - 1)); return CGPoint(x: c.x + cos(a) * rx, y: c.y + sin(a) * ry) }
        }
        return LensFace(box: b,
                        contour: ring(CGPoint(x: 0.5, y: 0.5), 0.2, 0.18, 17, from: .pi, to: 2 * .pi),
                        leftEye: ring(CGPoint(x: 0.42, y: 0.55), 0.035, 0.012, 8),
                        rightEye: ring(CGPoint(x: 0.58, y: 0.55), 0.035, 0.012, 8),
                        leftBrow: ring(CGPoint(x: 0.42, y: 0.6), 0.045, 0.008, 5, from: 0, to: .pi),
                        rightBrow: ring(CGPoint(x: 0.58, y: 0.6), 0.045, 0.008, 5, from: 0, to: .pi),
                        nose: [CGPoint(x: 0.5, y: 0.55), CGPoint(x: 0.49, y: 0.5), CGPoint(x: 0.5, y: 0.46), CGPoint(x: 0.51, y: 0.5)],
                        outerLips: ring(CGPoint(x: 0.5, y: 0.4), 0.06, 0.02, 10),
                        innerLips: ring(CGPoint(x: 0.5, y: 0.4), 0.045, 0.008, 8))
    }
}

/// The face button on the glass (top-right corner).
struct LensButton: View {
    let u: CGFloat
    @ObservedObject var lenses = LensController.shared
    var body: some View {
        Button { lenses.toggleTray() } label: {
            ZStack {
                Circle().fill(Color.black.opacity(0.38))
                LensGlyph(lens: lenses.lens == .none ? .googly : lenses.lens, color: lenses.lens == .none ? .white : W.accent)
                    .frame(width: 22 * u, height: 22 * u)
            }
            .frame(width: 34 * u, height: 34 * u)
            .overlay(Circle().strokeBorder(lenses.lens == .none ? Color.white.opacity(0.4) : W.accent, lineWidth: 1.5))
            .padding(5 * u)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("btn.lens")
        .accessibilityLabel("Face lenses")
        .accessibilityValue(lenses.lens.name)
    }
}

/// The tray: category chips + a paging carousel, at the bottom of the glass.
struct LensTray: View {
    let u: CGFloat
    @ObservedObject var lenses = LensController.shared
    @State private var scrolled: LensID?

    var body: some View {
        VStack(spacing: 6 * u) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6 * u) {
                    ForEach(LensCategory.allCases) { c in
                        let on = c == lenses.category
                        Button {
                            lenses.category = c
                            Feedback.shared.play(.filterClick, intensity: 0.5)
                            scrolled = LensID.lenses.first { $0.category == c }
                        } label: {
                            Text(verbatim: c.rawValue).font(W.font(11 * u, .bold))
                                .foregroundStyle(on ? W.onAccent : Color.white)
                                .padding(.horizontal, 10 * u).frame(height: 24 * u)
                                .background(Capsule().fill(on ? W.accent : Color.black.opacity(0.4)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("lens.cat.\(c.rawValue.lowercased())")
                    }
                }
                .padding(.horizontal, 10 * u)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8 * u) {
                    ForEach([LensID.none] + LensID.lenses) { l in
                        let on = l == lenses.lens
                        Button { lenses.select(l) } label: {
                            VStack(spacing: 3 * u) {
                                ZStack {
                                    Circle().fill(Color.black.opacity(0.45))
                                    if l == .none {
                                        Image(systemName: "nosign").font(.system(size: 18 * u, weight: .semibold)).foregroundStyle(.white)
                                    } else {
                                        LensGlyph(lens: l, color: on ? W.accent : .white).frame(width: 30 * u, height: 30 * u)
                                    }
                                }
                                .frame(width: 50 * u, height: 50 * u)
                                .overlay(Circle().strokeBorder(on ? W.accent : Color.white.opacity(0.25), lineWidth: on ? 3 : 1))
                                .scaleEffect(on ? 1.08 : 1)
                                Text(verbatim: l.name).font(W.font(9 * u, .semibold)).foregroundStyle(.white)
                                    .lineLimit(1).minimumScaleFactor(0.7).frame(width: 60 * u)
                                    .shadow(color: .black.opacity(0.6), radius: 2)
                            }
                        }
                        .buttonStyle(.plain)
                        .id(l)
                        .accessibilityIdentifier("lens.item.\(l.rawValue)")
                        .accessibilityLabel(l.name)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 10 * u)
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $scrolled, anchor: .center)
            .frame(height: 72 * u)
        }
        .padding(.vertical, 8 * u)
        .background(LinearGradient(colors: [.clear, Color.black.opacity(0.45)], startPoint: .top, endPoint: .bottom))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lens.tray")
        .onAppear { scrolled = lenses.lens }
        .onChange(of: scrolled) { _, s in
            if let s, s.category != lenses.category, s != .none { lenses.category = s.category }
            if s != nil { Feedback.shared.hapticOnly(.focusTick, intensity: 0.5) }
        }
    }
}

/// A small drawn mark for each lens (Lahza's own glyphs, not system emoji).
struct LensGlyph: View {
    let lens: LensID
    let color: Color
    var body: some View {
        Canvas { ctx, s in
            let w = s.width, h = s.height
            let c = CGPoint(x: w / 2, y: h / 2)
            func circle(_ p: CGPoint, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)) }
            switch lens {
            case .googly, .none:
                for x in [0.3, 0.7] {
                    ctx.fill(circle(CGPoint(x: w * x, y: h * 0.5), w * 0.2), with: .color(.white))
                    ctx.stroke(circle(CGPoint(x: w * x, y: h * 0.5), w * 0.2), with: .color(color), lineWidth: 1.5)
                    ctx.fill(circle(CGPoint(x: w * x, y: h * 0.6), w * 0.09), with: .color(.black))
                }
            case .bobble, .squish, .chatterbox:
                let sy: CGFloat = lens == .squish ? 0.32 : 0.42
                ctx.stroke(Path(ellipseIn: CGRect(x: w * 0.18, y: h * (0.5 - sy), width: w * 0.64, height: h * sy * 2)), with: .color(color), lineWidth: 2)
                if lens == .chatterbox { ctx.fill(Path(ellipseIn: CGRect(x: w * 0.38, y: h * 0.58, width: w * 0.24, height: h * 0.16)), with: .color(color)) }
            case .softGlow, .goldenHour:
                ctx.fill(circle(c, w * 0.22), with: .color(color))
                for i in 0..<8 {
                    let a = Double(i) / 8 * 2 * .pi
                    var p = Path(); p.move(to: CGPoint(x: c.x + cos(a) * w * 0.3, y: c.y + sin(a) * w * 0.3)); p.addLine(to: CGPoint(x: c.x + cos(a) * w * 0.45, y: c.y + sin(a) * w * 0.45))
                    ctx.stroke(p, with: .color(color.opacity(lens == .softGlow ? 0.5 : 1)), lineWidth: 1.5)
                }
            case .freckleKiss:
                for (x, y) in [(0.3, 0.5), (0.38, 0.6), (0.25, 0.62), (0.7, 0.5), (0.62, 0.6), (0.75, 0.62)] { ctx.fill(circle(CGPoint(x: w * x, y: h * y), w * 0.05), with: .color(color)) }
            case .paperFold, .neonWire, .porcelain, .liquidChrome:
                var p = Path()
                p.move(to: CGPoint(x: w * 0.5, y: h * 0.1)); p.addLine(to: CGPoint(x: w * 0.85, y: h * 0.4)); p.addLine(to: CGPoint(x: w * 0.65, y: h * 0.9))
                p.addLine(to: CGPoint(x: w * 0.35, y: h * 0.9)); p.addLine(to: CGPoint(x: w * 0.15, y: h * 0.4)); p.closeSubpath()
                p.move(to: CGPoint(x: w * 0.5, y: h * 0.1)); p.addLine(to: CGPoint(x: w * 0.5, y: h * 0.9))
                p.move(to: CGPoint(x: w * 0.15, y: h * 0.4)); p.addLine(to: CGPoint(x: w * 0.85, y: h * 0.4))
                ctx.stroke(p, with: .color(color), lineWidth: lens == .neonWire ? 2 : 1.4)
            case .crownHalo:
                var p = Path()
                p.move(to: CGPoint(x: w * 0.15, y: h * 0.75)); p.addLine(to: CGPoint(x: w * 0.15, y: h * 0.35)); p.addLine(to: CGPoint(x: w * 0.35, y: h * 0.55))
                p.addLine(to: CGPoint(x: w * 0.5, y: h * 0.25)); p.addLine(to: CGPoint(x: w * 0.65, y: h * 0.55)); p.addLine(to: CGPoint(x: w * 0.85, y: h * 0.35))
                p.addLine(to: CGPoint(x: w * 0.85, y: h * 0.75)); p.closeSubpath()
                ctx.fill(p, with: .color(color))
            case .specsShop:
                ctx.stroke(circle(CGPoint(x: w * 0.3, y: h * 0.5), w * 0.17), with: .color(color), lineWidth: 2)
                ctx.stroke(circle(CGPoint(x: w * 0.7, y: h * 0.5), w * 0.17), with: .color(color), lineWidth: 2)
                var p = Path(); p.move(to: CGPoint(x: w * 0.47, y: h * 0.5)); p.addLine(to: CGPoint(x: w * 0.53, y: h * 0.5)); ctx.stroke(p, with: .color(color), lineWidth: 2)
            case .hatRack:
                var p = Path()
                p.move(to: CGPoint(x: w * 0.1, y: h * 0.75)); p.addLine(to: CGPoint(x: w * 0.9, y: h * 0.75))
                p.move(to: CGPoint(x: w * 0.25, y: h * 0.75)); p.addLine(to: CGPoint(x: w * 0.5, y: h * 0.15)); p.addLine(to: CGPoint(x: w * 0.75, y: h * 0.75))
                ctx.stroke(p, with: .color(color), lineWidth: 2)
            case .heartRain:
                var p = Path()
                p.move(to: CGPoint(x: w * 0.5, y: h * 0.82))
                p.addCurve(to: CGPoint(x: w * 0.5, y: h * 0.3), control1: CGPoint(x: w * 0.0, y: h * 0.45), control2: CGPoint(x: w * 0.3, y: h * 0.05))
                p.addCurve(to: CGPoint(x: w * 0.5, y: h * 0.82), control1: CGPoint(x: w * 0.7, y: h * 0.05), control2: CGPoint(x: w * 1.0, y: h * 0.45))
                ctx.fill(p, with: .color(color))
            case .snowGlobe:
                ctx.stroke(circle(CGPoint(x: w * 0.5, y: h * 0.45), w * 0.33), with: .color(color), lineWidth: 1.6)
                ctx.fill(Path(CGRect(x: w * 0.25, y: h * 0.8, width: w * 0.5, height: h * 0.1)), with: .color(color))
                for (x, y) in [(0.4, 0.35), (0.6, 0.45), (0.48, 0.58)] { ctx.fill(circle(CGPoint(x: w * x, y: h * y), w * 0.04), with: .color(color)) }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A short line on the glass (lens hint, thermal notice).
struct LensToast: View {
    let u: CGFloat
    @ObservedObject var lenses = LensController.shared
    var body: some View {
        if let t = lenses.toast {
            Text(verbatim: t).font(W.font(12 * u, .bold)).foregroundStyle(.white)
                .padding(.horizontal, 12 * u).frame(height: 26 * u)
                .background(Capsule().fill(Color.black.opacity(0.5)))
                .transition(.opacity)
                .accessibilityIdentifier("lens.toast")
        }
    }
}
