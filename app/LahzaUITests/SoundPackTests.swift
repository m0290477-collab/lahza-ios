import XCTest

/// Build 65: every camera has its own sound + haptic pack (29 packs x 42 sounds). Checks that the pack of the
/// camera in use is the one loaded, complete, and that the controls still answer with a sound/haptic.
final class SoundPackTests: XCTestCase {
    private func run(theme: String?) -> (XCUIApplication, String) {
        let app = XCUIApplication()
        var args = ["--ui-testing", "--demo", "--reset", "--onboarded", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if let theme { args += ["-theme", theme] }
        app.launchArguments = args
        app.launch()
        let probe = app.descendants(matching: .any).matching(identifier: "qa.feel").firstMatch
        XCTAssertTrue(probe.waitForExistence(timeout: 15), "feel probe")
        let want = "pack=\(theme ?? "coral")"
        var v = ""
        let end = Date().addingTimeInterval(12)
        while Date() < end {
            v = (probe.value as? String) ?? ""
            if v.contains("snd=42 ") && v.contains(want) { break }
            usleep(250_000)
        }
        return (app, v)
    }

    func testEachCameraLoadsItsOwnPack() {
        for t in ["rage", "ramadan", "night"] {
            let (app, v) = run(theme: t)
            XCTAssertTrue(v.contains("snd=42 "), "\(t): all 42 sounds loaded: \(v)")
            XCTAssertTrue(v.contains("pack=\(t)"), "\(t): its own pack: \(v)")
            app.terminate()
        }
    }

    func testDefaultPackAndControlsPlay() {
        let (app, v) = run(theme: nil)
        XCTAssertTrue(v.contains("snd=42 ") && v.contains("pack=coral"), "default camera pack: \(v)")
        let probe = app.descendants(matching: .any).matching(identifier: "qa.feel").firstMatch
        let before = Int(((probe.value as? String) ?? "").split(separator: " ").first ?? "") ?? -1
        for id in ["toggle.flip", "switch.capture"] {
            let e = app.descendants(matching: .any).matching(identifier: id).firstMatch
            if e.waitForExistence(timeout: 5) { e.tap(); sleep(1) }
        }
        let after = Int(((probe.value as? String) ?? "").split(separator: " ").first ?? "") ?? -1
        XCTAssertGreaterThan(after, before, "controls played their feel")
    }
}
