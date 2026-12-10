import SwiftUI
import UIKit

// MARK: - stickers

/// What a sticker is: a system emoji, or one of Lahza's own drawn stickers (original vector art).
enum StickerKind: Hashable {
    case emoji(String)
    case art(String)

    var id: String {
        switch self {
        case .emoji(let e): return "e." + e.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: "-")
        case .art(let a): return "a." + a
        }
    }
}

/// One sticker placed on the photo. Position is a fraction of the photo (0...1), scale 1 = a fifth of its width.
struct PlacedSticker: Identifiable, Equatable {
    let id = UUID()
    var kind: StickerKind
    var pos: CGPoint
    var scale: CGFloat = 1
    var angle: Double = 0
}

/// The sticker shop: every pack is free and made for Lahza.
struct StickerPack: Identifiable {
    let id: String
    let icon: String
    let items: [StickerKind]
    var title: String { L("deco.cat.\(id)") }

    static let all: [StickerPack] = [
        StickerPack(id: "funny", icon: "theatermasks.fill", items: [
            .art("glasses"), .art("moustache"), .art("crown"), .art("sparkles"), .art("partyhat"), .art("blush"),
            .emoji("🕶️"), .emoji("🥸"), .emoji("🎩"), .emoji("👑"), .emoji("🎉"), .emoji("🦄"), .emoji("🐱"), .emoji("🍕"),
        ]),
        StickerPack(id: "hearts", icon: "heart.fill", items: [
            .art("heart"), .art("heartpink"), .art("hearts3"),
            .emoji("❤️"), .emoji("🧡"), .emoji("💛"), .emoji("💚"), .emoji("💙"), .emoji("💜"), .emoji("🤍"), .emoji("💖"), .emoji("💘"), .emoji("💕"), .emoji("😍"),
        ]),
        StickerPack(id: "emoji", icon: "face.smiling.inverse", items: [
            .emoji("😀"), .emoji("😂"), .emoji("🥳"), .emoji("😎"), .emoji("🤪"), .emoji("🤩"), .emoji("😇"), .emoji("🥹"),
            .emoji("😜"), .emoji("🤠"), .emoji("😴"), .emoji("🙈"), .emoji("🔥"), .emoji("⭐️"), .emoji("🌴"), .emoji("☀️"),
        ]),
        StickerPack(id: "words", icon: "text.bubble.fill", items: [
            .art("bubble.wow"), .art("bubble.yasalam"), .art("bubble.lol"), .art("bubble.habibi"),
            .art("burst.hi"), .art("burst.lahza"), .art("burst.yay"), .art("burst.wallah"),
        ]),
    ]
}

/// Draws any sticker at a side length `s`.
struct StickerArt: View {
    let kind: StickerKind
    let s: CGFloat

    var body: some View {
        switch kind {
        case .emoji(let e):
            Text(verbatim: e).font(.system(size: s * 0.78)).frame(width: s, height: s)
        case .art(let name):
            art(name).frame(width: s, height: s)
        }
    }

