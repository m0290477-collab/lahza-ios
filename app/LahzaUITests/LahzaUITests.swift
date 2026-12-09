import XCTest

/// Taps every control in demo mode (simulator, bundled scene instead of a camera) and records screenshots.
final class LahzaUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    private func launch(_ extra: [String] = [], lang: String = "en") {
        app.launchArguments = ["--ui-testing", "--demo", "--reset", "--onboarded",
                               "-AppleLanguages", "(\(lang))", "-AppleLocale", lang == "ar" ? "ar_IQ" : "en_US"] + extra
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        sleep(2)
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func el(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tap(_ id: String, _ file: StaticString = #filePath, _ line: UInt = #line) {
        let e = el(id)
        XCTAssertTrue(e.waitForExistence(timeout: 6), "missing \(id)", file: file, line: line)
        if e.exists { e.tap() }
        usleep(350_000)
    }

    func testCameraControls() {
        launch()
        shot("01_camera")
        tap("dial.look")
        tap("dial.look")
        el("dial.look").swipeLeft()
        tap("ring.exposure")
        el("ring.exposure").swipeLeft()
        el("ring.exposure").swipeRight()
        tap("turret.lens")
        tap("turret.lens")
        tap("btn.flash")
        tap("btn.macro")
        tap("btn.macro")
        tap("btn.raw")
        tap("btn.shutter")
        sleep(2)
        shot("02_after_shot")
        tap("lever.mode")
        for p in ["shutter", "iso", "wb", "focus", "ev"] { tap("chip.\(p)") }
        el("ring.exposure").swipeLeft()
        shot("03_manual")
        tap("lever.mode")
        tap("switch.capture")
        tap("btn.shutter")
        sleep(3)
        shot("04_recording")
        tap("btn.shutter")
        sleep(2)
        tap("switch.capture")
        let focus = el("vf.preview")
        if focus.waitForExistence(timeout: 3) { focus.tap() }
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testSheets() {
        launch()
        tap("btn.lookName")
        shot("05_looks")
        tap("looks.card.tigris_night")
        tap("looks.card.silver60")
        tap("looks.close")
        tap("btn.settings")
        shot("06_settings")
        tap("theme.brass")
        tap("theme.black")
        tap("theme.titanium")
        for t in ["toggle.histogram", "toggle.zebra", "toggle.peaking", "toggle.grid"] {
            let e = el(t)
            if e.waitForExistence(timeout: 3) { e.tap(); usleep(250_000) }
        }
        app.swipeUp()
        for t in ["toggle.sounds", "toggle.haptics"] {
            let e = el(t)
            if e.waitForExistence(timeout: 3) { e.tap(); e.tap() }
        }
        tap("settings.close")
        shot("07_aids")
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testRoll() {
        launch()
        tap("btn.shutter")
        sleep(2)
        tap("btn.shutter")
        sleep(2)
        tap("btn.roll")
        shot("08_roll")
        tap("roll.filter")
        tap("roll.filter")
        tap("roll.item.0")
        shot("09_roll_detail")
        tap("roll.fav")
        tap("roll.delete")
        // The confirmation dialog exposes the button more than once; take the first match.
        let confirm = app.buttons["roll.delete.confirm"].firstMatch
        let byLabel = app.buttons["Remove from roll"].firstMatch
        if confirm.waitForExistence(timeout: 3) { confirm.tap() } else if byLabel.waitForExistence(timeout: 2) { byLabel.tap() }
        usleep(500_000)
        let close = el("roll.detail.close")
        if close.waitForExistence(timeout: 3) { close.tap() }
        tap("roll.close")
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testArabicAndOnboarding() {
        app.launchArguments = ["--ui-testing", "--demo", "--reset", "--no-onboard", "-AppleLanguages", "(ar)", "-AppleLocale", "ar_IQ"]
        app.launch()
        sleep(3)
        shot("10_onboarding_ar")
        tap("onb.begin")
        sleep(2)
        shot("11_camera_ar")
        tap("dial.look")
        tap("lever.mode")
        shot("12_manual_ar")
        XCTAssertEqual(app.state, .runningForeground)
    }
}
