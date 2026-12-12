import SwiftUI
import UIKit

/// An instant print: cream card, picture window, thick bottom margin. `develop` 0 = blank cream, 1 = done.
struct PrintCard: View {
    let image: UIImage?
    let develop: Double
    let width: CGFloat
    var isVideo = false
    var frame: PrintFrame = .classic

    static func height(for w: CGFloat) -> CGFloat {
        let photo: CGFloat = w * 0.88
        let margins: CGFloat = w * 0.27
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
                // undeveloped chemistry: milky white with a faint blue cast, fading away (photo fun: from white)
                LinearGradient(colors: [Color(red: 0.97, green: 0.97, blue: 0.95), Color(red: 0.90, green: 0.93, blue: 0.94)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .opacity(1 - develop)
                if isVideo {
                    Image(systemName: "play.circle.fill").font(.system(size: pw * 0.2)).foregroundStyle(Color.white.opacity(0.85))
                }
            }
            .frame(width: pw, height: pw)
            .clipped()
            .padding(.top, width * 0.06)
            Spacer(minLength: 0)
        }
        .frame(width: width, height: Self.height(for: width))
        // build 18: the camera's own frame (paper, pattern, mark), drawn by the same code as the saved file
        .background(Image(uiImage: PrintFrameArt.card(frame, width: max(20, width))).resizable())
    }
}

/// A rectangle with its top `trim` points cut off (the part of the print still inside the slot).
struct TopTrimmedRect: Shape {
    var trim: CGFloat
    func path(in rect: CGRect) -> Path {
        let t = min(max(0, trim), rect.height)
        return Path(CGRect(x: rect.minX, y: rect.minY + t, width: rect.width, height: rect.height - t))
    }
}
