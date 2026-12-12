import AppIntents
import Foundation

/// Shared by the app, the Lock Screen capture extension and the control widget.
struct LahzaCaptureContext: Codable, Sendable {
    var lookID: String
    var front: Bool
    /// R4: the current camera, so the Lock Screen camera wears its colours and name (about 100 bytes).
    var worldName: String? = nil
    var worldNumber: Int? = nil
    var accent: String? = nil
    var body: String? = nil
    var ink: String? = nil
    var cream: String? = nil
}

struct LahzaCaptureIntent: CameraCaptureIntent {
    typealias AppContext = LahzaCaptureContext

    static let title: LocalizedStringResource = "Lahza Camera"
    static let description = IntentDescription("Opens the Lahza camera, ready to shoot.")

    @MainActor
    func perform() async throws -> some IntentResult {
        // in the app (device unlocked): land on a ready camera whatever screen was open
        NotificationCenter.default.post(name: .lahzaOpenCamera, object: nil)
        return .result()
    }
}

extension Notification.Name {
    /// Posted by the capture control / Siri / Shortcuts: the app shows its camera, ready to shoot.
    static let lahzaOpenCamera = Notification.Name("lahza.openCamera")
}
