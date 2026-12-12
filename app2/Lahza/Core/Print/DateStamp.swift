import SwiftUI
import UIKit

/// Build 40 (Settings > Prints > Date stamp): the orange date a film camera printed in the corner of the photo.
/// Drawn by the same rules on the saved / shared file and on the print in the album.
enum DateStamp {
    static var on: Bool { UserDefaults.standard.bool(forKey: "dateStamp") }
    static var style: Int { UserDefaults.standard.integer(forKey: "dateStampStyle") }

    static let styles: [(title: String, format: String)] = [
        ("Film  '26 12 11", "''yy MM dd"),
        ("US  12 11 '26", "MM dd ''yy"),
        ("Long  DEC 11 2026", "MMM dd yyyy"),
    ]

    /// Health audit: one formatter per style (a new DateFormatter was made for every print on every album redraw).
    private static let formatters: [DateFormatter] = styles.map { st in
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = st.format
        return f
    }

    static func text(_ d: Date, style: Int = DateStamp.style) -> String {
        formatters[max(0, min(styles.count - 1, style))].string(from: d).uppercased()
    }

    static let ink = UIColor(red: 1.0, green: 0.56, blue: 0.16, alpha: 0.95)

    /// Draws the stamp at the bottom-right of `window` (the photo's rectangle) in a CoreGraphics context.
    static func draw(_ date: Date, in c: CGContext, window: CGRect) {
        let size = max(10, window.width * 0.048)
        let font = UIFont.monospacedDigitSystemFont(ofSize: size, weight: .bold)
        let glow = NSShadow()
        glow.shadowColor = UIColor(red: 1.0, green: 0.35, blue: 0.05, alpha: 0.8)
        glow.shadowBlurRadius = size * 0.35
        glow.shadowOffset = .zero
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink, .shadow: glow, .kern: size * 0.08]
        let s = NSAttributedString(string: text(date), attributes: attrs)
        let b = s.size()
        let inset = window.width * 0.045
        let o = CGPoint(x: window.maxX - inset - b.width, y: window.maxY - inset - b.height)
        UIGraphicsPushContext(c)
        s.draw(at: o)
        UIGraphicsPopContext()
    }

    /// A copy of a photo with the stamp burned in.
    static func stamped(_ img: UIImage, _ date: Date) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = img.scale
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: img.size, format: fmt).image { ctx in
            img.draw(in: CGRect(origin: .zero, size: img.size))
            draw(date, in: ctx.cgContext, window: CGRect(origin: .zero, size: img.size))
        }
    }

    /// A captured photo with the stamp (JPEG), or nil when it can't be made.
    static func stampedMedia(_ m: CapturedMedia, date: Date) -> CapturedMedia? {
        guard m.kind == .photo, let d = m.data, let img = UIImage(data: d),
              let out = stamped(img, date).jpegData(compressionQuality: 0.92) else { return nil }
        return CapturedMedia(kind: .photo, data: out, fileURL: nil, rawURL: nil, fileExtension: "jpg",
                             lookID: m.lookID, thumbnail: m.thumbnail)
    }
}

/// The stamp on a print in the app (album, print viewer), placed like the saved file's.
struct DateStampLabel: View {
    let date: Date
    /// the photo's rectangle on the print
    let window: CGRect

    var body: some View {
        let size = max(5, window.width * 0.048)
        Text(verbatim: DateStamp.text(date))
            .font(.system(size: size, weight: .bold).monospacedDigit())
            .kerning(size * 0.08)
            .foregroundStyle(Color(DateStamp.ink))
            .shadow(color: Color(red: 1, green: 0.35, blue: 0.05).opacity(0.8), radius: size * 0.2)
            .lineLimit(1).fixedSize()
            .padding(.trailing, window.width * 0.045)
            .padding(.bottom, window.width * 0.045)
            .frame(width: window.width, height: window.height, alignment: .bottomTrailing)
            .offset(x: window.minX, y: window.minY)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
