import AppIntents

/// Opens Lahza from Siri, Spotlight or the Action button.
struct OpenLahzaIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Lahza"
    static let description = IntentDescription("Opens the Lahza camera.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        .result()
    }
}

struct LahzaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenLahzaIntent(),
                    phrases: ["Open \(.applicationName)", "Take a photo with \(.applicationName)"],
                    shortTitle: "Open Lahza",
                    systemImageName: "camera.aperture")
    }
}
