import AVFoundation
import Photos
import SwiftUI
import UIKit

// R4: the remaining per-world screens (SPEC §6.10, §6.13, §6.14): share cards, permission screens, app icons.

// MARK: - share card (1080 × 1350, the framed print on the world's own card)

enum ShareCard {
    static let size = CGSize(width: 1080, height: 1350)

    /// The card for a print, drawn in the world's colours, board texture, attachment and date form.
    static func render(print: UIImage, world w: ThemeWorld, date: Date) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: size, format: fmt).image { r in
            let c = r.cgContext
            let top = UIColor(RGB(hex: w.palette.bgTop).color), bottom = UIColor(RGB(hex: w.palette.bgBottom).color)
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [top.cgColor, bottom.cgColor] as CFArray, locations: [0, 1])!
            c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            if let n = w.textures["board"], let tile = TextureCache.image(n) {
                c.saveGState()
                c.setAlpha(0.22)
                UIColor(patternImage: tile).setFill()
                c.fill(CGRect(origin: .zero, size: size))
                c.restoreGState()
            }
            // the print, slightly turned, with a soft shadow
            let pw: CGFloat = 780
            let ph = pw * print.size.height / max(1, print.size.width)
            let box = CGRect(x: (size.width - pw) / 2, y: (size.height - ph) / 2 - 40, width: pw, height: ph)
            c.saveGState()
            c.translateBy(x: box.midX, y: box.midY)
            c.rotate(by: -0.03)
            c.translateBy(x: -box.midX, y: -box.midY)
            c.setShadow(offset: CGSize(width: 0, height: 24), blur: 44, color: UIColor.black.withAlphaComponent(0.35).cgColor)
            print.draw(in: box)
            c.setShadow(offset: .zero, blur: 0)
            attachment(c, w, box)
            c.restoreGState()
            // the capture date in the world's own form, under the print
            let text = CaptureDates.text(date, form: w.parts.dateForm)
            let font = uiFont(w.parts.dateForm, 46)
            let ink = UIColor(W.readable(on: RGB(hex: w.palette.bgBottom), prefer: RGB(hex: w.palette.ink)).color)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
            let ts = (text as NSString).size(withAttributes: attrs)
            (text as NSString).draw(at: CGPoint(x: (size.width - ts.width) / 2, y: box.maxY + 70), withAttributes: attrs)
        }
    }

    private static func uiFont(_ f: DateForm, _ s: CGFloat) -> UIFont {
        let name: String? = {
            switch f {
            case .handwritten: return "Kalam-Bold"
            case .typed: return "SpecialElite-Regular"
            case .calligraphy: return "GreatVibes-Regular"
            case .splitflap: return "Bungee-Regular"
            default: return nil
            }
        }()
        if let name, let font = UIFont(name: name, size: s) { return font }
        return f == .lcd ? .monospacedSystemFont(ofSize: s, weight: .bold) : .systemFont(ofSize: s, weight: .heavy)
    }

    /// Washi tape, a pin, photo corners or a peg, in the world's accent.
    private static func attachment(_ c: CGContext, _ w: ThemeWorld, _ box: CGRect) {
        let accent = UIColor(RGB(hex: w.palette.accent).color)
        switch w.parts.attach {
        case .washi, .tape, .ribbon:
            c.saveGState()
            c.translateBy(x: box.midX, y: box.minY)
            c.rotate(by: 0.05)
            c.setFillColor(accent.withAlphaComponent(0.78).cgColor)
            c.fill(CGRect(x: -150, y: -34, width: 300, height: 68))
            c.restoreGState()
        case .corner:
            c.setFillColor(UIColor(white: 0.12, alpha: 0.85).cgColor)
            for (x, y, sx, sy) in [(box.minX, box.minY, 1.0, 1.0), (box.maxX, box.minY, -1.0, 1.0), (box.minX, box.maxY, 1.0, -1.0), (box.maxX, box.maxY, -1.0, -1.0)] {
                c.move(to: CGPoint(x: x - 14 * sx, y: y - 14 * sy))
                c.addLine(to: CGPoint(x: x + 90 * sx, y: y - 14 * sy))
                c.addLine(to: CGPoint(x: x - 14 * sx, y: y + 90 * sy))
                c.closePath()
                c.fillPath()
            }
        case .peg, .clip, .paperclip:
            c.setFillColor(UIColor(red: 0.72, green: 0.56, blue: 0.38, alpha: 1).cgColor)
            c.fill(CGRect(x: box.midX - 22, y: box.minY - 70, width: 44, height: 130))
        default:
            c.setShadow(offset: CGSize(width: 0, height: 8), blur: 10, color: UIColor.black.withAlphaComponent(0.4).cgColor)
            c.setFillColor(accent.cgColor)
            c.fillEllipse(in: CGRect(x: box.midX - 30, y: box.minY - 10, width: 60, height: 60))
        }
    }
}

