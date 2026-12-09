import SwiftUI
import UIKit

/// A dark plate inset in the leather with a thin chrome rim (settings, sheets).
struct EngravedPanel<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.black.opacity(0.55))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(LinearGradient(stops: ChromeGradient.stops, startPoint: .top, endPoint: .bottom), lineWidth: 1.4)
                    .opacity(0.85)
            )
            .shadow(color: .black.opacity(0.5), radius: 4, y: 2)
    }
}

/// Round chrome icon button used in sheets and the roll.
struct ChromeIconButton: View {
    let system: String
    let id: String
    let a11y: String
    var size: CGFloat = 36
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: system) }
            .buttonStyle(ChromeButtonStyle(size: size))
            .accessibilityIdentifier(id)
            .accessibilityLabel(a11y)
    }
}
