import CoreTransferable
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The instant print's geometry, shared by `PrintCard`, the sticker editor and every export, so a sticker
/// lands in the saved file exactly where it was placed. Fractions of the card width `w`:
/// card w × 1.15w, square picture window at (0.06w, 0.06w) sized 0.88w, thick bottom margin.
enum PrintGeo {
    static let heightK: CGFloat = 1.15
    static let inset: CGFloat = 0.06
    static let windowK: CGFloat = 0.88
    static func size(_ w: CGFloat) -> CGSize { CGSize(width: w, height: w * heightK) }
    static func window(_ w: CGFloat) -> CGRect { CGRect(x: w * inset, y: w * inset, width: w * windowK, height: w * windowK) }
}

/// Saved / shared versions of a print: the whole print with its white frame (default), or the photo only.
enum PrintExport {
    /// Draws the whole print (white frame + the photo aspect-filled into the window), sized to keep the photo's detail.
    static func framed(_ img: UIImage, maxWidth: CGFloat = 4000) -> UIImage {
        let px = min(img.size.width * img.scale, img.size.height * img.scale)
        let w = (min(maxWidth, max(900, px / PrintGeo.windowK))).rounded()
        let size = CGSize(width: w, height: (w * PrintGeo.heightK).rounded())
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            let c = ctx.cgContext
            UIColor.white.setFill()
            c.fill(CGRect(origin: .zero, size: size))
            let card = UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: w * 0.025)
            c.saveGState()
            card.addClip()
            let cs = CGColorSpaceCreateDeviceRGB()
            if let g = CGGradient(colorsSpace: cs, colors: [UIColor.white.cgColor,
                                                              UIColor(red: 0.97, green: 0.965, blue: 0.955, alpha: 1).cgColor] as CFArray,
                                  locations: [0, 1]) {
                c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            c.restoreGState()
            let win = PrintGeo.window(w)
            UIColor(red: 0.36, green: 0.33, blue: 0.36, alpha: 1).setFill()
            c.fill(win)
            c.saveGState()
            c.clip(to: win)
            img.draw(in: aspectFill(img.size, into: win))
            c.restoreGState()
            UIColor(white: 0, alpha: 0.06).setStroke()
            card.lineWidth = max(1, w / 360)
            card.stroke()
        }
    }

    /// The picture window cut out of a whole-print image (any stickers inside the window stay).
    static func photoOnly(fromFramed img: UIImage) -> UIImage {
        guard let cg = img.cgImage else { return img }
        let w = CGFloat(cg.width)
        let r = PrintGeo.window(w).integral.intersection(CGRect(x: 0, y: 0, width: w, height: CGFloat(cg.height)))
        guard let cut = cg.cropping(to: r) else { return img }
        return UIImage(cgImage: cut, scale: 1, orientation: .up)
    }

    static func aspectFill(_ s: CGSize, into r: CGRect) -> CGRect {
        let k = max(r.width / max(1, s.width), r.height / max(1, s.height))
        let w = s.width * k, h = s.height * k
        return CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
    }

    /// JPEG bytes for Photos / sharing.
    static func jpeg(_ img: UIImage) -> Data? { img.jpegData(compressionQuality: 0.92) }

    /// Writes the export of a roll file to a temporary JPEG and returns its URL.
    static func write(source: URL, sourceFramed: Bool, frame: Bool, name: String) throws -> URL {
        guard let img = UIImage(contentsOfFile: source.path) else { throw CocoaError(.fileReadCorruptFile) }
        let out: UIImage
        switch (sourceFramed, frame) {
        case (true, true): out = img
        case (true, false): out = photoOnly(fromFramed: img)
        case (false, true): out = framed(img)
        case (false, false): out = img
        }
        guard let data = jpeg(out) else { throw CocoaError(.fileWriteUnknown) }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("LahzaExport", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(name)\(frame ? "" : "-photo").jpg")
        try? FileManager.default.removeItem(at: url)
        try data.write(to: url, options: .atomic)
        return url
    }

    /// A captured photo with the white frame drawn around it (for Photos), or nil when it can't be made.
    static func framedMedia(_ m: CapturedMedia) -> CapturedMedia? {
        guard m.kind == .photo, let d = m.data, let img = UIImage(data: d) else { return nil }
        let out = framed(img)
        guard let data = jpeg(out) else { return nil }
        return CapturedMedia(kind: .photo, data: data, fileURL: nil, rawURL: nil, fileExtension: "jpg",
                             lookID: m.lookID, thumbnail: m.thumbnail)
    }
}

/// A print to share: rendered lazily, only when the share sheet asks for the file.
struct SharedPrint: Transferable {
    let source: URL
    let sourceFramed: Bool
    let frame: Bool
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .jpeg) { p in
            SentTransferredFile(try PrintExport.write(source: p.source, sourceFramed: p.sourceFramed, frame: p.frame, name: p.name))
        }
    }
}

extension RollStore {
    func shared(_ item: RollItem, frame: Bool) -> SharedPrint {
        SharedPrint(source: url(item), sourceFramed: item.framed == true, frame: frame,
                    name: "Lahza-" + String(item.id.uuidString.prefix(8)))
    }
}

/// A roll item drawn as a print: a whole-print file (decorated, stickers on the frame) as it is,
/// anything else inside a `PrintCard`.
struct RollPrint: View {
    let item: RollItem
    let image: UIImage?
    let width: CGFloat

    var body: some View {
        if item.framed == true, let img = image {
            Image(uiImage: img).resizable()
                .frame(width: width, height: PrintCard.height(for: width))
                .clipShape(RoundedRectangle(cornerRadius: width * 0.025, style: .continuous))
        } else {
            PrintCard(image: image, develop: 1, width: width, isVideo: item.isVideo)
        }
    }
}

/// "With frame / Photo only" for what you save and share. Default: with frame.
struct FrameChoice: View {
    @Binding var withFrame: Bool
    var compact = false

    var body: some View {
        HStack(spacing: 0) {
            seg(true, "export.frame", "rectangle.portrait.bottomhalf.inset.filled")
            seg(false, "export.photo", "photo")
        }
        .padding(3)
        .background(Capsule().fill(Clay.creamLight))
        .shadow(color: Clay.shadow.opacity(0.2), radius: 2, y: 2)
        .environment(\.layoutDirection, isArabicUI ? .rightToLeft : .leftToRight)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("export.choice")
    }

    private func seg(_ v: Bool, _ key: String, _ icon: String) -> some View {
        Button {
            guard withFrame != v else { return }
            Feedback.shared.play(.toggle, intensity: 0.6)
            withFrame = v
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 12, weight: .bold))
                Text(verbatim: L(key)).font(Clay.font(compact ? 12 : 13, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(withFrame == v ? Clay.onAccent : Clay.ink)
            .padding(.horizontal, compact ? 9 : 12).frame(height: compact ? 28 : 32)
            .background(Capsule().fill(withFrame == v ? Clay.accent : Color.clear))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(v ? "export.frame" : "export.photo")
        .accessibilityAddTraits(withFrame == v ? .isSelected : [])
    }
}