    @ViewBuilder private func art(_ name: String) -> some View {
        let ink = Color(red: 0.16, green: 0.12, blue: 0.12)
        switch name {
        case "glasses":
            ZStack {
                Capsule().fill(ink).frame(width: s * 0.2, height: s * 0.06).offset(y: -s * 0.03)
                ForEach([-1.0, 1.0], id: \.self) { side in
                    ZStack {
                        Circle().fill(Color(red: 0.55, green: 0.80, blue: 0.95).opacity(0.35))
                        Circle().strokeBorder(ink, lineWidth: s * 0.07)
                        Capsule().fill(Color.white.opacity(0.85)).frame(width: s * 0.05, height: s * 0.14).rotationEffect(.degrees(30)).offset(x: -s * 0.06, y: -s * 0.05)
                    }
                    .frame(width: s * 0.4, height: s * 0.4)
                    .offset(x: CGFloat(side) * s * 0.25)
                }
            }
        case "moustache":
            Moustache().fill(LinearGradient(colors: [Color(red: 0.30, green: 0.18, blue: 0.12), Color(red: 0.16, green: 0.09, blue: 0.06)], startPoint: .top, endPoint: .bottom))
                .overlay(Moustache().stroke(Color.white.opacity(0.25), lineWidth: s * 0.01))
                .frame(width: s, height: s * 0.4)
        case "crown":
            ZStack {
                Crown().fill(LinearGradient(colors: [Color(red: 1.0, green: 0.86, blue: 0.35), Color(red: 0.93, green: 0.63, blue: 0.13)], startPoint: .top, endPoint: .bottom))
                Crown().stroke(Color(red: 0.62, green: 0.38, blue: 0.06), lineWidth: s * 0.025)
                HStack(spacing: s * 0.1) {
                    ForEach(0..<3, id: \.self) { k in
                        Circle().fill(k == 1 ? Color(red: 0.93, green: 0.30, blue: 0.40) : Color(red: 0.35, green: 0.62, blue: 0.95))
                            .frame(width: s * 0.1, height: s * 0.1)
                            .overlay(Circle().fill(Color.white.opacity(0.7)).frame(width: s * 0.03).offset(x: -s * 0.015, y: -s * 0.015))
                    }
                }
                .offset(y: s * 0.13)
            }
            .frame(width: s, height: s * 0.72)
        case "sparkles":
            ZStack {
                Twinkle().fill(Color(red: 1.0, green: 0.85, blue: 0.30)).frame(width: s * 0.62, height: s * 0.62).offset(x: -s * 0.1, y: s * 0.08)
                Twinkle().fill(Color.white).frame(width: s * 0.3, height: s * 0.3).offset(x: s * 0.28, y: -s * 0.24)
                Twinkle().fill(Color(red: 1.0, green: 0.62, blue: 0.55)).frame(width: s * 0.22, height: s * 0.22).offset(x: s * 0.3, y: s * 0.3)
            }
            .shadow(color: .black.opacity(0.2), radius: s * 0.02, y: s * 0.02)
        case "partyhat":
            ZStack {
                PartyHat().fill(LinearGradient(colors: [Color(red: 0.55, green: 0.80, blue: 0.97), Color(red: 0.36, green: 0.56, blue: 0.90)], startPoint: .leading, endPoint: .trailing))
                PartyHat().stroke(ink.opacity(0.6), lineWidth: s * 0.02)
                ForEach(0..<3, id: \.self) { k in
                    Circle().fill(Color(red: 1.0, green: 0.85, blue: 0.3)).frame(width: s * 0.07).offset(x: CGFloat(k - 1) * s * 0.08, y: CGFloat(k) * s * 0.18 - s * 0.05)
                }
                Circle().fill(Color(red: 0.94, green: 0.45, blue: 0.48)).frame(width: s * 0.16).offset(y: -s * 0.42)
            }
        case "blush":
            HStack(spacing: s * 0.34) {
                ForEach(0..<2, id: \.self) { _ in
                    Ellipse().fill(Color(red: 1.0, green: 0.45, blue: 0.52).opacity(0.65)).frame(width: s * 0.3, height: s * 0.18).blur(radius: s * 0.02)
                }
            }
        case "heart":
            heart(Color(red: 0.93, green: 0.26, blue: 0.33))
        case "heartpink":
            heart(Color(red: 1.0, green: 0.55, blue: 0.70))
        case "hearts3":
            ZStack {
                HeartShape().fill(Color(red: 0.93, green: 0.26, blue: 0.33)).frame(width: s * 0.5, height: s * 0.46).offset(x: -s * 0.14, y: s * 0.1)
                HeartShape().fill(Color(red: 1.0, green: 0.55, blue: 0.70)).frame(width: s * 0.34, height: s * 0.31).offset(x: s * 0.24, y: -s * 0.14)
                HeartShape().fill(Color.white).frame(width: s * 0.22, height: s * 0.2).offset(x: s * 0.26, y: s * 0.28)
            }
            .shadow(color: .black.opacity(0.18), radius: s * 0.02, y: s * 0.02)
        default:
            if name.hasPrefix("bubble.") {
                WordBubble(text: Self.word(name), s: s)
            } else if name.hasPrefix("burst.") {
                WordBurst(text: Self.word(name), s: s)
            } else {
                Color.clear
            }
        }
    }

    private func heart(_ c: Color) -> some View {
        ZStack {
            HeartShape().fill(Color.white).frame(width: s * 0.98, height: s * 0.9)
            HeartShape().fill(LinearGradient(colors: [c.opacity(0.85), c], startPoint: .top, endPoint: .bottom)).frame(width: s * 0.84, height: s * 0.76)
            Ellipse().fill(Color.white.opacity(0.6)).frame(width: s * 0.16, height: s * 0.1).rotationEffect(.degrees(-30)).offset(x: -s * 0.2, y: -s * 0.18)
        }
    }

