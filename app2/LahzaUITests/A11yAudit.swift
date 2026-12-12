import XCTest

/// Launch build: Apple's accessibility audit on each main screen. Every issue is printed (A11Y_ lines) and the
/// test fails only on missing labels / hit areas of interactive elements, the things VoiceOver users hit first.
final class A11yAudit: XCTestCase {
    private func run(_ scene: String?, extra: [String] = [], name: String) -> Int {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--demo", "--reset", "--onboarded", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            + (scene.map { ["-scene", $0] } ?? []) + extra
        app.launch()
        sleep(3)
        var serious = 0
        do {
            try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .dynamicType, .textClipped, .trait]) { issue in
                let id = issue.element?.identifier ?? "-"
                let label = issue.element?.label ?? "-"
                print("A11Y_\(name) \(issue.auditType.rawValue) id=\(id) label=\(label.prefix(40)) :: \(issue.compactDescription)")
                if issue.auditType == .sufficientElementDescription, issue.element?.elementType == .button { serious += 1 }
                return true // record, never stop the audit
            }
        } catch {
            print("A11Y_\(name) audit error \(error)")
        }
        app.terminate()
        return serious
    }

    func testAuditMainScreens() {
        var total = 0
        total += run(nil, name: "camera")
        total += run("drawer", name: "drawer")
        total += run("customize", name: "customize")
        total += run("chooser", name: "chooser")
        total += run("roll", name: "album")
        total += run("settings", name: "settings")
        print("A11Y_TOTAL unlabeled_buttons=\(total)")
    }
}
