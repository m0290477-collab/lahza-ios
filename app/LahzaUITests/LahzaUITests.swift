import XCTest

/// Taps every control of the film-camera body in demo mode (simulator, bundled scene instead of a
/// camera) and records screenshots.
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

    /// Controls that only exist on some hardware (macro, RAW).
    private func tapIfPresent(_ id: String) {
        let e = el(id)
        if e.waitForExistence(timeout: 2) { e.tap(); usleep(300_000) }
    }

    private func value(_ id: String) -> String {
        (el(id).value as? String) ?? ""
    }

    /// Pull the film-advance lever through its full stroke (tip swings up around the hub).
    private func pullLever() {
        let tip = el("lever.advance")
        XCTAssertTrue(tip.waitForExistence(timeout: 5), "missing lever.advance")
        let start = tip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = start.withOffset(CGVector(dx: -100, dy: -110))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.05)
        usleep(600_000)
    }

    func testCameraControls() {
        launch()
        shot("01_camera")
        // top deck
        tap("dial.shutter")
        tap("dial.shutter")
        el("dial.shutter").swipeDown()
        usleep(500_000)
        tap("btn.flash")
        tap("btn.flash")
        tap("btn.flash")
        tapIfPresent("btn.macro")
        tapIfPresent("btn.macro")
        tapIfPresent("btn.raw")
        tapIfPresent("btn.raw")
        // knobs and rings
        tap("knob.focus")
        el("knob.focus").swipeLeft()
        tap("dial.look")
        tap("dial.look")
        el("dial.look").swipeRight()
        tap("knob.set")
        el("knob.set").swipeUp()
        tap("turret.lens")
        el("turret.lens").swipeUp()
        usleep(600_000)
        // shutter + auto advance: the counter goes to 1
        let before = Int(value("btn.roll")) ?? 0
        tap("btn.shutter")
        sleep(2)
        XCTAssertEqual(Int(value("btn.roll")), before + 1, "frame counter should advance after a shot")
        shot("02_after_shot")
        // lever by hand (decorative in auto mode, must not block)
        pullLever()
        tap("lever.advance")
        // AUTO/MAN + SET parameters
        tap("lever.mode")
        for p in ["iso", "wb", "ev"] { tap("set.\(p)") }
        for p in ["chip.iso", "chip.wb", "chip.ev"] { tap(p) }
        el("knob.set").swipeDown()
        tap("dial.shutter")
        shot("03_manual")
        tap("lever.mode")
        // depth-of-field button opens the aids
        tap("btn.dof")
        for a in ["aid.histogram", "aid.zebra", "aid.peaking", "aid.grid"] { tap(a) }
        shot("03b_aids")
        for a in ["aid.zebra", "aid.peaking", "aid.grid"] { tap(a) }
        tap("btn.dof")
        // cine: record state
        tap("switch.capture")
        tap("btn.shutter")
        sleep(3)
        XCTAssertEqual(value("led.rec"), "On")
        shot("04_recording")
        tap("btn.shutter")
        sleep(2)
        tap("switch.capture")
        let vf = el("vf.preview")
        if vf.waitForExistence(timeout: 3) { vf.tap() }
        XCTAssertTrue(el("meter.light").exists)
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Build 5: every control sits inside the screen and no two controls overlap (any iPhone size).
    func testLayoutNoOverlap() {
        launch()
        let ids = ["dial.shutter", "btn.flash", "btn.dof", "btn.settings", "btn.roll", "vf.preview",
                   "btn.shutter", "meter.light", "switch.capture", "lever.mode",
                   "turret.lens", "knob.focus", "dial.look", "knob.set", "btn.lookName"]
        let screen = app.windows.firstMatch.frame
        var frames: [(String, CGRect)] = []
        for id in ids {
            let e = el(id)
            XCTAssertTrue(e.waitForExistence(timeout: 6), "missing \(id)")
            guard e.exists else { continue }
            let f = e.frame
            XCTAssertTrue(screen.insetBy(dx: -1, dy: -1).contains(f), "\(id) leaves the screen: \(f) in \(screen)")
            frames.append((id, f))
        }
        for i in 0..<frames.count {
            for j in (i + 1)..<frames.count {
                let a = frames[i].1.insetBy(dx: 1, dy: 1), b = frames[j].1.insetBy(dx: 1, dy: 1)
                XCTAssertFalse(a.intersects(b), "\(frames[i].0) \(frames[i].1) overlaps \(frames[j].0) \(frames[j].1)")
            }
        }
        var report = "screen \(screen)\n"
        for (id, f) in frames { report += "\(id) \(f)\n" }
        let a = XCTAttachment(string: report)
        a.name = "layout_frames"
        a.lifetime = .keepAlways
        add(a)
        shot("00_layout")
    }

    func testManualAdvance() {
        launch(["--manual-advance"])
        let start = Int(value("btn.roll")) ?? 0
        tap("btn.shutter")
        sleep(2)
        XCTAssertEqual(Int(value("btn.roll")), start, "manual advance: counter waits for the lever")
        tap("btn.shutter") // blocked until the lever is pulled; must not crash
        sleep(1)
        pullLever()
        if Int(value("btn.roll")) == start { tap("lever.advance"); sleep(1) }
        XCTAssertEqual(Int(value("btn.roll")), start + 1, "lever stroke advances the frame")
        tap("btn.shutter")
        sleep(2)
        shot("13_manual_advance")
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testSheets() {
        launch()
        tap("btn.lookName")
        if !el("looks.card.natural").waitForExistence(timeout: 4) { tap("btn.lookName") }
        shot("05_looks")
        tap("looks.card.tigris_night")
        tap("looks.card.silver60")
        tap("looks.close")
        tap("btn.settings")
        shot("06_settings")
        tap("theme.tan")
        tap("theme.olive")
        tap("theme.black")
        let adv = el("toggle.advance")
        if adv.waitForExistence(timeout: 3) { adv.tap(); usleep(250_000); adv.tap() }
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

    /// Build 6 intro: the camera assembles by itself, then the leather carousel, then load film.
    func testIntroAndReplay() {
        app.launchArguments = ["--ui-testing", "--demo", "--reset", "--no-onboard", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        sleep(2)
        shot("14_intro_assembling")
        let next = el("onb.colour.next")
        XCTAssertTrue(next.waitForExistence(timeout: 15), "the intro should reach the leather carousel by itself")
        shot("15_intro_colour")
        tap("onb.colour.nextPage")
        tap("onb.colour.nextPage")
        app.swipeLeft()
        usleep(600_000)
        tap("onb.colour.prev")
        tap("onb.colour.next")
        shot("16_intro_load")
        tap("onb.begin")
        sleep(2)
        XCTAssertTrue(el("btn.shutter").waitForExistence(timeout: 6), "camera opens after loading film")
        // replay from Settings, skip, finish
        tap("btn.settings")
        app.swipeUp()
        tap("settings.replay")
        sleep(2)
        tap("onb.skip")
        tap("onb.colour.next")
        tap("onb.begin")
        sleep(2)
        XCTAssertTrue(el("btn.shutter").waitForExistence(timeout: 6))
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testArabicAndOnboarding() {
        app.launchArguments = ["--ui-testing", "--demo", "--reset", "--no-onboard", "-AppleLanguages", "(ar)", "-AppleLocale", "ar_IQ"]
        app.launch()
        sleep(3)
        shot("10_onboarding_ar")
        tapIfPresent("onb.skip")
        tap("onb.colour.next")
        tap("onb.begin")
        sleep(2)
        shot("11_camera_ar")
        tap("dial.look")
        tap("lever.mode")
        tap("knob.focus")
        tap("btn.shutter")
        sleep(2)
        shot("12_manual_ar")
        XCTAssertEqual(app.state, .runningForeground)
    }
}
