import AppIntents
import Foundation

/// Shared by the app, the Lock Screen capture extension and the control widget.
struct LahzaCaptureContext: Codable, Sendable {
    var lookID: String
    var front: Bool
}

struct LahzaCaptureIntent: CameraCaptureIntent {
    typealias AppContext = LahzaCaptureContext

    static let title: LocalizedStringResource = "Lahza Camera"
    static let description = IntentDescription("Opens the Lahza camera, ready to shoot.")

    @MainActor
    func perform() async throws -> some IntentResult {
        .result()
    }
}
