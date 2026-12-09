import Foundation

/// Localized string from Localizable.strings (English + Arabic).
func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

enum LaunchArgs {
    static let all = ProcessInfo.processInfo.arguments
    static func has(_ flag: String) -> Bool { all.contains(flag) }
    static func value(_ name: String) -> String? {
        guard let i = all.firstIndex(of: name), i + 1 < all.count else { return nil }
        return all[i + 1]
    }
    static var uiTesting: Bool { has("--ui-testing") }
    static var demo: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return has("--demo")
        #endif
    }
}