/// The share sheet for the card: preview + ShareLink (Messages, Instagram…).
struct ShareCardSheet: View {
    let item: RollItem
    let close: () -> Void
    @EnvironmentObject var roll: RollStore
    @EnvironmentObject var store: WorldStore
    @State private var card: UIImage?

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Button(action: close) { Image(systemName: "xmark") }
                    .buttonStyle(WorldButtonStyle(size: 44, tone: .body, feel: nil))
                    .accessibilityIdentifier("sharecard.close").accessibilityLabel("Close")
                Spacer()
            }
            Spacer(minLength: 0)
            if let card {
                Image(uiImage: card).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .shadow(color: .black.opacity(0.3), radius: 12, y: 8)
                    .accessibilityIdentifier("sharecard.preview")
                ShareLink(item: Image(uiImage: card), preview: SharePreview(Text(verbatim: "A print"), image: Image(uiImage: card))) {
                    Label { Text(verbatim: "Share card") } icon: { Image(systemName: "square.and.arrow.up") }
                        .font(W.font(16, .bold)).foregroundStyle(W.onAccent)
                        .padding(.horizontal, 22).frame(height: 50)
                        .background(Capsule().fill(W.accent))
                }
                .simultaneousGesture(TapGesture().onEnded { Feedback.shared.play(.share) })
                .accessibilityIdentifier("sharecard.share")
            } else {
                ProgressView()
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .background(ThemedBackground())
        .task {
            let it = item, w = store.world
            let date = it.date
            let sp = roll.shared(it, frame: true)
            card = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let u = try? PrintExport.write(source: sp.source, sourceFramed: sp.sourceFramed, frame: sp.frame, name: sp.name,
                                                     spec: sp.spec, ink: sp.ink, stamp: sp.stamp),
                      let img = UIImage(contentsOfFile: u.path) else { return nil }
                return ShareCard.render(print: img, world: w, date: date)
            }.value
        }
    }
}

// MARK: - permission screens (camera, microphone, photos, location), in the world's skin

enum PermissionKind: String, Identifiable {
    case camera, microphone, photos, location
    var id: String { rawValue }
    var line: String {
        switch self {
        case .camera: return "Lahza needs the camera to take your prints."
        case .microphone: return "Videos are recording without sound. Allow the microphone to keep it."
        case .photos: return "Allow Photos so your prints are saved to your library."
        case .location: return "Location is off for Lahza, so prints are saved without a place."
        }
    }
    var glyph: String {
        switch self {
        case .camera: return "camera.fill"
        case .microphone: return "mic.fill"
        case .photos: return "photo.on.rectangle"
        case .location: return "location.fill"
        }
    }
}

final class PermissionCenter: ObservableObject {
    static let shared = PermissionCenter()
    @Published var showing: PermissionKind?
    private var shown: Set<PermissionKind> = []

    /// Shows a kind once per launch (never during the intro or over another sheet).
    func show(_ k: PermissionKind) {
        guard !shown.contains(k) else { return }
        shown.insert(k)
        DispatchQueue.main.async { withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { self.showing = k } }
    }

    func checkMicrophone() { if AVCaptureDevice.authorizationStatus(for: .audio) == .denied { show(.microphone) } }
    func checkPhotos() {
        let s = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if s == .denied || s == .restricted { show(.photos) }
    }
}