    static func word(_ name: String) -> String {
        switch name {
        case "bubble.wow": return "WOW!"
        case "bubble.yasalam": return "Wow!"
        case "bubble.lol": return "LOL"
        case "bubble.habibi": return "Love it"
        case "burst.hi": return "Hi!"
        case "burst.lahza": return "lahza"
        case "burst.yay": return "YAY!"
        case "burst.wallah": return "No way!"
        default: return ""
        }
    }
}

struct WordBubble: View {
    let text: String
    let s: CGFloat
    var body: some View {
        ZStack {
            SpeechBubble().fill(Color.white)
            SpeechBubble().stroke(Color(red: 0.16, green: 0.12, blue: 0.12), lineWidth: s * 0.035)
            Text(verbatim: text)
                .font(.system(size: s * 0.2, weight: .black, design: .rounded))
                .foregroundStyle(Color(red: 0.16, green: 0.12, blue: 0.12))
                .lineLimit(1).minimumScaleFactor(0.4)
                .padding(.horizontal, s * 0.1)
                .offset(y: -s * 0.06)
        }
        .frame(width: s, height: s * 0.72)
    }
}

struct WordBurst: View {
    let text: String
    let s: CGFloat
    var body: some View {
        ZStack {
            Burst(points: 12).fill(Color(red: 1.0, green: 0.84, blue: 0.28))
            Burst(points: 12).stroke(Color(red: 0.85, green: 0.38, blue: 0.20), lineWidth: s * 0.03)
            Text(verbatim: text)
                .font(.system(size: s * 0.2, weight: .black, design: .rounded))
                .foregroundStyle(Color(red: 0.75, green: 0.20, blue: 0.22))
                .lineLimit(1).minimumScaleFactor(0.4)
                .padding(.horizontal, s * 0.18)
        }
    }
}

// MARK: - shapes (Lahza's own sticker art)

struct Moustache: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height, x = r.minX, y = r.minY
        p.move(to: CGPoint(x: x + w * 0.5, y: y + h * 0.28))
        p.addCurve(to: CGPoint(x: x + w * 0.02, y: y + h * 0.38), control1: CGPoint(x: x + w * 0.38, y: y - h * 0.05), control2: CGPoint(x: x + w * 0.12, y: y + h * 0.05))
        p.addCurve(to: CGPoint(x: x + w * 0.16, y: y + h * 0.18), control1: CGPoint(x: x - w * 0.02, y: y + h * 0.3), control2: CGPoint(x: x + w * 0.06, y: y + h * 0.16))
        p.addCurve(to: CGPoint(x: x + w * 0.5, y: y + h * 0.95), control1: CGPoint(x: x + w * 0.1, y: y + h * 0.9), control2: CGPoint(x: x + w * 0.4, y: y + h * 1.05))
        p.addCurve(to: CGPoint(x: x + w * 0.84, y: y + h * 0.18), control1: CGPoint(x: x + w * 0.6, y: y + h * 1.05), control2: CGPoint(x: x + w * 0.9, y: y + h * 0.9))
        p.addCurve(to: CGPoint(x: x + w * 0.98, y: y + h * 0.38), control1: CGPoint(x: x + w * 0.94, y: y + h * 0.16), control2: CGPoint(x: x + w * 1.02, y: y + h * 0.3))
        p.addCurve(to: CGPoint(x: x + w * 0.5, y: y + h * 0.28), control1: CGPoint(x: x + w * 0.88, y: y + h * 0.05), control2: CGPoint(x: x + w * 0.62, y: y - h * 0.05))
        p.closeSubpath()
        return p
    }
}

struct Crown: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height, x = r.minX, y = r.minY
        p.move(to: CGPoint(x: x + w * 0.1, y: y + h * 0.95))
        p.addLine(to: CGPoint(x: x + w * 0.04, y: y + h * 0.2))
        p.addLine(to: CGPoint(x: x + w * 0.3, y: y + h * 0.5))
        p.addLine(to: CGPoint(x: x + w * 0.5, y: y + h * 0.05))
        p.addLine(to: CGPoint(x: x + w * 0.7, y: y + h * 0.5))
        p.addLine(to: CGPoint(x: x + w * 0.96, y: y + h * 0.2))
        p.addLine(to: CGPoint(x: x + w * 0.9, y: y + h * 0.95))
        p.closeSubpath()
        return p
    }
}

