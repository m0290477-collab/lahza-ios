import SwiftUI
import UIKit

// MARK: - stickers

/// What a sticker is: a system emoji, or one of Lahza's own drawn stickers (original vector art).
enum StickerKind: Hashable, Codable {
    case emoji(String)
    case art(String)

    // build 28: stored in the photo editor's edit recipe as one string ("e:😀" / "a:crown")
    init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        if s.hasPrefix("e:") { self = .emoji(String(s.dropFirst(2))) } else { self = .art(String(s.dropFirst(2))) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .emoji(let e): try c.encode("e:" + e)
        case .art(let a): try c.encode("a:" + a)
        }
    }

    var id: String {
        switch self {
        case .emoji(let e): return "e." + e.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: "-")
        case .art(let a): return "a." + a
        }
    }
}

/// One sticker placed on the photo. Position is a fraction of the photo (0...1), scale 1 = a fifth of its width.
struct PlacedSticker: Identifiable, Equatable, Codable {
    var id = UUID()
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
                .font(.system(size: s * 0.2, weight: .semibold))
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
                .font(.system(size: s * 0.2, weight: .semibold))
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
