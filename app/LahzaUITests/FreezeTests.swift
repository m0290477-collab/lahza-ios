import XCTest

/// Build 63 (owner, build 62 on his Pro Max): "in Settings, when I tap options, the whole app stops", and quick
/// taps on the album, photo/video, flip, PRO and the print slot made the app freeze and turn heavy.
/// These tests open every Settings row and sub-page and come back, then hammer the camera controls ~50 times,
/// and check from inside the app (MainLag, qa.lag) that the main thread was never blocked and the camera is live.
final class FreezeTests: XCTestCase {
    var app: XCUIApplication!

    /// Worst single main-thread stall (ms) allowed after a tap, on the CI simulator's software renderer.
    /// A phone answers far faster; a real freeze is seconds.
    let stallLimit = 1500

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    private func launch() {
        app.launchArguments = ["--ui-testing", "--demo", "--reset", "--onboarded",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        sleep(2)
    }

    private func el(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func value(_ id: String) -> String { (el(id).value as? String) ?? "" }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    @discardableResult
    private func tap(_ id: String, wait: TimeInterval = 8, _ file: StaticString = #filePath, _ line: UInt = #line) -> Bool {
        let e = el(id)
        guard e.waitForExistence(timeout: wait) else {
            XCTFail("missing \(id)", file: file, line: line)
            return false
        }
        e.tap()
        return true
    }

    /// The app answers: a probe is readable and the app is still in front.
    private func assertResponsive(_ step: String, _ file: StaticString = #filePath, _ line: UInt = #line) {
        XCTAssertEqual(app.state, .runningForeground, "app left the foreground after \(step)", file: file, line: line)
        XCTAssertTrue(el("qa.lag").waitForExistence(timeout: 5), "app did not answer after \(step)", file: file, line: line)
    }

    /// name -> (count, median stall, max stall, median busy) from qa.lag.
    private func lag() -> [String: [Int]] {
        var out: [String: [Int]] = [:]
        for part in value("qa.lag").split(separator: " ") {
            let kv = part.split(separator: "=", maxSplits: 1)
            guard kv.count == 2 else { continue }
            let nums = kv[1].split(separator: "/").compactMap { Int($0) }
            out[String(kv[0])] = nums
        }
        return out
    }

    private func assertNoStall(_ names: [String], _ file: StaticString = #filePath, _ line: UInt = #line) {
        sleep(2) // let the last marked second close
        let l = lag()
        print("FREEZE_LAG \(value("qa.lag"))")
        for n in names {
            guard let f = l[n], f.count == 4 else { XCTFail("no main-thread probe for \(n): \(value("qa.lag"))", file: file, line: line); continue }
            XCTAssertLessThan(f[2], stallLimit, "\(n): a tap blocked the main thread for \(f[2]) ms", file: file, line: line)
        }
    }

    private func openSettings() {
        if !el("drawer.panel").exists { tap("drawer.handle") }
        XCTAssertTrue(el("drawer.panel").waitForExistence(timeout: 5), "PRO drawer")
        usleep(400_000)
        tap("btn.settings")
        XCTAssertTrue(el("hub.capture").waitForExistence(timeout: 6), "Settings opened")
    }

    private func scrollHub(to id: String) {
        let e = el(id)
        let list = app.scrollViews.firstMatch
        for _ in 0..<12 {
            if e.exists && e.isHittable { return }
            let win = app.windows.firstMatch.frame
            if e.exists && e.frame.midY < win.midY { list.swipeDown(velocity: 700) } else { list.swipeUp(velocity: 700) }
            usleep(500_000)
        }
    }

    private func back(_ step: String) {
        tap("hub.back")
        XCTAssertTrue(el("hub.capture").waitForExistence(timeout: 6), "back to Settings after \(step)")
    }

    /// From the intro / chooser back to the camera.
    private func finishIntro(_ step: String) {
        XCTAssertTrue(el("intro.view").waitForExistence(timeout: 8), "\(step) opened the intro / chooser")
        let confirm = el("intro.confirm")
        XCTAssertTrue(confirm.waitForExistence(timeout: 60), "\(step): chooser confirm")
        confirm.tap()
        XCTAssertTrue(el("btn.shutter").waitForExistence(timeout: 25), "\(step): back on the camera")
    }

    /// Every row the owner circled (Change camera, Capture, Controls, Guide, Start with, Replay intro), every
    /// option inside the sub-pages, then the rest of Settings; back each time; nothing may stall the main thread.
    func testSettingsEveryOption() {
        launch()
        openSettings()
        shot("63_settings_top")

        // Capture: every option, twice (on and back)
        tap("hub.capture")
        XCTAssertTrue(el("toggle.hdr").waitForExistence(timeout: 6), "Capture page")
        for id in ["toggle.hdr", "toggle.location", "toggle.mirror"] {
            if el(id).waitForExistence(timeout: 3) { el(id).tap(); usleep(250_000); el(id).tap(); usleep(250_000) }
            assertResponsive("Capture \(id)")
        }
        for id in ["picker.resolution", "picker.format"] {
            let p = el(id)
            if p.waitForExistence(timeout: 3), p.buttons.count >= 2 {
                p.buttons.element(boundBy: 1).tap(); usleep(250_000); p.buttons.element(boundBy: 0).tap(); usleep(250_000)
            }
            assertResponsive("Capture \(id)")
        }
        XCTAssertEqual(value("toggle.location"), "1", "Embed location is on by default")
        shot("63_capture")
        back("Capture")

        // Controls
        tap("hub.controls")
        for id in ["toggle.sounds", "toggle.haptics"] {
            if el(id).waitForExistence(timeout: 3) { el(id).tap(); usleep(250_000); el(id).tap(); usleep(250_000) }
        }
        tap("ctl.test")
        assertResponsive("Controls")
        back("Controls")

        // Guide
        tap("hub.guide")
        XCTAssertTrue(el("guide.diagram").waitForExistence(timeout: 6), "Guide page")
        back("Guide")

        // the three pages again, quickly, in and out
        for _ in 0..<3 {
            for id in ["hub.capture", "hub.controls", "hub.guide"] {
                tap(id)
                XCTAssertTrue(el("hub.back").waitForExistence(timeout: 6), "\(id) opened")
                back(id)
            }
        }
        assertResponsive("pages in and out")

        // Start with: open the menu, pick a camera, open again, back to Last camera used
        tap("settings.launchCamera")
        let night = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'N°'")).element(boundBy: 1)
        if night.waitForExistence(timeout: 5) { night.tap() } else { XCTFail("Start with menu did not open") }
        usleep(500_000)
        assertResponsive("Start with pick")
        tap("settings.launchCamera")
        let last = app.buttons["Last camera used"]
        if last.waitForExistence(timeout: 5) { last.tap() } else { XCTFail("Start with menu did not open twice") }
        usleep(500_000)
        assertResponsive("Start with back to last")

        // the rest of Settings: toggles, sheets, detail pages
        scrollHub(to: "toggle.autoSave")
        for id in ["toggle.autoSave", "toggle.autoSave", "toggle.dateStamp", "toggle.dateStamp"] {
            if el(id).exists { el(id).tap(); usleep(300_000) }
        }
        scrollHub(to: "toggle.shake")
        for id in ["toggle.shake", "toggle.shake", "toggle.filmPack", "toggle.filmPack"] {
            if el(id).exists { el(id).tap(); usleep(300_000) }
        }
        scrollHub(to: "hub.shortcuts")
        tap("hub.shortcuts")
        XCTAssertTrue(el("shortcuts.sheet").waitForExistence(timeout: 5), "Shortcuts sheet")
        tap("shortcuts.close")
        scrollHub(to: "about.whatsNew")
        tap("about.whatsNew")
        XCTAssertTrue(el("info.sheet").waitForExistence(timeout: 5), "What's New")
        tap("info.close")
        scrollHub(to: "about.thanks")
        tap("about.thanks")
        XCTAssertTrue(el("info.sheet").waitForExistence(timeout: 5), "Acknowledgements")
        tap("info.close")
        scrollHub(to: "hub.achievements")
        if el("hub.achievements").exists {
            tap("hub.achievements")
            XCTAssertTrue(el("hub.back").waitForExistence(timeout: 6), "Achievements")
            back("Achievements")
        }
        assertResponsive("rest of Settings")
        assertNoStall(["settings"])

        // Replay intro (circled): closes Settings, plays the film, back to the camera
        scrollHub(to: "settings.replay")
        tap("settings.replay")
        finishIntro("Replay intro")
        assertResponsive("Replay intro")

        // Change camera (circled): closes Settings, opens the chooser, back to the camera
        openSettings()
        scrollHub(to: "hub.changeCamera")
        tap("hub.changeCamera")
        finishIntro("Change camera")
        assertResponsive("Change camera")
        XCTAssertTrue(el("btn.shutter").isHittable, "camera usable after Settings")
        shot("63_settings_done")
    }

    /// ~50 quick taps over the controls the owner circled: album, photo/video, flip, PRO, the print slot.
    /// The main thread must never stall and the viewfinder must be live, with no switch cover left on, after.
    func testRapidCameraControls() {
        launch()
        XCTAssertTrue(el("qa.engine").waitForExistence(timeout: 8), "engine probe")
        var taps = 0
        for round in 0..<8 {
            // photo / video, twice, back to back
            if tap("switch.capture") { taps += 1 }
            if tap("switch.capture") { taps += 1 }
            // front / back, twice
            if tap("toggle.flip") { taps += 1 }
            if tap("toggle.flip") { taps += 1 }
            // PRO open + close
            if tap("drawer.handle") { taps += 1 }
            if tap("drawer.handle") { taps += 1 }
            // album button, then the print slot (each opens the album; close it at once)
            if round % 2 == 0 {
                if tap("btn.roll") { taps += 1 }
            } else {
                if tap("slot.print") { taps += 1 }
            }
            if tap("roll.close", wait: 10) { taps += 1 }
            assertResponsive("round \(round)")
        }
        print("RAPID_TAPS \(taps)")
        XCTAssertGreaterThanOrEqual(taps, 48, "about 50 taps went through")
        shot("63_after_rapid_taps")

        // the camera settles: no cover left, frames flowing, back camera in photo mode works
        var settled = false
        for _ in 0..<60 where !settled {
            settled = value("qa.engine").contains("switching=0")
            if !settled { usleep(100_000) }
        }
        XCTAssertTrue(settled, "switch cover left on after the taps: \(value("qa.engine"))")
        let a = frameCount()
        sleep(2)
        let b = frameCount()
        XCTAssertGreaterThan(b, a + 5, "viewfinder frozen after the taps (\(a) -> \(b))")
        assertNoStall(["toggle", "flip", "drawer", "roll"])
        XCTAssertTrue(el("btn.shutter").waitForExistence(timeout: 5))
        el("btn.shutter").tap()
        XCTAssertTrue(el("print.out").waitForExistence(timeout: 10), "a photo after the taps")
        XCTAssertEqual(app.state, .runningForeground)
    }

    private func frameCount() -> Int {
        for part in value("qa.engine").split(separator: " ") where part.hasPrefix("frames=") {
            return Int(part.dropFirst(7)) ?? -1
        }
        return -1
    }
}