/// A four-point twinkle star.
struct Twinkle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), a = r.width / 2, b = r.height / 2
        p.move(to: CGPoint(x: c.x, y: c.y - b))
        p.addQuadCurve(to: CGPoint(x: c.x + a, y: c.y), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + b), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x - a, y: c.y), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - b), control: c)
        p.closeSubpath()
        return p
    }
}

struct PartyHat: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY + r.height * 0.1))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.2, y: r.maxY - r.height * 0.05))
        p.addQuadCurve(to: CGPoint(x: r.maxX - r.width * 0.2, y: r.maxY - r.height * 0.05), control: CGPoint(x: r.midX, y: r.maxY + r.height * 0.06))
        p.closeSubpath()
        return p
    }
}

struct HeartShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height, x = r.minX, y = r.minY
        p.move(to: CGPoint(x: x + w * 0.5, y: y + h))
        p.addCurve(to: CGPoint(x: x, y: y + h * 0.3), control1: CGPoint(x: x + w * 0.2, y: y + h * 0.78), control2: CGPoint(x: x, y: y + h * 0.55))
        p.addArc(center: CGPoint(x: x + w * 0.25, y: y + h * 0.27), radius: w * 0.25, startAngle: .degrees(175), endAngle: .degrees(-20), clockwise: false)
        p.addLine(to: CGPoint(x: x + w * 0.5, y: y + h * 0.2))
        p.addArc(center: CGPoint(x: x + w * 0.75, y: y + h * 0.27), radius: w * 0.25, startAngle: .degrees(200), endAngle: .degrees(5), clockwise: false)
        p.addCurve(to: CGPoint(x: x + w * 0.5, y: y + h), control1: CGPoint(x: x + w, y: y + h * 0.55), control2: CGPoint(x: x + w * 0.8, y: y + h * 0.78))
        p.closeSubpath()
        return p
    }
}

struct SpeechBubble: Shape {
    func path(in r: CGRect) -> Path {
        let body = CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height * 0.78)
        var p = Path(roundedRect: body, cornerRadius: body.height * 0.42, style: .continuous)
        var tail = Path()
        tail.move(to: CGPoint(x: r.minX + r.width * 0.26, y: body.maxY - 2))
        tail.addLine(to: CGPoint(x: r.minX + r.width * 0.18, y: r.maxY))
        tail.addLine(to: CGPoint(x: r.minX + r.width * 0.44, y: body.maxY - 2))
        tail.closeSubpath()
        p.addPath(tail)
        return p
    }
}