/// One themed card: the world's illustration object (a small camera in its own materials with the subject's mark),
/// one sentence, one button.
struct PermissionCard: View {
    let kind: PermissionKind
    var dismiss: (() -> Void)?
    @EnvironmentObject var store: WorldStore

    var body: some View {
        let c = PartColors(store)
        VStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(colors: [c.body.tone(0.12).color, c.body.tone(-0.18).color], startPoint: .top, endPoint: .bottom))
                    .frame(width: 112, height: 84)
                    .shadow(color: .black.opacity(0.3), radius: 6, y: 5)
                Circle().fill(RadialGradient(colors: [c.lens.tone(0.3).color, c.lens.tone(-0.35).color], center: .topLeading, startRadius: 2, endRadius: 40))
                    .frame(width: 52, height: 52)
                    .overlay(Circle().strokeBorder(c.trim.color, lineWidth: 4))
                Image(systemName: kind.glyph).font(.system(size: 18, weight: .bold)).foregroundStyle(W.readable(on: c.lens, prefer: c.buttons).color)
            }
            .accessibilityHidden(true)
            Text(verbatim: kind.line).font(W.font(16, .semibold)).foregroundStyle(W.ink).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                Feedback.shared.play(.button)
                if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                dismiss?()
            } label: {
                Text(verbatim: "Open Settings").font(W.font(15, .bold)).foregroundStyle(W.onAccent)
                    .padding(.horizontal, 22).frame(height: 46)
                    .background(Capsule().fill(W.accent))
            }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("perm.open")
            if let dismiss {
                Button("Not now") { Feedback.shared.play(.pop, intensity: 0.6); dismiss() }
                    .font(W.font(14, .semibold)).foregroundStyle(W.inkSoft)
                    .accessibilityIdentifier("perm.later")
            }
        }
        .padding(22)
        .frame(maxWidth: 320)
        .background(MaterialSurface(slot: "panel", shape: RoundedRectangle(cornerRadius: 28, style: .continuous), shadow: 1.2))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("perm.card.\(kind.rawValue)")
    }
}

/// The app-wide holder for permission cards (camera denied is shown in the viewfinder itself).
struct PermissionLayer: View {
    @ObservedObject var center = PermissionCenter.shared
    var body: some View {
        if let k = center.showing {
            ZStack {
                Color.black.opacity(0.35).ignoresSafeArea().onTapGesture { center.showing = nil }
                PermissionCard(kind: k) { withAnimation { center.showing = nil } }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
            .zIndex(50)
        }
    }
}

// MARK: - alternate app icons (one per world)

enum AppIcons {
    static func name(_ id: String) -> String { "AppIcon-" + id }

    static var current: String? { UIApplication.shared.alternateIconName }

    static func set(_ id: String?) {
        guard UIApplication.shared.supportsAlternateIcons else { return }
        UIApplication.shared.setAlternateIconName(id.map(name)) { _ in }
    }
}

struct AppIconScreen: View {
    @State private var current = AppIcons.current
    private let cols = [GridItem(.adaptive(minimum: 76), spacing: 14)]

    var body: some View {
        SubPage(title: "App icon") {
            ThemedSection("Choose an icon", footer: "Every camera has its own icon. iOS shows a short notice when the icon changes.") {
                LazyVGrid(columns: cols, spacing: 14) {
                    tile(nil, title: "Lahza", image: UIImage(named: "AppIconPreview"))
                    ForEach(WorldCatalog.all) { w in
                        tile(w.id, title: w.name, image: UIImage(named: "IconPreview-" + w.id))
                    }
                }
                .padding(14)
            }
        }
    }

    private func tile(_ id: String?, title: String, image: UIImage?) -> some View {
        let on = current == id.map(AppIcons.name)
        return Button {
            Feedback.shared.play(.pop)
            AppIcons.set(id)
            current = id.map(AppIcons.name)
        } label: {
            VStack(spacing: 6) {
                Group {
                    if let image { Image(uiImage: image).resizable() } else { RoundedRectangle(cornerRadius: 14).fill(W.accent) }
                }
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(on ? W.accent : Color.clear, lineWidth: 3).padding(-3))
                Text(verbatim: title).font(W.font(11, .semibold)).foregroundStyle(W.ink).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier("icon.\(id ?? "default")")
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
