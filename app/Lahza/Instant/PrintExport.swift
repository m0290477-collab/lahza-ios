import CoreTransferable
import ImageIO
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
    static func framed(_ img: UIImage, frame: PrintFrame = .classic, maxWidth: CGFloat = 4000, stamp: Date? = nil) -> UIImage {
        let px = min(img.size.width * img.scale, img.size.height * img.scale)
        let w = (min(maxWidth, max(900, px / PrintGeo.windowK))).rounded()
        let size = CGSize(width: w, height: (w * PrintGeo.heightK).rounded())
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            let c = ctx.cgContext
            // the corners outside the rounded card stay white (JPEG has no transparency)
            UIColor.white.setFill()
            c.fill(CGRect(origin: .zero, size: size))
            PrintFrameArt.draw(frame, in: c, size: size)
            let win = PrintGeo.window(w)
            c.saveGState()
            c.clip(to: win)
            img.draw(in: aspectFill(img.size, into: win))
            if let stamp { DateStamp.draw(stamp, in: c, window: win) }
            c.restoreGState()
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
    static func write(source: URL, sourceFramed: Bool, frame: Bool, name: String, spec: PrintFrame = .classic,
                      ink: [InkStroke] = [], stamp: Date? = nil) throws -> URL {
        // health audit: a plain photo that gets its frame is decoded only as large as the print uses
        let small = !sourceFramed && frame ? decodeForPrint(nil, url: source) : nil
        guard let img = small ?? UIImage(contentsOfFile: source.path) else { throw CocoaError(.fileReadCorruptFile) }
        var out: UIImage
        switch (sourceFramed, frame) {
        case (true, true): out = img
        case (true, false): out = photoOnly(fromFramed: img)
        case (false, true): out = framed(img, frame: spec, stamp: stamp)
        case (false, false): out = stamp.map { DateStamp.stamped(img, $0) } ?? img
        }
        // photo fun: the handwriting on the border goes out with the whole print ("With frame")
        if frame && !ink.isEmpty { out = InkArt.burn(out, ink) }
        guard let data = jpeg(out) else { throw CocoaError(.fileWriteUnknown) }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("LahzaExport", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(name)\(frame ? "" : "-photo").jpg")
        try? FileManager.default.removeItem(at: url)
        try data.write(to: url, options: .atomic)
        return url
    }

    /// Health audit: the photo decoded only as large as the print can use (its short side fills a 4000 px print's
    /// window). A 48 MP shot was decoded whole (~190 MB) next to the 4000 px print (~70 MB) on every framed save,
    /// enough to get Lahza ended for memory on a 6 GB phone. Same output size as before.
    static func decodeForPrint(_ data: Data?, url: URL? = nil, maxWidth: CGFloat = 4000) -> UIImage? {
        let src: CGImageSource? = data.flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }
            ?? url.flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }
        guard let src, let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let h = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue, w > 0, h > 0 else { return nil }
        let short = min(w, h), long = max(w, h)
        let needShort = Double(maxWidth * PrintGeo.windowK)
        let maxPx = short > needShort ? Int((long * needShort / short).rounded(.up)) : Int(long)
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPx,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// A captured photo with the white frame drawn around it (for Photos), or nil when it can't be made.
    static func framedMedia(_ m: CapturedMedia, frame: PrintFrame = .classic, stamp: Date? = nil) -> CapturedMedia? {
        guard m.kind == .photo, let d = m.data, let img = decodeForPrint(d) ?? UIImage(data: d) else { return nil }
        let out = framed(img, frame: frame, stamp: stamp)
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
    var spec: PrintFrame = .classic
    var ink: [InkStroke] = []
    var stamp: Date? = nil

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .jpeg) { p in
            SentTransferredFile(try PrintExport.write(source: p.source, sourceFramed: p.sourceFramed, frame: p.frame, name: p.name, spec: p.spec, ink: p.ink, stamp: p.stamp))
        }
    }
}

extension RollStore {
    func shared(_ item: RollItem, frame: Bool) -> SharedPrint {
        // photo fun: a booth strip always goes out as the strip it is
        if item.strip == true {
            return SharedPrint(source: url(item), sourceFramed: true, frame: true,
                               name: "Lahza-Booth-" + String(item.id.uuidString.prefix(8)), spec: item.frameSpec ?? .classic)
        }
        // build 28: a no-frame print is already "photo only" as it is
        return SharedPrint(source: url(item), sourceFramed: item.framed == true && item.noFrame != true, frame: frame,
                           name: "Lahza-" + String(item.id.uuidString.prefix(8)), spec: item.frameSpec ?? .classic,
                           ink: item.ink ?? [],
                           stamp: DateStamp.on && !item.isVideo && item.framed != true ? item.date : nil)
    }
}

/// A roll item drawn as a print: a whole-print file (decorated, stickers on the frame) as it is,
/// anything else inside a `PrintCard`.
struct RollPrint: View {
    let item: RollItem
    let image: UIImage?
    let width: CGFloat
    /// Photo fun: draw the handwriting on the border (off inside the writing editor, which draws its own).
    var showInk = true
    /// Photo fun: re-draws a sealed time capsule when it opens.
    @ObservedObject var capsules = CapsuleClock.shared

    var body: some View {
        if let d = item.unlockAt, d > Date() {
            // photo fun: a sealed time capsule shows only its envelope
            SealedCard(date: d, width: width)
        } else if item.strip == true {
            StripCard(image: image, width: width)
                .overlay(alignment: .bottomTrailing) { if item.sound != nil { SoundChip(playing: false, size: max(0.5, min(1.4, width / 170))).padding(width * 0.04) } }
        } else {
            card
                .overlay(alignment: .topLeading) {
                    if showInk, let ink = item.ink, !ink.isEmpty {
                        InkLayer(strokes: ink, width: width)
                            .accessibilityElement()
                            .accessibilityIdentifier("print.ink")
                            .accessibilityValue("\(ink.count)")
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    // photo fun: this print has its sound (tap it in the album to hear it)
                    if item.sound != nil {
                        SoundChip(playing: false, size: max(0.5, min(1.4, width / 170)))
                            .padding(width * 0.035)
                            .accessibilityIdentifier("print.hasSound")
                    }
                }
        }
    }

    @ViewBuilder private var card: some View {
        if item.framed == true, let img = image {
            Image(uiImage: img).resizable()
                .frame(width: width, height: PrintCard.height(for: width))
                .clipShape(RoundedRectangle(cornerRadius: width * 0.025, style: .continuous))
        } else {
            PrintCard(image: image, develop: 1, width: width, isVideo: item.isVideo, frame: item.frameSpec ?? .classic)
                // build 40: Settings > Prints > Date stamp (the same stamp the saved file gets)
                .overlay(alignment: .topLeading) {
                    if DateStamp.on && !item.isVideo {
                        DateStampLabel(date: item.date, window: PrintGeo.window(width))
                    }
                }
        }
    }
}

/// "With frame / Photo only" for what you save and share. Default: with frame.
struct FrameChoice: View {
    @Binding var withFrame: Bool
    var compact = false
    /// Build 41: in the video editor the second choice reads "Video only".
    var video = false

    var body: some View {
        HStack(spacing: 0) {
            seg(true, "export.frame", "rectangle.portrait.bottomhalf.inset.filled")
            seg(false, video ? "export.video" : "export.photo", video ? "video" : "photo")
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