struct Burst: Shape {
    let points: Int
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY)
        let n = points * 2
        for i in 0..<n {
            let a = CGFloat(Double(i) / Double(n) * 2 * Double.pi - Double.pi / 2)
            let k: CGFloat = i % 2 == 0 ? 1 : 0.72
            let pt = CGPoint(x: c.x + cos(a) * r.width / 2 * k, y: c.y + sin(a) * r.height / 2 * k)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

// MARK: - editor

/// Decorate a print: pick stickers from the (free) shop, drag to move, pinch to resize, twist to turn,
/// tap the × to remove. Save writes a new decorated copy to the album and to Photos.
struct DecorateView: View {
    let item: RollItem
    let close: () -> Void
    @EnvironmentObject var roll: RollStore
    @EnvironmentObject var settings: AppSettings
    @State private var image: UIImage?
    @State private var stickers: [PlacedSticker] = []
    @State private var selected: UUID?
    @State private var pack = "funny"
    @State private var saving = false
    @State private var saved = false
    // live two-finger gesture on the selected sticker
    @State private var pinch: CGFloat = 1
    @State private var twist: Double = 0
    @State private var dragFrom: CGPoint?
    @State private var lastCanvas: CGSize = .zero

    var body: some View {
        ZStack {
            Clay.backdrop.ignoresSafeArea()
            VStack(spacing: 10) {
                header
                GeometryReader { g in
                    let fit = canvasSize(in: g.size)
                    let _ = DispatchQueue.main.async { if lastCanvas != fit { lastCanvas = fit } }
                    // the whole print is the canvas: stickers go on the photo or on the white frame
                    canvas(size: fit)
                        .frame(width: fit.width, height: fit.height)
                        .shadow(color: Clay.shadow.opacity(0.3), radius: 12, y: 8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if let sel = selected, stickers.contains(where: { $0.id == sel }) {
                    // build 18: a big, easy delete for the selected sticker (the small × on the sticker stays too)
                    Button {
                        Feedback.shared.play(.button)
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                            stickers.removeAll { $0.id == sel }
                            selected = nil
                        }
                    } label: {
                        Label(L("deco.delete"), systemImage: "trash.fill")
                            .font(Clay.font(15, .heavy)).foregroundStyle(.white)
                            .padding(.horizontal, 18).frame(height: 44)
                            .background(Capsule().fill(Color(red: 0.86, green: 0.22, blue: 0.2)))
                    }
                    .buttonStyle(PressStyle(depth: 2))
                    .accessibilityIdentifier("deco.delete")
                } else {
                    Text(verbatim: L("deco.hint"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                        .frame(minHeight: 44)
                }
                FrameChoice(withFrame: $settings.printFrame, compact: true)
                shop
            }
            if saved {
                Label(L("deco.saved"), systemImage: "checkmark.circle.fill")
                    .font(Clay.font(17, .heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 18).frame(height: 48)
                    .background(Capsule().fill(Color.black.opacity(0.85)))
                    .transition(.scale.combined(with: .opacity))
                    .accessibilityIdentifier("deco.saved")
            }
        }
        .environment(\.colorScheme, .dark)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityIdentifier("deco.view")
        .onAppear {
            image = roll.image(item)
            if LaunchArgs.has("--demo-stickers") && stickers.isEmpty {
                // card fractions: the photo window is y 0.052...0.817 of the print; below it is the white margin
                stickers = [
                    PlacedSticker(kind: .art("crown"), pos: CGPoint(x: 0.5, y: 0.2), scale: 1.5, angle: -8),
                    PlacedSticker(kind: .art("glasses"), pos: CGPoint(x: 0.3, y: 0.5), scale: 1.2, angle: 6),
                    PlacedSticker(kind: .art("bubble.yasalam"), pos: CGPoint(x: 0.68, y: 0.905), scale: 1.3, angle: 4),
                    PlacedSticker(kind: .emoji("💖"), pos: CGPoint(x: 0.16, y: 0.9), scale: 1.0, angle: -10),
                    PlacedSticker(kind: .emoji("⭐️"), pos: CGPoint(x: 0.94, y: 0.06), scale: 0.8, angle: 12),
                ]
                stickers = stickers.map { st in var c = st; c.pos = Self.clamped(st.pos, st); return c }
                selected = stickers.last?.id
                if LaunchArgs.has("--demo-export") {
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 4_000_000_000)
                        save()
                    }
                }
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: saved)
    }

    private var header: some View {
        HStack {
            Button {
                Feedback.shared.play(.pop)
                close()
            } label: { Image(systemName: "xmark") }
                .buttonStyle(ClayButtonStyle(size: 46, tone: .cream, feel: nil))
                .accessibilityIdentifier("deco.close")
                .accessibilityLabel(L("a11y.close"))
            Spacer()
            Text(verbatim: L("deco.title")).font(Clay.font(20, .heavy)).foregroundStyle(Clay.ink)
            Spacer()
            Button { save() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.down.fill")
                    Text(verbatim: L("deco.save"))
                }
                .font(Clay.font(15, .heavy)).foregroundStyle(Clay.onAccent)
                .padding(.horizontal, 14).frame(height: 44)
                .background(Capsule().fill(Clay.accent))
                .shadow(color: Clay.shadow.opacity(0.3), radius: 3, y: 3)
            }
            .buttonStyle(PressStyle(depth: 2))
            .disabled(saving || stickers.isEmpty)
            .opacity(stickers.isEmpty ? 0.5 : 1)
            .accessibilityIdentifier("deco.save")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func canvasSize(in avail: CGSize) -> CGSize {
        let aspect = 1 / PrintGeo.heightK
        let maxW = max(100, avail.width - 52), maxH = max(100, avail.height - 30)
        var w = maxW, h = w / aspect
        if h > maxH { h = maxH; w = h * aspect }
        return CGSize(width: w, height: h)
    }

    /// The whole print (frame + photo) with its stickers, plus the selection frame and the gestures.
    /// Sticker positions are fractions of the whole print, so the export (same view, bigger) matches.
    private func canvas(size: CGSize) -> some View {
        ZStack {
            RollPrint(item: item, image: image, width: size.width)
            ForEach(stickers) { st in
                stickerNode(st, size: size)
            }
        }
        .frame(width: size.width, height: size.height)
        // not clipped: stickers are kept inside the print, and the selection box / × stay whole near an edge
        .contentShape(Rectangle())
        .onTapGesture { selected = nil }
        .simultaneousGesture(MagnifyGesture()
            .onChanged { v in pinch = v.magnification }
            .onEnded { v in
                update(selected) { $0.scale = max(0.35, min(5, $0.scale * v.magnification)); $0.pos = Self.clamped($0.pos, $0) }
                pinch = 1
            })
        .simultaneousGesture(RotateGesture()
            .onChanged { v in twist = v.rotation.degrees }
            .onEnded { v in
                update(selected) { $0.angle += v.rotation.degrees; $0.pos = Self.clamped($0.pos, $0) }
                twist = 0
            })
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("deco.canvas")
    }

    private func stickerNode(_ st: PlacedSticker, size: CGSize) -> some View {
        let isSel = st.id == selected
        let base = size.width * 0.2
        let sc = st.scale * (isSel ? pinch : 1)
        let ang = st.angle + (isSel ? twist : 0)
        let i = stickers.firstIndex(where: { $0.id == st.id }) ?? 0
        return StickerArt(kind: st.kind, s: base)
            .overlay {
                if isSel {
                    RoundedRectangle(cornerRadius: 6).strokeBorder(Color.white, style: StrokeStyle(lineWidth: 1.5 / max(0.3, sc), dash: [5 / max(0.3, sc), 4 / max(0.3, sc)]))
                        .padding(-6)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isSel {
                    Button {
                        Feedback.shared.play(.button)
                        stickers.removeAll { $0.id == st.id }
                        selected = nil
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 13 / max(0.3, sc), weight: .heavy)).foregroundStyle(.white)
                            .frame(width: 30 / max(0.3, sc), height: 30 / max(0.3, sc))
                            .background(Circle().fill(Color.black.opacity(0.8)))
                    }
                    .buttonStyle(.plain)
                    .offset(x: 14 / max(0.3, sc), y: -14 / max(0.3, sc))
                    .accessibilityIdentifier("deco.delete.x")
                    .accessibilityLabel(L("deco.delete"))
                }
            }
            .scaleEffect(sc)
            .rotationEffect(.degrees(ang))
            .position(x: st.pos.x * size.width, y: st.pos.y * size.height)
            .onTapGesture {
                Feedback.shared.play(.button, intensity: 0.4)
                selected = st.id
                bringToFront(st.id)
            }
            .gesture(DragGesture(minimumDistance: 2)
                .onChanged { v in
                    if dragFrom == nil { dragFrom = st.pos; selected = st.id }
                    guard let from = dragFrom else { return }
                    update(st.id) {
                        $0.pos = Self.clamped(CGPoint(x: from.x + v.translation.width / size.width,
                                                      y: from.y + v.translation.height / size.height), $0)
                    }
                }
                .onEnded { _ in dragFrom = nil })
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("deco.sticker.\(i)")
    }

    private var shop: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "bag.fill").foregroundStyle(Clay.accent)
                Text(verbatim: L("deco.shop")).font(Clay.font(16, .heavy)).foregroundStyle(Clay.ink)
                Text(verbatim: L("deco.free")).font(Clay.font(11, .heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 8).frame(height: 20).background(Capsule().fill(Clay.accentSky))
                Spacer()
            }
            .padding(.horizontal, 18)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(StickerPack.all) { p in
                        Button {
                            Feedback.shared.play(.toggle, intensity: 0.5)
                            pack = p.id
                        } label: {
                            Label(p.title, systemImage: p.icon)
                                .font(Clay.font(14, .heavy))
                                .foregroundStyle(pack == p.id ? Clay.onAccent : Clay.ink)
                                .padding(.horizontal, 12).frame(height: 34)
                                .background(Capsule().fill(pack == p.id ? Clay.accent : Clay.creamDeep))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("deco.tab.\(p.id)")
                    }
                }
                .padding(.horizontal, 18)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(rows: [GridItem(.fixed(64), spacing: 8), GridItem(.fixed(64), spacing: 8)], spacing: 8) {
                    ForEach(StickerPack.all.first(where: { $0.id == pack })?.items ?? [], id: \.self) { k in
                        Button { add(k) } label: {
                            StickerArt(kind: k, s: 48)
                                .frame(width: 64, height: 64)
                                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.85)))
                                .shadow(color: Clay.shadow.opacity(0.18), radius: 2, y: 2)
                        }
                        .buttonStyle(SquishStyle())
                        .accessibilityIdentifier("deco.item.\(k.id)")
                    }
                }
                .padding(.horizontal, 18)
            }
            .frame(height: 140)
        }
        .padding(.top, 12)
        .padding(.bottom, 6)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Clay.creamUI)
            .shadow(color: Clay.shadow.opacity(0.2), radius: 10, y: -3)
            .ignoresSafeArea(edges: .bottom))
    }

    // MARK: actions

    private func add(_ k: StickerKind) {
        Feedback.shared.play(.pop)
        let n = stickers.count
        // new stickers land near the middle, fanned out a little so they don't stack exactly
        let jitter = CGFloat(n % 5) * 0.06 - 0.12
        let s = PlacedSticker(kind: k, pos: CGPoint(x: 0.5 + jitter, y: 0.42 + jitter * 0.6), scale: 1.2, angle: Double((n % 3) - 1) * 6)
        var placed = s
        placed.pos = Self.clamped(s.pos, s)
        stickers.append(placed)
        selected = placed.id
    }

    /// The ink bounding box of one sticker drawn alone on a print `width` wide, as fractions of the print.
    @MainActor static func stickerBox(_ st: PlacedSticker, width: CGFloat, scale: CGFloat) -> CGRect? {
        let size = PrintGeo.size(width)
        let v = ZStack {
            Color.clear
            StickerArt(kind: st.kind, s: width * 0.2)
                .scaleEffect(st.scale)
                .rotationEffect(.degrees(st.angle))
                .position(x: st.pos.x * width, y: st.pos.y * size.height)
        }
        .frame(width: size.width, height: size.height)
        .environment(\.layoutDirection, .leftToRight)
        let r = ImageRenderer(content: v)
        r.scale = scale
        guard let cg = r.cgImage else { return nil }
        let W = cg.width, H = cg.height
        guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let buf = ctx.data else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))
        let p = buf.bindMemory(to: UInt8.self, capacity: W * H * 4)
        var x0 = W, y0 = H, x1 = -1, y1 = -1
        for y in 0..<H {
            for x in 0..<W where p[(y * W + x) * 4 + 3] > 24 {
                x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
            }
        }
        guard x1 >= x0, y1 >= y0 else { return nil }
        // a bitmap context's memory runs top row first
        let top = CGFloat(y0), bottom = CGFloat(y1)
        return CGRect(x: CGFloat(x0) / CGFloat(W), y: top / CGFloat(H), width: CGFloat(x1 - x0 + 1) / CGFloat(W), height: (bottom - top + 1) / CGFloat(H))
    }

    /// Keeps the whole sticker (its turned bounding box) inside the print: positions are fractions of the
    /// print, a sticker is 0.2 of the print width times its scale.
    static func clamped(_ p: CGPoint, _ st: PlacedSticker) -> CGPoint {
        let a = abs(st.angle) * .pi / 180
        let k = abs(cos(a)) + abs(sin(a))
        // + a small inset so the whole sticker (and its selection box) sits inside the print
        let hx = 0.1 * st.scale * CGFloat(k) * 1.04 + 0.015
        let hy = hx / PrintGeo.heightK
        func c(_ v: CGFloat, _ h: CGFloat) -> CGFloat { h >= 0.5 ? 0.5 : min(1 - h, max(h, v)) }
        return CGPoint(x: c(p.x, hx), y: c(p.y, hy))
    }

    private func update(_ id: UUID?, _ f: (inout PlacedSticker) -> Void) {
        guard let id, let i = stickers.firstIndex(where: { $0.id == id }) else { return }
        f(&stickers[i])
    }

    private func bringToFront(_ id: UUID) {
        guard let i = stickers.firstIndex(where: { $0.id == id }), i != stickers.count - 1 else { return }
        stickers.append(stickers.remove(at: i))
    }

    /// Renders the whole print + stickers (the editor's view, bigger) and adds it to the album as a whole print.
    /// Photos gets that, or just the photo window when "Photo only" is picked.
    @MainActor private func save() {
        guard let img = image, !saving else { return }
        saving = true
        selected = nil
        let w: CGFloat = 1000
        let size = PrintGeo.size(w)
        // every sticker whole inside the print (build 10: stickers dragged to an edge were cut off)
        let list = stickers.map { st -> PlacedSticker in var c = st; c.pos = Self.clamped(st.pos, st); return c }
        let flat = ZStack {
            RollPrint(item: item, image: img, width: w)
            ForEach(list) { st in
                StickerArt(kind: st.kind, s: w * 0.2)
                    .scaleEffect(st.scale)
                    .rotationEffect(.degrees(st.angle))
                    .position(x: st.pos.x * w, y: st.pos.y * size.height)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .background(Color.white)
        .environment(\.layoutDirection, .leftToRight)
        let r = ImageRenderer(content: flat)
        // keep the photo's detail: the window is 0.88 of the print width
        let px = item.framed == true ? img.size.width * img.scale : min(img.size.width, img.size.height) * img.scale / PrintGeo.windowK
        r.scale = min(4, max(1.5, px / w))
        r.isOpaque = true
        guard let out = r.uiImage, let data = out.jpegData(compressionQuality: 0.92) else { saving = false; return }
        let photoData = settings.printFrame ? data : (PrintExport.photoOnly(fromFramed: out).jpegData(compressionQuality: 0.92) ?? data)
        if LaunchArgs.has("--demo-export"), let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            try? data.write(to: docs.appendingPathComponent("export_framed.jpg"))
            try? PrintExport.photoOnly(fromFramed: out).jpegData(compressionQuality: 0.9)?.write(to: docs.appendingPathComponent("export_photo.jpg"))
            // editor vs export: each sticker drawn alone at the editor's size and at the export size; their
            // ink bounding boxes, as fractions of the print, must match (within 1 %)
            let editorW: CGFloat = lastCanvas.width > 10 ? lastCanvas.width : 330
            var rows: [[String: Any]] = []
            var worst: CGFloat = 0
            for st in list {
                let a = Self.stickerBox(st, width: editorW, scale: 3)
                let b = Self.stickerBox(st, width: w, scale: r.scale)
                if let a, let b {
                    let err = max(abs(a.minX - b.minX), abs(a.minY - b.minY), abs(a.maxX - b.maxX), abs(a.maxY - b.maxY))
                    worst = max(worst, err)
                    rows.append(["sticker": st.kind.id, "editor": [a.minX, a.minY, a.width, a.height], "export": [b.minX, b.minY, b.width, b.height], "err": err])
                }
            }
            let rep: [String: Any] = ["editorWidth": editorW, "exportWidthPx": w * r.scale, "maxError": worst, "pass": worst <= 0.01, "stickers": rows]
            if let j = try? JSONSerialization.data(withJSONObject: rep, options: [.prettyPrinted]) {
                try? j.write(to: docs.appendingPathComponent("export_check.json"))
            }
        }
        let media = CapturedMedia(kind: .photo, data: data, fileURL: nil, rawURL: nil, fileExtension: "jpg",
                                  lookID: item.lookID, thumbnail: FrameProcessor.thumbnail(from: data))
        // the decorated print takes the plain one's place in the album (one print per shot); Photos gets the
        // decorated version once
        let shotAsset = item.assetID
        let added = roll.replace(item.id, with: media, framed: true) ?? roll.add(media, framed: true)
        Feedback.shared.play(.chime)
        saved = true
        // Photos is asked for the first time here (a save), never earlier
        if let added {
            let toPhotos = CapturedMedia(kind: .photo, data: photoData, fileURL: nil, rawURL: nil, fileExtension: "jpg",
                                         lookID: item.lookID, thumbnail: media.thumbnail)
            // one photo per shot in Photos: the decorated print becomes an edit of the shot already saved
            PhotoSaver.saveDecorated(toPhotos, replacing: shotAsset) { asset in
                DispatchQueue.main.async { roll.setAsset(added.id, asset) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            saving = false
            close()
        }
    }
}
