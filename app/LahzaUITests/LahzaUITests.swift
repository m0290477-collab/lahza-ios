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
        el("dial.look").tap()
        XCTAssertTrue(el("vf.lookToast").waitForExistence(timeout: 1.5), "the look name should pop up on the glass")
        usleep(300_000)
        tap("dial.look")
        el("dial.look").swipeRight()
        usleep(500_000)
        tapIfPresent("vfchip.uw")
        tapIfPresent("vfchip.w")
        // drag on the glass: exposure (up/down) and focus (left/right)
        el("vf.preview").swipeUp()
        el("vf.preview").swipeLeft()
        usleep(400_000)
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
        checkLayout(cameraIDs, name: "layout_camera")
        shot("00_layout")
        openDrawer()
        var drawer = ["drawer.handle", "toggle.auto", "switch.capture", "btn.customize", "btn.settings", "knob.shutter", "knob.iso", "knob.wb", "knob.focus", "knob.ev",
                      "aid.grid", "aid.histogram", "aid.zebra", "aid.peaking", "btn.timer"]
        for opt in ["toggle.raw", "lens.uw", "lens.w", "lens.w2", "lens.tele", "btn.macro"] where el(opt).exists { drawer.append(opt) }
        checkLayout(drawer, name: "layout_drawer")
        shot("00_layout_drawer")
    }

    private let cameraIDs = ["btn.flash", "led.rec", "toggle.flip", "vf.preview", "btn.roll", "btn.shutter",
                             "dial.look", "label.look", "slot.print", "drawer.handle"]

    /// The body relayouts sideways: everything still on screen, nothing overlapping, the shutter works.
    func testLandscape() {
        launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        shot("16_landscape")
        checkLayout(cameraIDs, name: "layout_landscape")
        tap("btn.shutter")
        XCTAssertTrue(el("print.out").waitForExistence(timeout: 6), "print in landscape")
        sleep(2)
        shot("17_landscape_print")
        openDrawer()
        shot("18_landscape_drawer")
        closeDrawer()
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Customize: presets, a part tab, a swatch, a body shape, done.
    func testCustomize() {
        launch()
        openDrawer()
        tap("btn.customize")
        XCTAssertTrue(el("customize.view").waitForExistence(timeout: 5), "customize opens")
        sleep(2)
        tap("customize.preset.mint")
        sleep(1)
        shot("19_customize")
        tap("customize.tab.bezel")
        tap("customize.swatch.3")
        tap("customize.shape.block")
        sleep(1)
        shot("20_customize_custom")
        tap("customize.done")
        XCTAssertTrue(el("btn.shutter").waitForExistence(timeout: 5))
        sleep(1)
        shot("21_camera_custom")
        XCTAssertEqual(app.state, .runningForeground)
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
        openDrawer()
        tap("btn.settings")
        XCTAssertTrue(el("hub.customize").waitForExistence(timeout: 5), "settings hub")
        shot("08_settings")
        tap("hub.capture")
        let f = el("picker.format")
        if f.waitForExistence(timeout: 3) { f.buttons.element(boundBy: 1).tap(); usleep(250_000); f.buttons.element(boundBy: 0).tap() }
        tapIfPresent("toggle.hdr"); tapIfPresent("toggle.hdr")
        shot("08b_capture")
        tap("hub.back")
        tap("hub.controls")
        for t in ["toggle.sounds", "toggle.haptics"] {
            let e = el(t)
            if e.waitForExistence(timeout: 3) { e.tap(); usleep(200_000); e.tap() }
        }
        tap("ctl.test")
        tap("hub.back")
        tap("hub.styles")
        tap("look.eye.baghdad_dusk")
        tap("look.eye.baghdad_dusk")
        shot("08c_styles")
        tap("style.desert_gold")
        tap("style.use")
        sleep(1)
        tap("hub.back")
        tap("hub.guide")
        XCTAssertTrue(el("guide.diagram").waitForExistence(timeout: 4))
        shot("08d_guide")
        tap("hub.back")
        app.swipeUp()
        tap("hub.achievements")
        shot("08e_achievements")
        tap("hub.back")
        // bring Replay intro on screen by dragging the hub's list (a swipe down at the top closed the sheet)
        let replay = el("settings.replay")
        XCTAssertTrue(replay.waitForExistence(timeout: 5), "missing settings.replay")
        for _ in 0..<3 where replay.exists && !replay.isHittable {
            let win = app.windows.firstMatch
            let dy = win.frame.midY - replay.frame.midY
            let c = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            c.press(forDuration: 0.1, thenDragTo: c.withOffset(CGVector(dx: 0, dy: dy * 0.9)))
            usleep(800_000)
        }
        tap("settings.replay")
        XCTAssertTrue(el("intro.view").waitForExistence(timeout: 5), "Replay intro should open the intro")
        XCTAssertFalse(el("intro.skip").exists, "no skip button")
        sleep(3)
        shot("09_replay")
        let confirm = el("intro.confirm")
        XCTAssertTrue(confirm.waitForExistence(timeout: 45), "colour step after the build")
        confirm.tap()
        XCTAssertTrue(el("btn.shutter").waitForExistence(timeout: 25))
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

    /// First launch plays the 3D intro (no skip): build + permissions checklist, choose a colourway, finale.
    func testIntro() {
        launch(onboarded: false)
        XCTAssertTrue(el("intro.view").waitForExistence(timeout: 5), "intro should play on first launch")
        XCTAssertFalse(el("intro.skip").exists, "no skip button")
        sleep(5)
        shot("15_intro_build")
        XCTAssertTrue(el("intro.perm.camera").exists, "permission checklist under the camera")
        let confirm = el("intro.confirm")
        XCTAssertTrue(confirm.waitForExistence(timeout: 45), "choose your camera step")
        sleep(1)
        let card = el("intro.card.lilac")
        if card.waitForExistence(timeout: 3) { card.tap() }
        sleep(2)
        shot("15b_intro_choose")
        confirm.tap()
        sleep(3)
        shot("15c_intro_finale")
        XCTAssertTrue(el("btn.shutter").waitForExistence(timeout: 25), "camera after the intro")
        sleep(1)
        shot("15d_camera_lilac")
        XCTAssertEqual(app.state, .runningForeground)
    }
}
