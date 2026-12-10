import XCTest

/// Taps every control of the instant camera in demo mode (simulator, bundled scene instead of a camera)
/// and records screenshots.
final class LahzaUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    private func launch(_ extra: [String] = [], lang: String = "en", onboarded: Bool = true) {
        app.launchArguments = ["--ui-testing", "--demo", "--reset", onboarded ? "--onboarded" : "--no-onboard",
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

    private func tapIfPresent(_ id: String) {
        let e = el(id)
        if e.waitForExistence(timeout: 2) { e.tap(); usleep(300_000) }
    }

    private func value(_ id: String) -> String {
        (el(id).value as? String) ?? ""
    }

    private func openDrawer() {
        if !el("drawer.panel").exists { tap("drawer.handle") }
        XCTAssertTrue(el("drawer.panel").waitForExistence(timeout: 4), "drawer did not open")
        usleep(400_000)
    }

    private func closeDrawer() {
        if el("drawer.panel").exists { tap("drawer.handle") }
        usleep(500_000)
    }

    func testCameraControls() {
        launch()
        shot("01_camera")
        // body
        tap("btn.flash")
        tap("btn.flash")
        tap("btn.flash")
        tapIfPresent("toggle.flip")
        tapIfPresent("toggle.flip")
        tap("dial.look")
        tap("dial.look")
        el("dial.look").swipeRight()
        usleep(500_000)
        tapIfPresent("vfchip.uw")
        tapIfPresent("vfchip.w")
        // shutter: flash, clack, the print comes out
        let before = Int(value("btn.roll")) ?? 0
        tap("btn.shutter")
        XCTAssertTrue(el("print.out").waitForExistence(timeout: 6), "print should slide out after a shot")
        sleep(1)
        shot("02_print")
        XCTAssertEqual(Int(value("btn.roll")), before + 1, "print counter should advance after a shot")
        sleep(6)
        // pro drawer: every pro control
        openDrawer()
        shot("03_drawer")
        for k in ["knob.shutter", "knob.iso", "knob.wb", "knob.focus", "knob.ev"] { tap(k) }
        el("knob.iso").swipeUp()
        el("knob.ev").swipeDown()
        XCTAssertEqual(value("toggle.auto"), "MANUAL", "turning a manual knob switches to manual")
        shot("04_manual")
        tap("toggle.auto")
        tap("look.tigris_night")
        tap("look.silver60")
        for a in ["aid.grid", "aid.histogram", "aid.zebra", "aid.peaking"] { tap(a) }
        tapIfPresent("toggle.raw")
        tapIfPresent("toggle.raw")
        shot("05_aids")
        for a in ["aid.histogram", "aid.zebra", "aid.peaking", "aid.grid"] { tap(a) }
        tapIfPresent("lens.uw")
        tapIfPresent("lens.w2")
        tapIfPresent("lens.w")
        tapIfPresent("btn.macro")
        tapIfPresent("btn.macro")
        tap("btn.timer")
        tap("btn.timer")
        tap("btn.timer")
        XCTAssertEqual(value("btn.timer"), "Off")
        // video
        tap("switch.capture")
        closeDrawer()
        tap("btn.shutter")
        sleep(3)
        XCTAssertEqual(value("led.rec"), "On")
        shot("06_recording")
        tap("btn.shutter")
        sleep(3)
        openDrawer()
        tap("switch.capture")
        closeDrawer()
        let vf = el("vf.preview")
        if vf.waitForExistence(timeout: 3) { vf.tap() }
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Every control on the camera body sits inside the screen and no two overlap (any iPhone size).
    func testLayoutNoOverlap() {
        launch()
        checkLayout(["btn.flash", "btn.settings", "led.rec", "toggle.flip", "vf.preview", "btn.roll", "btn.shutter",
                     "dial.look", "label.look", "slot.print", "drawer.handle"], name: "layout_camera")
        shot("00_layout")
        openDrawer()
        var drawer = ["drawer.handle", "toggle.auto", "switch.capture", "knob.shutter", "knob.iso", "knob.wb", "knob.focus", "knob.ev",
                      "aid.grid", "aid.histogram", "aid.zebra", "aid.peaking", "btn.timer"]
        for opt in ["toggle.raw", "lens.uw", "lens.w", "lens.w2", "lens.tele", "btn.macro"] where el(opt).exists { drawer.append(opt) }
        checkLayout(drawer, name: "layout_drawer")
        shot("00_layout_drawer")
    }

    private func checkLayout(_ ids: [String], name: String) {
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
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testSelfTimer() {
        launch(["-timer", "3"])
        let start = Int(value("btn.roll")) ?? 0
        tap("btn.shutter")
        XCTAssertTrue(el("vf.countdown").waitForExistence(timeout: 2), "self-timer countdown should show")
        shot("07_timer")
        sleep(5)
        XCTAssertEqual(Int(value("btn.roll")), start + 1, "self-timer fires the shutter")
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testSheets() {
        launch()
        tap("btn.settings")
        shot("08_settings")
        let f = el("picker.format")
        if f.waitForExistence(timeout: 3) { f.buttons.element(boundBy: 1).tap(); usleep(250_000); f.buttons.element(boundBy: 0).tap() }
        app.swipeUp()
        for t in ["toggle.sounds", "toggle.haptics"] {
            let e = el(t)
            if e.waitForExistence(timeout: 3) { e.tap(); usleep(200_000); e.tap() }
        }
        app.swipeDown()
        tap("settings.replay")
        XCTAssertTrue(el("intro.view").waitForExistence(timeout: 5), "Replay intro should open the intro")
        sleep(2)
        shot("09_replay")
        let skip = el("intro.skip")
        if skip.waitForExistence(timeout: 20) { skip.tap() }
        sleep(1)
        XCTAssertTrue(el("btn.shutter").waitForExistence(timeout: 4))
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testRoll() {
        launch()
        tap("btn.shutter")
        sleep(2)
        tap("btn.shutter")
        sleep(7)
        tap("btn.roll")
        shot("10_album")
        tap("roll.filter")
        tap("roll.filter")
        tap("roll.item.0")
        shot("11_print_detail")
        tap("roll.fav")
        tap("roll.delete")
        let confirm = app.buttons["roll.delete.confirm"].firstMatch
        let byLabel = app.buttons["Remove from album"].firstMatch
        if confirm.waitForExistence(timeout: 3) { confirm.tap() } else if byLabel.waitForExistence(timeout: 2) { byLabel.tap() }
        usleep(500_000)
        let close = el("roll.detail.close")
        if close.waitForExistence(timeout: 3) { close.tap() }
        tap("roll.close")
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testArabicAndOnboarding() {
        launch(["--skip-intro"], lang: "ar", onboarded: false)
        sleep(1)
        shot("12_welcome_ar")
        tap("onb.begin")
        sleep(2)
        shot("13_camera_ar")
        tap("dial.look")
        openDrawer()
        tap("toggle.auto")
        tap("knob.focus")
        shot("14_drawer_ar")
        closeDrawer()
        tap("btn.shutter")
        sleep(2)
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// First launch plays the 3D intro; Skip goes to the welcome card, then the camera.
    func testIntro() {
        launch(onboarded: false)
        XCTAssertTrue(el("intro.view").waitForExistence(timeout: 5), "intro should play on first launch")
        sleep(3)
        shot("15_intro_mid")
        let skip = el("intro.skip")
        if skip.waitForExistence(timeout: 20) { skip.tap() }
        XCTAssertTrue(el("onb.begin").waitForExistence(timeout: 15), "welcome card after the intro")
        tap("onb.begin")
        XCTAssertTrue(el("btn.shutter").waitForExistence(timeout: 5))
        XCTAssertEqual(app.state, .runningForeground)
    }
}
