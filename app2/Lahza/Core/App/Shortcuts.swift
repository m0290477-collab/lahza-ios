import AppIntents
import Foundation

/// Opens Lahza from Siri, Spotlight or the Action button.
struct OpenLahzaIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Lahza"
    static let description = IntentDescription("Opens the Lahza camera, ready to shoot.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentInbox.send(.open(nil))
        return .result()
    }
}

/// Launch build: "Take a photo with Lahza": opens the camera and shoots after a short self-timer (hands-free).
struct TakePhotoIntent: AppIntent {
    static let title: LocalizedStringResource = "Take a Photo"
    static let description = IntentDescription("Opens Lahza and takes a photo after a short countdown.")
    static let openAppWhenRun = true

    @Parameter(title: "Countdown", description: "Seconds before the shutter fires.", default: 3, inclusiveRange: (0, 10))
    var seconds: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Take a photo after \(\.$seconds) seconds")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentInbox.send(.shoot(seconds))
        return .result()
    }
}

/// Every Lahza camera, for Siri and Shortcuts.
enum LahzaCameraChoice: String, AppEnum {
    case funny
    case love
    case rage
    case luxury
    case royal
    case horror
    case party
    case nostalgia
    case chill
    case mystery
    case sad
    case energy
    case coral
    case mint
    case lilac
    case sunny
    case night
    case allcream
    case berry
    case christmas
    case halloween
    case ramadan
    case birthday
    case eid
    case wedding
    case newyear
    case kids
    case graduation
    case engagement

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Camera"
    static let caseDisplayRepresentations: [LahzaCameraChoice: DisplayRepresentation] = [
        .funny: "Funny",
        .love: "Love",
        .rage: "Rage",
        .luxury: "Luxury",
        .royal: "Royal",
        .horror: "Horror",
        .party: "Party",
        .nostalgia: "Nostalgia",
        .chill: "Chill",
        .mystery: "Mystery",
        .sad: "Rainy",
        .energy: "Energy",
        .coral: "Coral",
        .mint: "Mint",
        .lilac: "Lilac",
        .sunny: "Sunny",
        .night: "Night",
        .allcream: "Cream",
        .berry: "Berry",
        .christmas: "Christmas",
        .halloween: "Halloween",
        .ramadan: "Ramadan",
        .birthday: "Birthday",
        .eid: "Eid",
        .wedding: "Wedding",
        .newyear: "New Year",
        .kids: "Kids",
        .graduation: "Graduation",
        .engagement: "Engagement",
    ]
}

/// Launch build: "Open Luxury in Lahza": opens the camera on that body (Lahza Pro cameras ask to unlock first).
struct OpenCameraIntent: AppIntent {
    static let title: LocalizedStringResource = "Open a Camera"
    static let description = IntentDescription("Opens Lahza on the camera you choose.")
    static let openAppWhenRun = true

    @Parameter(title: "Camera")
    var camera: LahzaCameraChoice

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$camera) in Lahza")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentInbox.send(.open(camera.rawValue))
        return .result()
    }
}

/// Siri / Shortcuts requests. Kept until the app model is up (a cold launch can run the intent first).
enum IntentInbox {
    enum Request { case open(String?), shoot(Int) }
    static let note = Notification.Name("lahza.intentRequest")
    private(set) static var pending: Request?
    static func send(_ r: Request) {
        pending = r
        NotificationCenter.default.post(name: note, object: nil)
    }
    static func take() -> Request? { defer { pending = nil }; return pending }
}

struct LahzaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TakePhotoIntent(),
                    phrases: ["Take a photo with \(.applicationName)", "Snap a photo with \(.applicationName)",
                              "Take a picture with \(.applicationName)"],
                    shortTitle: "Take a Photo",
                    systemImageName: "camera.shutter.button")
        AppShortcut(intent: OpenCameraIntent(),
                    phrases: ["Open \(\.$camera) in \(.applicationName)", "Switch \(.applicationName) to \(\.$camera)"],
                    shortTitle: "Open a Camera",
                    systemImageName: "camera.on.rectangle")
        AppShortcut(intent: OpenLahzaIntent(),
                    phrases: ["Open \(.applicationName)", "Open \(.applicationName) camera"],
                    shortTitle: "Open Lahza",
                    systemImageName: "camera.aperture")
    }
}
