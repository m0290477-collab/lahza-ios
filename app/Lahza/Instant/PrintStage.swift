import SwiftUI
import UIKit

/// The print: slides out of the slot with the motor, hops up in front of the camera, develops from
/// cream to colour, then flies into the album button. Tap it to open the album.
struct PrintStage: View {
    let lay: BodyLayout
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack {
            if let p = model.printOut {
                PrintFlight(lay: lay, print: p)
                    .id(p.id)
            }
        }
        .frame(width: lay.size.width, height: lay.size.height)
        .allowsHitTesting(model.printOut != nil)
    }
}

struct PrintFlight: View {
    let lay: BodyLayout
    let print: PrintOut
    @EnvironmentObject var model: AppModel

    enum Phase { case inside, ejecting, presented, flying }
    @State private var phase: Phase = .inside
    @State private var develop: Double = 0
    @State private var developStarted = false
    @State private var wiggle = false

    private var hold: Bool { LaunchArgs.has("--hold-print") }

    var body: some View {
        let u = lay.u
        let w = min(lay.slot.width * 0.66, 250 * u)
        let h = PrintCard.height(for: w)
        let slotY = lay.slot.midY
        let restLow: CGFloat = slotY - h / 2 - 30 * u
        let restHigh: CGFloat = lay.window.midY + 20 * u
        let restCenter = CGPoint(x: lay.body.midX, y: max(restHigh, restLow))
        let emergeY: CGFloat = phase == .inside ? slotY - h / 2 : slotY + h * 0.12
        let card = PrintCard(image: print.image, develop: develop, width: w, isVideo: print.isVideo)
            .contentShape(Rectangle())
            .onTapGesture { openAlbum() }
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("print.out")
            .accessibilityLabel(L("a11y.print"))
            .accessibilityValue(develop > 0.98 ? L("print.ready") : L("print.developing"))
            .accessibilityAddTraits(.isButton)
        // one view, no branch switches: position, tilt, scale and the slot mask all follow `phase`
        let center: CGPoint = {
            switch phase {
            case .inside: return CGPoint(x: lay.body.midX, y: slotY - h / 2)
            case .ejecting: return CGPoint(x: lay.body.midX, y: emergeY)
            case .presented: return restCenter
            case .flying: return lay.albumCenter
            }
        }()
        let top: CGFloat = center.y - h / 2
        let hidden: CGFloat = (phase == .inside || phase == .ejecting) ? max(0, min(h, slotY - top)) : 0
        let angle: Double = phase == .presented ? -3.5 : (phase == .flying ? 12 : 0)
        let scale: CGFloat = phase == .flying ? 0.16 : 1
        card
            .mask(alignment: .top) {
                Rectangle().padding(.top, hidden)
            }
            .offset(x: wiggle ? 0.6 : -0.6)
            .rotationEffect(.degrees(angle))
            .scaleEffect(scale)
            .shadow(color: Clay.shadow.opacity(phase == .presented ? 0.35 : 0), radius: 16 * u, y: 12 * u)
            .opacity(phase == .flying ? 0 : 1)
            .frame(width: w, height: h)
            .position(center)
            .onAppear { start() }
            .onChange(of: print.image != nil) { _, has in if has && phase == .presented { startDevelop() } }
    }

    private func start() {
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.12).repeatCount(8, autoreverses: true)) { wiggle.toggle() }
            withAnimation(.timingCurve(0.3, 0.1, 0.4, 1.0, duration: 0.95)) { phase = .ejecting }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            model.feel.play(.printSlide)
            withAnimation(.spring(response: 0.5, dampingFraction: 0.72)) { phase = .presented }
            if print.image != nil || model.printOut?.image != nil { startDevelop() }
            guard !hold else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.3) {
                model.feel.play(.pop)
                withAnimation(.easeIn(duration: 0.45)) { phase = .flying }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.47) { model.printDone(print.id) }
            }
        }
    }

    private func startDevelop() {
        guard !developStarted else { return }
        developStarted = true
        if hold {
            withAnimation(.easeOut(duration: 1.6)) { develop = 0.62 }
            return
        }
        withAnimation(.easeOut(duration: 3.2)) { develop = 1 }
    }

    private func openAlbum() {
        model.feel.play(.printSlide)
        model.printDone(print.id)
        model.showRoll = true
    }
}

/// An instant print: cream card, picture window, thick bottom margin. `develop` 0 = blank cream, 1 = done.
struct PrintCard: View {
    let image: UIImage?
    let develop: Double
    let width: CGFloat
    var isVideo = false

    static func height(for w: CGFloat) -> CGFloat {
        let photo: CGFloat = w * 0.88 * 4 / 3
        let margins: CGFloat = w * 0.28
        return photo + margins
    }

    var body: some View {
        let pw = width * 0.88
        VStack(spacing: 0) {
            ZStack {
                Color(red: 0.36, green: 0.33, blue: 0.36)
                if let img = image {
                    Image(uiImage: img).resizable().scaledToFill()
                        .saturation(0.15 + 0.85 * develop)
                        .contrast(0.7 + 0.3 * develop)
                }
                // undeveloped chemistry: milky cream with a faint blue cast, fading away
                LinearGradient(colors: [Color(red: 0.93, green: 0.92, blue: 0.86), Color(red: 0.84, green: 0.88, blue: 0.90)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .opacity(1 - develop)
                if isVideo {
                    Image(systemName: "play.circle.fill").font(.system(size: pw * 0.2)).foregroundStyle(Color.white.opacity(0.85))
                }
            }
            .frame(width: pw, height: pw * 4 / 3)
            .clipped()
            .padding(.top, width * 0.06)
            Spacer(minLength: 0)
        }
        .frame(width: width, height: Self.height(for: width))
        .background(
            RoundedRectangle(cornerRadius: width * 0.025, style: .continuous)
                .fill(LinearGradient(colors: [Clay.creamLight, Color(red: 0.96, green: 0.94, blue: 0.90)], startPoint: .top, endPoint: .bottom))
        )
        .overlay(RoundedRectangle(cornerRadius: width * 0.025, style: .continuous).strokeBorder(Color.black.opacity(0.06), lineWidth: 1))
    }
}
